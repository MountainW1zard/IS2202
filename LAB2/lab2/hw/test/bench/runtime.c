/* Software multiply and divide for RV32I (no M extension). libgcc is not
   used because it is built with compressed instructions. */
#include "bench.h"

uint32_t __mulsi3(uint32_t a, uint32_t b)
{
    uint32_t r = 0;
    while (b) {
        r += selb(b, a);           /* Assignment 4.1 */
        a <<= 1;
        b >>= 1;
    }
    return r;
}

uint32_t __udivmodsi4(uint32_t n, uint32_t d, uint32_t *rem)
{
    uint32_t q = 0, r = 0;
    for (int i = 31; i >= 0; i--) {
        r = (r << 1) | ((n >> i) & 1);
        if (r >= d) { r -= d; q |= 1u << i; }
    }
    if (rem) *rem = r;
    return q;
}

uint32_t __udivsi3(uint32_t n, uint32_t d) { return __udivmodsi4(n, d, 0); }
uint32_t __umodsi3(uint32_t n, uint32_t d) { uint32_t r; __udivmodsi4(n, d, &r); return r; }

int32_t __divsi3(int32_t n, int32_t d)
{
    int neg = (n < 0) ^ (d < 0);
    uint32_t q = __udivmodsi4(n < 0 ? -(uint32_t)n : n, d < 0 ? -(uint32_t)d : d, 0);
    return neg ? -(int32_t)q : (int32_t)q;
}

int32_t __modsi3(int32_t n, int32_t d)
{
    uint32_t r;
    __udivmodsi4(n < 0 ? -(uint32_t)n : n, d < 0 ? -(uint32_t)d : d, &r);
    return n < 0 ? -(int32_t)r : (int32_t)r;
}
