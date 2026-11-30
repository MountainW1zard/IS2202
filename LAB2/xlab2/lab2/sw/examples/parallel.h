/* Common code of the parallel applications (Lab 2, Part 4).

   Every application runs the same program on NUM_CORES cores (hart IDs
   0 .. NUM_CORES-1, set by is2202-run --cores N):

     1. core 0 creates the input data in SDRAM (not timed),
     2. all cores meet at a barrier, take the time, do their share of the
        work, and meet at a second barrier,
     3. core 0 reports the cycles between the two barriers, computes the
        result again on its own (the reference) and checks the parallel
        result against it.

   Run with 1 core and with 4 cores to compute the speedup:
       make run P=gemm ARGS="--wait"
       make run P=gemm ARGS="--cores 4 --wait"                         */
#ifndef PARALLEL_H
#define PARALLEL_H
#include "is2202.h"

#define DATA ((uint32_t)SYS(0x01000000))     /* input and output data in SDRAM */

/* My share [lo, hi) of n items, in contiguous blocks */
static inline void my_range(uint32_t n, uint32_t *lo, uint32_t *hi)
{
    uint32_t p = NUM_CORES, id = hartid();
    *lo = n * id / p;
    *hi = n * (id + 1) / p;
}

/* Pseudo-random numbers for the input data */
static inline uint32_t rnd(uint32_t *state)
{
    *state = *state * 1664525u + 1013904223u;
    return *state >> 8;
}

/* Run init (core 0 only), then work (all cores) between two barriers, then
   check (core 0 only, returns 1 if the result is correct). Core 0 prints
   one line: name, number of cores, cycles of the parallel part, result. */
static inline uint32_t run_parallel(const char *name, void (*init)(void),
                                    void (*work)(void), int (*check)(void))
{
    uint32_t id = hartid();
    if (id == 0)
        init();
    barrier();
    uint32_t t0 = rdcycle();
    work();
    barrier();
    uint32_t cycles = rdcycle() - t0;
    if (id != 0)
        return 0;
    int ok = check();
    mutex_lock();
    uart_puts(name); uart_puts(": "); uart_putu(NUM_CORES);
    uart_puts(NUM_CORES == 1 ? " core, " : " cores, ");
    uart_putu(cycles); uart_puts(" cycles, ");
    uart_puts(ok ? "result OK\r\n" : "result WRONG\r\n");
    mutex_unlock();
    return cycles;
}
#endif
