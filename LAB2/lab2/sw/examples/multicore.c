/* Multi-core test (Lab 2, Part 3). Run the same program on all four cores:
       make run P=multicore ARGS="--cores 4 --wait"
   Every core reads its hart ID, shows it on HEX(id), switches on LED id and
   computes its share of S = sum of i*i for 0 <= i < N (the i with
   i mod NUM_CORES = id). It prints its part, taking the hardware mutex so
   that the lines of the cores do not mix on the shared JTAG UART, and posts
   the part in SDRAM. After a barrier, core 0 adds the parts up and checks
   the total. Works with any number of cores (--cores 1 to 4). */
#include "is2202.h"

#define N        2000
#define EXPECTED (1999000u * 1333u)              /* (N-1)N/2 * (2N-1)/3 */
#define PART(k)  (((volatile uint32_t *)SYS(0x01F00100))[k])   /* SDRAM */

static const uint8_t seg7[10] = {               /* common-anode 7-segment codes */
    0x40, 0x79, 0x24, 0x30, 0x19, 0x12, 0x02, 0x78, 0x00, 0x10
};

uint32_t bench(void)
{
    uint32_t id = hartid(), p = NUM_CORES;

    HEX(id) = seg7[id];
    mutex_lock();
    LEDS = LEDS | (1u << id);                    /* read-modify-write: under the mutex */
    mutex_unlock();

    uint32_t c0 = rdcycle(), part = 0;
    for (uint32_t i = id; i < N; i += p)
        part += i * i;
    uint32_t cycles = rdcycle() - c0;

    mutex_lock();
    uart_puts("hart "); uart_putu(id); uart_puts(": part = "); uart_putu(part);
    uart_puts(", cycles = "); uart_putu(cycles); uart_puts("\r\n");
    mutex_unlock();

    PART(id) = part;
    barrier();                                   /* all parts posted */
    if (id != 0)
        return part;

    uint32_t sum = 0;
    for (uint32_t k = 0; k < p; k++)
        sum += PART(k);
    mutex_lock();
    uart_puts("hart 0: sum of i*i for i < "); uart_putu(N); uart_puts(" on ");
    uart_putu(p); uart_puts(p == 1 ? " core = " : " cores = "); uart_putu(sum);
    uart_puts(sum == EXPECTED ? " OK\r\n" : " WRONG\r\n");
    mutex_unlock();
    return sum;
}
