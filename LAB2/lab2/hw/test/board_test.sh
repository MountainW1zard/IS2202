#!/bin/bash
# Run the instruction test program (test/test.S) on the FPGA board and check
# its (actual, expected) result pairs, the same check the simulation does.
# Usage: test/board_test.sh      (run from hw/, tools built in ../sw/is2202-tools)
set -u
TOOLS=../sw/is2202-tools
BASE=0x0C000000                     # the core's scratchpad as seen from the host
RESULTS=0x1400; POINTER=0x1FFC
[ -f test/test.bin ] || make test/test.hex > /dev/null
# The program expects zeroed memory around its data (the simulator starts
# from zero): clear the scratchpad data area and the first SDRAM words.
mkdir -p test/build
head -c 2032 /dev/zero > test/build/zero2k.bin; head -c 256 /dev/zero > test/build/zero256.bin
LD_LIBRARY_PATH=$TOOLS $TOOLS/is2202-upload test/build/zero2k.bin $(printf %08X $((BASE + 0x1800))) > /dev/null 2>&1
LD_LIBRARY_PATH=$TOOLS $TOOLS/is2202-upload test/build/zero256.bin 00000000 > /dev/null 2>&1
LD_LIBRARY_PATH=$TOOLS $TOOLS/is2202-run test/test.bin --wait --verify --timeout 30 > test/build/board.log 2>&1 \
  || { echo "could not run the test program:"; tail -3 test/build/board.log; exit 1; }
LD_LIBRARY_PATH=$TOOLS $TOOLS/is2202-download test/build/ptr.bin $(printf %08X $((BASE + POINTER))) 4 > /dev/null 2>&1
ptr=$((16#$(od -An -tx4 test/build/ptr.bin | tr -d ' ')))
n=$(( (ptr - RESULTS) / 8 ))
LD_LIBRARY_PATH=$TOOLS $TOOLS/is2202-download test/build/pairs.bin $(printf %08X $((BASE + RESULTS))) $((n * 8)) > /dev/null 2>&1
od -An -tx4 -v -w8 test/build/pairs.bin | awk -v n=$n '
  { if ($1 != $2) { printf "test %d FAILED: got %s expected %s\n", NR-1, $1, $2; fail++ } }
  END { if (fail) printf "FAIL: %d of %d tests failed on the board\n", fail, n; else printf "PASS: all %d tests passed on the board\n", n; exit fail }'
