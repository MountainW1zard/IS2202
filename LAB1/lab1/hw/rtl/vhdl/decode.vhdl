library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.riscv_lib.all;

-- Decode stage: register file, immediate generation and instruction
-- decoding into an ExecPacket for the execute stage.
--
-- The register file is written at the clock edge by the writeback stage and
-- is read-through (a value written in this cycle is visible to the
-- instruction being decoded). The registers the instruction reads are
-- reported to the hazard unit, which may stall this stage for one cycle
-- (a bubble goes to EX). While the memory stage waits for an external
-- access the whole pipeline holds, including the ID/EX register.
--
-- The stage also owns the two performance counters of the RISC-V
-- unprivileged ISA, cycle and instret (64 bits each), readable with
-- rdcycle, rdcycleh, rdinstret and rdinstreth. A counter read is turned
-- into "rd = 0 + counter", the same path LUI uses. The value is sampled
-- when the read is decoded, so the difference of two rdinstret reads is
-- the number of instructions between them plus one (the first read).
entity decode is
  port ( clk      : in  std_logic;
         reset    : in  std_logic;
         fetched  : in  FetchPacket;
         instr    : in  Word;
         flush    : in  std_logic;
         stall    : in  std_logic;      -- load-use: hold IF/ID, bubble into EX
         hold     : in  std_logic;      -- memory wait: hold everything
         regwrite : in  RegWrite;
         decoded  : out ExecPacket;
         id_rs1   : out RegNr;          -- registers read by this instruction
         id_rs2   : out RegNr);         -- (0 = not used)
end entity;

architecture RTL of decode is

  type RegisterFile_t is array (0 to 31) of Word;
  signal RegisterFile : RegisterFile_t := (others => (others => '0'));

  -- The SRAM output register (instr) cannot be held, so the instruction is
  -- saved here during a stall cycle.
  signal instr_hold : Word;
  signal held       : std_logic := '0';
  signal cur        : Word;              -- instruction being decoded

  -- Instruction fields
  alias opc    : Opcode is cur(6 downto 0);
  alias rd     : RegNr  is cur(11 downto 7);
  alias rs1    : RegNr  is cur(19 downto 15);
  alias rs2    : RegNr  is cur(24 downto 20);
  alias funct3 : Funct3 is cur(14 downto 12);

  signal imm_i, imm_s, imm_b, imm_u, imm_j : Word;
  signal rs1_val, rs2_val                  : Word;
  signal uses_rs1, uses_rs2                : std_logic;
  signal ex                                : ExecPacket;   -- = decoded

  -- Performance counters (CSRs 0xC00/0xC80 cycle, 0xC02/0xC82 instret)
  alias  csr          : unsigned(11 downto 0) is cur(31 downto 20);
  signal cycle_cnt    : unsigned(63 downto 0) := (others => '0');
  signal instret_cnt  : unsigned(63 downto 0) := (others => '0');
  signal csr_value    : Word;
  signal csr_sel      : unsigned(1 downto 0);   -- high half, instret

begin

  cur     <= instr_hold when held = '1' else instr;
  decoded <= ex;

  ---------------------------- Immediates ----------------------------------
  imm_i <= unsigned(resize(signed(cur(31 downto 20)), 32));
  imm_u <= unsigned'(cur(31 downto 12) & x"000");
  -- TODO (Assignment 1.4): the S, B and J immediates (see the instruction
  -- formats in the lab text; imm_i and imm_u above show the two patterns).
  imm_s <= (others => '0');
  imm_b <= (others => '0');
  imm_j <= (others => '0');

  ---------------------------- Register file read ---------------------------
  -- TODO (Assignment 1.4): x0 must always read as zero, and a value being
  -- written back in this cycle (regwrite) must be read through.
  rs1_val <= RegisterFile(to_integer(rs1));
  rs2_val <= RegisterFile(to_integer(rs2));

  ---------------------------- Counter selected by a CSR read -------------
  csr_sel <= csr(7 downto 7) & csr(1 downto 1);
  with csr_sel select
    csr_value <= cycle_cnt(31 downto 0)    when "00",     -- cycle, time
                 instret_cnt(31 downto 0)  when "01",     -- instret
                 cycle_cnt(63 downto 32)   when "10",     -- cycleh, timeh
                 instret_cnt(63 downto 32) when others;   -- instreth

  ---------------------------- Registers read (to the hazard unit) ---------
  -- TODO (Assignment 4.1): the custom-0 instruction reads rs1 and rs2 too
  uses_rs1 <= '1' when (opc = opJALR or opc = opBRANCH or opc = opLOAD or
                        opc = opSTORE or opc = opIMM or opc = opREG) else '0';
  uses_rs2 <= '1' when (opc = opBRANCH or opc = opSTORE or opc = opREG) else '0';

  id_rs1 <= rs1 when (fetched.valid = '1' and uses_rs1 = '1') else (others => '0');
  id_rs2 <= rs2 when (fetched.valid = '1' and uses_rs2 = '1') else (others => '0');

  ---------------------------- Decode ---------------------------------------
  process (clk)
  begin
    if rising_edge(clk) then

      -- Performance counters: every clock, and every instruction leaving EX
      cycle_cnt <= cycle_cnt + 1;
      if ex.valid = '1' and hold = '0' then
        instret_cnt <= instret_cnt + 1;
      end if;

      -- Register file write (from the writeback stage)
      if regwrite.rd /= 0 then
        RegisterFile(to_integer(regwrite.rd)) <= regwrite.data;
      end if;

      -- Keep the instruction while stalled
      held       <= (stall or hold) and not reset;
      instr_hold <= cur;

      if reset = '1' then
        ex <= NOP_Exec;
      elsif hold = '1' then
        null;                              -- ID/EX register holds
      -- TODO (Assignment 1.4): an invalid instruction, a flush or a stall
      -- must send a bubble (NOP_Exec) into the execute stage.
      else
        ex        <= NOP_Exec;
        ex.valid  <= '1';
        ex.pc     <= fetched.pc;
        ex.rs1    <= rs1_val;
        ex.rs2    <= rs2_val;
        ex.funct3 <= funct3;
        if uses_rs1 = '1' then ex.rs1_nr <= rs1; end if;
        if uses_rs2 = '1' then ex.rs2_nr <= rs2; end if;

        case opc is
          when opLUI =>                    -- rd = imm
            ex.op1_src <= OP1_ZERO;
            ex.op2_src <= OP2_IMM;
            ex.imm     <= imm_u;
            ex.rd      <= rd;

          when opAUIPC =>                  -- rd = pc + imm
            ex.op1_src <= OP1_PC;
            ex.op2_src <= OP2_IMM;
            ex.imm     <= imm_u;
            ex.rd      <= rd;

          when opJAL =>                    -- rd = pc + 4, pc = pc + imm
            ex.op1_src <= OP1_PC;
            ex.op2_src <= OP2_FOUR;
            ex.imm     <= imm_j;
            ex.jump    <= J_JAL;
            ex.rd      <= rd;

          -- TODO (Assignment 1.4): decode opJALR (rd = pc + 4, pc = rs1 + imm),
          -- opBRANCH (pc = pc + imm if condition), opLOAD (rd = mem[rs1 + imm]),
          -- opSTORE (mem[rs1 + imm] = rs2), opIMM (rd = rs1 op imm; the ALU
          -- operation is funct3, SRAI is selected by bit 30) and opREG
          -- (rd = rs1 op rs2; the alternative operation is bit 30).

          -- TODO (Assignment 4.1): decode the custom-0 opcode (selb, R-type,
          -- funct3 = 0): operands rs1 and rs2, ALU operation aluSELB, writes rd.

          when opSYSTEM =>
            if funct3 = "000" and cur(20) = '1' then   -- EBREAK: stop the core
              ex.jump <= J_HALT;
              ex.imm  <= to_unsigned(4, 32);
            elsif funct3 = "010" and rs1 = 0 and csr(11 downto 8) = x"C" then
              ex.op1_src <= OP1_ZERO;      -- rdcycle/rdinstret (csrrs rd, csr, x0):
              ex.op2_src <= OP2_IMM;       -- rd = 0 + counter
              ex.imm     <= csr_value;
              ex.rd      <= rd;
            end if;                        -- ECALL and other CSR instructions: nop

          when opFENCE =>
            if funct3 = "001" then         -- FENCE.I: refetch what follows, so
              ex.jump <= J_JAL;            -- that stores to code are visible
              ex.imm  <= to_unsigned(4, 32);
            end if;                        -- FENCE: nop

          when others => null;             -- unknown: nop
        end case;
      end if;
    end if;
  end process;

end architecture RTL;
