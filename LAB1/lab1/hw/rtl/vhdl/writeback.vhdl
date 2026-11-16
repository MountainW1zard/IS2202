library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.riscv_lib.all;

-- Writeback stage: selects between the ALU result and (extended) load data
-- and hands the result to the register file in the decode stage.
--
-- SRAM load data is only present on 'readdata' in the first writeback
-- cycle. If the pipeline then holds (external access in the memory stage)
-- the data is kept in a local register so the result stays stable.
entity writeback is
  port ( clk      : in  std_logic;
         hold     : in  std_logic;
         wb       : in  WritebackPacket;
         readdata : in  Word;
         regwrite : out RegWrite);
end entity;

architecture RTL of writeback is
  signal data_q  : Word;         -- readdata captured while holding
  signal holding : std_logic := '0';
  signal raw     : Word;         -- load data as read
  signal shifted : Word;         -- load data aligned to bit 0
  signal loaded  : Word;         -- load data extended to 32 bits
begin

  process (clk)
  begin
    if rising_edge(clk) then
      if holding = '0' then
        data_q <= readdata;
      end if;
      holding <= hold;
    end if;
  end process;

  -- TODO (Assignment 1.6): the raw load data is wb.data for an external
  -- load (wb.ext), the saved copy data_q while holding, else readdata.
  raw <= readdata;

  -- TODO (Assignment 1.6): shift the addressed byte or halfword down to
  -- bit 0 using the two low address bits still in wb.result.
  shifted <= raw;

  -- TODO (Assignment 1.6): sign- or zero-extend according to wb.funct3
  -- (lb "000", lh "001", lbu "100", lhu "101", lw "010").
  loaded <= raw;

  regwrite.rd   <= wb.rd;
  -- TODO (Assignment 1.6): a load writes the extended load data, every
  -- other instruction its ALU result.
  regwrite.data <= wb.result;

end architecture RTL;
