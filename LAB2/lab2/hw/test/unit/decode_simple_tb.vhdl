library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.riscv_lib.all;
use work.unit_lib.all;

-- Unit test for the slot 1 decoder (Lab 2, Assignment 1.6). The testbench
-- plays pre-decode and offers an instruction in slot 1 of the IssuePacket
-- (slot 0 holds a load, which decode_simple must ignore). It also plays the
-- register file (a plain array it writes itself, read on ports 2 and 3), so
-- the test depends on no other unit.
entity decode_simple_tb is
end entity;

architecture SIM of decode_simple_tb is
  signal clk      : std_logic := '0';
  signal reset    : std_logic := '1';
  signal instr    : Word := (others => '0');      -- slot 1 instruction
  signal pc_in    : Word := x"00000100";          -- address of slot 0
  signal v1       : std_logic := '0';             -- slot 1 valid
  signal issued   : IssuePacket;
  signal flush    : std_logic := '0';
  signal stall    : std_logic := '0';
  signal hold     : std_logic := '0';
  signal decoded  : ExecPacket;
  signal id_rs1   : RegNr;
  signal id_rs2   : RegNr;
  signal done     : boolean := false;
  -- The register file, played by the testbench (read ports 2 and 3)
  type Regs_t is array (0 to 31) of Word;
  signal regs   : Regs_t := (others => (others => '0'));
  signal rf_rs1, rf_rs2         : RegNr;
  signal rf_rs1_val, rf_rs2_val : Word;

  constant f7_0   : unsigned(6 downto 0) := "0000000";
  constant f7_alt : unsigned(6 downto 0) := "0100000";
  constant LW     : Word := enc_i(opLOAD, "010", 1, 2, 0);
begin
  clk <= not clk after 5 ns when not done;

  issued.pc    <= pc_in;
  issued.instr <= instr & LW;
  issued.valid <= ('1', v1);

  DUT: entity work.decode_simple
    port map (clk, reset, issued, flush, stall, hold,
              rf_rs1, rf_rs2, rf_rs1_val, rf_rs2_val, decoded, id_rs1, id_rs2);

  rf_rs1_val <= regs(to_integer(rf_rs1));
  rf_rs2_val <= regs(to_integer(rf_rs2));

  process
    variable fails : natural := 0;
    procedure cycle is
    begin
      wait until rising_edge(clk);
      wait for 1 ns;
    end procedure;
    procedure decode_instr (i : Word) is
    begin
      instr <= i;
      v1    <= '1';
      wait for 1 ns;
      cycle;
    end procedure;
    procedure write_reg (rd : natural; v : integer) is
    begin
      regs(rd) <= to_word(v);
      wait for 1 ns;
    end procedure;
    -- An OP instruction: rd = rs1 op rs2
    procedure check_op (f3 : Funct3; f7 : unsigned(6 downto 0); alt : std_logic; name : string) is
    begin
      decode_instr(enc_r(opREG, f3, f7, 8, 5, 6));
      check(decoded.valid = '1' and decoded.alu_op = '0' & f3 and decoded.alu_alt = alt,
            name & ": ALU operation", fails);
      check(decoded.op1_src = OP1_RS1 and decoded.op2_src = OP2_RS2 and decoded.rd = 8,
            name & ": operands and rd", fails);
    end procedure;
  begin
    cycle;
    reset <= '0';
    cycle;
    check(decoded.valid = '0' and decoded.rd = 0, "reset: NOP", fails);
    write_reg(5, 50);
    write_reg(6, 60);

    -- OP: every operation, register operands and values, slot 1 address
    decode_instr(enc_r(opREG, "000", f7_0, 8, 5, 6));
    check(decoded.valid = '1' and decoded.pc = x"00000104", "add: valid, pc of slot 1 (pc + 4)", fails);
    check(decoded.rs1 = 50 and decoded.rs2 = 60, "add: register values from read ports 2 and 3", fails);
    check(decoded.rs1_nr = 5 and decoded.rs2_nr = 6, "add: register numbers for forwarding", fails);
    check(decoded.jump = J_NONE and decoded.mem_rd = '0' and decoded.mem_wr = '0', "add: no jump, no memory", fails);
    check_op("000", f7_0,   '0', "add");
    check_op("000", f7_alt, '1', "sub");
    check_op("001", f7_0,   '0', "sll");
    check_op("010", f7_0,   '0', "slt");
    check_op("011", f7_0,   '0', "sltu");
    check_op("100", f7_0,   '0', "xor");
    check_op("101", f7_0,   '0', "srl");
    check_op("101", f7_alt, '1', "sra");
    check_op("110", f7_0,   '0', "or");
    check_op("111", f7_0,   '0', "and");

    -- OP-IMM: immediate operand, sign extended; only SRAI uses bit 30
    decode_instr(enc_i(opIMM, "000", 9, 5, -3));
    check(decoded.op1_src = OP1_RS1 and decoded.op2_src = OP2_IMM and decoded.imm = x"FFFFFFFD",
          "addi: rs1 + sign-extended immediate", fails);
    check(decoded.alu_op = aluADD and decoded.rd = 9 and decoded.rs1_nr = 5 and decoded.rs2_nr = 0,
          "addi: operation, rd, only rs1 read", fails);
    decode_instr(enc_i(opIMM, "101", 9, 5, 16#400# + 3));        -- srai x9, x5, 3
    check(decoded.alu_op = aluSRL and decoded.alu_alt = '1', "srai: arithmetic shift", fails);
    decode_instr(enc_i(opIMM, "101", 9, 5, 3));                  -- srli
    check(decoded.alu_op = aluSRL and decoded.alu_alt = '0', "srli: logical shift", fails);
    decode_instr(enc_i(opIMM, "111", 9, 5, 16#400#));            -- andi with bit 30 set
    check(decoded.alu_op = aluAND and decoded.alu_alt = '0', "andi: bit 30 is part of the immediate", fails);

    -- LUI and AUIPC
    decode_instr(enc_u(opLUI, 10, 16#12345#));
    check(decoded.op1_src = OP1_ZERO and decoded.op2_src = OP2_IMM and decoded.imm = x"12345000" and
          decoded.rd = 10 and decoded.rs1_nr = 0 and decoded.rs2_nr = 0, "lui: 0 + upper immediate", fails);
    decode_instr(enc_u(opAUIPC, 11, 1));
    check(decoded.op1_src = OP1_PC and decoded.imm = x"00001000" and decoded.pc = x"00000104" and
          decoded.rd = 11, "auipc: pc of slot 1 + upper immediate", fails);

    -- selb (custom-0)
    decode_instr(enc_r(opCUSTOM0, "000", f7_0, 7, 5, 6));
    check(decoded.alu_op = aluSELB and decoded.rd = 7 and decoded.rs1_nr = 5 and decoded.rs2_nr = 6,
          "selb: custom ALU operation, both registers", fails);

    -- Registers reported to the hazard unit (combinational)
    instr <= enc_r(opREG, "000", f7_0, 8, 5, 6);
    wait for 1 ns;
    check(id_rs1 = 5 and id_rs2 = 6 and rf_rs1 = 5 and rf_rs2 = 6, "id_rs1/id_rs2 and read ports for add", fails);
    instr <= enc_i(opIMM, "000", 8, 5, 6);                       -- imm field = 6: not a register
    wait for 1 ns;
    check(id_rs1 = 5 and id_rs2 = 0, "id_rs1/id_rs2 for addi", fails);
    instr <= enc_u(opLUI, 9, 1);
    wait for 1 ns;
    check(id_rs1 = 0 and id_rs2 = 0, "id_rs1/id_rs2 for lui", fails);
    instr <= enc_r(opREG, "000", f7_0, 8, 5, 6);
    v1    <= '0';
    wait for 1 ns;
    check(id_rs1 = 0 and id_rs2 = 0, "id_rs1/id_rs2 for an empty slot", fails);

    -- The values are taken from the register file in the decode cycle
    write_reg(5, 55);
    write_reg(6, 66);
    decode_instr(enc_r(opREG, "000", f7_0, 8, 5, 6));
    check(decoded.rs1 = 55 and decoded.rs2 = 66, "register values as read in the decode cycle", fails);

    -- Not an ALU instruction (pre-decode never sends one): bubble
    decode_instr(LW);
    check(decoded.valid = '0' and decoded.mem_rd = '0' and decoded.rd = 0, "load: bubble", fails);
    decode_instr(enc_s(opSTORE, "010", 5, 6, 0));
    check(decoded.valid = '0' and decoded.mem_wr = '0', "store: bubble", fails);
    decode_instr(enc_b(brEQ, 5, 6, 8));
    check(decoded.valid = '0' and decoded.jump = J_NONE, "branch: bubble", fails);
    decode_instr(enc_j(1, 8));
    check(decoded.valid = '0' and decoded.jump = J_NONE and decoded.rd = 0, "jal: bubble", fails);
    decode_instr(enc_i(opSYSTEM, "000", 0, 0, 1));
    check(decoded.valid = '0' and decoded.jump = J_NONE, "ebreak: bubble", fails);

    -- Empty slot, flush and stall: bubble
    v1 <= '0';
    instr <= enc_i(opIMM, "000", 1, 0, 1);
    cycle;
    check(decoded.valid = '0' and decoded.rd = 0, "empty slot 1: bubble", fails);
    flush <= '1';
    decode_instr(enc_i(opIMM, "000", 1, 0, 1));
    flush <= '0';
    check(decoded.valid = '0' and decoded.rd = 0, "flush: bubble", fails);
    stall <= '1';
    decode_instr(enc_i(opIMM, "000", 1, 0, 1));
    stall <= '0';
    check(decoded.valid = '0' and decoded.rd = 0, "stall: bubble", fails);

    -- Hold: the ID/EX register does not change
    decode_instr(enc_i(opIMM, "000", 12, 0, 1));
    hold <= '1';
    decode_instr(enc_i(opIMM, "000", 13, 0, 1));
    check(decoded.rd = 12, "hold: ID/EX register unchanged", fails);
    hold <= '0';
    cycle;
    check(decoded.rd = 13, "after hold: decode continues", fails);

    finish("decode_simple", fails);
    done <= true;
    wait;
  end process;
end architecture;
