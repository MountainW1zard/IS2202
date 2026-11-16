library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;

entity riscv_system_top is
	port (
		MAX10_CLK1_50                       : in  std_logic                    := '0';
		RESET                   : in  std_logic                    := '0';

		BUTTON1   : in std_logic;
		DRAM_ADDR : out std_logic_vector(12 downto 0);
		DRAM_BA   : out std_logic_vector(1 downto 0);
		DRAM_CAS_N: out std_logic;
		DRAM_CLK  : out std_logic;
		DRAM_CKE  : out std_logic;
		DRAM_CS_N : out std_logic;
		DRAM_DQ   : inout std_logic_vector(15 downto 0);
		DRAM_LDQM : out std_logic;
		DRAM_RAS_N: out std_logic;
		DRAM_UDQM : out std_logic;
		DRAM_WE_N : out std_logic;

		-- 7-segment display
		HEX0      : out std_logic_vector(7 downto 0);
		HEX1      : out std_logic_vector(7 downto 0);
		HEX2      : out std_logic_vector(7 downto 0);
		HEX3      : out std_logic_vector(7 downto 0);
		HEX4      : out std_logic_vector(7 downto 0);
		HEX5      : out std_logic_vector(7 downto 0);

		SW : in std_logic_vector(9 downto 0);
		LEDR : out std_logic_vector(9 downto 0);
		VGA_B      : out std_logic_vector(3 downto 0);
		VGA_HS : out std_logic;
		VGA_G     : out std_logic_vector(3 downto 0);
		VGA_R       : out std_logic_vector(3 downto 0);
		VGA_VS   : out std_logic;

		GSENSOR_SCLK : out std_logic;
		GSENSOR_SDO : inout std_logic;
		GSENSOR_SDI : inout std_logic;
		GSENSOR_CS_N : out std_logic;

		GPIO : inout std_logic_vector(35 downto 0)
	);
end entity riscv_system_top;


architecture rtl of riscv_system_top is


component riscv_system is
		port (
			clk_clk             : in    std_logic                     := 'X';
			clk_sdram_clk       : out   std_logic;
			hex0_ext_export     : out   std_logic_vector(7 downto 0);
			hex1_ext_export     : out   std_logic_vector(7 downto 0);
			hex2_ext_export     : out   std_logic_vector(7 downto 0);
			hex3_ext_export     : out   std_logic_vector(7 downto 0);
			hex4_ext_export     : out   std_logic_vector(7 downto 0);
			hex5_ext_export     : out   std_logic_vector(7 downto 0);
			led_out_export      : out   std_logic_vector(9 downto 0);
			pll_areset_export   : in    std_logic                     := 'X';
			pll_lock_export     : out   std_logic;
			reset_reset_n       : in    std_logic                     := 'X';
			sdram_wire_addr     : out   std_logic_vector(12 downto 0);
			sdram_wire_ba       : out   std_logic_vector(1 downto 0);
			sdram_wire_cas_n    : out   std_logic;
			sdram_wire_cke      : out   std_logic;
			sdram_wire_cs_n     : out   std_logic;
			sdram_wire_dq       : inout std_logic_vector(15 downto 0) := (others => 'X');
			sdram_wire_dqm      : out   std_logic_vector(1 downto 0);
			sdram_wire_ras_n    : out   std_logic;
			sdram_wire_we_n     : out   std_logic;
			switches_out_export : in    std_logic_vector(9 downto 0)  := (others => 'X');
			vga_output_CLK      : out   std_logic;
			vga_output_HS       : out   std_logic;
			vga_output_VS       : out   std_logic;
			vga_output_BLANK    : out   std_logic;
			vga_output_SYNC     : out   std_logic;
			vga_output_R        : out   std_logic_vector(3 downto 0);
			vga_output_G        : out   std_logic_vector(3 downto 0);
			vga_output_B        : out   std_logic_vector(3 downto 0);
			button1_export      : in    std_logic_vector(7 downto 0)  := (others => 'X')
		);
	end component riscv_system;


	signal dqm : std_logic_vector(1 downto 0);
	signal pll_areset : std_logic;
	signal buttons : std_logic_vector(7 downto 0);

	begin
	DRAM_LDQM <= dqm(0);
	DRAM_UDQM <= dqm(1);
	pll_areset <= '0';

	buttons <= "0000000" & not(BUTTON1);

	u0 : component riscv_system
		port map (
			clk_clk             => MAX10_CLK1_50,
			clk_sdram_clk       => DRAM_CLK,
			led_out_export      => LEDR,
			pll_areset_export   => pll_areset,
			pll_lock_export     => open,
			reset_reset_n       => RESET,
			sdram_wire_addr     => DRAM_ADDR,
			sdram_wire_ba       => DRAM_BA,
			sdram_wire_cas_n    => DRAM_CAS_N,
			sdram_wire_cke      => DRAM_CKE,
			sdram_wire_cs_n     => DRAM_CS_N,
			sdram_wire_dq       => DRAM_DQ,
			sdram_wire_dqm      => dqm,
			sdram_wire_ras_n    => DRAM_RAS_N,
			sdram_wire_we_n     => DRAM_WE_N,
			switches_out_export => SW,
			hex0_ext_export     => HEX0,
			hex1_ext_export     => HEX1,
			hex2_ext_export     => HEX2,
			hex3_ext_export     => HEX3,
			hex4_ext_export     => HEX4,
			hex5_ext_export     => HEX5,
			vga_output_HS       => VGA_HS,
			vga_output_VS       => VGA_VS,
			vga_output_R        => VGA_R,
			vga_output_G        => VGA_G,
			vga_output_B        => VGA_B,
			vga_output_BLANK => open,
			vga_output_SYNC => open,
			vga_output_CLK => open,
			button1_export => buttons
		);

end architecture;
