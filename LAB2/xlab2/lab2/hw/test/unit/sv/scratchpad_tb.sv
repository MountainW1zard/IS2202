import riscv_lib::*;
import unit_lib::*;

// Unit test for the scratchpad: SRAM, port arbitration, Avalon slave and
// status register (Assignment 1.7).
module scratchpad_tb;
  localparam int MemBytes = 8192;
  localparam int AW       = $clog2(MemBytes/4) + 1;

  logic          clk = 0;
  logic          reset = 1;
  Word           i_addr = '0;
  InstrPair      instr;
  logic          d_req = 0, d_we = 0;
  Word           d_addr = '0, d_wdata = '0;
  logic [3:0]    d_be = 4'b1111;
  Word           readdata;
  logic          run, soft_reset;
  logic          halt = 0;
  logic [AW-1:0] avs_address = '0;
  logic          avs_read = 0;
  logic          avs_write = 0;
  logic [31:0]   avs_writedata = '0;
  logic [3:0]    avs_byteenable = 4'b1111;
  logic [31:0]   avs_readdata;
  logic          avs_waitrequest;
  bit            done = 0;
  int            fails = 0;
  logic [31:0]   v;

  initial while (!done) #5 clk = ~clk;

  scratchpad #(.MemBytes(MemBytes)) DUT
    (.clk(clk), .reset(reset), .i_addr(i_addr), .instr(instr),
     .d_req(d_req), .d_we(d_we), .d_addr(d_addr), .d_wdata(d_wdata), .d_be(d_be), .readdata(readdata),
     .run(run), .soft_reset(soft_reset), .halt(halt),
     .avs_address(avs_address), .avs_read(avs_read), .avs_write(avs_write), .avs_writedata(avs_writedata),
     .avs_byteenable(avs_byteenable), .avs_readdata(avs_readdata), .avs_waitrequest(avs_waitrequest));

  task cycle;
    @(posedge clk); #1;
  endtask

  task avs_wr(input int wadr, input logic [31:0] value, input logic [3:0] be = 4'b1111);
    avs_address    <= AW'(wadr);
    avs_writedata  <= value;
    avs_byteenable <= be;
    avs_write      <= 1;
    #1;
    do @(posedge clk); while (avs_waitrequest !== 1'b0);
    #1;
    avs_write <= 0;
  endtask

  task avs_rd(input int wadr, output logic [31:0] value);
    avs_address <= AW'(wadr);
    avs_read    <= 1;
    #1;
    do @(posedge clk); while (avs_waitrequest !== 1'b0);
    #1;
    avs_read <= 0;
    @(negedge clk);
    value = avs_readdata;
  endtask

  initial begin
    cycle;
    reset <= 0;
    cycle;
    check(run == 0 && soft_reset == 0, "reset: stopped", fails);
    check(avs_waitrequest == 0, "idle: no wait", fails);

    // Avalon writes and reads of the SRAM (read latency 1)
    avs_wr(0, 32'h11111111);
    avs_wr(1, 32'h22222222);
    avs_wr(MemBytes/4 - 1, 32'h33333333);
    avs_rd(0, v); check(v == 32'h11111111, "avalon read word 0", fails);
    avs_rd(1, v); check(v == 32'h22222222, "avalon read word 1", fails);
    avs_rd(MemBytes/4 - 1, v); check(v == 32'h33333333, "avalon read last word", fails);
    avs_wr(1, 32'h000000AA, 4'b0001);
    avs_rd(1, v); check(v == 32'h222222AA, "avalon byte enable", fails);

    // Port A: the aligned block of two words one cycle after the address
    // (word 0 in slot 0, word 1 in slot 1), whatever bit 2 of the address
    i_addr <= 32'h00000004;
    cycle;
    check(instr == 64'h222222AA_11111111, "fetch block 0 (odd word address)", fails);
    i_addr <= 32'h00000000;
    cycle;
    check(instr == 64'h222222AA_11111111, "fetch block 0 (even word address)", fails);
    i_addr <= Word'(MemBytes - 8);
    cycle;
    check(instr[63:32] == 32'h33333333, "fetch the last block (last word in slot 1)", fails);

    // Port B: data write then read, while port A keeps fetching
    d_req <= 1; d_we <= 1; d_addr <= 32'h00000008; d_wdata <= 32'h44444444; d_be <= 4'b1111;
    i_addr <= 32'h00000004;
    cycle;
    check(instr == 64'h222222AA_11111111, "fetch during a data write", fails);
    d_we <= 0;                            // read back on the data port
    cycle;
    check(readdata == 32'h44444444, "data write then read", fails);
    check(instr == 64'h222222AA_11111111, "fetch during a data read", fails);
    d_req <= 0;
    d_req <= 1; d_we <= 1; d_addr <= 32'h0000000C; d_wdata <= 32'h55555555; d_be <= 4'b1111;
    cycle;                                // odd word: bank 1
    d_we <= 0; d_addr <= 32'h00000008;    // read back both banks on the data port
    cycle;
    check(readdata == 32'h44444444, "data read, even word (bank 0)", fails);
    d_addr <= 32'h0000000C;
    cycle;
    check(readdata == 32'h55555555, "data read, odd word (bank 1)", fails);
    d_req <= 0;
    i_addr <= 32'h00000008;
    cycle;
    check(instr == 64'h55555555_44444444, "fetch sees the written words", fails);

    // Data port has priority over Avalon (waitrequest); fetch is unaffected
    avs_address <= AW'(2);
    avs_read <= 1;
    #1;
    check(avs_waitrequest == 0, "avalon alone: no wait", fails);
    d_req <= 1;
    #1;
    check(avs_waitrequest == 1, "data + avalon: avalon waits", fails);
    d_req <= 0;
    cycle;
    avs_read <= 0;
    @(negedge clk);
    check(avs_readdata == 32'h44444444, "avalon read after wait", fails);
    @(posedge clk);

    // Status register: start, read back, stop by halt, soft reset
    avs_wr(MemBytes/4, 32'h00000001);
    check(run == 1, "status write: run", fails);
    avs_rd(MemBytes/4, v); check(v[0] == 1, "status read: running", fails);
    avs_rd(0, v); check(v == 32'h11111111, "status write did not touch the SRAM", fails);
    halt <= 1;
    cycle;
    halt <= 0;
    check(run == 0, "halt stops the core", fails);
    avs_rd(MemBytes/4, v); check(v[0] == 0, "status read: stopped", fails);
    avs_address <= AW'(MemBytes/4);
    avs_writedata <= 32'h00000003;
    avs_write <= 1;
    cycle;
    avs_write <= 0;
    check(run == 1 && soft_reset == 1, "status write: run + reset pulse", fails);
    cycle;
    check(soft_reset == 0, "reset pulse is one cycle", fails);
    avs_wr(MemBytes/4, 32'h00000000);
    check(run == 0, "status write: stop", fails);

    finish("scratchpad", fails);
    done = 1;
  end
endmodule
