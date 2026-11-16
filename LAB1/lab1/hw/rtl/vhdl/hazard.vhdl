library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.riscv_lib.all;

-- Hazard unit: detects data hazards between the instructions in the
-- pipeline and decides how to resolve them.
--
--  * Forwarding: an operand of the instruction in EX that is produced by
--    the instruction in MEM (ALU result in the EX/MEM register) or in WB
--    (ALU or load result) is taken from there instead of from the register
--    file. Newest value wins. The instruction three ahead is already being
--    written into the register file, which decode reads through.
--
--  * Load-use: the instruction in EX is a load whose result the instruction
--    in ID needs. Load data only exists in WB, so the front end is stalled
--    one cycle; after that the WB forwarding path delivers the value.
entity hazard is
  port ( -- Registers read by the instruction in decode (0 = not used)
         id_rs1  : in  RegNr;
         id_rs2  : in  RegNr;
         -- Instructions further down the pipeline
         ex      : in  ExecPacket;
         mem     : in  MemPacket;
         wb      : in  RegWrite;
         -- Decisions
         stall   : out std_logic;      -- hold IF/ID, bubble into EX
         fwd_rs1 : out Forward_t;      -- operand sources for the instruction in EX
         fwd_rs2 : out Forward_t);
end entity;

architecture RTL of hazard is
begin

  -- TODO (Assignment 1.5): load-use stall. The instruction in EX is a load
  -- whose destination (not x0) is read by the instruction in ID.
  stall <= '0';

  -- TODO (Assignment 1.5): forwarding selects for the two operands of the
  -- instruction in EX. The instruction in MEM wins over the one in WB, a
  -- load in MEM is not forwarded, x0 is never forwarded.
  fwd_rs1 <= FWD_NONE;
  fwd_rs2 <= FWD_NONE;

end architecture RTL;
