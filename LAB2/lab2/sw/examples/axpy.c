/* AXPY: z = a * x + y for integer vectors of length N in SDRAM (Lab 2,
   Part 4). Each core computes a contiguous block of z. */
#include "parallel.h"

#define N 16384
#define ALPHA 3
static int32_t *const X = (int32_t *)DATA;
static int32_t *const Y = (int32_t *)DATA + N;
static int32_t *const Z = (int32_t *)DATA + 2 * N;

static void init(void)
{
    uint32_t s = 3;
    for (int i = 0; i < N; i++) { X[i] = rnd(&s) & 0xFFFF; Y[i] = rnd(&s) & 0xFFFF; }
}

static void work(void)
{
    uint32_t lo, hi;
    my_range(N, &lo, &hi);
    for (uint32_t i = lo; i < hi; i++)
        Z[i] = ALPHA * X[i] + Y[i];
}

static int check(void)
{
    for (int i = 0; i < N; i++)
        if (Z[i] != ALPHA * X[i] + Y[i]) return 0;
    return 1;
}

uint32_t bench(void) { return run_parallel("axpy", init, work, check); }
