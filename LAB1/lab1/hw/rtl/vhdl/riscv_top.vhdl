library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.riscv_lib.all;

-- 5-stage RV32I core (IF, ID, EX, MEM, WB) with a dual-port scratchpad SRAM,
-- an Avalon-MM slave for loading programs and controlling the core, and an
-- Avalon-MM master for loads and stores outside the SRAM.
--
-- The core (SRAM followed by the status register) is located at BaseAddress
-- in the system; the Avalon slave sees word addresses relative to it.
-- Execution starts at BaseAddress. Loads and stores with address bit 31
-- clear go to the SRAM (which repeats through that half of the address
-- space), those with bit 31 set go out through the master with bit 31
-- cleared (the pipeline waits for them).
entity riscv_top is
  generic ( BaseAddress : natural := 0;        -- must be aligned to 2*MemBytes
            MemBytes    : natural := 8192 );   -- SRAM size, power of two
  port ( clk             : in  std_logic;
         reset           : in  std_logic;
         avs_address     : in  std_logic_vector(log2(MemBytes/4) downto 0);
         avs_read        : in  std_logic;
         avs_write       : in  std_logic;
         avs_writedata   : in  std_logic_vector(31 downto 0);
         avs_byteenable  : in  std_logic_vector(3 downto 0);
         avs_readdata    : out std_logic_vector(31 downto 0);
         avs_waitrequest : out std_logic;
         -- Avalon-MM master
         avm_address     : out std_logic_vector(31 downto 0);
         avm_read        : out std_logic;
         avm_write       : out std_logic;
         avm_writedata   : out std_logic_vector(31 downto 0);
         avm_byteenable  : out std_logic_vector(3 downto 0);
         avm_readdata    : in  std_logic_vector(31 downto 0);
         avm_waitrequest : in  std_logic);
end entity;

architecture RTL of riscv_top is

  signal rst        : std_logic;        -- external or soft reset
  signal run        : std_logic;
  signal soft_reset : std_logic;
  signal halt       : std_logic;

  -- Pipeline registers / packets
  signal fetched    : FetchPacket;
  signal decoded    : ExecPacket;
  signal exec_to_mem: MemPacket;
  signal mem_to_wb  : WritebackPacket;
  signal regwrite   : RegWrite;
  signal redirect   : Redirect;

  -- Hazard unit
  signal id_rs1     : RegNr;
  signal id_rs2     : RegNr;
  signal stall      : std_logic;        -- load-use
  signal fwd_rs1    : Forward_t;
  signal fwd_rs2    : Forward_t;
  signal hold       : std_logic;        -- external memory access in progress
  signal fe_stall   : std_logic;        -- fetch holds for either reason

  -- SRAM ports
  signal pc         : Word;
  signal instr      : Word;             -- scratchpad port A
  signal readdata   : Word;             -- scratchpad port B
  signal d_req      : std_logic;
  signal d_we       : std_logic;
  signal d_addr     : Word;
  signal d_wdata    : Word;
  signal d_be       : std_logic_vector(3 downto 0);

begin

  assert 2**log2(MemBytes) = MemBytes
    report "MemBytes must be a power of two" severity failure;
  assert BaseAddress mod (2*MemBytes) = 0
    report "BaseAddress must be aligned to 2*MemBytes" severity failure;

  rst      <= reset or soft_reset;
  fe_stall <= stall or hold;

  IF0: fetch     generic map (BaseAddress)
                 port map (clk, rst, run, fe_stall, redirect, pc, fetched);

  ID0: decode    port map (clk, rst, fetched, instr, redirect.taken, stall, hold,
                           regwrite, decoded, id_rs1, id_rs2);

  EX0: execute   port map (clk, rst, decoded, regwrite, fwd_rs1, fwd_rs2, hold,
                           exec_to_mem, redirect, halt);

  HAZ0: hazard   port map (id_rs1, id_rs2, decoded, exec_to_mem, regwrite,
                           stall, fwd_rs1, fwd_rs2);

  MEM0: memory   port map (clk, rst, exec_to_mem, mem_to_wb, hold,
                           d_req, d_we, d_addr, d_wdata, d_be,
                           avm_address, avm_read, avm_write, avm_writedata,
                           avm_byteenable, avm_readdata, avm_waitrequest);

  WB0: writeback port map (clk, hold, mem_to_wb, readdata, regwrite);

  RAM0: scratchpad generic map (MemBytes)
                   port map (clk, reset,
                             pc, instr,
                             d_req, d_we, d_addr, d_wdata, d_be,
                             readdata,
                             run, soft_reset, halt,
                             avs_address, avs_read, avs_write, avs_writedata,
                             avs_byteenable, avs_readdata, avs_waitrequest);

end architecture RTL;
