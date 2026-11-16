/* Stream copy, scratchpad to scratchpad: copies a source array to a
   destination array word by word and reports cycles and bandwidth.
   Everything lives in the 8 KB scratchpad (code, two 1.5 KB arrays, stack). */
#include "stream_common.h"
#define N 384                            /* words per array */

static uint32_t src[N], dst[N];

uint32_t bench(void)
{
    uint32_t sum = 0, check = 0;
    uart_puts("Scratchpad stream copy, "); uart_putu(N * 4); uart_puts(" bytes\r\n");
    for (int i = 0; i < N; i++) { src[i] = 0x1000 + i; sum += src[i]; }
    for (int r = 0; r < 3; r++)
        report("copy", N, N * 8, copy_words(dst, src, N));
    for (int i = 0; i < N; i++) check += dst[i];
    uart_puts(check == sum ? "copy verified\r\n" : "copy MISMATCH\r\n");
    return check;
}
