/* Every benchmark defines bench() returning a checksum. The same source is
   compiled for the core and natively on the host; the checksums must match.
   Inputs are volatile so the compiler cannot precompute results. */
#include <stdint.h>
uint32_t bench(void);

/* Assignment 4.1: selb(x, m) = (x & 1) ? m : 0. The custom instruction on
   the core when compiled with -DUSE_SELB (make bench SELB=1), plain C
   otherwise and on the host. */
static inline uint32_t selb(uint32_t x, uint32_t m)
{
#if defined(__riscv) && defined(USE_SELB)
    uint32_t r;
    __asm__ (".insn r 0x0b, 0, 0, %0, %1, %2" : "=r"(r) : "r"(x), "r"(m));
    return r;
#else
    return (x & 1) ? m : 0;
#endif
}
