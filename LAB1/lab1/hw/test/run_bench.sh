#!/bin/bash
# Build and run the benchmarks in test/bench on the core, compare each checksum
# with a native run on the host, and report instructions, cycles and IPC.
# Usage: test/run_bench.sh [BASE] [MEMBYTES]     (run from lab1/hw/)
set -u
BASE=${1:-0}
MEMBYTES=${2:-8192}
RISCV=${RISCV:-/opt/riscv-gcc/2026.08.27/bin/riscv32-unknown-elf}
#RISCV=${RISCV:-/opt/riscv/bin/riscv32-unknown-elf}
TB=test
B=$TB/bench
BUILD=$TB/build; mkdir -p $BUILD
CFLAGS="-march=rv32i -mabi=ilp32 -O2 -static -nostdlib -nostartfiles -ffreestanding -Wl,--no-warn-rwx-segments"
[ -n "${SELB:-}" ] && CFLAGS="$CFLAGS -DUSE_SELB"     # selb custom instruction (Assignment 4.1)
# GCC 15+ turns the bit-serial CRC loop of crc32.c into a table lookup at -O2;
# keep it bit-serial (older compilers do not know the option and need nothing)
echo 'int x;' | $RISCV-gcc -fno-optimize-crc -x c -c - -o /dev/null 2>/dev/null && CFLAGS="$CFLAGS -fno-optimize-crc"

sed -e "s/@BASE@/$BASE/" -e "s/@MEMBYTES@/$MEMBYTES/" $B/link.ld.in > $BUILD/bench.ld

printf '%-8s %-8s %8s %8s %6s %7s %7s %7s\n' name result instr cycles IPC ld-use branch extwait
fail=0
for src in $B/*.c; do
  name=$(basename $src .c)
  [[ $name == runtime || $name == host_main ]] && continue
  $RISCV-gcc $CFLAGS -I$B -T$BUILD/bench.ld -o $BUILD/$name.elf $B/crt0.S $src $B/runtime.c \
    || { echo "$name: BUILD FAILED"; fail=1; continue; }
  $RISCV-objcopy -O binary $BUILD/$name.elf $BUILD/$name.bin
  od -An -tx4 -w4 -v $BUILD/$name.bin | tr -d ' ' > $BUILD/$name.hex
  gcc -O2 -I$B -o $BUILD/$name.host $B/host_main.c $src || { echo "$name: HOST BUILD FAILED"; fail=1; continue; }
  expected=$($BUILD/$name.host)
  out=$(vsim -c -quiet work.riscv_tb -gTestMode=bench -gHexFile=$BUILD/$name.hex \
          -gBaseAddress=$(printf %d $BASE) -gMemBytes=$MEMBYTES \
          -do "set NumericStdNoWarnings 1; run -all; quit -f" 2>&1)
  stats=$(echo "$out" | grep -o "STATS .*" | head -1)
  result=$(echo "$out" | grep -o "RESULT [0-9A-Fa-f]*" | head -1 | cut -d' ' -f2 | tr A-F a-f)
  if [[ -z "$stats" ]]; then echo "$name: NO RESULT"; fail=1; continue; fi
  set -- $stats     # STATS instr cycles ld-use branch extwait
  instr=$2; cycles=$3
  ipc=$(awk -v i=$instr -v c=$cycles 'BEGIN { printf "%.3f", i / c }')
  ok=OK; [[ "$result" == "$expected" ]] || { ok="WRONG (expected $expected)"; fail=1; }
  printf '%-8s %-8s %8d %8d %6s %7d %7d %7d  %s\n' $name $result $instr $cycles $ipc $4 $5 $6 "$ok"
done
exit $fail
