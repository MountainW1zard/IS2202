library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.riscv_lib.all;
use work.unit_lib.all;

-- Unit test for the decode stage (Assignment 1.4).
entity decode_tb is
  generic ( Selb : natural := 0 );        -- 1: also test selb (Assignment 4.1)
end entity;

architecture SIM of decode_tb is
  signal clk      : std_logic := '0';
  signal reset    : std_logic := '1';
  signal fetched  : FetchPacket := ((others => '0'), '0');
  signal instr    : Word := (others => '0');
  signal flush    : std_logic := '0';
  signal stall    : std_logic := '0';
  signal hold     : std_logic := '0';
  signal regwrite : RegWrite := ((others => '0'), (others => '0'));
  signal decoded  : ExecPacket;
  signal id_rs1   : RegNr;
  signal id_rs2   : RegNr;
  signal done     : boolean := false;

  constant f7_0   : unsigned(6 downto 0) := "0000000";
  constant f7_alt : unsigned(6 downto 0) := "0100000";
begin
  clk <= not clk after 5 ns when not done;

  DUT: entity work.decode
    port map (clk, reset, fetched, instr, flush, stall, hold, regwrite, decoded, id_rs1, id_rs2);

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
      fetched <= (to_word(pc), '1');
      wait for 1 ns;
      cycle;
    end procedure;
    -- Write a register through the writeback port
    procedure write_reg (rd : natural; v : integer) is
    begin
      regwrite <= (reg(rd), to_word(v));
      cycle;
      regwrite <= (reg(0), (others => '0'));
    end procedure;
  begin
    cycle;
    reset <= '0';
    cycle;
    check(decoded.valid = '0' and decoded.rd = 0, "reset: NOP packet", fails);

    write_reg(5, 100);
    write_reg(6, -7);
    write_reg(0, 12345);                 -- must be ignored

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

    -- x0 reads as zero even if someone tried to write it
    decode_instr(enc_r(opREG, "000", f7_0, 8, 0, 0));
    check(decoded.rs1 = 0 and decoded.rs2 = 0, "x0 reads as zero", fails);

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
    fetched <= (to_word(0), '1');
    wait for 1 ns;
    check(id_rs1 = 5 and id_rs2 = 6, "id_rs1/id_rs2 for add", fails);
    instr <= enc_i(opLOAD, "010", 8, 5, 8);
    wait for 1 ns;
    check(id_rs1 = 5 and id_rs2 = 0, "id_rs1/id_rs2 for lw", fails);
    instr <= enc_u(opLUI, 9, 1);
    wait for 1 ns;
    check(id_rs1 = 0 and id_rs2 = 0, "id_rs1/id_rs2 for lui", fails);
    fetched.valid <= '0';
    instr <= enc_r(opREG, "000", f7_0, 8, 5, 6);
    wait for 1 ns;
    check(id_rs1 = 0 and id_rs2 = 0, "id_rs1/id_rs2 for a bubble", fails);

    -- Read-through: a register written this cycle is seen by the decode
    regwrite <= (reg(5), to_word(55));
    decode_instr(enc_r(opREG, "000", f7_0, 8, 5, 5));
    regwrite <= (reg(0), (others => '0'));
    check(decoded.rs1 = 55 and decoded.rs2 = 55, "read-through from writeback", fails);
    decode_instr(enc_r(opREG, "000", f7_0, 8, 5, 5));
    check(decoded.rs1 = 55, "register file keeps the written value", fails);

    -- Bubble, flush and stall all produce a NOP packet
    fetched.valid <= '0';
    cycle;
    check(decoded.valid = '0' and decoded.rd = 0 and decoded.mem_wr = '0', "bubble in: NOP out", fails);
    flush <= '1';
    decode_instr(enc_s(opSTORE, "010", 5, 6, 0));
    flush <= '0';
    check(decoded.valid = '0' and decoded.mem_wr = '0', "flush: NOP out", fails);

    -- Stall: NOP out, and the instruction is kept for the next cycle even
    -- though the SRAM output (instr) has moved on
    stall <= '1';
    decode_instr(enc_s(opSTORE, "010", 5, 6, 0));
    check(decoded.valid = '0' and decoded.mem_wr = '0', "stall: NOP out", fails);
    stall <= '0';
    decode_instr(enc_i(opIMM, "000", 1, 0, 1));      -- a different instruction on the port
    check(decoded.mem_wr = '1' and decoded.rs2_nr = 6, "after stall: held instruction decoded", fails);
    decode_instr(enc_i(opIMM, "000", 1, 0, 1));
    check(decoded.mem_wr = '0' and decoded.rd = 1, "then the next instruction", fails);

    -- Hold: the ID/EX register does not change
    hold <= '1';
    decode_instr(enc_s(opSTORE, "010", 5, 6, 0));
    check(decoded.mem_wr = '0' and decoded.rd = 1, "hold: ID/EX register unchanged", fails);
    hold <= '0';
    cycle;
    check(decoded.mem_wr = '1', "after hold: decode continues", fails);

    finish("decode", fails);
    done <= true;
    wait;
  end process;
end architecture;
