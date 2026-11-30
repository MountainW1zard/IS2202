/* Prints the hart ID of the core (csrr mhartid, Lab 2, Assignment 2.1) on the
   JTAG UART, shows it on HEX0 (0-9, else '-') and stops with EBREAK. */
#include "is2202.h"

static const uint8_t seg7[10] = {          /* common-anode 7-segment codes */
    0x40, 0x79, 0x24, 0x30, 0x19, 0x12, 0x02, 0x78, 0x00, 0x10
};

uint32_t bench(void)
{
    uint32_t id = hartid();
    uart_puts("Hello from hart "); uart_putu(id); uart_puts("\r\n");
    HEX(0) = id < 10 ? seg7[id] : 0x3F;        /* 0x3F: a dash */
    return id;
}
