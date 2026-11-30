library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.riscv_lib.all;
use work.unit_lib.all;

-- Unit test for the writeback stage (Lab 1, Assignment 1.6), with slot 1
-- of Lab 2, Assignment 1.8.
entity writeback_tb is
end entity;

architecture SIM of writeback_tb is
  signal clk      : std_logic := '0';
  signal hold     : std_logic := '0';
  signal wb       : WritebackPacket := NOP_Wb;
  signal readdata : Word := (others => '0');
  signal wb1       : WritebackPacket := NOP_Wb;   -- slot 1 (Lab 2)
  signal regwrite1 : RegWrite;                    -- (before 'regwrite', which hides the type)
  signal regwrite : RegWrite;
  signal done     : boolean := false;

  function pkt (addr : Word; f3 : Funct3; rd : std_logic; rdn : natural;
                ext : std_logic := '0'; data : Word := x"00000000") return WritebackPacket is
  begin
    return (result => addr, data => data, ext => ext, funct3 => f3, mem_rd => rd, rd => reg(rdn));
  end function;
begin
  clk <= not clk after 5 ns when not done;

  DUT: entity work.writeback port map (clk, hold, wb, readdata, wb1, regwrite1, regwrite);

  process
    variable fails : natural := 0;
    procedure load (name : string; addr : Word; f3 : Funct3; data : Word; expect : Word) is
    begin
      wb       <= pkt(addr, f3, '1', 4);
      readdata <= data;
      wait for 1 ns;
      check(regwrite.data = expect, name & ": got " & to_hstring(regwrite.data), fails);
      check(regwrite.rd = 4, name & ": rd", fails);
    end procedure;
  begin
    wait until rising_edge(clk);

    -- ALU result
    wb <= pkt(x"00001234", "000", '0', 3);
    readdata <= x"FFFFFFFF";
    wait for 1 ns;
    check(regwrite.data = x"00001234" and regwrite.rd = 3, "alu result passes through", fails);

    -- Loads from the SRAM port, all widths and offsets
    load("lw",    x"00001000", "010", x"12345678", x"12345678");
    load("lb 0",  x"00001000", "000", x"12345678", x"00000078");
    load("lb 1",  x"00001001", "000", x"12345678", x"00000056");
    load("lb 3 negative", x"00001003", "000", x"82345678", x"FFFFFF82");
    load("lbu 3", x"00001003", "100", x"82345678", x"00000082");
    load("lh 0",  x"00001000", "001", x"12345678", x"00005678");
    load("lh 2",  x"00001002", "001", x"12345678", x"00001234");
    load("lh 2 negative", x"00001002", "001", x"92345678", x"FFFF9234");
    load("lhu 2", x"00001002", "101", x"92345678", x"00009234");

    -- External load: data comes from the packet, not the SRAM port
    wb <= pkt(x"80000001", "000", '1', 5, '1', x"0000C300");
    readdata <= x"FFFFFFFF";
    wait for 1 ns;
    check(regwrite.data = x"FFFFFFC3" and regwrite.rd = 5, "external lb: packet data, sign extended", fails);

    -- Hold: SRAM data seen in the first cycle is kept while the pipeline holds
    wb <= pkt(x"00001000", "010", '1', 6);
    readdata <= x"11111111";
    hold <= '1';
    wait for 1 ns;
    check(regwrite.data = x"11111111", "hold cycle 1: live data", fails);
    wait until rising_edge(clk);
    readdata <= x"22222222";              -- port has moved on
    wait for 1 ns;
    check(regwrite.data = x"11111111", "hold cycle 2: kept data", fails);
    wait until rising_edge(clk);
    readdata <= x"33333333";
    wait for 1 ns;
    check(regwrite.data = x"11111111", "hold cycle 3: kept data", fails);
    -- The access is accepted: hold drops during this cycle, the pipeline
    -- advances at its end, so this cycle still belongs to the held instruction
    wait until rising_edge(clk);
    hold <= '0';
    readdata <= x"44444444";
    wait for 1 ns;
    check(regwrite.data = x"11111111", "accept cycle: still the kept data", fails);
    wait until rising_edge(clk);
    readdata <= x"55555555";
    wait for 1 ns;
    check(regwrite.data = x"55555555", "no hold: live data again", fails);

    ---------------------------------------------------------------------
    -- Slot 1 (Lab 2, Assignment 1.8): its ALU result to write port 1
    ---------------------------------------------------------------------
    wb1 <= (result => x"00000077", data => x"DEADBEEF", ext => '0', funct3 => "010",
            mem_rd => '0', rd => reg(9));
    wb  <= pkt(x"00001002", "001", '1', 4);              -- slot 0: lh at the same time
    readdata <= x"92345678";
    wait for 1 ns;
    check(regwrite1.rd = 9 and regwrite1.data = x"00000077", "slot 1: result to write port 1", fails);
    check(regwrite.rd = 4 and regwrite.data = x"FFFF9234", "slot 0 load next to slot 1", fails);
    wb  <= pkt(x"00000123", "000", '0', 4);              -- slot 0: ALU result
    wb1.result <= x"00000456";
    wait for 1 ns;
    check(regwrite.data = x"00000123" and regwrite1.data = x"00000456", "both slots ALU results", fails);
    wb1.rd <= reg(0);
    wait for 1 ns;
    check(regwrite1.rd = 0, "slot 1 bubble: no write", fails);

    finish("writeback", fails);
    done <= true;
    wait;
  end process;
end architecture;
