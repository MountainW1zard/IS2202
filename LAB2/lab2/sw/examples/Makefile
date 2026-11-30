# Example programs for the IS2202 core on the DE10-Lite SoC.
#   make            builds every example (*.bin)
#   make run P=hello   loads and runs one with is2202-run (--wait for programs that halt)
#   make disasm P=crc  disassembles one (the .elf files are kept for this)
RISCV  ?= /opt/riscv/bin/riscv32-unknown-elf
BASE   ?= 0
MEMBYTES ?= 8192
# GCC 15+ may turn the bit-serial CRC loop into a table lookup at -O2; keep it
# bit-serial (older compilers do not know the option and need nothing)
NOCRC  := $(shell echo 'int x;' | $(RISCV)-gcc -fno-optimize-crc -x c -c - -o /dev/null 2>/dev/null && echo -fno-optimize-crc)
CFLAGS  = -march=rv32i_zicsr -mabi=ilp32 -O2 -static -nostdlib -nostartfiles -ffreestanding -Wl,--no-warn-rwx-segments $(NOCRC) $(CFLAGS_EXTRA)
TOOLS   = ../is2202-tools

PROGS = hello blink stream_scratch stream_sdram crc matmul hartid multicore sync \
        gemm gemv axpy dot jacobi2d histogram
all: $(addsuffix .bin,$(PROGS))

link.ld: link.ld.in
	sed -e "s/@BASE@/$(BASE)/" -e "s/@MEMBYTES@/$(MEMBYTES)/" $< > $@

%.elf: %.c crt0.S runtime.c is2202.h stream_common.h roofline_common.h parallel.h link.ld
	$(RISCV)-gcc $(CFLAGS) -Tlink.ld -o $@ crt0.S $< runtime.c

%.bin: %.elf
	$(RISCV)-objcopy -O binary $< $@

run: $(P).bin
	LD_LIBRARY_PATH=$(TOOLS) $(TOOLS)/is2202-run $(P).bin --verify $(ARGS)

disasm: $(P).elf
	$(RISCV)-objdump -d $(P).elf

.SECONDARY:                      # keep the .elf files

clean:
	rm -f *.elf *.bin link.ld
.PHONY: all run disasm clean
