#!/bin/bash
# Build and run every rv32ui test from riscv-tests on the core.
# Usage: test/run_riscv_tests.sh [BASE] [MEMBYTES]     (run from lab1/hw/)
set -u
BASE=${1:-0}
MEMBYTES=${2:-8192}
#RISCV=${RISCV:-/opt/riscv/bin/riscv32-unknown-elf}
RISCV=${RISCV:-RISCV:-/opt/riscv-gcc/2026.08.27/bin/riscv32-unknown-elf}
TB=test
BUILD=$TB/build; mkdir -p $BUILD
SKIP="ma_data"                 # misaligned accesses need a trap handler

printf '0x%x\n' $BASE > /dev/null || exit 1
sed -e "s/@BASE@/$BASE/" -e "s/@MEMBYTES@/$MEMBYTES/" $TB/env/link.ld.in > $BUILD/link.ld

pass=0; fail=0; failed=""
for src in $TB/riscv-tests/rv32ui/*.S; do
  name=$(basename $src .S)
  [[ " $SKIP " == *" $name "* ]] && continue
  $RISCV-gcc -march=rv32i_zifencei -mabi=ilp32 -static -nostdlib -nostartfiles -Wl,--no-warn-rwx-segments \
      -I$TB/env -I$TB/riscv-tests/macros -T$BUILD/link.ld \
      -o $BUILD/$name.elf $src || { echo "$name: BUILD FAILED"; fail=$((fail+1)); failed="$failed $name"; continue; }
  $RISCV-objcopy -O binary $BUILD/$name.elf $BUILD/$name.bin
  od -An -tx4 -w4 -v $BUILD/$name.bin | tr -d ' ' > $BUILD/$name.hex
  result=$(vsim -c -quiet work.riscv_tb -gTestMode=tohost -gHexFile=$BUILD/$name.hex \
             -gBaseAddress=$(printf %d $BASE) -gMemBytes=$MEMBYTES \
             -do "set NumericStdNoWarnings 1; run -all; quit -f" 2>&1 | grep -oE "(PASS|FAIL)[^#]*" | head -1)
  printf '%-10s %s\n' "$name" "${result:-NO RESULT}"
  if [[ "$result" == PASS* ]]; then pass=$((pass+1)); else fail=$((fail+1)); failed="$failed $name"; fi
done
echo "riscv-tests rv32ui: $pass passed, $fail failed${failed:+ ($failed )}"
[ $fail -eq 0 ]
