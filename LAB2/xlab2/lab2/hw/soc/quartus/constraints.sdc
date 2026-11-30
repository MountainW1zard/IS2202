# Timing constraints for the DE10-Lite (based on the Terasic template)

# Board clocks
create_clock -period "10.0 MHz" [get_ports ADC_CLK_10]
create_clock -period "50.0 MHz" [get_ports MAX10_CLK1_50]
create_clock -period "50.0 MHz" [get_ports MAX10_CLK2_50]

# SDRAM pin clock: PLL output c1, driven out on DRAM_CLK
create_generated_clock -source [get_pins { u0|altpll_0|sd1|pll7|clk[1] }] \
                       -name clk_dram_ext [get_ports {DRAM_CLK}]

# PLL output clocks
derive_pll_clocks
derive_clock_uncertainty

# SDRAM input delay, assuming +-100 ps skew:
#   board delay (data) + propagation delay - board delay (clock)
#   max 5.4 (max) + 0.4 (trace delay) + 0.1 = 5.9
#   min 2.7 (min) + 0.4 (trace delay) - 0.1 = 3.0
set_input_delay -max -clock clk_dram_ext 5.9 [get_ports DRAM_DQ*]
set_input_delay -min -clock clk_dram_ext 3.0 [get_ports DRAM_DQ*]

# Read data is captured one cycle later (shifted capture window)
set_multicycle_path -from [get_clocks {clk_dram_ext}] \
                    -to [get_clocks { u0|altpll_0|sd1|pll7|clk[0] }] \
                    -setup 2
set_multicycle_path -from [get_clocks {clk_dram_ext}] \
                    -to [get_ports MAX10_CLK1_50] \
                    -setup 2

# SDRAM output delay, assuming +-100 ps skew:
#   max: board delay (data) - board delay (clock) + tsu (external device) = 1.5 + 0.1 = 1.6
#   min: board delay (data) - board delay (clock) - th (external device) = -0.8 - 0.1 = -0.9
set_output_delay -max -clock clk_dram_ext 1.6  [get_ports {DRAM_DQ* DRAM_*DQM}]
set_output_delay -min -clock clk_dram_ext -0.9 [get_ports {DRAM_DQ* DRAM_*DQM}]
set_output_delay -max -clock clk_dram_ext 1.6  [get_ports {DRAM_ADDR* DRAM_BA* DRAM_RAS_N DRAM_CAS_N DRAM_WE_N DRAM_CKE DRAM_CS_N}]
set_output_delay -min -clock clk_dram_ext -0.9 [get_ports {DRAM_ADDR* DRAM_BA* DRAM_RAS_N DRAM_CAS_N DRAM_WE_N DRAM_CKE DRAM_CS_N}]
