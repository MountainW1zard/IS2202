# SoC for the IS2202 core (DE10-Lite, MAX 10)

`riscv_system.qsys` is the Platform Designer system around the core: SDRAM
controller, PLL, JTAG UART, JTAG host controller, timer, PIOs for the LEDs,
switches, button and 7-segment displays, and a VGA pipeline whose pixel DMA
reads its frame buffer from the SDRAM. The core has no interrupt input: the
switch and button PIOs have no IRQ logic, and the IRQ outputs of the timer
and JTAG UART are left unconnected.

Components in `ip/`:

* `ip/riscv_core`: the core. Slave `control` = scratchpad + status
  register, master `data` = loads and stores with core address bit 31 set.
  The RTL is taken from `../rtl/vhdl`, or from `../rtl/systemverilog` with
  `HDL=sv`, or from the directory given with `RTL=<dir>`.
* `ip/sdram_controller`: the SDRAM controller RTL that Platform Designer
  19.1 generated, wrapped as a component, since Quartus 25.1 no longer ships
  `altera_avalon_new_sdram_controller`. The generated Verilog is kept as-is,
  with the DE10-Lite timing parameters baked in.
* `ip/jtag_controller`: the host-side controller that reads commands from
  the JTAG UART at 0x04000040 and performs byte reads and writes on the bus.

System memory map (as seen by the host and on the bus):

| Range                    | Slave                                   |
|--------------------------|-----------------------------------------|
| 0x00000000 - 0x03FFFFFF  | SDRAM (64 MB)                           |
| 0x02000000 - 0x02012BFF  | VGA frame buffer in SDRAM (320x240, 8-bit RGB 3-3-2, one byte per pixel), read by the pixel DMA; back buffer address 0x02040000 |
| 0x04000000 - 0x040001FF  | LEDs 0x00, switches 0x10, timer 0x20, JTAG UART 0x40, hex0-5 0x50-0xA0, PLL 0xB0, mutex 0xC0, button 0xD0, pixel DMA control 0x100 |
| 0x0C000000 - 0x0C001FFF  | core scratchpad (8 KB, program + data)  |
| 0x0C002000               | core status register (bit 0 run, bit 1 reset) |

The core reaches the bus by setting address bit 31: core address
`0x80000000 + X` is bus address `X`, so the LEDs are at `0x84000000` for a
program on the core, and `0x8C000000` reads the core's own scratchpad
through the bus. Instruction fetch always comes from the scratchpad, and
the reset PC is 0 (`BaseAddress` parameter).

Loading and running a program from the host: write the program words to
`0x0C000000`, then write `1` to `0x0C002000`. Writing `3` resets the PC and
starts; the core stops itself with EBREAK (bit 0 then reads as 0).

Open or generate the system from this directory so that `ip/` is found
(`make soc-generate` in `..` does the second one):

    qsys-edit riscv_system.qsys --search-path="ip/**/*,$"
    qsys-generate riscv_system.qsys --synthesis=VHDL --search-path="ip/**/*,$" --family="MAX 10" --part=10M50DAF484C7G

The standard components are upgraded from 19.1 to 25.1 when the system is
loaded, which is expected. The Quartus project in `quartus/` uses the
generated `riscv_system/synthesis/riscv_system.qip`.
