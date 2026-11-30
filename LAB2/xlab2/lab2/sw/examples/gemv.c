/* GEMV: y = A * x for an N x N integer matrix A in SDRAM (Lab 2, Part 4).
   Each core computes a contiguous block of the elements of y. */
#include "parallel.h"

#define N 128
static int32_t *const A = (int32_t *)DATA;
static int32_t *const X = (int32_t *)DATA + N * N;
static int32_t *const Y = (int32_t *)DATA + N * N + N;

static void init(void)
{
    uint32_t s = 2;
    for (int i = 0; i < N * N; i++) A[i] = (rnd(&s) & 255) - 128;
    for (int i = 0; i < N; i++)     X[i] = (rnd(&s) & 255) - 128;
}

static int32_t row(uint32_t i)
{
    int32_t sum = 0;
    for (int j = 0; j < N; j++)
        sum += A[i * N + j] * X[j];
    return sum;
}

static void work(void)
{
    uint32_t lo, hi;
    my_range(N, &lo, &hi);
    for (uint32_t i = lo; i < hi; i++)
        Y[i] = row(i);
}

static int check(void)
{
    for (int i = 0; i < N; i++)
        if (Y[i] != row(i)) return 0;
    return 1;
}

uint32_t bench(void) { return run_parallel("gemv", init, work, check); }
