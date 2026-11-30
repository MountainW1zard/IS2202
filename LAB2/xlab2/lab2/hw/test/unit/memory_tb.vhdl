library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.riscv_lib.all;
use work.unit_lib.all;

-- Unit test for the memory stage (Lab 1, Assignment 1.2), with the slot 1
-- bypass of Lab 2, Assignment 1.7.
entity memory_tb is
end entity;

architecture SIM of memory_tb is
  signal clk             : std_logic := '0';
  signal reset           : std_logic := '1';
  signal mem             : MemPacket := NOP_Mem;
  signal wb              : WritebackPacket;
  signal hold            : std_logic;
  signal d_req, d_we     : std_logic;
  signal d_addr, d_wdata : Word;
  signal d_be            : std_logic_vector(3 downto 0);
  signal avm_address     : std_logic_vector(31 downto 0);
  signal avm_read        : std_logic;
  signal avm_write       : std_logic;
  signal avm_writedata   : std_logic_vector(31 downto 0);
  signal avm_byteenable  : std_logic_vector(3 downto 0);
  signal avm_readdata    : std_logic_vector(31 downto 0) := x"CAFEBABE";
  signal avm_waitrequest : std_logic := '0';
  signal done            : boolean := false;
  signal mem1            : MemPacket := NOP_Mem;     -- slot 1 (Lab 2)
  signal wb1             : WritebackPacket;

  function pkt (addr : Word; data : Word; f3 : Funct3; rd, wr : std_logic; rdn : natural) return MemPacket is
  begin
    return (result => addr, data => data, funct3 => f3, mem_rd => rd, mem_wr => wr, rd => reg(rdn));
  end function;
begin
  clk <= not clk after 5 ns when not done;

  DUT: entity work.memory
    port map (clk, reset, mem, wb, hold, d_req, d_we, d_addr, d_wdata, d_be,
              avm_address, avm_read, avm_write, avm_writedata, avm_byteenable,
              avm_readdata, avm_waitrequest, mem1, wb1);

  process
    variable fails : natural := 0;
    procedure cycle is
    begin
      wait until rising_edge(clk);
      wait for 1 ns;
    end procedure;
  begin
    cycle;
    reset <= '0';
    cycle;
    check(wb.rd = 0 and wb.mem_rd = '0', "reset: NOP packet", fails);
    check(d_req = '0' and avm_read = '0' and avm_write = '0' and hold = '0', "idle: no access", fails);

    -- ALU result passes through
    mem <= pkt(x"00001234", x"00000000", "000", '0', '0', 7);
    wait for 1 ns;
    check(d_req = '0' and avm_read = '0' and avm_write = '0', "alu op: no memory access", fails);
    cycle;
    check(wb.result = x"00001234" and wb.rd = 7 and wb.mem_rd = '0' and wb.ext = '0', "alu op: packet", fails);

    -- SRAM word store
    mem <= pkt(x"00001000", x"AABBCCDD", "010", '0', '1', 0);
    wait for 1 ns;
    check(d_req = '1' and d_we = '1' and d_addr = x"00001000", "sw: SRAM write", fails);
    check(d_wdata = x"AABBCCDD" and d_be = "1111", "sw: data and byte enables", fails);
    check(avm_write = '0' and avm_read = '0' and hold = '0', "sw: nothing on the master", fails);

    -- Byte and halfword stores: data moved to the right lanes
    mem <= pkt(x"00001001", x"000000DD", "000", '0', '1', 0);
    wait for 1 ns;
    check(d_be = "0010" and d_wdata(15 downto 8) = x"DD", "sb offset 1", fails);
    mem <= pkt(x"00001003", x"000000DD", "000", '0', '1', 0);
    wait for 1 ns;
    check(d_be = "1000" and d_wdata(31 downto 24) = x"DD", "sb offset 3", fails);
    mem <= pkt(x"00001002", x"0000CCDD", "001", '0', '1', 0);
    wait for 1 ns;
    check(d_be = "1100" and d_wdata(31 downto 16) = x"CCDD", "sh offset 2", fails);
    mem <= pkt(x"00001000", x"0000CCDD", "001", '0', '1', 0);
    wait for 1 ns;
    check(d_be = "0011" and d_wdata(15 downto 0) = x"CCDD", "sh offset 0", fails);

    -- SRAM load: request now, packet tells writeback to take SRAM data
    mem <= pkt(x"00001802", x"00000000", "101", '1', '0', 9);
    wait for 1 ns;
    check(d_req = '1' and d_we = '0' and d_addr = x"00001802", "lhu: SRAM read", fails);
    cycle;
    check(wb.mem_rd = '1' and wb.ext = '0' and wb.funct3 = "101" and wb.rd = 9, "lhu: packet", fails);
    check(wb.result = x"00001802", "lhu: address kept for alignment", fails);

    -- Address bit 31 clear: SRAM even far above its size (wrap)
    mem <= pkt(x"40001000", x"00000000", "010", '1', '0', 9);
    wait for 1 ns;
    check(d_req = '1' and avm_read = '0', "bit 31 clear: SRAM", fails);

    -- External load with wait states
    mem <= pkt(x"80000010", x"00000000", "010", '1', '0', 10);
    avm_waitrequest <= '1';
    wait for 1 ns;
    check(d_req = '0', "external: not on the SRAM port", fails);
    check(avm_read = '1' and avm_write = '0', "external lw: read", fails);
    check(avm_address = x"00000010" and avm_byteenable = "1111", "external lw: system address (bit 31 cleared)", fails);
    check(hold = '1', "external lw: hold while waitrequest", fails);
    cycle;
    check(wb.rd = 9, "hold: MEM/WB register unchanged", fails);
    cycle;
    check(wb.rd = 9 and hold = '1', "hold: still waiting", fails);
    avm_waitrequest <= '0';
    avm_readdata    <= x"0BADF00D";
    wait for 1 ns;
    check(hold = '0', "accepted: hold released", fails);
    cycle;
    check(wb.ext = '1' and wb.data = x"0BADF00D" and wb.rd = 10 and wb.mem_rd = '1', "external lw: data captured", fails);

    -- External byte store
    mem <= pkt(x"80000021", x"00000055", "000", '0', '1', 0);
    wait for 1 ns;
    check(avm_write = '1' and avm_read = '0' and d_req = '0', "external sb: write", fails);
    check(avm_address = x"00000020" and avm_byteenable = "0010", "external sb: word address, byte enable", fails);
    check(avm_writedata(15 downto 8) = x"55", "external sb: data lane", fails);
    avm_waitrequest <= '1';
    wait for 1 ns;
    check(hold = '1', "external sb: hold", fails);
    avm_waitrequest <= '0';
    wait for 1 ns;
    check(hold = '0', "external sb: done", fails);

    -- waitrequest without an external access must not hold the pipeline
    mem <= pkt(x"00001000", x"00000000", "010", '1', '0', 1);
    avm_waitrequest <= '1';
    wait for 1 ns;
    check(hold = '0', "SRAM access ignores waitrequest", fails);
    avm_waitrequest <= '0';

    ---------------------------------------------------------------------
    -- Slot 1 (Lab 2, Assignment 1.7): the ALU result bypasses memory
    ---------------------------------------------------------------------
    mem  <= NOP_Mem;
    mem1 <= pkt(x"80ABCDEF", x"12345678", "010", '0', '0', 7);   -- bit 31 set: still no access
    wait for 1 ns;
    check(d_req = '0' and avm_read = '0' and avm_write = '0' and hold = '0', "slot 1: no memory access", fails);
    cycle;
    check(wb1.result = x"80ABCDEF" and wb1.rd = 7, "slot 1: result and rd in its MEM/WB register", fails);
    check(wb1.mem_rd = '0' and wb1.ext = '0', "slot 1: never a load", fails);

    -- Both slots in the same cycle: slot 0 uses the SRAM port, slot 1 passes
    mem  <= pkt(x"00000100", x"00000042", "010", '0', '1', 0);
    mem1 <= pkt(x"00000005", x"00000000", "000", '0', '0', 3);
    wait for 1 ns;
    check(d_req = '1' and d_we = '1' and d_addr = x"00000100" and d_wdata = x"00000042",
          "slot 0 store not disturbed by slot 1", fails);
    cycle;
    check(wb1.result = x"00000005" and wb1.rd = 3, "slot 1 next to a store", fails);

    -- An external access of slot 0 holds slot 1 too
    mem  <= pkt(x"80000010", x"00000000", "010", '1', '0', 10);
    mem1 <= pkt(x"00000099", x"00000000", "000", '0', '0', 8);
    avm_waitrequest <= '1';
    wait for 1 ns;
    check(hold = '1', "slot 0 external: hold", fails);
    cycle;
    check(wb1.result = x"00000005" and wb1.rd = 3, "hold: slot 1 MEM/WB register unchanged", fails);
    avm_waitrequest <= '0';
    avm_readdata    <= x"0BADF00D";
    cycle;
    check(wb1.result = x"00000099" and wb1.rd = 8, "accepted: slot 1 moves on with slot 0", fails);
    check(wb.rd = 10 and wb.data = x"0BADF00D", "accepted: slot 0 load data", fails);

    -- Reset
    reset <= '1';
    cycle;
    reset <= '0';
    check(wb1.rd = 0, "reset: slot 1 bubble", fails);

    finish("memory", fails);
    done <= true;
    wait;
  end process;
end architecture;
