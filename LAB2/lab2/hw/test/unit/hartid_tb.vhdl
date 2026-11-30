library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.riscv_lib.all;
use work.unit_lib.all;

-- Unit test for reading the hart ID (Lab 2, Assignment 2.1). Two decoders
-- with different HartId generics get the same instructions (the testbench
-- plays pre-decode and the register file): csrr rd, mhartid must give each
-- its own number, and nothing else may read it.
entity hartid_tb is
end entity;

architecture SIM of hartid_tb is
  constant IdA : natural := 0;
  constant IdB : natural := 13;

  signal clk      : std_logic := '0';
  signal reset    : std_logic := '1';
  signal instr    : Word := (others => '0');
  signal issued   : IssuePacket;
  signal decA     : ExecPacket;
  signal decB     : ExecPacket;
  signal id_rs1A, id_rs2A, id_rs1B, id_rs2B : RegNr;
  signal rf_rs1A, rf_rs2A, rf_rs1B, rf_rs2B : RegNr;
  signal done     : boolean := false;

  -- csrrs rd, csr, rs1 / csrrw rd, csr, rs1
  function csr_insn (f3 : Funct3; csr : unsigned(11 downto 0); rd, rs1 : natural) return Word is
  begin
    return csr & reg(rs1) & f3 & reg(rd) & opSYSTEM;
  end function;
  constant MHARTID : unsigned(11 downto 0) := x"F14";
begin
  clk <= not clk after 5 ns when not done;

  issued.pc    <= x"00000040";
  issued.instr <= x"00000013" & instr;
  issued.valid <= "10";

  DUT_A: entity work.decode generic map (HartId => IdA)
    port map (clk, reset, issued, '0', '0', '0', rf_rs1A, rf_rs2A, x"55555555", x"55555555",
              decA, id_rs1A, id_rs2A, '0');
  DUT_B: entity work.decode generic map (HartId => IdB)
    port map (clk, reset, issued, '0', '0', '0', rf_rs1B, rf_rs2B, x"55555555", x"55555555",
              decB, id_rs1B, id_rs2B, '0');

  process
    variable fails : natural := 0;
    procedure decode_instr (i : Word) is
    begin
      instr <= i;
      wait for 1 ns;
      wait until rising_edge(clk);
      wait for 1 ns;
    end procedure;
  begin
    wait until rising_edge(clk);
    reset <= '0';
    wait until rising_edge(clk);

    -- csrr t0, mhartid = csrrs t0, mhartid, x0: rd = 0 + hart ID
    decode_instr(csr_insn("010", MHARTID, 5, 0));
    check(decA.valid = '1' and decA.rd = 5 and decA.op1_src = OP1_ZERO and decA.op2_src = OP2_IMM and
          decA.imm = to_word(IdA), "mhartid: hart 0 reads 0", fails);
    check(decB.valid = '1' and decB.rd = 5 and decB.op1_src = OP1_ZERO and decB.op2_src = OP2_IMM and
          decB.imm = to_word(IdB), "mhartid: hart 13 reads 13", fails);
    check(decB.alu_op = aluADD and decB.alu_alt = '0' and decB.jump = J_NONE and
          decB.mem_rd = '0' and decB.mem_wr = '0', "mhartid: an addition, no side effects", fails);
    check(decB.rs1_nr = 0 and decB.rs2_nr = 0, "mhartid: no register operands", fails);
    instr <= csr_insn("010", MHARTID, 5, 0);
    wait for 1 ns;
    check(id_rs1B = 0 and id_rs2B = 0, "mhartid: no registers reported to the hazard unit", fails);

    -- Into another register
    decode_instr(csr_insn("010", MHARTID, 31, 0));
    check(decB.rd = 31 and decB.imm = to_word(IdB), "mhartid into x31", fails);

    -- Not a plain read: no register written (a nop, as for other CSRs)
    decode_instr(csr_insn("010", MHARTID, 5, 6));       -- csrrs t0, mhartid, t1
    check(decB.rd = 0, "csrrs with rs1 /= x0: nop", fails);
    decode_instr(csr_insn("001", MHARTID, 5, 0));       -- csrrw t0, mhartid, x0
    check(decB.rd = 0, "csrrw mhartid: nop", fails);
    decode_instr(csr_insn("010", x"F11", 5, 0));        -- csrr t0, mvendorid
    check(decB.rd = 0, "another machine CSR: nop", fails);
    decode_instr(csr_insn("010", x"F15", 5, 0));        -- the CSR number after mhartid
    check(decB.rd = 0, "CSR 0xF15: nop", fails);
    decode_instr(csr_insn("010", x"314", 5, 0));        -- same low bits, other CSR
    check(decB.rd = 0, "CSR 0x314: nop (all 12 bits of the CSR number count)", fails);
    decode_instr(csr_insn("010", x"F04", 5, 0));
    check(decB.rd = 0, "CSR 0xF04: nop", fails);

    -- The counters still work next to it
    decode_instr(csr_insn("010", x"C00", 5, 0));        -- rdcycle t0
    check(decB.rd = 5 and decB.imm > 5, "rdcycle unaffected", fails);

    finish("hartid", fails);
    done <= true;
    wait;
  end process;
end architecture;
