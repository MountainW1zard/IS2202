library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.riscv_lib.all;

-- Fetch stage: owns the program counter and reads the instruction port of
-- the scratchpad. Branches are predicted not taken, so the PC simply advances
-- by 4 until the execute stage redirects it. While the pipeline is stalled
-- (load-use hazard or external memory wait) the PC and the IF/ID packet
-- are held.
entity fetch is
  generic ( BaseAddress : natural := 0 );      -- reset PC
  port ( clk      : in  std_logic;
         reset    : in  std_logic;
         run      : in  std_logic;
         stall    : in  std_logic;      -- pipeline holds (hazard or memory wait)
         redirect : in  Redirect;
         pc       : out Word;           -- fetch address to the SRAM
         fetched  : out FetchPacket);
end entity;

architecture RTL of fetch is
  signal ProgramCounter : Word := to_unsigned(BaseAddress, 32);
  signal issue          : std_logic;
begin

  -- TODO (Assignment 1.3): present the program counter on the instruction
  -- port of the scratchpad.
  pc <= (others => '0');

  -- TODO (Assignment 1.3): a fetch is issued when the core runs, the
  -- pipeline is not held and the execute stage is not redirecting us (the
  -- current PC is then wrong).
  issue <= '0';

  process (clk)
  begin
    if rising_edge(clk) then
      -- TODO (Assignment 1.3): on reset load BaseAddress into the program
      -- counter and mark the packet invalid. Otherwise, unless the pipeline
      -- stalls, emit the FetchPacket (the PC and valid = issue) and update
      -- the program counter: the redirect target when a redirect arrives,
      -- else + 4 when a fetch was issued.
      fetched.valid <= '0';
    end if;
  end process;

end architecture RTL;
