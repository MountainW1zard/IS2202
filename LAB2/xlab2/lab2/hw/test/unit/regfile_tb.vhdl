library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.riscv_lib.all;
use work.unit_lib.all;

-- Unit test for the register file (Lab 2, Assignment 1.1): four read
-- ports, two write ports, x0, read-through and write priority.
entity regfile_tb is
end entity;

architecture SIM of regfile_tb is
  signal clk   : std_logic := '0';
  signal raddr : RegNrArray(0 to RF_READ_PORTS - 1) := (others => (others => '0'));
  signal rdata : WordArray(0 to RF_READ_PORTS - 1);
  signal wr    : RegWriteArray(0 to RF_WRITE_PORTS - 1) := (others => NO_RegWrite);
  signal done  : boolean := false;
begin
  clk <= not clk after 5 ns when not done;

  DUT: entity work.regfile port map (clk, raddr, rdata, wr);

  process
    variable fails : natural := 0;
    variable ok    : boolean;
    procedure cycle is
    begin
      wait until rising_edge(clk);
      wait for 1 ns;
    end procedure;
    -- Write one register through the given port (the other port idle)
    procedure write_reg (port_nr, rd : natural; v : integer) is
    begin
      wr <= (others => NO_RegWrite);
      wr(port_nr) <= (reg(rd), to_word(v));
      cycle;
      wr <= (others => NO_RegWrite);
    end procedure;
    procedure read4 (a0, a1, a2, a3 : natural) is
    begin
      raddr <= (reg(a0), reg(a1), reg(a2), reg(a3));
      wait for 1 ns;
    end procedure;
  begin
    cycle;

    -- Fill x1..x31 with distinct values, alternating the write ports
    for r in 1 to 31 loop
      write_reg(r mod 2, r, 1000 + r);
    end loop;

    -- Every register through every read port
    ok := true;
    for r in 1 to 31 loop
      read4(r, r, r, r);
      for p in 0 to RF_READ_PORTS - 1 loop
        ok := ok and rdata(p) = to_word(1000 + r);
      end loop;
    end loop;
    check(ok, "x1..x31 written by both write ports, read on all four read ports", fails);

    -- Four different registers in the same cycle
    read4(3, 17, 30, 8);
    check(rdata(0) = 1003 and rdata(1) = 1017 and rdata(2) = 1030 and rdata(3) = 1008,
          "four different registers at once", fails);

    -- x0 reads zero and is not written
    write_reg(0, 0, 77);
    write_reg(1, 0, 78);
    read4(0, 0, 0, 0);
    check(rdata(0) = 0 and rdata(1) = 0 and rdata(2) = 0 and rdata(3) = 0,
          "x0 reads zero after writes to it", fails);
    wr <= ((reg(0), to_word(5)), (reg(0), to_word(6)));
    wait for 1 ns;
    check(rdata(0) = 0 and rdata(3) = 0, "x0 is not read through", fails);
    cycle;
    wr <= (others => NO_RegWrite);

    -- Two writes to different registers in one cycle
    wr <= ((reg(4), to_word(44)), (reg(5), to_word(55)));
    cycle;
    wr <= (others => NO_RegWrite);
    read4(4, 5, 4, 5);
    check(rdata(0) = 44 and rdata(1) = 55 and rdata(2) = 44 and rdata(3) = 55,
          "two writes in one cycle, different registers", fails);

    -- Two writes to the same register: port 1 (the younger) wins
    wr <= ((reg(6), to_word(60)), (reg(6), to_word(61)));
    read4(6, 6, 6, 6);
    check(rdata(0) = 61 and rdata(3) = 61, "same register: port 1 read through", fails);
    cycle;
    wr <= (others => NO_RegWrite);
    wait for 1 ns;
    check(rdata(0) = 61 and rdata(1) = 61, "same register: port 1 stored", fails);

    -- Read-through from each write port, on every read port, while the
    -- other read ports still see stored values
    raddr <= (reg(9), reg(7), reg(9), reg(10));
    wr    <= ((reg(9), to_word(90)), NO_RegWrite);
    wait for 1 ns;
    check(rdata(0) = 90 and rdata(2) = 90 and rdata(1) = 1007 and rdata(3) = 1010,
          "read-through from write port 0", fails);
    cycle;
    raddr <= (reg(11), reg(12), reg(12), reg(11));
    wr    <= (NO_RegWrite, (reg(12), to_word(120)));
    wait for 1 ns;
    check(rdata(1) = 120 and rdata(2) = 120 and rdata(0) = 1011 and rdata(3) = 1011,
          "read-through from write port 1", fails);
    wr    <= ((reg(11), to_word(110)), (reg(12), to_word(120)));
    wait for 1 ns;
    check(rdata(0) = 110 and rdata(1) = 120 and rdata(2) = 120 and rdata(3) = 110,
          "read-through from both write ports at once", fails);
    cycle;
    wr <= (others => NO_RegWrite);
    read4(9, 11, 12, 1);
    check(rdata(0) = 90 and rdata(1) = 110 and rdata(2) = 120 and rdata(3) = 1001,
          "read-through values were also stored", fails);

    finish("regfile", fails);
    done <= true;
    wait;
  end process;
end architecture;
