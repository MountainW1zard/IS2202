library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.riscv_lib.all;
use work.unit_lib.all;

-- Unit test for the instruction counter of the dual-issue core (Lab 2,
-- Assignment 1.5), in the decode stage. The testbench plays pre-decode and
-- the register file, and drives ex1_valid as if an instruction of slot 1
-- were in the execute stage. It checks that instret counts both slots and
-- that rdinstret is exact: it returns the number of instructions older than
-- the read, including those still in execute.
entity counters_tb is
end entity;

architecture SIM of counters_tb is
  signal clk       : std_logic := '0';
  signal reset     : std_logic := '1';
  signal instr     : Word := (others => '0');
  signal fv        : std_logic := '0';
  signal issued    : IssuePacket;
  signal flush     : std_logic := '0';
  signal stall     : std_logic := '0';
  signal hold      : std_logic := '0';
  signal ex1_valid : std_logic := '0';
  signal decoded   : ExecPacket;
  signal id_rs1    : RegNr;
  signal id_rs2    : RegNr;
  signal rf_rs1, rf_rs2 : RegNr;
  signal done      : boolean := false;

  constant RDINSTRET : Word := x"C02" & "00000" & "010" & "00101" & opSYSTEM;   -- rdinstret x5
  constant ADDI      : Word := enc_i(opIMM, "000", 1, 0, 1);
begin
  clk <= not clk after 5 ns when not done;

  issued.pc    <= x"00000040";
  issued.instr <= x"00000013" & instr;
  issued.valid <= (fv, '0');

  DUT: entity work.decode
    port map (clk, reset, issued, flush, stall, hold,
              rf_rs1, rf_rs2, (others => '0'), (others => '0'),
              decoded, id_rs1, id_rs2, ex1_valid);

  process
    variable fails : natural := 0;
    variable n1    : Word;
    procedure cycle is
    begin
      wait until rising_edge(clk);
      wait for 1 ns;
    end procedure;
    -- Decode instruction i; ex1 says whether a slot 1 instruction is in EX
    -- during this decode cycle (next to the instruction decoded before)
    procedure decode_instr (i : Word; ex1 : std_logic := '0') is
    begin
      instr     <= i;
      fv        <= '1';
      ex1_valid <= ex1;
      wait for 1 ns;
      cycle;
      ex1_valid <= '0';
    end procedure;
  begin
    cycle;
    reset <= '0';
    cycle;
    decode_instr(ADDI);                                  -- something in EX

    -- Single issue, as in Lab 1: the read itself plus one instruction
    decode_instr(RDINSTRET);
    n1 := decoded.imm;
    decode_instr(ADDI);
    decode_instr(RDINSTRET);
    check(decoded.imm = n1 + 2, "single issue: first read + 1 instruction", fails);

    -- Pairs in EX are counted twice
    decode_instr(RDINSTRET);
    n1 := decoded.imm;
    decode_instr(ADDI, '1');                             -- the read with a slot 1 partner
    decode_instr(ADDI, '1');                             -- pairs: addi + slot 1
    decode_instr(ADDI, '1');
    decode_instr(ADDI, '1');
    decode_instr(RDINSTRET);
    check(decoded.imm = n1 + 9, "pairs: read + 4 instructions + 4 in slot 1", fails);

    -- Exact: a slot 1 instruction in EX while the read is decoded is older
    -- than the read and must be included
    decode_instr(RDINSTRET);
    n1 := decoded.imm;
    decode_instr(ADDI);
    decode_instr(RDINSTRET, '1');                        -- addi and a slot 1 instruction in EX
    check(decoded.imm = n1 + 3, "exact: instructions in EX (both slots) included", fails);

    -- Exact: the instruction in EX is included whether or not it has left
    -- yet; a memory wait (hold) changes nothing
    decode_instr(RDINSTRET);
    n1 := decoded.imm;
    decode_instr(ADDI);
    instr <= RDINSTRET;
    hold  <= '1';
    cycle; cycle; cycle;                                 -- addi stays in EX, not counted
    hold  <= '0';
    cycle;                                               -- read decoded after the hold
    check(decoded.imm = n1 + 2, "exact: a hold does not change the count", fails);

    -- Bubbles are not counted
    decode_instr(RDINSTRET);
    n1 := decoded.imm;
    fv <= '0';
    cycle; cycle;                                        -- two bubbles
    decode_instr(RDINSTRET);
    check(decoded.imm = n1 + 1, "bubbles are not instructions", fails);

    finish("counters", fails);
    done <= true;
    wait;
  end process;
end architecture;
