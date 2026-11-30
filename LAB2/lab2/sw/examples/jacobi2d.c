/* Jacobi 2D: T iterations of a 4-point stencil on an N x N integer grid in
   SDRAM (Lab 2, Part 4): every inner point becomes the average of its four
   neighbors. Each core updates a contiguous block of rows; the cores meet
   at a barrier after every iteration, since the next one reads the rows
   of the neighbors. */
#include "parallel.h"

#define N 64
#define T 8
static int32_t *const G0 = (int32_t *)DATA;          /* the two grids */
static int32_t *const G1 = (int32_t *)DATA + N * N;
static int32_t *const R0 = (int32_t *)DATA + 2 * N * N;   /* the reference */
static int32_t *const R1 = (int32_t *)DATA + 3 * N * N;

static void init(void)
{
    uint32_t s = 5;
    for (int i = 0; i < N * N; i++) G0[i] = G1[i] = R0[i] = R1[i] = rnd(&s) & 0xFFFF;
}

static void step(const int32_t *in, int32_t *out, uint32_t lo, uint32_t hi)
{
    if (lo < 1) lo = 1;
    if (hi > N - 1) hi = N - 1;
    for (uint32_t i = lo; i < hi; i++)
        for (int j = 1; j < N - 1; j++)
            out[i * N + j] = (in[(i - 1) * N + j] + in[(i + 1) * N + j] +
                              in[i * N + j - 1] + in[i * N + j + 1]) >> 2;
}

static void work(void)
{
    uint32_t lo, hi;
    my_range(N, &lo, &hi);
    for (int t = 0; t < T; t++) {
        step(t & 1 ? G1 : G0, t & 1 ? G0 : G1, lo, hi);
        barrier();
    }
}

static int check(void)
{
    for (int t = 0; t < T; t++)
        step(t & 1 ? R1 : R0, t & 1 ? R0 : R1, 0, N);
    const int32_t *g = T & 1 ? G1 : G0, *r = T & 1 ? R1 : R0;
    for (int i = 0; i < N * N; i++)
        if (g[i] != r[i]) return 0;
    return 1;
}

uint32_t bench(void) { return run_parallel("jacobi2d", init, work, check); }
