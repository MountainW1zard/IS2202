#!/bin/bash
# Run the per-stage unit tests in test/unit. Usage: test/run_unit.sh [stage ...]
# With SELB=1 in the environment the decode and execute tests also check the
# selb instruction of Assignment 4.1, and with PAIRMEM=1 the predecode test
# expects the relaxed pairing rule of Assignment 1.13.
set -u
UNITS=${@:-regfile fetch predecode decode decode_simple counters hartid execute memory writeback hazard scratchpad}
fail=0
run_one () {      # run_one <unit> [generics]
  local out
  out=$(vsim -c -quiet $2 work.$1_tb -do "set NumericStdNoWarnings 1; run -all; quit -f" 2>&1)
  echo "$out" | grep -E "FAILED|: (PASS|FAIL)" | sed 's/^# \*\* [A-Za-z]*: //'
  echo "$out" | grep -q ": PASS" || { fail=1; echo "$out" | grep -E "Error|Fatal" | grep -v "FAILED" | head -3; }
}
for u in $UNITS; do
  gen=""
  if [ -n "${SELB:-}" ]; then
    case $u in decode|execute) gen="-gSelb=1";; esac
  fi
  if [ -n "${PAIRMEM:-}" ] && [ $u = predecode ]; then
    gen="$gen -gPairMem=1"          # relaxed pairing rule (Assignment 1.13)
  fi
  run_one $u "$gen"
done
exit $fail
