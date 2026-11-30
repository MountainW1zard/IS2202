library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.riscv_lib.all;
use work.unit_lib.all;

-- Unit test for the fetch stage (Lab 1, Assignment 1.3), extended for the
-- two-instruction fetch block and the stall from the pre-decode buffer of
-- Lab 2, Assignment 1.3 (stall = do not fetch; every
-- block fetched is taken, so the packet is never held).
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
    check(fetched.valid = "00", "reset: nothing fetched", fails);

    -- Stopped core: PC does not move, nothing is fetched
    cycle;
    check(pc = x"00000100" and fetched.valid = "00", "run=0: PC holds, no fetch", fails);

    -- Running: one block of two instructions per cycle, PC + 8
    run <= '1';
    cycle;
    check(fetched.pc = x"00000100" and fetched.valid = "11", "first block at BaseAddress, both slots", fails);
    check(pc = x"00000108", "PC advanced to the next block (+8)", fails);
    cycle;
    check(fetched.pc = x"00000108" and fetched.valid = "11", "second block", fails);
    check(pc = x"00000110", "PC advanced to +16", fails);
    cycle;
    check(fetched.pc = x"00000110" and fetched.valid = "11", "third block", fails);
    check(pc = x"00000118", "PC advanced to +24", fails);

    -- Stall (pre-decode buffer full): no fetch, the PC holds
    stall <= '1';
    cycle;
    check(pc = x"00000118", "stall: PC holds", fails);
    check(fetched.valid = "00", "stall: no block fetched", fails);
    cycle;
    check(pc = x"00000118" and fetched.valid = "00", "stall: still nothing fetched", fails);
    stall <= '0';
    cycle;
    check(fetched.pc = x"00000118" and fetched.valid = "11", "after stall: fetch continues", fails);
    check(pc = x"00000120", "after stall: PC advances", fails);

    -- A redirect is taken even while stalled
    stall <= '1';
    redirect <= ('1', x"00000180");
    cycle;
    redirect.taken <= '0';
    check(pc = x"00000180" and fetched.valid = "00", "redirect during a stall: PC = target", fails);
    cycle;
    check(pc = x"00000180" and fetched.valid = "00", "stall after the redirect: nothing fetched", fails);
    stall <= '0';
    cycle;
    check(fetched.pc = x"00000180" and fetched.valid = "11", "block at the target after the stall", fails);
    check(pc = x"00000188", "then the next block", fails);

    -- Redirect to the first word of a block: the fetch in flight is dropped
    redirect <= ('1', x"00000200");
    cycle;
    redirect.taken <= '0';
    check(pc = x"00000200", "redirect: PC = target", fails);
    check(fetched.valid = "00", "redirect: wrong-path block invalid", fails);
    cycle;
    check(fetched.pc = x"00000200" and fetched.valid = "11", "block at the target, both slots", fails);
    check(pc = x"00000208", "then the next block", fails);

    -- Redirect to the second word of a block: only slot 1 is valid, and
    -- the following block is aligned again
    redirect <= ('1', x"00000304");
    cycle;
    redirect.taken <= '0';
    check(pc = x"00000304", "redirect to an odd word: PC = target", fails);
    check(fetched.valid = "00", "redirect to an odd word: wrong-path block invalid", fails);
    cycle;
    check(fetched.pc = x"00000300" and fetched.valid = "01", "odd target: block address, slot 1 only", fails);
    check(pc = x"00000308", "odd target: next block is aligned", fails);
    cycle;
    check(fetched.pc = x"00000308" and fetched.valid = "11", "aligned block after the odd target", fails);

    -- A stall at an odd target keeps slot 0 invalid
    redirect <= ('1', x"00000404");
    cycle;
    redirect.taken <= '0';
    stall <= '1';
    cycle;
    check(pc = x"00000404" and fetched.valid = "00", "stall right after a redirect", fails);
    stall <= '0';
    cycle;
    check(fetched.pc = x"00000400" and fetched.valid = "01", "odd target after a stall: slot 1 only", fails);

    -- Reset in the middle of running
    reset <= '1';
    cycle;
    reset <= '0';
    check(pc = x"00000100" and fetched.valid = "00", "reset again", fails);

    finish("fetch", fails);
    done <= true;
    wait;
  end process;
end architecture;
