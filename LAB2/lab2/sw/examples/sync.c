/* Test of the synchronization helpers of is2202.h (Lab 2, Assignment 3.2):
       make run P=sync ARGS="--cores 4 --wait"
   1. Mutex: every core adds 1 to a shared counter in SDRAM K times, each
      time under the mutex (read, add, write). Without mutual exclusion,
      cores overwrite each other's updates and the total comes out short.
   2. Barrier: in each of R rounds every core writes the round number into
      its own slot, meets the others at a barrier and checks that all slots
      hold the same round, then meets them at a second barrier before the
      next round. A barrier that lets a core through too early shows up as a
      slot from another round.
   Core 0 prints the result of each test. If the mutex does not work, the
   barrier (which uses it) may hang after the first result is printed.
   The test does not rely on the order in which the cores start: shared
   data is tagged with RUN_ID, which the host tool sets anew for every run.
   Works with 1 to 4 cores. */
#include "is2202.h"

#define K 2000                                   /* increments per core */
#define R 200                                    /* barrier rounds */

#define SHARED   ((volatile uint32_t *)SYS(0x01F00200))   /* SDRAM */
#define COUNTER  SHARED[0]
#define DONE1(k) SHARED[4 + (k)]                 /* = RUN_ID: core k finished test 1 */
#define SLOT(k)  SHARED[8 + (k)]                 /* round written by core k */
#define ERR(k)   SHARED[12 + (k)]                /* errors seen by core k */
#define DONE2(k) SHARED[16 + (k)]                /* = RUN_ID: core k finished test 2 */
#define START(k) SHARED[20 + (k)]                /* = RUN_ID: core k has started */

static void wait_all(volatile uint32_t *flags, uint32_t p, uint32_t run)
{
    for (uint32_t k = 0; k < p; k++)
        while (flags[k] != run) ;
}

uint32_t bench(void)
{
    uint32_t id = hartid(), p = NUM_CORES, run = RUN_ID, ok = 1;

    /* 1. Mutex. The cores are started one after the other, so they first
       wait for each other (with flags, which needs neither the mutex nor
       the barrier) to make sure that they all increment at the same time. */
    if (id == 0)
        COUNTER = 0;
    START(id) = run;
    wait_all(&START(0), p, run);
    for (uint32_t i = 0; i < K; i++) {
        mutex_lock();
        uint32_t v = COUNTER;
        COUNTER = v + 1;
        mutex_unlock();
    }
    DONE1(id) = run;
    if (id == 0) {
        wait_all(&DONE1(0), p, run);
        uint32_t c = COUNTER;
        uart_puts("mutex:   counter = "); uart_putu(c);
        uart_puts(", expected "); uart_putu(K * p);
        uart_puts(c == K * p ? " OK\r\n" : " WRONG\r\n");
        ok &= (c == K * p);
    }

    /* 2. Barrier */
    uint32_t errors = 0;
    for (uint32_t r = 1; r <= R; r++) {
        uint32_t tag = (run << 16) | r;
        SLOT(id) = tag;
        barrier();                               /* all slots written */
        for (uint32_t k = 0; k < p; k++)
            if (SLOT(k) != tag)
                errors++;
        barrier();                               /* all slots checked */
    }
    ERR(id) = errors;
    DONE2(id) = run;
    if (id == 0) {
        wait_all(&DONE2(0), p, run);
        uint32_t e = 0;
        for (uint32_t k = 0; k < p; k++)
            e += ERR(k);
        uart_puts("barrier: "); uart_putu(R); uart_puts(" rounds, ");
        uart_putu(e); uart_puts(e == 0 ? " errors OK\r\n" : " errors WRONG\r\n");
        ok &= (e == 0);
        uart_puts(ok ? "sync: OK\r\n" : "sync: FAIL\r\n");
    }
    return ok;
}
