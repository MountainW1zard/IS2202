library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;
use std.env.all;
use work.riscv_lib.all;

-- Testbench acting as the Avalon master: loads a program into the SRAM,
-- starts the core, waits for it to stop (EBREAK) and checks the result.
--
-- TestMode "pairs":  compares the (actual, expected) pairs left in memory
--                    by test/test.S.
-- TestMode "tohost": riscv-tests convention, reads the 'tohost' word in the
--                    last 16 bytes of the SRAM: 1 = pass, else testnum*2+1.
-- TestMode "bench":  prints the 'tohost' word as RESULT and the pipeline
--                    statistics as STATS (instructions, cycles, stall sources).
entity riscv_tb is
  generic ( HexFile     : string  := "test/test.hex";
            TestMode    : string  := "pairs";
            Trace       : boolean := false;     -- print every executed instruction
            ExtWait     : natural := 3;         -- external slave: wait states cycle 0..ExtWait
            BaseAddress : natural := 0;
            MemBytes    : natural := 8192;
            HartId      : natural := 0 );       -- mhartid of the core
end entity;

architecture SIM of riscv_tb is

  constant AvsAddrBits : natural := log2(MemBytes/4)+1;
  constant ResultBase  : natural := BaseAddress + 16#1400#;   -- first (actual, expected) pair
  constant PointerAdr  : natural := BaseAddress + 16#1FFC#;   -- program stores final pointer here
  constant StatusAdr   : natural := BaseAddress + MemBytes;   -- status register (byte address)
  constant ToHostAdr   : natural := BaseAddress + MemBytes - 16;
  constant Period      : time    := 10 ns;

  signal clk             : std_logic := '0';
  signal reset           : std_logic := '1';
  signal avs_address     : std_logic_vector(AvsAddrBits-1 downto 0) := (others => '0');
  signal avs_read        : std_logic := '0';
  signal avs_write       : std_logic := '0';
  signal avs_writedata   : std_logic_vector(31 downto 0) := (others => '0');
  signal avs_byteenable  : std_logic_vector(3 downto 0) := "1111";
  signal avs_readdata    : std_logic_vector(31 downto 0);
  signal avs_waitrequest : std_logic;

  -- Avalon master side: a small external memory at system address ExtBase
  -- (core address 0x80000000 + ExtBase) with 0..3 wait states per access.
  constant ExtBase       : unsigned(31 downto 0) := x"00000000";
  type ExtMem_t is array (0 to 63) of std_logic_vector(31 downto 0);
  signal ext_mem         : ExtMem_t := (others => (others => '0'));
  signal avm_address     : std_logic_vector(31 downto 0);
  signal avm_read        : std_logic;
  signal avm_write       : std_logic;
  signal avm_writedata   : std_logic_vector(31 downto 0);
  signal avm_byteenable  : std_logic_vector(3 downto 0);
  signal avm_readdata    : std_logic_vector(31 downto 0);
  signal avm_waitrequest : std_logic;
  signal ext_wait        : natural := 2;                -- wait states left
  signal ext_pattern     : natural := 0;                -- wait states of the next access
  signal ext_accesses    : natural := 0;
  signal leds_q          : unsigned(31 downto 0) := (others => '0');

  signal done : boolean := false;

  -- Pipeline statistics, counted while the core runs
  signal st_cycles  : natural := 0;    -- clock cycles with run = '1'
  signal st_instr   : natural := 0;    -- instructions leaving the execute stage
  signal st_loaduse : natural := 0;    -- load-use stall cycles
  signal st_branch  : natural := 0;    -- taken branches/jumps (3 bubbles each)
  signal st_extwait : natural := 0;    -- cycles waiting for the Avalon master
  signal st_pairs   : natural := 0;    -- instruction pairs the pre-decode rule allows

begin

  clk <= not clk after Period/2 when not done;

  DUT: entity work.riscv_top
    generic map (BaseAddress, MemBytes, HartId)
    port map (clk, reset, avs_address, avs_read, avs_write, avs_writedata,
              avs_byteenable, avs_readdata, avs_waitrequest,
              avm_address, avm_read, avm_write, avm_writedata, avm_byteenable,
              avm_readdata, avm_waitrequest);

  ---------------------------- External slave model -------------------------
  -- 64 words of memory at ExtBase, plus a few board peripherals at their
  -- system addresses so that the example programs run: LEDs (0x04000000),
  -- the JTAG UART (0x04000040 data, 0x04000044 control: always write space)
  -- and the hex displays (0x04000050..0xA0, ignored).
  avm_waitrequest <= '1' when ext_wait /= 0 else '0';
  avm_readdata    <= std_logic_vector(leds_q)                            when avm_address = x"04000000" else
                     x"FFFF0000"                                         when avm_address = x"04000044" else
                     x"00000000"                                         when avm_address(31 downto 8) = x"040000" else
                     ext_mem(to_integer(unsigned(avm_address(7 downto 2))));

  process (clk)
    variable idx       : natural;
    variable prev_adr  : std_logic_vector(31 downto 0);
    variable prev_data : std_logic_vector(31 downto 0);
    variable prev_be   : std_logic_vector(3 downto 0);
    variable prev_rw   : std_logic_vector(1 downto 0);
    variable pending   : boolean := false;
  begin
    if rising_edge(clk) then
      if (avm_read = '1' or avm_write = '1') and avm_address(31 downto 8) = x"040000" then
        if avm_write = '1' and ext_wait = 0 then
          if avm_address = x"04000000" then
            leds_q <= unsigned(avm_writedata);
          elsif avm_address = x"04000040" then
            write(output, "" & character'val(to_integer(unsigned(avm_writedata(7 downto 0)))));
          end if;
        end if;
      end if;
      if avm_read = '1' or avm_write = '1' then
        assert unsigned(avm_address(31 downto 8)) = ExtBase(31 downto 8) or avm_address(31 downto 8) = x"040000"
          report "External access outside the model: " & to_hstring(avm_address) severity error;
        assert avm_read /= avm_write report "Read and write at the same time" severity error;

        -- A master must keep its signals stable while waitrequest is high
        if pending then
          assert avm_address = prev_adr and avm_byteenable = prev_be and
                 (avm_read & avm_write) = prev_rw and
                 (avm_write = '0' or avm_writedata = prev_data)
            report "Master changed signals during waitrequest" severity error;
        end if;
        prev_adr := avm_address; prev_be := avm_byteenable;
        prev_rw := avm_read & avm_write; prev_data := avm_writedata;

        if ext_wait = 0 then                 -- access accepted this cycle
          pending := false;
          idx := to_integer(unsigned(avm_address(7 downto 2)));
          if avm_write = '1' and unsigned(avm_address(31 downto 8)) = ExtBase(31 downto 8) then
            for i in 0 to 3 loop
              if avm_byteenable(i) = '1' then
                ext_mem(idx)(8*i+7 downto 8*i) <= avm_writedata(8*i+7 downto 8*i);
              end if;
            end loop;
          end if;
          ext_accesses <= ext_accesses + 1;
          ext_wait     <= ext_pattern;       -- wait states for the next access
          ext_pattern  <= (ext_pattern + 1) mod (ExtWait + 1);
        else
          pending  := true;
          ext_wait <= ext_wait - 1;
        end if;
      end if;
    end if;
  end process;

  ---------------------------- Statistics ----------------------------------
  process (clk)
    alias run   is <<signal .riscv_tb.DUT.run : std_logic>>;
    alias ex    is <<signal .riscv_tb.DUT.decoded : ExecPacket>>;
    alias ex1   is <<signal .riscv_tb.DUT.decoded1 : ExecPacket>>;
    alias hold  is <<signal .riscv_tb.DUT.hold : std_logic>>;
    alias stall is <<signal .riscv_tb.DUT.stall : std_logic>>;
    alias redir is <<signal .riscv_tb.DUT.redirect : Redirect>>;
    alias pair_ok  is <<signal .riscv_tb.DUT.PD0.pair_ok : std_logic>>;
    alias n_issue  is <<signal .riscv_tb.DUT.PD0.n_issue : natural range 0 to 2>>;
  begin
    if rising_edge(clk) and run = '1' then
      st_cycles <= st_cycles + 1;
      if ex.valid = '1' and ex1.valid = '1' and hold = '0' then
        st_instr <= st_instr + 2;                        -- a pair in EX
      elsif (ex.valid = '1' or ex1.valid = '1') and hold = '0' then
        st_instr <= st_instr + 1;
      end if;
      if hold = '1'                     then st_extwait <= st_extwait + 1; end if;
      if stall = '1' and hold = '0'     then st_loaduse <= st_loaduse + 1; end if;
      if redir.taken = '1'              then st_branch  <= st_branch + 1;  end if;
      -- slot 0 taken by decode while the pairing rule holds: the pairs issued
      if pair_ok = '1' and n_issue > 0 and redir.taken = '0' then st_pairs <= st_pairs + 1; end if;
    end if;
  end process;

  -- Instruction trace: PC of every instruction leaving the execute stages
  -- (slot 1 marked with "+")
  TRACE1: if Trace generate
    process (clk)
      alias ex is <<signal .riscv_tb.DUT.decoded1 : ExecPacket>>;
      alias rs is <<signal .riscv_tb.DUT.EX1.rs1 : Word>>;
      alias rt is <<signal .riscv_tb.DUT.EX1.rs2 : Word>>;
      alias res is <<signal .riscv_tb.DUT.EX1.alu_res : Word>>;
    begin
      if rising_edge(clk) and ex.valid = '1' then
        report "+pc=" & to_hstring(ex.pc) & " rs1=" & to_hstring(rs) & " rs2=" & to_hstring(rt) &
               " alu=" & to_hstring(res) & " rd=" & integer'image(to_integer(ex.rd));
      end if;
    end process;
  end generate;

  TRACE0: if Trace generate
    process (clk)
      alias ex is <<signal .riscv_tb.DUT.decoded : ExecPacket>>;
      alias rs is <<signal .riscv_tb.DUT.EX0.rs1 : Word>>;
      alias rt is <<signal .riscv_tb.DUT.EX0.rs2 : Word>>;
      alias res is <<signal .riscv_tb.DUT.EX0.alu_res : Word>>;
    begin
      if rising_edge(clk) and ex.valid = '1' then
        report "pc=" & to_hstring(ex.pc) & " rs1=" & to_hstring(rs) & " rs2=" & to_hstring(rt) &
               " alu=" & to_hstring(res) & " rd=" & integer'image(to_integer(ex.rd));
      end if;
    end process;
  end generate;

  process
    file     f      : text;
    variable l      : line;
    variable data   : std_logic_vector(31 downto 0);
    variable words  : natural := 0;
    variable cycles : natural := 0;
    variable ptr    : natural;
    variable ntests : natural;
    variable actual, expected : std_logic_vector(31 downto 0);
    variable failed : natural := 0;

    -- Avalon write of one word (system byte address)
    procedure bus_write (adr : natural; value : std_logic_vector(31 downto 0)) is
    begin
      avs_address   <= std_logic_vector(to_unsigned((adr-BaseAddress)/4, AvsAddrBits));
      avs_writedata <= value;
      avs_write     <= '1';
      loop
        wait until rising_edge(clk);
        exit when avs_waitrequest = '0';
      end loop;
      avs_write <= '0';
    end procedure;

    -- Avalon read of one word (system byte address), read latency 1
    procedure bus_read (adr : natural; value : out std_logic_vector(31 downto 0)) is
    begin
      avs_address <= std_logic_vector(to_unsigned((adr-BaseAddress)/4, AvsAddrBits));
      avs_read    <= '1';
      loop
        wait until rising_edge(clk);
        exit when avs_waitrequest = '0';
      end loop;
      avs_read <= '0';
      wait until falling_edge(clk);
      value := avs_readdata;
    end procedure;

  begin
    wait for 3*Period;
    wait until rising_edge(clk);
    reset <= '0';

    -- Load the program
    file_open(f, HexFile, read_mode);
    while not endfile(f) loop
      readline(f, l);
      hread(l, data);
      bus_write(BaseAddress + words*4, data);
      words := words + 1;
    end loop;
    file_close(f);
    report "Loaded " & integer'image(words) & " words from " & HexFile;

    -- Start the core and wait until it stops itself (EBREAK)
    bus_write(StatusAdr, x"00000001");
    loop
      bus_read(StatusAdr, data);
      if TestMode /= "bench" then
        bus_read(BaseAddress, actual); -- also exercise SRAM arbitration while running
      end if;
      cycles := cycles + 4;
      exit when data(0) = '0';
      assert cycles < 2000000 report "Timeout: core did not stop" severity failure;
    end loop;
    report "Core stopped after " & integer'image(st_cycles) & " cycles, " &
           integer'image(st_instr) & " instructions, " &
           integer'image(ext_accesses) & " external accesses";

    if TestMode = "bench" then
      bus_read(ToHostAdr, data);
      report "RESULT " & to_hstring(data);
      report "STATS " & integer'image(st_instr) & " " & integer'image(st_cycles) & " " &
             integer'image(st_loaduse) & " " &
             integer'image(st_branch) & " " & integer'image(st_extwait) & " " &
             integer'image(st_pairs);
      done <= true;
      wait;
    end if;

    if TestMode = "tohost" then
      bus_read(ToHostAdr, data);
      if data = x"00000001" then
        report "PASS";
      else
        report "FAIL: test " & integer'image(to_integer(unsigned(data(31 downto 1)))) severity error;
      end if;
      done <= true;
      wait;
    end if;

    -- Compare the result pairs
    bus_read(PointerAdr, data);
    ptr    := to_integer(unsigned(data));
    ntests := (ptr - ResultBase) / 8;
    for i in 0 to ntests-1 loop
      bus_read(ResultBase + 8*i,     actual);
      bus_read(ResultBase + 8*i + 4, expected);
      if actual /= expected then
        failed := failed + 1;
        report "Test " & integer'image(i) & " FAILED: got " & to_hstring(actual) &
               " expected " & to_hstring(expected) severity error;
      end if;
    end loop;

    -- The slots after the pointer must be untouched (flushed EBREAK shadows)
    for i in 0 to 1 loop
      bus_read(ptr + 4*i, actual);
      if actual /= x"00000000" then
        failed := failed + 1;
        report "Shadow instruction after EBREAK was executed" severity error;
      end if;
    end loop;

    if failed = 0 then
      report "PASS: all " & integer'image(ntests) & " tests passed";
    else
      report "FAIL: " & integer'image(failed) & " of " & integer'image(ntests) &
             " tests failed" severity error;
    end if;

    done <= true;
    wait;
  end process;

end architecture SIM;
