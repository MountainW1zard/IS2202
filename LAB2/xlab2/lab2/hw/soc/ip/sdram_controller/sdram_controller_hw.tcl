# Platform Designer component wrapping the generated SDRAM controller
# (altera_avalon_new_sdram_controller 19.1, DE10-Lite
# 64 MB SDRAM: 13 row bits, 10 column bits, 4 banks, 16-bit data, CAS 3,
# 30 MHz). Quartus 25.1 no longer ships that IP, so the generated RTL is
# kept here as a plain Verilog component.

package require -exact qsys 16.1

set_module_property NAME sdram_controller
set_module_property VERSION 1.0
set_module_property DISPLAY_NAME "SDRAM controller (DE10-Lite, generated)"
set_module_property DESCRIPTION "Generated altera_avalon_new_sdram_controller for the DE10-Lite SDRAM"
set_module_property AUTHOR "IS2202"
set_module_property GROUP "IS2202"
set_module_property INTERNAL false
set_module_property OPAQUE_ADDRESS_MAP true
set_module_property INSTANTIATE_IN_SYSTEM_MODULE true
set_module_property EDITABLE false
set_module_property REPORT_TO_TALKBACK false
set_module_property ALLOW_GREYBOX_GENERATION false
set_module_property REPORT_HIERARCHY false

add_fileset QUARTUS_SYNTH QUARTUS_SYNTH "" ""
set_fileset_property QUARTUS_SYNTH TOP_LEVEL sdram_controller
set_fileset_property QUARTUS_SYNTH ENABLE_RELATIVE_INCLUDE_PATHS true
set_fileset_property QUARTUS_SYNTH ENABLE_FILE_OVERWRITE_MODE false
add_fileset_file sdram_controller.v VERILOG PATH sdram_controller.v TOP_LEVEL_FILE

add_interface clk clock end
set_interface_property clk clockRate 0
add_interface_port clk clk clk Input 1

add_interface reset reset end
set_interface_property reset associatedClock clk
set_interface_property reset synchronousEdges DEASSERT
add_interface_port reset reset_n reset_n Input 1

add_interface s1 avalon end
set_interface_property s1 addressUnits WORDS
set_interface_property s1 associatedClock clk
set_interface_property s1 associatedReset reset
set_interface_property s1 bitsPerSymbol 8
set_interface_property s1 burstOnBurstBoundariesOnly false
set_interface_property s1 burstcountUnits WORDS
set_interface_property s1 explicitAddressSpan 0
set_interface_property s1 holdTime 0
set_interface_property s1 linewrapBursts false
set_interface_property s1 maximumPendingReadTransactions 7
set_interface_property s1 maximumPendingWriteTransactions 0
set_interface_property s1 readLatency 0
set_interface_property s1 readWaitTime 1
set_interface_property s1 setupTime 0
set_interface_property s1 timingUnits Cycles
set_interface_property s1 writeWaitTime 0
set_interface_property s1 ENABLED true

add_interface_port s1 az_addr        address       Input  25
add_interface_port s1 az_be_n        byteenable_n  Input  2
add_interface_port s1 az_cs          chipselect    Input  1
add_interface_port s1 az_data        writedata     Input  16
add_interface_port s1 az_rd_n        read_n        Input  1
add_interface_port s1 az_wr_n        write_n       Input  1
add_interface_port s1 za_data        readdata      Output 16
add_interface_port s1 za_valid       readdatavalid Output 1
add_interface_port s1 za_waitrequest waitrequest   Output 1
set_interface_assignment s1 embeddedsw.configuration.isFlash 0
set_interface_assignment s1 embeddedsw.configuration.isMemoryDevice 1
set_interface_assignment s1 embeddedsw.configuration.isNonVolatileStorage 0
set_interface_assignment s1 embeddedsw.configuration.isPrintableDevice 0

add_interface wire conduit end
set_interface_property wire associatedClock clk
add_interface_port wire zs_addr  addr  Output 13
add_interface_port wire zs_ba    ba    Output 2
add_interface_port wire zs_cas_n cas_n Output 1
add_interface_port wire zs_cke   cke   Output 1
add_interface_port wire zs_cs_n  cs_n  Output 1
add_interface_port wire zs_dq    dq    Bidir  16
add_interface_port wire zs_dqm   dqm   Output 2
add_interface_port wire zs_ras_n ras_n Output 1
add_interface_port wire zs_we_n  we_n  Output 1
