/* Insertion sort of 64 words: loads, stores and data-dependent branches. */
#include "bench.h"
#define N 64
volatile uint32_t seed_in = 12345;
uint32_t bench(void)
{
    uint32_t a[N], x = seed_in, sum = 0;
    for (int i = 0; i < N; i++) { x = x * 1103515245u + 12345u; a[i] = x >> 8; }
    for (int i = 1; i < N; i++) {
        uint32_t v = a[i]; int j = i - 1;
        while (j >= 0 && a[j] > v) { a[j + 1] = a[j]; j--; }
        a[j + 1] = v;
    }
    for (int i = 0; i < N; i++) sum = sum * 31 + a[i];
    return sum;
}
