library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.riscv_lib.all;
use work.unit_lib.all;

-- Unit test for the pre-decode stage (Lab 2, Assignment 1.4). The testbench
-- plays the fetch stage (one block per cycle, only when 'full' is low) and
-- the decode stage (stall, hold, flush). It checks the pairing rule, the
-- order and addresses of the instructions through the shift register (one
-- or two at a time), the stalls, 'full' and 'flush'.
entity predecode_tb is
  generic ( PairMem : natural := 0 );     -- 1: relaxed pairing rule of Assignment 1.13
end entity;

architecture SIM of predecode_tb is
  signal clk     : std_logic := '0';
  signal reset   : std_logic := '1';
  signal fetched : FetchPacket := ((others => '0'), "00");
  signal instr   : InstrPair := (others => '0');
  signal flush   : std_logic := '0';
  signal stall   : std_logic := '0';
  signal hold    : std_logic := '0';
  signal issued  : IssuePacket;
  signal full    : std_logic;
  signal done    : boolean := false;

  constant f7_0 : unsigned(6 downto 0) := "0000000";

  function addi (rd, rs1 : natural; imm : integer) return Word is
  begin return enc_i(opIMM, "000", rd, rs1, imm); end function;
  function add (rd, rs1, rs2 : natural) return Word is
  begin return enc_r(opREG, "000", f7_0, rd, rs1, rs2); end function;
begin
  clk <= not clk after 5 ns when not done;

  DUT: entity work.predecode
    port map (clk, reset, fetched, instr, flush, stall, hold, issued, full);

  process
    variable fails : natural := 0;
    procedure cycle is
    begin
      wait until rising_edge(clk);
      wait for 1 ns;
    end procedure;
    -- A block arrives from the scratchpad in this cycle
    procedure send (pc : integer; v : SlotValid; i0, i1 : Word) is
    begin
      fetched <= (to_word(pc), v);
      instr   <= i1 & i0;
      wait for 1 ns;
    end procedure;
    procedure no_block is
    begin
      fetched.valid <= "00";
      wait for 1 ns;
    end procedure;
    -- Send a two-instruction block at pc into an empty buffer, then let
    -- decode take what is offered: both together when they pair (and
    -- else one per cycle. Ends with the buffer empty.
    procedure pair_test (i0, i1 : Word; pairs : boolean; msg : string; pc : integer := 16#100#) is
    begin
      send(pc, "11", i0, i1);
      check(issued.valid = "00", msg & ": nothing offered while the block arrives", fails);
      cycle;
      no_block;
      check(issued.valid(0) = '1' and issued.instr(31 downto 0) = i0 and issued.pc = to_word(pc),
            msg & ": slot 0 offered", fails);
      if pairs then
        check(issued.valid(1) = '1' and issued.instr(63 downto 32) = i1, msg & ": pair offered", fails);
        cycle;
      else
        check(issued.valid(1) = '0', msg & ": not paired", fails);
        cycle;
        check(issued.valid = "10" and issued.instr(31 downto 0) = i1 and issued.pc = to_word(pc + 4),
              msg & ": then slot 1 alone", fails);
        cycle;
      end if;
      check(issued.valid = "00", msg & ": buffer empty", fails);
    end procedure;
  begin
    cycle;
    reset <= '0';
    cycle;
    check(issued.valid = "00" and full = '0', "reset: empty, not full", fails);

    ---------------------------------------------------------------------
    -- The pairing rule
    ---------------------------------------------------------------------
    pair_test(addi(1, 0, 1), addi(2, 0, 2), true,  "independent addi, addi");
    pair_test(add(3, 1, 2),  add(4, 5, 6),  true,  "independent add, add");
    pair_test(addi(1, 0, 1), add(2, 1, 0),  false, "RAW through rs1");
    pair_test(addi(1, 0, 1), add(2, 0, 1),  false, "RAW through rs2");
    pair_test(addi(1, 0, 1), addi(2, 3, 1), true,  "addi has no rs2: its imm field is not a register");
    pair_test(addi(0, 0, 0), addi(2, 0, 5), true,  "x0 is not a dependency");
    pair_test(addi(1, 0, 1), addi(1, 0, 2), true,  "WAW is allowed");
    pair_test(addi(1, 2, 1), addi(2, 0, 0), true,  "WAR is allowed");
    pair_test(enc_u(opLUI, 5, 1), addi(6, 5, 1), false, "lui then a reader");
    pair_test(enc_u(opLUI, 5, 1), enc_u(opAUIPC, 6, 1), true, "lui, auipc");
    pair_test(enc_r(opCUSTOM0, "000", f7_0, 1, 2, 3), add(4, 5, 6), true, "selb, add");
    pair_test(enc_r(opCUSTOM0, "000", f7_0, 1, 2, 3), add(4, 1, 6), false, "selb then a reader");
    pair_test(enc_i(opLOAD, "010", 1, 2, 0), addi(3, 0, 1), PairMem = 1, "load in slot 0");
    if PairMem = 1 then                      -- Assignment 1.13: a load or store in slot 0
      pair_test(enc_s(opSTORE, "010", 2, 4, 0), addi(3, 0, 1), true, "store in slot 0, independent addi");
      pair_test(enc_i(opLOAD, "010", 1, 2, 0), addi(3, 1, 1), false, "load in slot 0, then a reader");
      pair_test(enc_i(opLOAD, "010", 1, 2, 0), enc_i(opLOAD, "010", 3, 2, 4), false, "two loads");
    end if;
    pair_test(addi(3, 0, 1), enc_i(opLOAD, "010", 1, 2, 0), false, "load in slot 1");
    pair_test(addi(3, 0, 1), enc_s(opSTORE, "010", 2, 4, 0), false, "store in slot 1");
    pair_test(addi(3, 0, 1), enc_b(brEQ, 1, 2, 8), false, "branch in slot 1");
    pair_test(enc_j(0, 8), addi(3, 0, 1), false, "jal in slot 0");
    pair_test(enc_i(opSYSTEM, "000", 0, 0, 1), addi(3, 0, 1), false, "ebreak in slot 0");

    ---------------------------------------------------------------------
    -- A block entered at its second word: only slot 1 goes in
    ---------------------------------------------------------------------
    send(16#200#, "01", addi(9, 0, 9), addi(7, 0, 7));
    cycle;
    no_block;
    check(issued.valid = "10" and issued.instr(31 downto 0) = addi(7, 0, 7) and issued.pc = x"00000204",
          "second-word entry: slot 1 of the block offered at pc + 4", fails);
    cycle;
    check(issued.valid = "00", "second-word entry: buffer empty", fails);

    ---------------------------------------------------------------------
    -- Stall and hold: nothing is taken, the same instructions stay offered
    ---------------------------------------------------------------------
    send(16#300#, "11", addi(1, 0, 1), addi(2, 0, 2));
    cycle;
    no_block;
    stall <= '1';
    cycle;
    check(issued.valid(0) = '1' and issued.pc = x"00000300", "stall: still offered", fails);
    stall <= '0';
    hold  <= '1';
    cycle;
    check(issued.valid(0) = '1' and issued.pc = x"00000300", "hold: still offered", fails);
    hold  <= '0';
    cycle;
    check(issued.valid = "00", "after stall and hold: both taken", fails);

    ---------------------------------------------------------------------
    -- Filling the buffer while decode is stalled; 'full' and FIFO order
    ---------------------------------------------------------------------
    stall <= '1';
    send(16#400#, "11", add(1, 0, 0), add(2, 0, 0));
    check(full = '0', "fill: 2 entries after this cycle, not full", fails);
    cycle;
    send(16#408#, "11", add(3, 0, 0), add(4, 0, 0));
    check(full = '1', "fill: 4 entries after this cycle, full", fails);
    cycle;
    no_block;
    check(full = '1', "fill: buffer of 4 stays full while stalled", fails);
    cycle;
    check(issued.instr(31 downto 0) = add(1, 0, 0) and issued.pc = x"00000400", "fill: oldest first", fails);
    stall <= '0';
    wait for 1 ns;
    check(full = '0', "fill: 4 - 2 taken = 2 entries, not full", fails);
    check(issued.valid = "11", "fill: first pair", fails);
    cycle;
    check(issued.valid = "11" and issued.instr = add(4, 0, 0) & add(3, 0, 0) and issued.pc = x"00000408",
          "fill: second pair, shifted by 64 bits", fails);
    cycle;
    check(issued.valid = "00" and full = '0', "fill: drained", fails);

    -- The same with a dependent chain: one instruction at a time (32 bits)
    stall <= '1';
    send(16#480#, "11", add(1, 0, 0), add(2, 1, 0));
    cycle;
    send(16#488#, "11", add(3, 2, 0), add(4, 3, 0));
    cycle;
    no_block;
    stall <= '0';
    wait for 1 ns;
    check(full = '1', "chain: 4 - 1 taken = 3 entries, still full", fails);
    for k in 1 to 4 loop
      check(issued.valid = "10" and issued.instr(31 downto 0) = add(k, k - 1, 0) and
            issued.pc = to_word(16#480# + 4 * (k - 1)), "chain: one at a time, in order", fails);
      cycle;
    end loop;
    check(issued.valid = "00" and full = '0', "chain: drained", fails);

    -- A block arriving while instructions are taken: it goes behind them
    send(16#500#, "11", add(1, 0, 0), addi(1, 1, 1));    -- dependent: never a pair
    cycle;
    send(16#508#, "11", add(3, 1, 0), add(4, 0, 0));     -- add x3 reads x1: no pair with addi x1
    check(issued.instr(31 downto 0) = add(1, 0, 0), "append: head offered", fails);
    cycle;
    no_block;
    check(issued.valid(0) = '1' and issued.instr(31 downto 0) = addi(1, 1, 1) and issued.pc = x"00000504",
          "append: remaining entry first", fails);
    cycle;
    check(issued.instr(31 downto 0) = add(3, 1, 0) and issued.pc = x"00000508",
          "append: then the appended block", fails);
    cycle;
    check(issued.valid = "00", "append: drained", fails);

    -- Three entries are already too many for another block
    stall <= '1';
    send(16#580#, "11", add(1, 0, 0), add(2, 0, 0));
    cycle;
    send(16#588#, "01", add(3, 0, 0), add(4, 0, 0));    -- one instruction (second word)
    check(full = '1', "three entries after this cycle: full", fails);
    cycle;
    no_block;
    check(full = '1', "three entries: stays full while stalled", fails);
    check(issued.pc = x"00000580", "three entries: oldest first", fails);
    flush <= '1';                                       -- clear for the next test
    cycle;
    flush <= '0';
    stall <= '0';

    ---------------------------------------------------------------------
    -- Flush: buffer and the block in flight are dropped
    ---------------------------------------------------------------------
    stall <= '1';
    send(16#600#, "11", add(1, 0, 0), add(2, 0, 0));
    cycle;
    send(16#608#, "11", add(3, 0, 0), add(4, 0, 0));
    cycle;
    send(16#610#, "11", add(5, 0, 0), add(6, 0, 0));    -- not allowed by full, but flushed
    stall <= '0';
    flush <= '1';
    wait for 1 ns;
    check(full = '0', "flush: never full", fails);
    cycle;
    flush <= '0';
    no_block;
    check(issued.valid = "00", "flush: buffer empty, block in flight dropped", fails);
    send(16#700#, "11", addi(1, 0, 1), addi(2, 0, 2));
    cycle;
    no_block;
    check(issued.valid(0) = '1' and issued.pc = x"00000700", "flush: the target block comes next", fails);
    cycle;
    check(issued.valid = "00", "flush: drained", fails);

    -- Reset empties the buffer too
    send(16#800#, "11", addi(1, 0, 1), addi(2, 0, 2));
    cycle;
    no_block;
    reset <= '1';
    cycle;
    reset <= '0';
    check(issued.valid = "00", "reset: buffer empty", fails);

    finish("predecode", fails);
    done <= true;
    wait;
  end process;
end architecture;
