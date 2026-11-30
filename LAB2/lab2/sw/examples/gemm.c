/* GEMM: C = A * B for N x N integer matrices in SDRAM (Lab 2, Part 4).
   Each core computes a contiguous block of rows of C. */
#include "parallel.h"

#define N 32
static int32_t *const A = (int32_t *)DATA;
static int32_t *const B = (int32_t *)DATA + N * N;
static int32_t *const C = (int32_t *)DATA + 2 * N * N;

static void init(void)
{
    uint32_t s = 1;
    for (int i = 0; i < N * N; i++) { A[i] = (rnd(&s) & 255) - 128; B[i] = (rnd(&s) & 255) - 128; }
}

static void rows(uint32_t lo, uint32_t hi, int32_t *out)
{
    for (uint32_t i = lo; i < hi; i++)
        for (int j = 0; j < N; j++) {
            int32_t sum = 0;
            for (int k = 0; k < N; k++)
                sum += A[i * N + k] * B[k * N + j];
            out[i * N + j] = sum;
        }
}

static void work(void)
{
    uint32_t lo, hi;
    my_range(N, &lo, &hi);
    rows(lo, hi, C);
}

static int check(void)
{
    for (int i = 0; i < N; i++)                  /* one row at a time, in the scratchpad */
        for (int j = 0; j < N; j++) {
            int32_t sum = 0;
            for (int k = 0; k < N; k++)
                sum += A[i * N + k] * B[k * N + j];
            if (C[i * N + j] != sum) return 0;
        }
    return 1;
}

uint32_t bench(void) { return run_parallel("gemm", init, work, check); }
