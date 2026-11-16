library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.riscv_lib.all;

-- Dual-port SRAM of MemBytes bytes plus the core status register.
--
-- Port A is read-only and belongs to the fetch stage: an instruction every
-- cycle, never stalled. Port B is shared by the memory stage and the
-- Avalon-MM slave (host): the memory stage can never be stalled, so it has
-- priority and the host is held off with waitrequest.
--
-- Avalon word address map (relative to the base address of the core):
--   0 .. MemWords-1 : SRAM (read latency 1)
--   MemWords        : status register
--                       write: bit 0 = run, bit 1 = reset the core
--                       read:  bit 0 = run
entity scratchpad is
  generic ( MemBytes : natural := 8192 );
  port ( clk             : in  std_logic;
         reset           : in  std_logic;
         -- Port A: instruction fetch (read only)
         i_addr          : in  Word;
         instr           : out Word;        -- one cycle after i_addr
         -- Port B: data port from the memory stage (priority over the host)
         d_req           : in  std_logic;
         d_we            : in  std_logic;
         d_addr          : in  Word;
         d_wdata         : in  Word;
         d_be            : in  std_logic_vector(3 downto 0);
         -- Port B read data, one cycle after the request (memory stage / host)
         readdata        : out Word;
         -- Core control (status register)
         run             : out std_logic;
         soft_reset      : out std_logic;
         halt            : in  std_logic;
         -- Avalon-MM slave (read latency 1)
         avs_address     : in  std_logic_vector(log2(MemBytes/4) downto 0);
         avs_read        : in  std_logic;
         avs_write       : in  std_logic;
         avs_writedata   : in  std_logic_vector(31 downto 0);
         avs_byteenable  : in  std_logic_vector(3 downto 0);
         avs_readdata    : out std_logic_vector(31 downto 0);
         avs_waitrequest : out std_logic);
end entity;

architecture RTL of scratchpad is

  constant MemWords    : natural := MemBytes/4;
  constant WordBits    : natural := log2(MemWords);  -- word address bits
  constant AvsAddrBits : natural := WordBits+1;      -- + status register select

  -- One RAM per byte lane, so that synthesis infers block RAM (a
  -- byte-enabled write loop on one array does not)
  type Lane_t is array (0 to MemWords-1) of std_logic_vector(7 downto 0);
  signal q_i : std_logic_vector(31 downto 0); -- port A read data, one cycle later
  signal q   : std_logic_vector(31 downto 0); -- port B read data, one cycle later

  -- Selected port
  signal addr  : unsigned(WordBits-1 downto 0);      -- word address
  signal we    : std_logic;
  signal be    : std_logic_vector(3 downto 0);
  signal wdata : Word;

  -- Avalon decode
  signal avs_ram    : std_logic;     -- SRAM access requested
  signal avs_status : std_logic;     -- status register selected

  -- Status register
  signal run_reg     : std_logic := '0';
  signal status_q    : std_logic_vector(31 downto 0);
  signal status_sel  : std_logic;    -- last Avalon read was the status register

begin

  avs_status <= avs_address(AvsAddrBits-1);
  avs_ram    <= (avs_read or avs_write) and not avs_status;

  ---------------------------- Port B arbitration ---------------------------
  avs_waitrequest <= avs_ram and d_req;

  -- Only the low address bits index the SRAM (it repeats through the
  -- address space), both for the core and for the host.
  addr  <= d_addr(WordBits+1 downto 2)                when d_req = '1'   else
           unsigned(avs_address(WordBits-1 downto 0));
  we    <= d_we                    when d_req = '1' else avs_write and avs_ram;
  be    <= d_be                    when d_req = '1' else avs_byteenable;
  wdata <= d_wdata                 when d_req = '1' else unsigned(avs_writedata);

  ---------------------------- RAM ------------------------------------------
  -- One true dual-port RAM per byte lane: port B reads and writes, port A
  -- only reads. A fetch of a word being written in the same cycle returns
  -- old data; the FENCE.I flush makes sure code never relies on that.
  LANES: for i in 0 to 3 generate
    signal lane : Lane_t := (others => (others => '0'));
  begin
    PORT_B: process (clk)
    begin
      if rising_edge(clk) then
        if we = '1' and be(i) = '1' then
          lane(to_integer(addr)) <= std_logic_vector(wdata(8*i+7 downto 8*i));
        end if;
        q(8*i+7 downto 8*i) <= lane(to_integer(addr));
      end if;
    end process;

    PORT_A: process (clk)
    begin
      if rising_edge(clk) then
        q_i(8*i+7 downto 8*i) <= lane(to_integer(i_addr(WordBits+1 downto 2)));
      end if;
    end process;
  end generate;

  instr    <= unsigned(q_i);
  readdata <= unsigned(q);

  ---------------------------- Status register ------------------------------
  process (clk)
  begin
    if rising_edge(clk) then
      soft_reset <= '0';
      if reset = '1' then
        run_reg <= '0';
      else
        if avs_write = '1' and avs_status = '1' then
          run_reg    <= avs_writedata(0);
          soft_reset <= avs_writedata(1);
        end if;
        if halt = '1' then
          run_reg <= '0';
        end if;
      end if;

      -- Registered status read (same latency as the SRAM)
      status_q    <= (0 => run_reg, others => '0');
      status_sel  <= avs_read and avs_status;
    end if;
  end process;

  run <= run_reg;

  avs_readdata <= status_q when status_sel = '1' else q;

end architecture RTL;
