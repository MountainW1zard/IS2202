/* 8x8 integer matrix multiply with software multiply: loads and ALU work. */
#include "bench.h"
#define N 8
volatile int32_t seed_in = 3;
uint32_t bench(void)
{
    int32_t a[N][N], b[N][N], c[N][N], s = seed_in;
    uint32_t sum = 0;
    for (int i = 0; i < N; i++)
        for (int j = 0; j < N; j++) { a[i][j] = (i + s) * (j + 1) - 20; b[i][j] = (j - s) * (i + 2) + 3; }
    for (int i = 0; i < N; i++)
        for (int j = 0; j < N; j++) {
            int32_t acc = 0;
            for (int k = 0; k < N; k++) acc += a[i][k] * b[k][j];
            c[i][j] = acc;
        }
    for (int i = 0; i < N; i++)
        for (int j = 0; j < N; j++) sum = (sum << 1) ^ (uint32_t)c[i][j];
    return sum;
}
