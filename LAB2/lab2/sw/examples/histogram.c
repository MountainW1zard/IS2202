/* Histogram: count N bytes in SDRAM into B bins (Lab 2, Part 4). Each core
   counts a contiguous block into a private histogram in its scratchpad,
   then adds it to the shared histogram in SDRAM under the mutex. */
#include "parallel.h"

#define N 32768                                   /* bytes */
#define B 64                                      /* bins: byte value / 4 */
static const uint32_t *const IN = (const uint32_t *)DATA;    /* 4 bytes per word */
static volatile uint32_t *const HIST = (volatile uint32_t *)DATA + N / 4;

static void init(void)
{
    uint32_t s = 6;
    for (int i = 0; i < N / 4; i++) ((uint32_t *)IN)[i] = rnd(&s) ^ (rnd(&s) << 8);
    for (int b = 0; b < B; b++) HIST[b] = 0;
}

static void count(uint32_t lo, uint32_t hi, uint32_t *h)
{
    for (int b = 0; b < B; b++) h[b] = 0;
    for (uint32_t i = lo; i < hi; i++) {
        uint32_t w = IN[i];
        h[(w >> 2) & 63]++;
        h[(w >> 10) & 63]++;
        h[(w >> 18) & 63]++;
        h[(w >> 26) & 63]++;
    }
}

static void work(void)
{
    uint32_t lo, hi, h[B];
    my_range(N / 4, &lo, &hi);
    count(lo, hi, h);
    mutex_lock();
    for (int b = 0; b < B; b++)
        HIST[b] += h[b];
    mutex_unlock();
}

static int check(void)
{
    uint32_t h[B];
    count(0, N / 4, h);
    for (int b = 0; b < B; b++)
        if (HIST[b] != h[b]) return 0;
    return 1;
}

uint32_t bench(void) { return run_parallel("histogram", init, work, check); }
