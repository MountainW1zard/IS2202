/* Board definitions for programs on the IS2202 core (DE10-Lite SoC).
   Peripherals are reached with core address 0x80000000 + system address;
   see hw/soc/README.md for the memory map. */
#ifndef IS2202_H
#define IS2202_H
#include <stdint.h>

#define SYS(addr)     (0x80000000u | (addr))
#define REG(addr)     (*(volatile unsigned *)SYS(addr))

#define LEDS          REG(0x04000000)         /* 10 LEDs */
#define SWITCHES      REG(0x04000010)         /* 10 switches */
#define TIMER_BASE    SYS(0x04000020)
#define UART_DATA     REG(0x04000040)         /* JTAG UART data register */
#define UART_CTRL     REG(0x04000044)         /* bits 31..16: write space */
#define HEX(n)        REG(0x04000050 + 0x10 * (n))   /* 7-segment display n = 0..5 */
#define BUTTON        REG(0x040000D0)
#define DMA_BUFFER    REG(0x04000100)         /* pixel DMA: write = swap request */
#define DMA_BACK      REG(0x04000104)         /* back buffer address */
#define DMA_RESOLUTION REG(0x04000108)        /* height << 16 | width */
#define DMA_STATUS    REG(0x0400010C)         /* bit 0 = swap pending */
#define FRAMEBUFFER   0x02000000u             /* 320x240 RGB 3-3-2, one byte per pixel, consecutive */
#define FRAMEBUFFER2  0x02040000u
#define CORE_CLOCK_HZ 50000000u
#define TOHOST        (*(volatile unsigned *)0x1FF0u)   /* top of the scratchpad; the host can read it at 0x0C001FF0 */

static inline void uart_putc(char c)
{
    while (((UART_CTRL >> 16) & 0xFFFFu) == 0) ;
    UART_DATA = (unsigned char)c;
}
static inline void uart_puts(const char *s) { while (*s) uart_putc(*s++); }

/* Performance counters of the core (64-bit cycle and retired instructions) */
static inline uint32_t rdcycle(void)   { uint32_t v; __asm__ volatile ("rdcycle %0"   : "=r"(v)); return v; }
static inline uint32_t rdinstret(void) { uint32_t v; __asm__ volatile ("rdinstret %0" : "=r"(v)); return v; }

/* Print an unsigned number in decimal on the JTAG UART */
static inline void uart_putu(uint32_t v)
{
    char buf[11]; int n = 0;
    do { buf[n++] = '0' + v % 10; v /= 10; } while (v);
    while (n) uart_putc(buf[--n]);
}

static inline uint8_t rgb332(int r, int g, int b)    /* 0..255 each */
{
    return (uint8_t)(((r >> 5) << 5) | ((g >> 5) << 2) | (b >> 6));
}

/* Make the pixel DMA display the buffer at sys_addr, from the next frame on.
   A swap request that arrives while the DMA idles at a frame start (during
   vertical blanking) is dropped although the status bit reads as done, so
   the front buffer register is checked and the request repeated if needed. */
static inline void vga_swap_to(unsigned sys_addr)
{
    do {
        DMA_BACK = sys_addr;
        DMA_BUFFER = 1;
        while (DMA_STATUS & 1) ;
    } while (DMA_BUFFER != sys_addr);
}

/* Every program defines this; crt0 calls it, stores the result at the top
   of the scratchpad and stops the core with EBREAK. */
uint32_t bench(void);
#endif
