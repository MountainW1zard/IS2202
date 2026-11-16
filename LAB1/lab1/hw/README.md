# 5-stage RV32I core

The RTL is in `rtl/vhdl/`, with the same design in SystemVerilog in
`rtl/systemverilog/`. All tests are in `test/`, and the Platform Designer
system for the DE10-Lite board is in `soc/` (see `soc/README.md`).

| File                | Contents                                                   |
|---------------------|------------------------------------------------------------|
| `riscv_lib.vhdl`    | Types, opcodes, pipeline records, component declarations   |
| `fetch.vhdl`        | IF: program counter, fetch requests to the scratchpad      |
| `decode.vhdl`       | ID: register file, immediates, decoding -> `ExecPacket`    |
| `execute.vhdl`      | EX: ALU, branch/jump resolution -> `MemPacket`, `Redirect` |
| `memory.vhdl`       | MEM: scratchpad data port or Avalon master -> `WritebackPacket` |
| `writeback.vhdl`    | WB: load extension, result select -> `RegWrite`            |
| `hazard.vhdl`       | Hazard unit: load-use stall and forwarding selects         |
| `scratchpad.vhdl`   | Dual-port SRAM, host arbitration, Avalon slave, status     |
| `riscv_top.vhdl`    | Binds the stages and the scratchpad together               |
| `test/riscv_tb.vhdl`| Full-core testbench (acts as the host), `test/test.S` test program |
| `test/unit/`        | One unit testbench per stage and the hazard unit           |
| `test/bench/`       | Small C benchmarks, start-up code and software mul/div     |
| `test/riscv-tests/` | Official riscv-tests rv32ui sources (unmodified)           |
| `test/env/`         | `riscv_test.h` and linker script for those tests           |

The SystemVerilog files have the same names with `.sv`; their unit tests
are in `test/unit/sv/`.

## Skeleton

The RTL is delivered as a skeleton: the parts marked `-- TODO (Assignment N)`
are the students' work, so on a fresh copy every stage test except the
scratchpad reports FAIL and `make sim` times out. `make sim RTL=<dir>` takes the
RTL from another directory.

## Targets

* `make unit` runs the unit tests (fetch, decode, execute, memory,
  writeback, hazard, scratchpad), each driving one entity directly and
  checking its outputs; `make unit-decode` runs a single one.
* `make sim` runs `test/test.S` on the whole core and checks its result
  pairs; `make gui` does the same with waveforms. `make sim BASE=0x40000`
  links the test at another base address and sets the `BaseAddress` generic
  to match.
* `make riscv-tests` builds and runs the 41 rv32ui tests of the official
  riscv-tests suite (`ma_data` is left out, misaligned accesses need traps).
  A test writes its result to `tohost` (last 16 bytes of the scratchpad) and
  stops the core with EBREAK.
* `make bench` compiles the C kernels in `test/bench` for the core (rv32i,
  -O2, with its own `runtime.c` for multiply and divide since libgcc uses
  compressed instructions) and natively, checks that both produce the same
  checksum, and prints instructions, cycles, IPC and the stall sources the
  testbench counts: load-use stalls (`ld-use`), taken branches and jumps
  (`branch`, two bubbles each) and Avalon master wait cycles (`extwait`).
  The sources can overlap in a cycle, so they are an indication, not an
  exact sum.
* `make fpga` generates the Platform Designer system and compiles the
  Quartus project in `soc/quartus`; `make program` loads the bitstream;
  `make reports` prints resources, Fmax and slack; `make board-test` runs
  `test/test.S` on the board through the JTAG tools and checks its result
  pairs.

Options:

* `SELB=1` (for `unit`, `sim`, `bench` and `board-test`) also tests the selb
  custom instruction of Assignment 4.1. It is off by default so that Parts
  1 to 3 pass without it.
* `HDL=sv` switches every target to the SystemVerilog version: the RTL in
  `rtl/systemverilog/`, the testbench `test/riscv_tb.sv`, the unit tests in
  `test/unit/sv/`, and (for `soc-generate` and `fpga`) the SystemVerilog
  files in the Platform Designer component. The two versions are
  cycle-identical; the work library is recreated when `HDL` changes.
* The instruction trace prints every executed instruction:
  `vsim -c work.riscv_tb -gTrace=true -do "run -all"` with the VHDL
  testbench, `-gTrace=1` with the SystemVerilog one.

## Generics of `riscv_top`

* `BaseAddress` (default 0): where the core is located in the system, both
  for the host (Avalon) and the core itself. Execution starts there.
  Must be aligned to `2*MemBytes`.
* `MemBytes` (default 8192): scratchpad size in bytes, a power of two. The
  Avalon address width follows from it.

Avalon word address map relative to `BaseAddress`: `0..MemBytes/4-1` is the
scratchpad, `MemBytes/4` (byte offset `MemBytes`) the status register.
Write bit 0 = run, bit 1 = reset the pipeline and PC; read bit 0 = run.
