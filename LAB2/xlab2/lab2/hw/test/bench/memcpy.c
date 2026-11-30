/* Word copy of 256 words followed by a checksum: load/store streams. */
#include "bench.h"
#define N 256
volatile uint32_t seed_in = 99;
uint32_t bench(void)
{
    uint32_t src[N], dst[N], x = seed_in, sum = 0;
    for (int i = 0; i < N; i++) { x ^= x << 13; x ^= x >> 17; x ^= x << 5; src[i] = x; }
    for (int i = 0; i < N; i++) dst[i] = src[i];
    for (int i = 0; i < N; i++) sum += dst[i] ^ (uint32_t)i;
    return sum;
}
