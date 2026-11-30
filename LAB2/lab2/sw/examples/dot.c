/* DOT: s = x . y for integer vectors of length N in SDRAM (Lab 2, Part 4).
   Each core computes the dot product of a contiguous block and adds it to
   the shared sum under the mutex (a parallel reduction). */
#include "parallel.h"

#define N 16384
static int32_t *const X = (int32_t *)DATA;
static int32_t *const Y = (int32_t *)DATA + N;
static volatile int32_t *const SUM = (int32_t *)DATA + 2 * N;

static void init(void)
{
    uint32_t s = 4;
    for (int i = 0; i < N; i++) { X[i] = (rnd(&s) & 255) - 128; Y[i] = (rnd(&s) & 255) - 128; }
    *SUM = 0;
}

static int32_t dot(uint32_t lo, uint32_t hi)
{
    int32_t s = 0;
    for (uint32_t i = lo; i < hi; i++)
        s += X[i] * Y[i];
    return s;
}

static void work(void)
{
    uint32_t lo, hi;
    my_range(N, &lo, &hi);
    int32_t part = dot(lo, hi);
    mutex_lock();
    *SUM += part;
    mutex_unlock();
}

static int check(void) { return *SUM == dot(0, N); }

uint32_t bench(void) { return run_parallel("dot", init, work, check); }
