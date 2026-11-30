# Startup for the benchmarks: stack at the top of the SRAM (just below
# tohost), call bench(), store its result to tohost and stop the core.
        .section .text.init
        .globl _start
_start:
        la    sp, tohost
        la    gp, __global_pointer$
        call  bench
        la    t0, tohost
        sw    a0, 0(t0)
        ebreak
1:      j     1b
