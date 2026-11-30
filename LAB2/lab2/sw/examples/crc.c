/* CRC-32 benchmark: bitwise CRC-32 over bytes, run on data in the
   scratchpad and in SDRAM. */
#include "roofline_common.h"
#define NS 2048                     /* bytes in the scratchpad */
#define ND 32768                    /* bytes in SDRAM */
static uint8_t buf[NS];

#ifdef USE_SELB
static inline uint32_t selb(uint32_t x, uint32_t m)
{ uint32_t r; __asm__ (".insn r 0x0b, 0, 0, %0, %1, %2" : "=r"(r) : "r"(x), "r"(m)); return r; }
#define SELECT(crc) selb(crc, 0xEDB88320u)
#define OPS 40
#else
#define SELECT(crc) (0xEDB88320u & -((crc) & 1))
#define OPS 56
#endif

static uint32_t crc32(volatile uint8_t *p, uint32_t n)
{
    uint32_t crc = 0xFFFFFFFFu;
    for (uint32_t i = 0; i < n; i++) {
        crc ^= p[i];
        for (int k = 0; k < 8; k++) crc = (crc >> 1) ^ SELECT(crc);
    }
    return ~crc;
}

uint32_t bench(void)
{
    uart_puts("crc32: 1 byte per element\r\n");
    for (int i = 0; i < NS; i++) buf[i] = (uint8_t)(i * 7);
    tic(); uint32_t r1 = crc32(buf, NS); toc();
    report("scratchpad", NS, OPS, 1);
    volatile uint8_t *sd = (volatile uint8_t *)SDRAM_A;
    for (uint32_t i = 0; i < ND; i++) sd[i] = (uint8_t)(i * 7);
    tic(); uint32_t r2 = crc32(sd, ND); toc();
    report("sdram     ", ND, OPS, 1);
    return r1 ^ r2;
}
