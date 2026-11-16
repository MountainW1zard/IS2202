library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.riscv_lib.all;
use work.unit_lib.all;

-- Unit test for the fetch stage (Assignment 1.3).
entity fetch_tb is
end entity;

architecture SIM of fetch_tb is
  signal clk      : std_logic := '0';
  signal reset    : std_logic := '1';
  signal run      : std_logic := '0';
  signal stall    : std_logic := '0';
  signal redirect : Redirect  := ('0', (others => '0'));
  signal pc       : Word;
  signal fetched  : FetchPacket;
  signal done     : boolean := false;
begin
  clk <= not clk after 5 ns when not done;

  DUT: entity work.fetch generic map (BaseAddress => 16#100#)
    port map (clk, reset, run, stall, redirect, pc, fetched);

  process
    variable fails : natural := 0;
    procedure cycle is
    begin
      wait until rising_edge(clk);
      wait for 1 ns;
    end procedure;
  begin
    cycle; cycle;
    reset <= '0';
    cycle;
    check(pc = x"00000100", "reset: PC = BaseAddress", fails);
    check(fetched.valid = '0', "reset: nothing fetched", fails);

    -- Stopped core: PC does not move, nothing is fetched
    cycle;
    check(pc = x"00000100" and fetched.valid = '0', "run=0: PC holds, no fetch", fails);

    -- Running: one fetch per cycle, PC + 4
    run <= '1';
    cycle;
    check(fetched.pc = x"00000100" and fetched.valid = '1', "first fetch at BaseAddress", fails);
    check(pc = x"00000104", "PC advanced to +4", fails);
    cycle;
    check(fetched.pc = x"00000104" and fetched.valid = '1', "second fetch", fails);
    check(pc = x"00000108", "PC advanced to +8", fails);

    cycle;
    check(fetched.pc = x"00000108" and fetched.valid = '1', "third fetch", fails);
    check(pc = x"0000010C", "PC advanced to +12", fails);

    -- Pipeline stall: PC and the IF/ID packet both hold
    stall <= '1';
    cycle;
    check(pc = x"0000010C", "stall: PC holds", fails);
    check(fetched.pc = x"00000108" and fetched.valid = '1', "stall: IF/ID packet holds", fails);
    cycle;
    check(fetched.pc = x"00000108" and fetched.valid = '1', "stall: still holds", fails);
    stall <= '0';
    cycle;
    check(fetched.pc = x"0000010C" and fetched.valid = '1', "after stall: fetch continues", fails);

    -- Redirect (taken branch): PC jumps, the fetch in flight is dropped
    redirect <= ('1', x"00000200");
    cycle;
    redirect.taken <= '0';
    check(pc = x"00000200", "redirect: PC = target", fails);
    check(fetched.valid = '0', "redirect: wrong-path fetch invalid", fails);
    cycle;
    check(fetched.pc = x"00000200" and fetched.valid = '1', "fetch from target", fails);

    -- Reset in the middle of running
    reset <= '1';
    cycle;
    reset <= '0';
    check(pc = x"00000100" and fetched.valid = '0', "reset again", fails);

    finish("fetch", fails);
    done <= true;
    wait;
  end process;
end architecture;
