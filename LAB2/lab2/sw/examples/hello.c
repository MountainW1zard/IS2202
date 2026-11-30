/* Board test for the IS2202 core: prints on the JTAG UART, walks the LEDs,
   shows a digit on HEX0 and stops with EBREAK. Peripherals are at core
   address 0x80000000 + system address. */
#include "is2202.h"
#ifndef DELAY_ITER
#define DELAY_ITER 300000          /* about 0.1 s per step at 50 MHz */
#endif


uint32_t bench(void)
{
    uint32_t sum = 0;
    uint32_t c0 = rdcycle(), i0 = rdinstret();
    uart_puts("Hello from the IS2202 RISC-V core!\r\n");
    HEX(0) = 0x40;                               /* '0' on a common-anode display */
    for (int i = 0; i < 10; i++) {
        LEDS = 1u << i;
        sum += LEDS * 3 + i;
        for (volatile int d = 0; d < DELAY_ITER; d++) ;
    }
    LEDS = 0x3FF;
    uint32_t c = rdcycle() - c0, i = rdinstret() - i0;
    uart_puts("cycles="); uart_putu(c);
    uart_puts(" instructions="); uart_putu(i);
    uint32_t ipc = i / (c / 1000);                      /* permille, 32-bit arithmetic */
    uart_puts(" IPC=");
    uart_putu(ipc / 1000); uart_putc('.');
    if (ipc % 1000 < 100) uart_putc('0');
    if (ipc % 1000 < 10)  uart_putc('0');
    uart_putu(ipc % 1000);
    uart_puts("\r\nDone, halting.\r\n");
    return sum;
}
