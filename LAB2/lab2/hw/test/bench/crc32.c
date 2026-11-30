/* Bitwise CRC-32 over 256 bytes: shifts, xors, byte loads, short loops. */
#include "bench.h"
#define N 256
volatile uint32_t seed_in = 7;
uint32_t bench(void)
{
    uint8_t buf[N];
    uint32_t x = seed_in, crc = 0xFFFFFFFFu;
    for (int i = 0; i < N; i++) { x = x * 1664525u + 1013904223u; buf[i] = x >> 24; }
    for (int i = 0; i < N; i++) {
        crc ^= buf[i];
        for (int k = 0; k < 8; k++) crc = (crc >> 1) ^ selb(crc, 0xEDB88320u);
    }
    return ~crc;
}
