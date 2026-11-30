import riscv_lib::*;
import unit_lib::*;

// Unit test for the writeback stage (Lab 1, Assignment 1.6), with slot 1
// of Lab 2, Assignment 1.8.
module writeback_tb;
  logic           clk = 0;
  logic           hold = 0;
  WritebackPacket wb = NOP_Wb;
  Word            readdata = '0;
  WritebackPacket wb1 = NOP_Wb;         // slot 1 (Lab 2)
  RegWrite        regwrite1;
  RegWrite        regwrite;
  bit             done = 0;
  int             fails = 0;

  function automatic WritebackPacket pkt(input Word addr, input Funct3 f3, input logic rd, input int rdn,
                                         input logic ext = 1'b0, input Word data = 32'h00000000);
    return '{result: addr, data: data, ext: ext, funct3: f3, mem_rd: rd, rd: regn(rdn)};
  endfunction

  initial while (!done) #5 clk = ~clk;

  writeback DUT
    (.clk(clk), .hold(hold), .wb(wb), .readdata(readdata), .wb1(wb1),
     .regwrite1(regwrite1), .regwrite(regwrite));

  task load(input string name, input Word addr, input Funct3 f3, input Word data, input Word expected);
    string got;
    wb       <= pkt(addr, f3, 1'b1, 4);
    readdata <= data;
    #1;
    got = $sformatf("%h", regwrite.data);
    check(regwrite.data == expected, {name, ": got ", got.toupper()}, fails);
    check(regwrite.rd == 4, {name, ": rd"}, fails);
  endtask

  initial begin
    @(posedge clk);

    // ALU result
    wb <= pkt(32'h00001234, 3'b000, 1'b0, 3);
    readdata <= 32'hFFFFFFFF;
    #1;
    check(regwrite.data == 32'h00001234 && regwrite.rd == 3, "alu result passes through", fails);

    // Loads from the SRAM port, all widths and offsets
    load("lw",    32'h00001000, 3'b010, 32'h12345678, 32'h12345678);
    load("lb 0",  32'h00001000, 3'b000, 32'h12345678, 32'h00000078);
    load("lb 1",  32'h00001001, 3'b000, 32'h12345678, 32'h00000056);
    load("lb 3 negative", 32'h00001003, 3'b000, 32'h82345678, 32'hFFFFFF82);
    load("lbu 3", 32'h00001003, 3'b100, 32'h82345678, 32'h00000082);
    load("lh 0",  32'h00001000, 3'b001, 32'h12345678, 32'h00005678);
    load("lh 2",  32'h00001002, 3'b001, 32'h12345678, 32'h00001234);
    load("lh 2 negative", 32'h00001002, 3'b001, 32'h92345678, 32'hFFFF9234);
    load("lhu 2", 32'h00001002, 3'b101, 32'h92345678, 32'h00009234);

    // External load: data comes from the packet, not the SRAM port
    wb <= pkt(32'h80000001, 3'b000, 1'b1, 5, 1'b1, 32'h0000C300);
    readdata <= 32'hFFFFFFFF;
    #1;
    check(regwrite.data == 32'hFFFFFFC3 && regwrite.rd == 5, "external lb: packet data, sign extended", fails);

    // Hold: SRAM data seen in the first cycle is kept while the pipeline holds
    wb <= pkt(32'h00001000, 3'b010, 1'b1, 6);
    readdata <= 32'h11111111;
    hold <= 1;
    #1;
    check(regwrite.data == 32'h11111111, "hold cycle 1: live data", fails);
    @(posedge clk);
    readdata <= 32'h22222222;             // port has moved on
    #1;
    check(regwrite.data == 32'h11111111, "hold cycle 2: kept data", fails);
    @(posedge clk);
    readdata <= 32'h33333333;
    #1;
    check(regwrite.data == 32'h11111111, "hold cycle 3: kept data", fails);
    // The access is accepted: hold drops during this cycle, the pipeline
    // advances at its end, so this cycle still belongs to the held instruction
    @(posedge clk);
    hold <= 0;
    readdata <= 32'h44444444;
    #1;
    check(regwrite.data == 32'h11111111, "accept cycle: still the kept data", fails);
    @(posedge clk);
    readdata <= 32'h55555555;
    #1;
    check(regwrite.data == 32'h55555555, "no hold: live data again", fails);

    //---------------------------------------------------------------------
    // Slot 1 (Lab 2, Assignment 1.8): its ALU result to write port 1
    //---------------------------------------------------------------------
    wb1 <= '{result: 32'h00000077, data: 32'hDEADBEEF, ext: 1'b0, funct3: 3'b010,
             mem_rd: 1'b0, rd: regn(9)};
    wb  <= pkt(32'h00001002, 3'b001, 1'b1, 4);           // slot 0: lh at the same time
    readdata <= 32'h92345678;
    #1;
    check(regwrite1.rd == 9 && regwrite1.data == 32'h00000077, "slot 1: result to write port 1", fails);
    check(regwrite.rd == 4 && regwrite.data == 32'hFFFF9234, "slot 0 load next to slot 1", fails);
    wb  <= pkt(32'h00000123, 3'b000, 1'b0, 4);           // slot 0: ALU result
    wb1.result <= 32'h00000456;
    #1;
    check(regwrite.data == 32'h00000123 && regwrite1.data == 32'h00000456, "both slots ALU results", fails);
    wb1.rd <= regn(0);
    #1;
    check(regwrite1.rd == 0, "slot 1 bubble: no write", fails);

    finish("writeback", fails);
    done = 1;
  end
endmodule
