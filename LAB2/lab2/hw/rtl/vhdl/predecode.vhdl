library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.riscv_lib.all;

-- Pre-decode stage (Lab 2, Assignment 1.4): sits between fetch and decode,
-- buffers the fetched instructions and decides how many of them go to
-- decode together.
--
-- The buffer is a 128-bit shift register of four 32-bit entries; entry 0
-- (bits 31..0) is the oldest instruction. The entries hold consecutive
-- instructions, so only the address of entry 0 is kept (head_pc); entry i
-- is at head_pc + 4*i.
--
-- Output: the two oldest entries as an IssuePacket. Slot 0 is valid when the
-- buffer holds an instruction; slot 1 is valid only when it can execute in
-- the same cycle as slot 0:
--   * both are ALU instructions (OP, OP-IMM, LUI, AUIPC, custom-0), and
--   * slot 1 does not read the register that slot 0 writes (no RAW
--     dependency; x0 is not a dependency).
--
-- Every cycle the buffer shifts out the instructions decode takes (32 or 64
-- bits; none while decode is stalled or the pipeline holds) and appends the
-- valid instructions of the block arriving from the scratchpad. The block
-- in flight cannot be stopped (the SRAM output register is not held), so it
-- must always fit: 'full' stops the fetch stage when the buffer, after this
-- cycle, holds more than two instructions, i.e. when a block fetched now
-- might not fit when it arrives next cycle.
--
-- 'flush' (a taken branch or jump in execute) empties the buffer and drops
-- the block in flight: they are all on the wrong path.
entity predecode is
  port ( clk     : in  std_logic;
         reset   : in  std_logic;
         fetched : in  FetchPacket;     -- the block arriving in this cycle...
         instr   : in  InstrPair;       -- ...and its instructions (scratchpad)
         flush   : in  std_logic;       -- taken branch: empty the buffer
         stall   : in  std_logic;       -- load-use: decode keeps its instruction
         hold    : in  std_logic;       -- memory wait: decode holds
         issued  : out IssuePacket;     -- to decode
         full    : out std_logic);      -- no room for another block: hold fetch
end entity;

architecture RTL of predecode is

  constant Entries : natural := 4;

  signal buf     : unsigned(32*Entries-1 downto 0) := (others => '0');
  signal count   : natural range 0 to Entries := 0;   -- valid entries
  signal head_pc : Word := (others => '0');           -- address of entry 0

  signal i0, i1   : Word;                   -- the two oldest instructions
  signal pair_ok  : std_logic;              -- they issue together
  signal n_issue  : natural range 0 to 2;   -- instructions decode takes now
  signal n_in     : natural range 0 to 2;   -- valid instructions arriving now
  signal in_words : unsigned(63 downto 0);  -- them, the first in bits 31..0
  signal in_pc    : Word;                   -- address of the first
  signal n_after  : integer;                -- entries after this cycle (0..6)

  -- Instruction classes for the pairing rule
  -- TODO (Assignment 1.4): is i an ALU instruction (OP, OP-IMM, LUI, AUIPC
  -- or custom-0)? These are the only instructions that may pair.
  function is_alu (i : Word) return boolean is
    constant opc : Opcode := i(6 downto 0);
  begin
    return false;
  end function;

  function reads_rs1 (i : Word) return boolean is
    constant opc : Opcode := i(6 downto 0);
  begin
    return opc = opREG or opc = opIMM or opc = opCUSTOM0 or opc = opJALR or
           opc = opBRANCH or opc = opLOAD or opc = opSTORE;
  end function;

  function reads_rs2 (i : Word) return boolean is
    constant opc : Opcode := i(6 downto 0);
  begin
    return opc = opREG or opc = opCUSTOM0 or opc = opBRANCH or opc = opSTORE;
  end function;

  -- TODO (Assignment 1.4): does instruction b read the register that
  -- instruction a writes? Only the registers b actually reads count (use
  -- reads_rs1 and reads_rs2), and x0 is never a dependency.
  function depends (a, b : Word) return boolean is
    constant rd : RegNr := a(11 downto 7);
  begin
    return true;
  end function;

begin

  i0 <= buf(31 downto 0);
  i1 <= buf(63 downto 32);

  ---------------------------- Pairing ---------------------------------------
  -- TODO (Assignment 1.4): the pairing rule. Entries 0 and 1 issue together
  -- when the buffer holds both, both are ALU instructions and i1 does not
  -- depend on i0.
  pair_ok <= '0';

  issued.pc       <= head_pc;
  issued.instr    <= buf(63 downto 0);
  -- TODO (Assignment 1.4): slot 0 is valid when the buffer holds an
  -- instruction; slot 1 when the pair may issue.
  issued.valid(0) <= '0';
  issued.valid(1) <= '0';

  -- Decode takes what is offered unless it is stalled or held. (A flush
  -- also discards it, but it empties the buffer anyway, so the shift does
  -- not need to know: this keeps the late redirect signal off the shift
  -- logic, which is on the critical path.)
  -- TODO (Assignment 1.4): the number of instructions decode takes in this
  -- cycle: none when decode is stalled or held or the buffer is empty, two
  -- for a pair, otherwise one. Do not use flush here.
  n_issue <= 0;

  ---------------------------- Block arriving from fetch --------------------
  -- Slot 0 is invalid when the block was entered at its second word
  n_in     <= 2 when fetched.valid = "11" else
              1 when fetched.valid = "01" or fetched.valid = "10" else
              0;
  in_words <= instr when fetched.valid(0) = '1' else x"00000000" & instr(63 downto 32);
  in_pc    <= fetched.pc when fetched.valid(0) = '1' else fetched.pc + 4;

  n_after <= count - n_issue + n_in;

  -- A block fetched now arrives next cycle with up to two instructions,
  -- while decode may take none: it is only safe with at most two entries.
  -- TODO (Assignment 1.4): raise full when the buffer will hold more than
  -- two instructions after this cycle (n_after), except during a flush,
  -- which empties it.
  full <= '0';

  ---------------------------- Shift register --------------------------------
  process (clk)
    variable b : unsigned(32*Entries-1 downto 0);
    variable n : natural range 0 to Entries;
  begin
    if rising_edge(clk) then
      if reset = '1' or flush = '1' then
        count <= 0;
      else
        assert n_after <= Entries
          report "predecode: fetch block arrived with no room in the buffer" severity failure;

        -- TODO (Assignment 1.4): shift and append.
        --  * Shift out what decode took: shift buf right by 32 * n_issue
        --    bits into b, and let n be the number of entries that remain.
        --  * Append the n_in arriving instructions (in_words, the first in
        --    bits 31..0) at entries n and n + 1 of b.
        --  * Update buf and count (n + n_in), and head_pc: the address of
        --    the new entry 0, which is in_pc when no entry remained and
        --    head_pc + 4 * n_issue otherwise.
        b := buf;
        n := count;
        buf   <= b;
        count <= n;
      end if;
    end if;
  end process;

end architecture RTL;
