library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.riscv_lib.all;
use work.unit_lib.all;

-- Unit test for the decode stage (Lab 1, Assignment 1.4), as changed in
-- Lab 2, Assignment 1.5: the register file is outside decode and the
-- instructions come from the pre-decode stage. The
-- testbench plays pre-decode (one instruction in slot 0 of the
-- IssuePacket) and the register file (a plain array it writes itself), so
-- the test depends on no other unit. The register file's own behavior (x0,
-- read-through) is tested by regfile_tb, and the slot 1 instruction count
-- by counters_tb.
entity decode_tb is
  generic ( Selb : natural := 0 );        -- 1: also test selb (Assignment 4.1)
end entity;

architecture SIM of decode_tb is
  signal clk      : std_logic := '0';
  signal reset    : std_logic := '1';
  -- The instruction offered by pre-decode (slot 0), its PC and valid bit
  signal instr    : Word := (others => '0');
  signal pc_in    : Word := (others => '0');
  signal fv       : std_logic := '0';
  signal issued   : IssuePacket;
  signal ex1_valid : std_logic := '0';      -- slot 1 in EX: tested in counters_tb
  signal flush    : std_logic := '0';
  signal stall    : std_logic := '0';
  signal hold     : std_logic := '0';
  signal decoded  : ExecPacket;
  signal id_rs1   : RegNr;
  signal id_rs2   : RegNr;
  signal done     : boolean := false;
  -- The register file, played by the testbench: decode reads it on read
  -- ports 0 and 1 (asynchronous read)
  type Regs_t is array (0 to 31) of Word;
  signal regs   : Regs_t := (others => (others => '0'));
  signal rf_rs1, rf_rs2         : RegNr;
  signal rf_rs1_val, rf_rs2_val : Word;

  constant f7_0   : unsigned(6 downto 0) := "0000000";
  constant f7_alt : unsigned(6 downto 0) := "0100000";
begin
  clk <= not clk after 5 ns when not done;

  issued.pc    <= pc_in;
  issued.instr <= x"00000013" & instr;        -- slot 1: a nop, never valid here
  issued.valid <= (fv, '0');

  DUT: entity work.decode
    port map (clk, reset, issued, flush, stall, hold,
              rf_rs1, rf_rs2, rf_rs1_val, rf_rs2_val, decoded, id_rs1, id_rs2, ex1_valid);

  rf_rs1_val <= regs(to_integer(rf_rs1));
  rf_rs2_val <= regs(to_integer(rf_rs2));

  process
    variable fails : natural := 0;
    variable n1    : Word;
    procedure cycle is
    begin
      wait until rising_edge(clk);
      wait for 1 ns;
    end procedure;
    -- Present an instruction at the given PC and let decode register it
    procedure decode_instr (i : Word; pc : integer := 16#40#) is
    begin
      instr   <= i;
      pc_in   <= to_word(pc);
      fv      <= '1';
      wait for 1 ns;
      cycle;
    end procedure;
    -- Set a register of the testbench's register file
    procedure write_reg (rd : natural; v : integer) is
    begin
      regs(rd) <= to_word(v);
      wait for 1 ns;
    end procedure;
  begin
    cycle;
    reset <= '0';
    cycle;
    check(decoded.valid = '0' and decoded.rd = 0, "reset: NOP packet", fails);

    write_reg(5, 100);
    write_reg(6, -7);

    -- ADDI x7, x5, -3
    decode_instr(enc_i(opIMM, "000", 7, 5, -3));
    check(decoded.valid = '1', "addi: valid", fails);
    check(decoded.pc = x"00000040", "addi: pc", fails);
    check(decoded.op1_src = OP1_RS1 and decoded.op2_src = OP2_IMM, "addi: operand sources", fails);
    check(decoded.imm = x"FFFFFFFD", "addi: imm_i sign extended", fails);
    check(decoded.rs1 = 100 and decoded.rs1_nr = 5, "addi: rs1 value and number", fails);
    check(decoded.rs2_nr = 0, "addi: rs2 not used", fails);
    check(decoded.alu_op = aluADD and decoded.alu_alt = '0', "addi: ALU op", fails);
    check(decoded.rd = 7 and decoded.jump = J_NONE and decoded.mem_rd = '0' and decoded.mem_wr = '0',
          "addi: rd and no side effects", fails);

    -- SRAI x7, x6, 3 (funct7 bit 5 selects the arithmetic shift)
    decode_instr(f7_alt & "00011" & reg(6) & "101" & reg(7) & opIMM);
    check(decoded.alu_op = aluSRL and decoded.alu_alt = '1', "srai: ALU op with alt", fails);
    check(decoded.imm(4 downto 0) = 3, "srai: shift amount", fails);
    check(decoded.rs1 = x"FFFFFFF9", "srai: rs1 = x6 = -7", fails);

    -- SUB x8, x5, x6 and AND x8, x5, x6
    decode_instr(enc_r(opREG, "000", f7_alt, 8, 5, 6));
    check(decoded.op1_src = OP1_RS1 and decoded.op2_src = OP2_RS2, "sub: operand sources", fails);
    check(decoded.alu_op = aluADD and decoded.alu_alt = '1', "sub: ALU op with alt", fails);
    check(decoded.rs1 = 100 and decoded.rs2 = x"FFFFFFF9", "sub: register values", fails);
    check(decoded.rs1_nr = 5 and decoded.rs2_nr = 6, "sub: register numbers", fails);
    decode_instr(enc_r(opREG, "111", f7_0, 8, 5, 6));
    check(decoded.alu_op = aluAND and decoded.alu_alt = '0', "and: ALU op", fails);

    -- The register fields go to the register file read ports (combinational)
    instr <= enc_r(opREG, "000", f7_0, 8, 5, 6);
    wait for 1 ns;
    check(rf_rs1 = 5 and rf_rs2 = 6, "rs1/rs2 fields on the register file read ports", fails);
    instr <= enc_s(opSTORE, "010", 9, 10, 0);
    wait for 1 ns;
    check(rf_rs1 = 9 and rf_rs2 = 10, "rs1/rs2 fields of a store", fails);

    -- LUI x9, 0x12345 and AUIPC x9, 0x12345
    decode_instr(enc_u(opLUI, 9, 16#12345#));
    check(decoded.op1_src = OP1_ZERO and decoded.op2_src = OP2_IMM, "lui: 0 + imm", fails);
    check(decoded.imm = x"12345000" and decoded.rd = 9, "lui: imm_u", fails);
    check(decoded.rs1_nr = 0 and decoded.rs2_nr = 0, "lui: no register operands", fails);
    decode_instr(enc_u(opAUIPC, 9, 16#12345#), 16#80#);
    check(decoded.op1_src = OP1_PC and decoded.op2_src = OP2_IMM, "auipc: pc + imm", fails);
    check(decoded.pc = x"00000080", "auipc: pc", fails);

    -- JAL x1, -8 and JALR x0, x5, 4
    decode_instr(enc_j(1, -8));
    check(decoded.jump = J_JAL and decoded.rd = 1, "jal: jump type and link", fails);
    check(decoded.imm = x"FFFFFFF8", "jal: imm_j", fails);
    check(decoded.op1_src = OP1_PC and decoded.op2_src = OP2_FOUR, "jal: link = pc + 4", fails);
    decode_instr(enc_j(0, 16#100#));
    check(decoded.imm = x"00000100" and decoded.rd = 0, "jal: positive imm_j", fails);
    decode_instr(enc_i(opJALR, "000", 0, 5, 4));
    check(decoded.jump = J_JALR and decoded.imm = 4 and decoded.rs1_nr = 5, "jalr", fails);

    -- BLT x5, x6, -16
    decode_instr(enc_b("100", 5, 6, -16));
    check(decoded.jump = J_BRANCH and decoded.funct3 = "100", "blt: jump type and condition", fails);
    check(decoded.imm = x"FFFFFFF0", "blt: imm_b", fails);
    check(decoded.rs1_nr = 5 and decoded.rs2_nr = 6 and decoded.rd = 0, "blt: operands, no rd", fails);
    decode_instr(enc_b("000", 5, 6, 16#7FE#));
    check(decoded.imm = x"000007FE", "beq: positive imm_b", fails);

    -- LW x8, 8(x5) and SW x6, -4(x5)
    decode_instr(enc_i(opLOAD, "010", 8, 5, 8));
    check(decoded.mem_rd = '1' and decoded.mem_wr = '0' and decoded.rd = 8, "lw: load flags", fails);
    check(decoded.op1_src = OP1_RS1 and decoded.op2_src = OP2_IMM and decoded.imm = 8, "lw: address", fails);
    check(decoded.funct3 = "010" and decoded.rs2_nr = 0, "lw: width, no rs2", fails);
    decode_instr(enc_s(opSTORE, "001", 5, 6, -4));
    check(decoded.mem_wr = '1' and decoded.mem_rd = '0' and decoded.rd = 0, "sh: store flags", fails);
    check(decoded.imm = x"FFFFFFFC", "sh: imm_s", fails);
    check(decoded.rs2 = x"FFFFFFF9" and decoded.rs2_nr = 6, "sh: store data from rs2", fails);

    -- System and fence instructions
    decode_instr(x"00100073");           -- EBREAK
    check(decoded.jump = J_HALT and decoded.imm = 4, "ebreak: halt", fails);
    decode_instr(x"00000073");           -- ECALL
    check(decoded.jump = J_NONE and decoded.rd = 0, "ecall: nop", fails);
    decode_instr(x"0000000F");           -- FENCE
    check(decoded.jump = J_NONE and decoded.rd = 0, "fence: nop", fails);
    decode_instr(x"0000100F");           -- FENCE.I
    check(decoded.jump = J_JAL and decoded.imm = 4 and decoded.rd = 0, "fence.i: refetch", fails);

    -- Performance counters: rdcycle x5 / rdinstret x5 (csrrs rd, csr, x0)
    decode_instr(x"C00" & reg(0) & "010" & reg(5) & opSYSTEM);       -- rdcycle
    check(decoded.op1_src = OP1_ZERO and decoded.op2_src = OP2_IMM and decoded.rd = 5, "rdcycle: 0 + counter", fails);
    check(decoded.imm > 10, "rdcycle: cycles have passed", fails);
    decode_instr(x"C02" & reg(0) & "010" & reg(5) & opSYSTEM);       -- rdinstret
    check(decoded.imm > 10 and decoded.imm < 200, "rdinstret: plausible count", fails);
    n1 := decoded.imm;
    decode_instr(enc_i(opIMM, "000", 1, 0, 1));                      -- one instruction in between
    decode_instr(x"C02" & reg(0) & "010" & reg(5) & opSYSTEM);
    -- the difference counts the first read itself plus the instructions in between
    check(decoded.imm = n1 + 2, "rdinstret: counts the instructions in between", fails);
    decode_instr(x"C82" & reg(0) & "010" & reg(5) & opSYSTEM);       -- rdinstreth
    check(decoded.imm = 0, "rdinstreth: high half is zero", fails);
    decode_instr(x"C01" & reg(0) & "001" & reg(5) & opSYSTEM);       -- csrrw: not a counter read
    check(decoded.rd = 0, "csrrw: nop", fails);

    if Selb /= 0 then                         -- Assignment 4.1 (make unit-decode SELB=1)
      -- SELB x7, x5, x6
      decode_instr(enc_r(opCUSTOM0, "000", f7_0, 7, 5, 6));
      check(decoded.alu_op = aluSELB and decoded.rd = 7, "selb: ALU op", fails);
      check(decoded.rs1_nr = 5 and decoded.rs2_nr = 6, "selb: register operands", fails);
    end if;

    -- Registers read are reported to the hazard unit (combinational)
    instr   <= enc_r(opREG, "000", f7_0, 8, 5, 6);
    pc_in   <= to_word(0);
    fv      <= '1';
    wait for 1 ns;
    check(id_rs1 = 5 and id_rs2 = 6, "id_rs1/id_rs2 for add", fails);
    instr <= enc_i(opLOAD, "010", 8, 5, 8);
    wait for 1 ns;
    check(id_rs1 = 5 and id_rs2 = 0, "id_rs1/id_rs2 for lw", fails);
    instr <= enc_u(opLUI, 9, 1);
    wait for 1 ns;
    check(id_rs1 = 0 and id_rs2 = 0, "id_rs1/id_rs2 for lui", fails);
    fv <= '0';
    instr <= enc_r(opREG, "000", f7_0, 8, 5, 6);
    wait for 1 ns;
    check(id_rs1 = 0 and id_rs2 = 0, "id_rs1/id_rs2 for a bubble", fails);

    -- The values are taken from the register file in the decode cycle
    write_reg(5, 55);
    decode_instr(enc_r(opREG, "000", f7_0, 8, 5, 5));
    check(decoded.rs1 = 55 and decoded.rs2 = 55, "register values as read in the decode cycle", fails);

    -- Bubble, flush and stall all produce a NOP packet
    fv <= '0';
    cycle;
    check(decoded.valid = '0' and decoded.rd = 0 and decoded.mem_wr = '0', "bubble in: NOP out", fails);
    flush <= '1';
    decode_instr(enc_s(opSTORE, "010", 5, 6, 0));
    flush <= '0';
    check(decoded.valid = '0' and decoded.mem_wr = '0', "flush: NOP out", fails);

    -- Stall: NOP out; pre-decode keeps offering the same instruction, which
    -- is decoded once the stall is over
    stall <= '1';
    decode_instr(enc_s(opSTORE, "010", 5, 6, 0));
    check(decoded.valid = '0' and decoded.mem_wr = '0', "stall: NOP out", fails);
    stall <= '0';
    decode_instr(enc_s(opSTORE, "010", 5, 6, 0));
    check(decoded.mem_wr = '1' and decoded.rs2_nr = 6, "after stall: the instruction is decoded", fails);
    decode_instr(enc_i(opIMM, "000", 1, 0, 1));
    check(decoded.mem_wr = '0' and decoded.rd = 1, "then the next instruction", fails);

    -- Hold: the ID/EX register does not change
    hold <= '1';
    decode_instr(enc_s(opSTORE, "010", 5, 6, 0));
    check(decoded.mem_wr = '0' and decoded.rd = 1, "hold: ID/EX register unchanged", fails);
    hold <= '0';
    cycle;
    check(decoded.mem_wr = '1', "after hold: decode continues", fails);

    -- Slot 1 is ignored by decode (single-issue back end)
    instr <= enc_i(opIMM, "000", 3, 0, 3);
    pc_in <= x"00000104";
    fv    <= '1';
    cycle;
    check(decoded.rd = 3 and decoded.pc = x"00000104", "slot 0 decoded at its own PC (second word of a block)", fails);

    finish("decode", fails);
    done <= true;
    wait;
  end process;
end architecture;
