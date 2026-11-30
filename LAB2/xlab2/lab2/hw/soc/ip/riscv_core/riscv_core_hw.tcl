# Platform Designer component for the IS2202 dual-issue RV32I core (Lab 2).
#
# Interfaces:
#   control : Avalon-MM slave, word addressed. Words 0 .. MemBytes/4-1 are
#             the scratchpad SRAM, word MemBytes/4 is the status register
#             (write bit 0 = run, bit 1 = reset; read bit 0 = run).
#             Read latency 1, waitrequest while the core uses the SRAM.
#   data    : Avalon-MM master for loads and stores with core address
#             bit 31 set; the core emits the address with bit 31 cleared,
#             so core address 0x80000000 + X is system address X.
#
# The RTL is taken from ../../../rtl/vhdl (relative to this file), or from
# ../../../rtl/systemverilog when the environment variable IS2202_HDL is "sv"
# (make soc-generate HDL=sv / make fpga HDL=sv). IS2202_RTL_DIR, when set,
# overrides the directory (the Makefile sets it from RTL=<dir>).

package require -exact qsys 16.1

set_module_property NAME riscv_core
set_module_property VERSION 1.0
set_module_property DISPLAY_NAME "IS2202 RISC-V core"
set_module_property DESCRIPTION "Dual-issue in-order RV32I core with 8 KB scratchpad (IS2202 lab 2)"
set_module_property AUTHOR "IS2202"
set_module_property GROUP "IS2202"
set_module_property INTERNAL false
set_module_property OPAQUE_ADDRESS_MAP true
set_module_property INSTANTIATE_IN_SYSTEM_MODULE true
set_module_property EDITABLE true
set_module_property REPORT_TO_TALKBACK false
set_module_property ALLOW_GREYBOX_GENERATION false
set_module_property REPORT_HIERARCHY false
set_module_property ELABORATION_CALLBACK elaborate

#
# file sets (synthesis and simulation use the same sources)
#
# 'units' lists the RTL files of the core in compile order: the package
# riscv_lib first and the top level riscv_top last. A new unit must be added
# here, or Platform Designer will not include it in the system.
#
set hdl vhdl
if {[info exists ::env(IS2202_HDL)]} { set hdl $::env(IS2202_HDL) }
set units {riscv_lib regfile fetch predecode decode decode_simple
           execute memory writeback hazard scratchpad riscv_top}
if {$hdl eq "sv"} {
    set simfs SIM_VERILOG
    set dir ../../../rtl/systemverilog
} else {
    set simfs SIM_VHDL
    set dir ../../../rtl/vhdl
}
if {[info exists ::env(IS2202_RTL_DIR)]} { set dir $::env(IS2202_RTL_DIR) }
foreach fs [list QUARTUS_SYNTH $simfs] {
    add_fileset $fs $fs "" ""
    set_fileset_property $fs TOP_LEVEL riscv_top
    set_fileset_property $fs ENABLE_RELATIVE_INCLUDE_PATHS true
    set_fileset_property $fs ENABLE_FILE_OVERWRITE_MODE false
    foreach u $units {
        set top ""
        if {$u eq "riscv_top"} { set top TOP_LEVEL_FILE }
        if {$hdl eq "sv"} {
            add_fileset_file $u.sv SYSTEM_VERILOG PATH $dir/$u.sv {*}$top
        } else {
            add_fileset_file $u.vhdl VHDL PATH $dir/$u.vhdl {*}$top
        }
    }
}

#
# parameters (map to the generics of riscv_top)
#
add_parameter BaseAddress NATURAL 0
set_parameter_property BaseAddress DISPLAY_NAME "Reset PC (core address)"
set_parameter_property BaseAddress DESCRIPTION "Address the core starts executing from after reset. Bit 31 must be clear (scratchpad)."
set_parameter_property BaseAddress HDL_PARAMETER true
set_parameter_property BaseAddress AFFECTS_ELABORATION false

add_parameter HartId NATURAL 0
set_parameter_property HartId DISPLAY_NAME "Hart ID"
set_parameter_property HartId DESCRIPTION "The number of this core, read by software with csrr rd, mhartid."
set_parameter_property HartId HDL_PARAMETER true
set_parameter_property HartId AFFECTS_ELABORATION false

add_parameter MemBytes NATURAL 8192
set_parameter_property MemBytes DISPLAY_NAME "Scratchpad size (bytes)"
set_parameter_property MemBytes DESCRIPTION "Size of the local SRAM, a power of two. The control slave spans twice this (SRAM + status register)."
set_parameter_property MemBytes ALLOWED_RANGES {1024 2048 4096 8192 16384 32768 65536}
set_parameter_property MemBytes HDL_PARAMETER true
set_parameter_property MemBytes AFFECTS_ELABORATION true

#
# clock and reset
#
add_interface clock clock end
set_interface_property clock clockRate 0
add_interface_port clock clk clk Input 1

add_interface reset reset end
set_interface_property reset associatedClock clock
set_interface_property reset synchronousEdges DEASSERT
add_interface_port reset reset reset Input 1

#
# control: Avalon-MM slave (scratchpad + status register)
#
add_interface control avalon end
set_interface_property control addressUnits WORDS
set_interface_property control associatedClock clock
set_interface_property control associatedReset reset
set_interface_property control bitsPerSymbol 8
set_interface_property control burstOnBurstBoundariesOnly false
set_interface_property control burstcountUnits WORDS
set_interface_property control explicitAddressSpan 0
set_interface_property control holdTime 0
set_interface_property control linewrapBursts false
set_interface_property control maximumPendingReadTransactions 0
set_interface_property control maximumPendingWriteTransactions 0
set_interface_property control readLatency 1
set_interface_property control readWaitTime 0
set_interface_property control setupTime 0
set_interface_property control timingUnits Cycles
set_interface_property control writeWaitTime 0
set_interface_property control ENABLED true

add_interface_port control avs_address     address     Input  12
add_interface_port control avs_read        read        Input  1
add_interface_port control avs_write       write       Input  1
add_interface_port control avs_writedata   writedata   Input  32
add_interface_port control avs_byteenable  byteenable  Input  4
add_interface_port control avs_readdata    readdata    Output 32
add_interface_port control avs_waitrequest waitrequest Output 1
set_interface_assignment control embeddedsw.configuration.isFlash 0
set_interface_assignment control embeddedsw.configuration.isMemoryDevice 1
set_interface_assignment control embeddedsw.configuration.isNonVolatileStorage 0
set_interface_assignment control embeddedsw.configuration.isPrintableDevice 0

#
# data: Avalon-MM master (everything outside the scratchpad)
#
add_interface data avalon start
set_interface_property data addressUnits SYMBOLS
set_interface_property data associatedClock clock
set_interface_property data associatedReset reset
set_interface_property data bitsPerSymbol 8
set_interface_property data burstOnBurstBoundariesOnly false
set_interface_property data burstcountUnits WORDS
set_interface_property data doStreamReads false
set_interface_property data doStreamWrites false
set_interface_property data holdTime 0
set_interface_property data linewrapBursts false
set_interface_property data maximumPendingReadTransactions 0
set_interface_property data maximumPendingWriteTransactions 0
set_interface_property data readLatency 0
set_interface_property data readWaitTime 1
set_interface_property data setupTime 0
set_interface_property data timingUnits Cycles
set_interface_property data writeWaitTime 0
set_interface_property data ENABLED true

add_interface_port data avm_address     address     Output 32
add_interface_port data avm_read        read        Output 1
add_interface_port data avm_write       write       Output 1
add_interface_port data avm_writedata   writedata   Output 32
add_interface_port data avm_byteenable  byteenable  Output 4
add_interface_port data avm_readdata    readdata    Input  32
add_interface_port data avm_waitrequest waitrequest Input  1

#
# elaboration: the slave address width follows the scratchpad size
#
proc elaborate {} {
    set bytes [get_parameter_value MemBytes]
    set words [expr {$bytes / 4}]
    set bits 0
    while {(1 << $bits) < $words} { incr bits }
    set_port_property avs_address WIDTH_EXPR [expr {$bits + 1}]
}
