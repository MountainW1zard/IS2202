/* Flashes all ten LEDs at about 1 Hz, forever. */
#include "is2202.h"
static void delay(void) { for (volatile int d = 0; d < 1200000; d++) ; }
uint32_t bench(void)
{
    while (1) {
        LEDS = 0x3FF; delay();
        LEDS = 0x000; delay();
    }
    return 0;
}
