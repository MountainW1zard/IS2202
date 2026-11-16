library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.riscv_lib.all;

-- Execute stage: operand selection (with forwarding as decided by the
-- hazard unit), ALU, branch resolution and jump target computation.
-- A taken branch/jump is reported combinationally through
-- 'redirect' so that the fetch and decode stages can flush the two
-- wrong-path instructions in the same cycle.
entity execute is
  port ( clk      : in  std_logic;
         reset    : in  std_logic;
         decoded  : in  ExecPacket;
         regwrite : in  RegWrite;       -- MEM/WB result, for forwarding
         fwd_rs1  : in  Forward_t;
         fwd_rs2  : in  Forward_t;
         hold     : in  std_logic;      -- memory wait: hold everything
         mem      : out MemPacket;
         redirect : out Redirect;
         halt     : out std_logic);
end entity;

architecture RTL of execute is
  signal exmem    : MemPacket;     -- = mem (instruction now in MEM)
  signal rs1, rs2 : Word;          -- register values after forwarding
  signal A, B     : Word;          -- ALU operands
  signal alu_res  : Word;
  signal cond     : std_logic;     -- branch condition true
  signal taken    : std_logic;
  signal base     : Word;          -- jump target base
begin

  mem <= exmem;

  ---------------------------- Forwarding -----------------------------------
  with fwd_rs1 select
    rs1 <= exmem.result   when FWD_MEM,
           regwrite.data  when FWD_WB,
           decoded.rs1    when others;

  with fwd_rs2 select
    rs2 <= exmem.result   when FWD_MEM,
           regwrite.data  when FWD_WB,
           decoded.rs2    when others;

  with decoded.op1_src select
    A <= rs1              when OP1_RS1,
         decoded.pc       when OP1_PC,
         (others => '0')  when others;    -- OP1_ZERO

  with decoded.op2_src select
    B <= rs2                 when OP2_RS2,
         decoded.imm         when OP2_IMM,
         to_unsigned(4, 32)  when others;  -- OP2_FOUR

  ---------------------------- ALU ------------------------------------------
  process (decoded, A, B)
  begin
    case decoded.alu_op is
      -- TODO (Assignment 1.1): implement aluADD (A - B when alu_alt = '1'),
      -- aluSLL, aluSLT, aluSLTU, aluXOR, aluOR and aluAND according to the
      -- table in the lab text. aluSRL below shows how the operands are read
      -- and how the result is written.
      when aluSRL  => if decoded.alu_alt = '1' then
                        alu_res <= unsigned(shift_right(signed(A), to_integer(B(4 downto 0))));
                      else
                        alu_res <= shift_right(A, to_integer(B(4 downto 0)));
                      end if;
      -- TODO (Assignment 4.1): aluSELB, rd = rs2 if rs1(0) = '1' else 0
      when others  => alu_res <= (others => '0');
    end case;
  end process;

  ---------------------------- Branches and jumps ---------------------------
  -- TODO (Assignment 1.1): evaluate the branch condition selected by
  -- decoded.funct3 (brEQ, brNE, brLT, brGE, brLTU, brGEU) on the forwarded
  -- register values rs1 and rs2.
  cond <= '0';

  base <= rs1 when decoded.jump = J_JALR else decoded.pc;

  redirect.target <= (base + decoded.imm) and x"FFFFFFFE" when decoded.jump = J_JALR else
                     base + decoded.imm;

  taken <= cond when decoded.jump = J_BRANCH else
           '0'  when decoded.jump = J_NONE   else
           '1';

  -- Resolved only once the pipeline moves again
  redirect.taken <= taken and not hold;
  halt           <= '1' when (decoded.jump = J_HALT and hold = '0') else '0';

  ---------------------------- EX/MEM register ------------------------------
  process (clk)
  begin
    if rising_edge(clk) then
      if reset = '1' then
        exmem <= NOP_Mem;
      elsif hold = '0' then
        exmem.result <= alu_res;
        exmem.data   <= rs2;
        exmem.funct3 <= decoded.funct3;
        exmem.mem_rd <= decoded.mem_rd;
        exmem.mem_wr <= decoded.mem_wr;
        exmem.rd     <= decoded.rd;
      end if;
    end if;
  end process;

end architecture RTL;
