library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.riscv_lib.all;

-- Memory stage: addresses with bit 31 clear go to the shared SRAM
-- (synchronous, data returned in the writeback cycle; only the low address
-- bits are used, so the SRAM repeats through that half of the address
-- space). Addresses with bit 31 set go out through the Avalon-MM master
-- with bit 31 cleared, so core address 0x80000000 + X is system address X,
-- even if the system routes it back to this core. The master may take
-- any number of cycles, so 'hold' freezes the pipeline until the access is
-- accepted; read data is captured into the MEM/WB register in that cycle.
entity memory is
  port ( clk             : in  std_logic;
         reset           : in  std_logic;
         mem             : in  MemPacket;
         wb              : out WritebackPacket;
         hold            : out std_logic;   -- waiting for an external access
         -- SRAM data port
         d_req           : out std_logic;
         d_we            : out std_logic;
         d_addr          : out Word;
         d_wdata         : out Word;
         d_be            : out std_logic_vector(3 downto 0);
         -- Avalon-MM master for everything outside the SRAM
         avm_address     : out std_logic_vector(31 downto 0);
         avm_read        : out std_logic;
         avm_write       : out std_logic;
         avm_writedata   : out std_logic_vector(31 downto 0);
         avm_byteenable  : out std_logic_vector(3 downto 0);
         avm_readdata    : in  std_logic_vector(31 downto 0);
         avm_waitrequest : in  std_logic);
end entity;

architecture RTL of memory is
  alias width  : unsigned(1 downto 0) is mem.funct3(1 downto 0);
  alias offset : unsigned(1 downto 0) is mem.result(1 downto 0);

  signal internal : std_logic;        -- address is in the SRAM
  signal req      : std_logic;        -- any memory access
  signal ext_req  : std_logic;        -- access through the master
  signal wait_ext : std_logic;
  signal wdata    : Word;
  signal be       : std_logic_vector(3 downto 0);
begin

  internal <= not mem.result(31);
  req      <= mem.mem_rd or mem.mem_wr;
  ext_req  <= req and not internal;
  wait_ext <= ext_req and avm_waitrequest;
  hold     <= wait_ext;

  -- Place the store data in the right byte lanes
  wdata <= shift_left(mem.data, 8 * to_integer(offset));

  -- TODO (Assignment 1.2): byte enables for bytes (any offset), halfwords
  -- (offset 0 and 2) and words. Only an aligned halfword is handled so far.
  be <= "0011" when (width = memHALF and offset = "00") else
        "0000";

  ---------------------------- SRAM port ------------------------------------
  d_req   <= req and internal;
  d_we    <= mem.mem_wr;
  d_addr  <= mem.result;
  d_wdata <= wdata;
  d_be    <= be;

  ---------------------------- Avalon master --------------------------------
  -- TODO (Assignment 1.2): drive the master for accesses outside the SRAM
  -- (ext_req): the word-aligned address with bit 31 cleared, read and write
  -- strobes, the lane-aligned store data and the byte enables.
  avm_address    <= (others => '0');
  avm_read       <= '0';
  avm_write      <= '0';
  avm_writedata  <= (others => '0');
  avm_byteenable <= (others => '0');

  ---------------------------- MEM/WB register ------------------------------
  process (clk)
  begin
    if rising_edge(clk) then
      if reset = '1' then
        wb <= NOP_Wb;
      elsif wait_ext = '0' then
        wb.result <= mem.result;
        wb.data   <= unsigned(avm_readdata);
        wb.ext    <= ext_req;
        wb.funct3 <= mem.funct3;
        wb.mem_rd <= mem.mem_rd;
        wb.rd     <= mem.rd;
      end if;
    end if;
  end process;

end architecture RTL;
