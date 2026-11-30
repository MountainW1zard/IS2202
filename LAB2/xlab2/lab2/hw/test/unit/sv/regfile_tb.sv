import riscv_lib::*;
import unit_lib::*;

// Unit test for the register file (Lab 2, Assignment 1.1): four read
// ports, two write ports, x0, read-through and write priority.
module regfile_tb;
  logic         clk = 0;
  RegNrArray    raddr = '0;
  WordArray     rdata;
  RegWriteArray wr = '{default: NO_RegWrite};
  bit           done = 0;
  int           fails = 0;
  logic         ok;

  initial while (!done) #5 clk = ~clk;

  regfile DUT (.clk(clk), .raddr(raddr), .rdata(rdata), .wr(wr));

  task cycle;
    @(posedge clk); #1;
  endtask

  // Write one register through the given port (the other port idle)
  task write_reg(input int port_nr, rd, v);
    wr <= '{default: NO_RegWrite};
    wr[port_nr] <= '{rd: regn(rd), data: Word'(v)};
    cycle;
    wr <= '{default: NO_RegWrite};
  endtask

  task read4(input int a0, a1, a2, a3);
    raddr <= '{regn(a0), regn(a1), regn(a2), regn(a3)};
    #1;
  endtask

  initial begin
    cycle;

    // Fill x1..x31 with distinct values, alternating the write ports
    for (int r = 1; r <= 31; r++)
      write_reg(r % 2, r, 1000 + r);

    // Every register through every read port
    ok = 1;
    for (int r = 1; r <= 31; r++) begin
      read4(r, r, r, r);
      for (int p = 0; p < RF_READ_PORTS; p++)
        ok = ok && rdata[p] == Word'(1000 + r);
    end
    check(ok, "x1..x31 written by both write ports, read on all four read ports", fails);

    // Four different registers in the same cycle
    read4(3, 17, 30, 8);
    check(rdata[0] == 1003 && rdata[1] == 1017 && rdata[2] == 1030 && rdata[3] == 1008,
          "four different registers at once", fails);

    // x0 reads zero and is not written
    write_reg(0, 0, 77);
    write_reg(1, 0, 78);
    read4(0, 0, 0, 0);
    check(rdata[0] == 0 && rdata[1] == 0 && rdata[2] == 0 && rdata[3] == 0,
          "x0 reads zero after writes to it", fails);
    wr <= '{'{rd: regn(0), data: Word'(5)}, '{rd: regn(0), data: Word'(6)}};
    #1;
    check(rdata[0] == 0 && rdata[3] == 0, "x0 is not read through", fails);
    cycle;
    wr <= '{default: NO_RegWrite};

    // Two writes to different registers in one cycle
    wr <= '{'{rd: regn(4), data: Word'(44)}, '{rd: regn(5), data: Word'(55)}};
    cycle;
    wr <= '{default: NO_RegWrite};
    read4(4, 5, 4, 5);
    check(rdata[0] == 44 && rdata[1] == 55 && rdata[2] == 44 && rdata[3] == 55,
          "two writes in one cycle, different registers", fails);

    // Two writes to the same register: port 1 (the younger) wins
    wr <= '{'{rd: regn(6), data: Word'(60)}, '{rd: regn(6), data: Word'(61)}};
    read4(6, 6, 6, 6);
    check(rdata[0] == 61 && rdata[3] == 61, "same register: port 1 read through", fails);
    cycle;
    wr <= '{default: NO_RegWrite};
    #1;
    check(rdata[0] == 61 && rdata[1] == 61, "same register: port 1 stored", fails);

    // Read-through from each write port, on every read port, while the
    // other read ports still see stored values
    raddr <= '{regn(9), regn(7), regn(9), regn(10)};
    wr    <= '{'{rd: regn(9), data: Word'(90)}, NO_RegWrite};
    #1;
    check(rdata[0] == 90 && rdata[2] == 90 && rdata[1] == 1007 && rdata[3] == 1010,
          "read-through from write port 0", fails);
    cycle;
    raddr <= '{regn(11), regn(12), regn(12), regn(11)};
    wr    <= '{NO_RegWrite, '{rd: regn(12), data: Word'(120)}};
    #1;
    check(rdata[1] == 120 && rdata[2] == 120 && rdata[0] == 1011 && rdata[3] == 1011,
          "read-through from write port 1", fails);
    wr    <= '{'{rd: regn(11), data: Word'(110)}, '{rd: regn(12), data: Word'(120)}};
    #1;
    check(rdata[0] == 110 && rdata[1] == 120 && rdata[2] == 120 && rdata[3] == 110,
          "read-through from both write ports at once", fails);
    cycle;
    wr <= '{default: NO_RegWrite};
    read4(9, 11, 12, 1);
    check(rdata[0] == 90 && rdata[1] == 110 && rdata[2] == 120 && rdata[3] == 1001,
          "read-through values were also stored", fails);

    finish("regfile", fails);
    done = 1;
  end
endmodule
