/* Sieve of Eratosthenes up to 1000: byte stores, strided loops. */
#include "bench.h"
#define N 1000
volatile int limit_in = N;
uint32_t bench(void)
{
    uint8_t flags[N + 1];
    int limit = limit_in, count = 0;
    for (int i = 0; i <= limit; i++) flags[i] = 1;
    for (int i = 2; i <= limit; i++)
        if (flags[i]) {
            count++;
            for (int j = i + i; j <= limit; j += i) flags[j] = 0;
        }
    return count;
}
