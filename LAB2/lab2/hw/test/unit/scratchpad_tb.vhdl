library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.riscv_lib.all;
use work.unit_lib.all;

-- Unit test for the scratchpad: SRAM, port arbitration, Avalon slave and
-- status register (Assignment 1.7).
entity scratchpad_tb is
end entity;

architecture SIM of scratchpad_tb is
  constant MemBytes : natural := 8192;
  constant AW       : natural := log2(MemBytes/4) + 1;

  signal clk             : std_logic := '0';
  signal reset           : std_logic := '1';
  signal i_addr          : Word := (others => '0');
  signal instr           : InstrPair;
  signal d_req, d_we     : std_logic := '0';
  signal d_addr, d_wdata : Word := (others => '0');
  signal d_be            : std_logic_vector(3 downto 0) := "1111";
  signal readdata        : Word;
  signal run, soft_reset : std_logic;
  signal halt            : std_logic := '0';
  signal avs_address     : std_logic_vector(AW-1 downto 0) := (others => '0');
  signal avs_read        : std_logic := '0';
  signal avs_write       : std_logic := '0';
  signal avs_writedata   : std_logic_vector(31 downto 0) := (others => '0');
  signal avs_byteenable  : std_logic_vector(3 downto 0) := "1111";
  signal avs_readdata    : std_logic_vector(31 downto 0);
  signal avs_waitrequest : std_logic;
  signal done            : boolean := false;
begin
  clk <= not clk after 5 ns when not done;

  DUT: entity work.scratchpad generic map (MemBytes)
    port map (clk, reset, i_addr, instr, d_req, d_we, d_addr, d_wdata, d_be, readdata,
              run, soft_reset, halt, avs_address, avs_read, avs_write, avs_writedata,
              avs_byteenable, avs_readdata, avs_waitrequest);

  process
    variable fails : natural := 0;
    procedure cycle is
    begin
      wait until rising_edge(clk);
      wait for 1 ns;
    end procedure;
    procedure avs_wr (wadr : natural; v : std_logic_vector(31 downto 0); be : std_logic_vector(3 downto 0) := "1111") is
    begin
      avs_address <= std_logic_vector(to_unsigned(wadr, AW));
      avs_writedata <= v;
      avs_byteenable <= be;
      avs_write <= '1';
      wait for 1 ns;
      loop
        wait until rising_edge(clk);
        exit when avs_waitrequest = '0';
      end loop;
      wait for 1 ns;
      avs_write <= '0';
    end procedure;
    procedure avs_rd (wadr : natural; v : out std_logic_vector(31 downto 0)) is
    begin
      avs_address <= std_logic_vector(to_unsigned(wadr, AW));
      avs_read <= '1';
      wait for 1 ns;
      loop
        wait until rising_edge(clk);
        exit when avs_waitrequest = '0';
      end loop;
      wait for 1 ns;
      avs_read <= '0';
      wait until falling_edge(clk);
      v := avs_readdata;
    end procedure;
    variable v : std_logic_vector(31 downto 0);
  begin
    cycle;
    reset <= '0';
    cycle;
    check(run = '0' and soft_reset = '0', "reset: stopped", fails);
    check(avs_waitrequest = '0', "idle: no wait", fails);

    -- Avalon writes and reads of the SRAM (read latency 1)
    avs_wr(0, x"11111111");
    avs_wr(1, x"22222222");
    avs_wr(MemBytes/4 - 1, x"33333333");
    avs_rd(0, v); check(v = x"11111111", "avalon read word 0", fails);
    avs_rd(1, v); check(v = x"22222222", "avalon read word 1", fails);
    avs_rd(MemBytes/4 - 1, v); check(v = x"33333333", "avalon read last word", fails);
    avs_wr(1, x"000000AA", "0001");
    avs_rd(1, v); check(v = x"222222AA", "avalon byte enable", fails);

    -- Port A: the aligned block of two words one cycle after the address
    -- (word 0 in slot 0, word 1 in slot 1), whatever bit 2 of the address
    i_addr <= x"00000004";
    cycle;
    check(instr = x"222222AA_11111111", "fetch block 0 (odd word address)", fails);
    i_addr <= x"00000000";
    cycle;
    check(instr = x"222222AA_11111111", "fetch block 0 (even word address)", fails);
    i_addr <= to_word(MemBytes - 8);
    cycle;
    check(instr(63 downto 32) = x"33333333", "fetch the last block (last word in slot 1)", fails);

    -- Port B: data write then read, while port A keeps fetching
    d_req <= '1'; d_we <= '1'; d_addr <= x"00000008"; d_wdata <= x"44444444"; d_be <= "1111";
    i_addr <= x"00000004";
    cycle;
    check(instr = x"222222AA_11111111", "fetch during a data write", fails);
    d_we <= '0';                          -- read back on the data port
    cycle;
    check(readdata = x"44444444", "data write then read", fails);
    check(instr = x"222222AA_11111111", "fetch during a data read", fails);
    d_req <= '0';
    d_req <= '1'; d_we <= '1'; d_addr <= x"0000000C"; d_wdata <= x"55555555"; d_be <= "1111";
    cycle;                                -- odd word: bank 1
    d_we <= '0'; d_addr <= x"00000008";   -- read back both banks on the data port
    cycle;
    check(readdata = x"44444444", "data read, even word (bank 0)", fails);
    d_addr <= x"0000000C";
    cycle;
    check(readdata = x"55555555", "data read, odd word (bank 1)", fails);
    d_req <= '0';
    i_addr <= x"00000008";
    cycle;
    check(instr = x"55555555_44444444", "fetch sees the written words", fails);

    -- Data port has priority over Avalon (waitrequest); fetch is unaffected
    avs_address <= std_logic_vector(to_unsigned(2, AW));
    avs_read <= '1';
    wait for 1 ns;
    check(avs_waitrequest = '0', "avalon alone: no wait", fails);
    d_req <= '1';
    wait for 1 ns;
    check(avs_waitrequest = '1', "data + avalon: avalon waits", fails);
    d_req <= '0';
    cycle;
    avs_read <= '0';
    wait until falling_edge(clk);
    check(avs_readdata = x"44444444", "avalon read after wait", fails);
    wait until rising_edge(clk);

    -- Status register: start, read back, stop by halt, soft reset
    avs_wr(MemBytes/4, x"00000001");
    check(run = '1', "status write: run", fails);
    avs_rd(MemBytes/4, v); check(v(0) = '1', "status read: running", fails);
    avs_rd(0, v); check(v = x"11111111", "status write did not touch the SRAM", fails);
    halt <= '1';
    cycle;
    halt <= '0';
    check(run = '0', "halt stops the core", fails);
    avs_rd(MemBytes/4, v); check(v(0) = '0', "status read: stopped", fails);
    avs_address <= std_logic_vector(to_unsigned(MemBytes/4, AW));
    avs_writedata <= x"00000003";
    avs_write <= '1';
    cycle;
    avs_write <= '0';
    check(run = '1' and soft_reset = '1', "status write: run + reset pulse", fails);
    cycle;
    check(soft_reset = '0', "reset pulse is one cycle", fails);
    avs_wr(MemBytes/4, x"00000000");
    check(run = '0', "status write: stop", fails);

    finish("scratchpad", fails);
    done <= true;
    wait;
  end process;
end architecture;
