# Prints the worst setup path of the core clock, node by node.
# Run from hw/soc/quartus after a compile:  quartus_sta -t ../../test/critical_path.tcl
project_open riscv_system_top
create_timing_netlist -model slow
read_sdc
update_timing_netlist
report_timing -to_clock [get_clocks {MAX10_CLK1_50}] -npaths 1 -setup -detail full_path -stdout
delete_timing_netlist
project_close
