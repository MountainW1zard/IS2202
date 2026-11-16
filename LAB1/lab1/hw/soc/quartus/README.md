# Quartus project for the DE10-Lite

`riscv_system_top.qpf/.qsf` is the project, `top.vhd` the board top level
that instantiates the generated `riscv_system`, `constraints.sdc` the
clock constraints, and the pin assignments are inside the .qsf. The
Platform Designer system is generated into `../riscv_system` first.

From `hw/`:

    make fpga       generate the system and compile (about 5-10 minutes)
    make program    load the bitstream into the FPGA over the USB-Blaster
    make reports    print resource use, Fmax and the critical path

Reports after compilation, in `soc/quartus/output_files/`:

* `riscv_system_top.fit.summary` and `riscv_system_top.fit.rpt`: resource
  use for the whole design and per entity ("Fitter Resource Utilization by
  Entity"), including M9K memory blocks.
* `riscv_system_top.sta.rpt`: timing analysis; "Fmax Summary" per clock and
  the worst setup paths ("Slow 1200mV 85C Model Setup").
* `riscv_system_top.map.rpt`: synthesis messages, inferred RAMs and
  state machines.
