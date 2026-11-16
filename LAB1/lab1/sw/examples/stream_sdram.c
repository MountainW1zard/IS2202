/* Stream copy, SDRAM to SDRAM through the Avalon master: copies a buffer
   at system address 0x03000000 word by word to 0x03100000 and reports
   cycles and bandwidth. */
#include "stream_common.h"
#define N 16384                          /* words per buffer: 64 KB */
#define SRC ((volatile uint32_t *)SYS(0x03000000))
#define DST ((volatile uint32_t *)SYS(0x03100000))

uint32_t bench(void)
{
    uint32_t sum = 0, check = 0;
    uart_puts("SDRAM stream copy, "); uart_putu(N * 4); uart_puts(" bytes\r\n");
    for (uint32_t i = 0; i < N; i++) { SRC[i] = 0x2000 + i; sum += 0x2000 + i; }
    for (int r = 0; r < 3; r++)
        report("copy", N, N * 8, copy_words(DST, SRC, N));
    for (uint32_t i = 0; i < N; i++) check += DST[i];
    uart_puts(check == sum ? "copy verified\r\n" : "copy MISMATCH\r\n");
    return check;
}
