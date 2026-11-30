/* Shared by the benchmarks crc and matmul: each kernel is
   run on data in the scratchpad and on data in SDRAM, timed with the
   cycle and instruction counters, and reported on the JTAG UART. */
#include "is2202.h"
#define SDRAM_A ((volatile uint32_t *)SYS(0x03000000))
#define SDRAM_B ((volatile uint32_t *)SYS(0x03100000))
#define SDRAM_C ((volatile uint32_t *)SYS(0x03200000))

static uint32_t t_cycles, t_instr;
static inline void tic(void) { t_cycles = rdcycle(); t_instr = rdinstret(); }
static inline void toc(void) { t_cycles = rdcycle() - t_cycles; t_instr = rdinstret() - t_instr; }

static void put_tenths(uint32_t v)       /* v in tenths: prints "12.3" */
{ uart_putu(v / 10); uart_putc('.'); uart_putu(v % 10); }

/* elements processed, algorithmic ops and bytes moved per element, as counted by hand */
static void report(const char *where, uint32_t elements, uint32_t ops_per_elem, uint32_t bytes_per_elem)
{
    uart_puts(where); uart_puts(": "); uart_putu(t_cycles); uart_puts(" cycles, ");
    uart_putu(t_instr); uart_puts(" instructions, IPC=");
    uint32_t ipc = t_instr / (t_cycles / 1000);          /* permille */
    uart_putu(ipc / 1000); uart_putc('.');
    if (ipc % 1000 < 100) uart_putc('0');
    if (ipc % 1000 < 10)  uart_putc('0');
    uart_putu(ipc % 1000);
    uart_puts(", "); uart_putu(t_cycles * 10 / elements); uart_puts("/10 cycles per element, ");
    put_tenths(elements * ops_per_elem * (CORE_CLOCK_HZ / 100000) / t_cycles); uart_puts(" Mops/s, ");
    put_tenths(elements * bytes_per_elem * (CORE_CLOCK_HZ / 100000) / t_cycles); uart_puts(" MB/s\r\n");
}
