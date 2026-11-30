library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.riscv_lib.all;

-- Register file: 32 x 32-bit registers with RF_READ_PORTS (4) asynchronous
-- read ports and RF_WRITE_PORTS (2) write ports, written at the clock edge.
--
--  * x0 always reads as zero, and a write to x0 is ignored.
--  * Read-through: a value written in this cycle is returned by a read of the
--    same register in the same cycle, so the instruction in decode sees the
--    result of the instruction in writeback without forwarding.
--  * Two writes to the same register in one cycle: write port 1 wins, both
--    in the register and on the read-through path. With two issue slots,
--    port 1 belongs to the younger instruction, whose value is the newest.
--
entity regfile is
  port ( clk   : in  std_logic;
         raddr : in  RegNrArray(0 to RF_READ_PORTS - 1);
         rdata : out WordArray(0 to RF_READ_PORTS - 1);
         wr    : in  RegWriteArray(0 to RF_WRITE_PORTS - 1));
end entity;

architecture RTL of regfile is
  type RegisterFile_t is array (0 to 31) of Word;
  signal RegisterFile : RegisterFile_t := (others => (others => '0'));
begin

  ---------------------------- Write ports ----------------------------------
  -- TODO (Assignment 1.1): at the rising clock edge, write wr(p).data into
  -- register wr(p).rd for every write port p, except when rd = 0. When both
  -- ports write the same register, port 1 must win.

  ---------------------------- Read ports -----------------------------------
  -- TODO (Assignment 1.1): rdata(r) is the value of register raddr(r) for
  -- every read port r, read asynchronously. A value being written in this
  -- cycle is read through (port 1 before port 0), and x0 always reads 0.
  rdata <= (others => (others => '0'));

end architecture RTL;
