#!/bin/bash
# Run the per-stage unit tests in test/unit. Usage: test/run_unit.sh [stage ...]
# With SELB=1 in the environment the decode and execute tests also check the
# selb instruction of Assignment 4.1.
set -u
UNITS=${@:-fetch decode execute memory writeback hazard scratchpad}
fail=0
for u in $UNITS; do
  gen=""
  if [ -n "${SELB:-}" ]; then
    case $u in decode|execute) gen="-gSelb=1";; esac
  fi
  out=$(vsim -c -quiet $gen work.${u}_tb -do "set NumericStdNoWarnings 1; run -all; quit -f" 2>&1)
  echo "$out" | grep -E "FAILED|: (PASS|FAIL)" | sed 's/^# \*\* [A-Za-z]*: //'
  echo "$out" | grep -q ": PASS" || { fail=1; echo "$out" | grep -E "Error|Fatal" | grep -v "FAILED" | head -3; }
done
exit $fail
