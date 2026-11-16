# Example programs for the IS2202 core

Self-contained C programs for the DE10-Lite SoC in `../../hw/soc`. Each
defines `bench()`; `crt0.S` sets up the stack in the scratchpad, calls it,
stores the return value at the top of the scratchpad and stops the core
with EBREAK. `is2202.h` has the peripheral addresses (core address
0x80000000 + system address) and small helpers; `runtime.c` provides
multiply and divide, since RV32I has no M extension.

| Program     | What it does                                                        |
|-------------|---------------------------------------------------------------------|
| hello       | prints on the JTAG UART, walks the LEDs, shows a digit, halts       |
| blink       | flashes all LEDs at about 1 Hz forever                              |
| stream_scratch | word copy loop in the scratchpad, timed with rdcycle |
| stream_sdram   | the same through the Avalon master into SDRAM |
| crc         | roofline benchmark, compute bound: bitwise CRC-32; `make CFLAGS_EXTRA=-DUSE_SELB` uses the custom instruction |
| matmul      | roofline benchmark, in between: 16x16 word matrix multiply with a 16-bit software multiply (selb variant too) |

The frame buffer is 320x240 with one 3-3-2 byte per pixel at
`FRAMEBUFFER`; `vga_swap_to()` in the header switches the displayed buffer
at the next vertical sync and checks that the DMA really took the request
(a request during vertical blanking is otherwise silently dropped). The
pixel DMA keeps its state across program loads, so a program should not
assume where the buffers are. `TOHOST` is a word at the top of the
scratchpad that the host can read at 0x0C001FF0, handy as a progress counter.
`rdcycle()` and `rdinstret()` read the core's performance counters; `hello`
prints its own cycle count, instruction count and IPC.

Build with `make`, run with `make run P=hello ARGS=--wait` (programs that
halt) or `make run P=blink` (runs forever; the tool shows the console
until interrupted). The tools in `../is2202-tools` must be built first.
