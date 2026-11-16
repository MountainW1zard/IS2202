/* Shared by stream_scratch.c and stream_sdram.c: a word copy loop timed
   with the cycle counter, and a report on the JTAG UART. */
#include "is2202.h"

static uint32_t copy_words(volatile uint32_t *dst, volatile uint32_t *src, uint32_t n)
{
    uint32_t t0 = rdcycle();
    for (uint32_t i = 0; i < n; i++)
        dst[i] = src[i];
    return rdcycle() - t0;
}

/* bytes moved (read + write for a copy) per second at CORE_CLOCK_HZ, in MB/s */
static void report(const char *what, uint32_t words, uint32_t bytes_moved, uint32_t cycles)
{
    uart_puts(what); uart_puts(": "); uart_putu(words); uart_puts(" words in ");
    uart_putu(cycles); uart_puts(" cycles = ");
    uart_putu(cycles * 10 / words); uart_puts("/10 cycles per word, ");
    uart_putu(bytes_moved * (CORE_CLOCK_HZ / 1000000) / cycles);   /* 32-bit: bytes_moved < 80 MB */
    uart_puts(" MB/s\r\n");
}
