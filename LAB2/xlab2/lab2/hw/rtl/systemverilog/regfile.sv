import riscv_lib::*;

// Register file: 32 x 32-bit registers with RF_READ_PORTS (4) asynchronous
// read ports and RF_WRITE_PORTS (2) write ports, written at the clock edge.
//
//  * x0 always reads as zero, and a write to x0 is ignored.
//  * Read-through: a value written in this cycle is returned by a read of the
//    same register in the same cycle, so the instruction in decode sees the
//    result of the instruction in writeback without forwarding.
//  * Two writes to the same register in one cycle: write port 1 wins, both
//    in the register and on the read-through path. With two issue slots,
//    port 1 belongs to the younger instruction, whose value is the newest.
module regfile
   ( input  logic         clk,
     input  RegNrArray    raddr,
     output WordArray     rdata,
     input  RegWriteArray wr );

  Word RegisterFile [0:31];
  initial for (int i = 0; i < 32; i++) RegisterFile[i] = '0;

  //---------------------------- Write ports ---------------------------------
  // TODO (Assignment 1.1): at the rising clock edge, write wr[p].data into
  // register wr[p].rd for every write port p, except when rd = 0. When both
  // ports write the same register, port 1 must win.

  //---------------------------- Read ports ----------------------------------
  // TODO (Assignment 1.1): rdata[r] is the value of register raddr[r] for
  // every read port r, read asynchronously. A value being written in this
  // cycle is read through (port 1 before port 0), and x0 always reads 0.
  assign rdata = '0;

endmodule
