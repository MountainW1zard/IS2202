# 5-stage RV32I core: compile and simulate with QuestaSim
RISCV  ?= /opt/riscv/bin/riscv32-unknown-elf
VSIM    = vsim -c -quiet
# Base address of the core (SRAM + status register) and SRAM size
BASE     ?= 0
MEMBYTES ?= 8192
# HARTID=n: the hart ID of the simulated core (mhartid; test.S checks it)
HARTID   ?= 0
# SELB=1: also test the selb custom instruction (Assignment 4.1)
SELB     ?=
# PAIRMEM=1: the predecode unit test expects the relaxed pairing rule (Assignment 1.13)
PAIRMEM  ?=
# BENCHFLAGS: extra compiler flags for make bench, e.g. BENCHFLAGS=-funroll-all-loops
BENCHFLAGS ?=
# HDL=vhdl (default) or HDL=sv: which version of the RTL and testbenches to use
HDL      ?= vhdl

ifeq ($(HDL),sv)
# Where the RTL is taken from (override with RTL=<dir>)
RTL     ?= rtl/systemverilog
EXT      = sv
COMPILE  = vlog -sv -quiet -timescale 1ns/1ps -svinputport=net
UNITDIR  = test/unit/sv
else
# Where the RTL is taken from (override with RTL=<dir>)
RTL     ?= rtl/vhdl
EXT      = vhdl
COMPILE  = vcom -2008 -quiet
UNITDIR  = test/unit
endif

SRC = $(addprefix $(RTL)/, $(addsuffix .$(EXT), riscv_lib regfile fetch predecode decode decode_simple execute memory \
      writeback hazard scratchpad riscv_top))
TB  = test/riscv_tb.$(EXT)

all: sim

# The work library holds one language at a time: recreate it when HDL changes
work:
	@if [ "$$(cat work/.hdl 2>/dev/null)" != "$(HDL)" ]; then rm -rf work; vlib work; echo $(HDL) > work/.hdl; fi

compile: work $(SRC) $(TB)
	$(COMPILE) $(SRC) $(TB)

test/test.hex: test/test.S FORCE          # always rebuilt: depends on BASE
	$(RISCV)-gcc -march=rv32i_zicsr -mabi=ilp32 -nostdlib -nostartfiles -Ttext=$(BASE) $(if $(SELB),-DWITH_SELB) -DHARTID=$(HARTID) -o test/test.elf test/test.S
	$(RISCV)-objcopy -O binary test/test.elf test/test.bin
	od -An -tx4 -w4 -v test/test.bin | tr -d ' ' > test/test.hex

sim: compile test/test.hex
	$(VSIM) work.riscv_tb -gBaseAddress=$$(printf %d $(BASE)) -gMemBytes=$(MEMBYTES) -gHartId=$(HARTID) -do "set NumericStdNoWarnings 1; run -all; quit -f"

# Interactive run with waveforms
gui: compile test/test.hex
	vsim work.riscv_tb -gBaseAddress=$$(printf %d $(BASE)) -gMemBytes=$(MEMBYTES) -gHartId=$(HARTID) -do "set NumericStdNoWarnings 1; add wave -r /riscv_tb/DUT/*; run -all"

# Per-unit tests (test/unit): make unit, or make unit-<unit>. Each test
# compiles only riscv_lib, its own unit and the testbench, so a unit can be
# tested while other units are still in their Lab 1 form. The tests
# 'counters' and 'hartid' test the decode unit.
UNITS = regfile fetch predecode decode decode_simple counters hartid execute memory writeback hazard scratchpad
unit_rtl = $(if $(filter counters hartid,$(1)),decode,$(1))
unit: work
	@fail=0; for u in $(UNITS); do $(MAKE) -s --no-print-directory unit-$$u || fail=1; done; exit $$fail

unit-%: work
	$(COMPILE) $(RTL)/riscv_lib.$(EXT) $(RTL)/$(call unit_rtl,$*).$(EXT) $(UNITDIR)/unit_lib.$(EXT) $(UNITDIR)/$*_tb.$(EXT)
	SELB=$(SELB) PAIRMEM=$(PAIRMEM) test/run_unit.sh $*

# Official riscv-tests (rv32ui) with our own environment in test/env
riscv-tests: compile
	test/run_riscv_tests.sh $(BASE) $(MEMBYTES)

# Small C benchmarks: checksums checked against a native run, IPC reported
bench: compile
	SELB=$(SELB) BENCHFLAGS="$(BENCHFLAGS)" test/run_bench.sh $(BASE) $(MEMBYTES)

# FPGA flow: Platform Designer system in soc/, Quartus project in soc/quartus
# (needs Quartus on the PATH: export PATH=/opt/altera_lite/25.1std/quartus/bin:$PATH)
# The core component (soc/ip/riscv_core) takes the VHDL or the SystemVerilog
# RTL depending on IS2202_HDL, so HDL=sv selects it for the FPGA flow too.
QSYS_ARGS = --synthesis=VHDL --search-path="ip/**/*,\$$" --family="MAX 10" --part=10M50DAF484C7G
soc-generate:
	cd soc && IS2202_HDL=$(HDL) IS2202_RTL_DIR=$(abspath $(RTL)) qsys-generate riscv_system.qsys $(QSYS_ARGS) --output-directory=riscv_system

fpga: soc-generate
	cd soc/quartus && quartus_sh --flow compile riscv_system_top

program:
	cd soc/quartus && quartus_pgm -m jtag -o "p;output_files/riscv_system_top.sof"

board-test: test/test.hex
	test/board_test.sh

reports:
	@grep -E "Total logic elements|Total registers|Total memory bits|Total pins" soc/quartus/output_files/riscv_system_top.fit.summary
	@grep -E "M9Ks " soc/quartus/output_files/riscv_system_top.fit.rpt | head -1
	@echo "--- resources of the core and its stages (logic cells ; registers ; memory bits ; M9Ks):"
	@grep -E "^; +\|(riscv_top:riscv_[0-9]|regfile:RF0|fetch:IF0|predecode:PD0|decode:ID0|decode_simple:ID1|execute:EX1|execute:EX0|memory:MEM0|writeback:WB0|hazard:HAZ0|scratchpad:RAM0)\|" soc/quartus/output_files/riscv_system_top.fit.rpt | awk -F';' '{gsub(/ +/," "); print $$2 ";" $$3 ";" $$4 ";" $$6 ";" $$7}'
	@echo "--- Fmax per clock:"
	@grep -A9 "Slow 1200mV 85C Model Fmax Summary" soc/quartus/output_files/riscv_system_top.sta.rpt | grep MHz
	@echo "--- worst setup slack per clock (positive = timing met):"
	@grep -A8 "Slow 1200mV 85C Model Setup Summary" soc/quartus/output_files/riscv_system_top.sta.rpt | grep -E "^; [A-Za-z]" | grep -v Clock
	@echo "--- critical path: cd soc/quartus && quartus_sta -t ../../test/critical_path.tcl"

disasm: test/test.hex
	$(RISCV)-objdump -d test/test.elf

clean:
	rm -rf work transcript vsim.wlf vish_stacktrace.vstf test/test.elf test/test.bin test/test.hex test/build

FORCE:

.PHONY: all work compile sim gui unit riscv-tests bench soc-generate fpga program reports board-test disasm clean FORCE
