import riscv_lib::*;
import unit_lib::*;

// Unit test for the memory stage (Lab 1, Assignment 1.2), with the slot 1
// bypass of Lab 2, Assignment 1.7.
module memory_tb;
  logic           clk = 0;
  logic           reset = 1;
  MemPacket       mem = NOP_Mem;
  WritebackPacket wb;
  logic           hold;
  logic           d_req, d_we;
  Word            d_addr, d_wdata;
  logic [3:0]     d_be;
  logic [31:0]    avm_address;
  logic           avm_read;
  logic           avm_write;
  logic [31:0]    avm_writedata;
  logic [3:0]     avm_byteenable;
  logic [31:0]    avm_readdata = 32'hCAFEBABE;
  logic           avm_waitrequest = 0;
  bit             done = 0;
  MemPacket       mem1 = NOP_Mem;                    // slot 1 (Lab 2)
  WritebackPacket wb1;
  int             fails = 0;

  function automatic MemPacket pkt(input Word addr, data, input Funct3 f3, input logic rd, wr, input int rdn);
    return '{result: addr, data: data, funct3: f3, mem_rd: rd, mem_wr: wr, rd: regn(rdn)};
  endfunction

  initial while (!done) #5 clk = ~clk;

  memory DUT
    (.clk(clk), .reset(reset), .mem(mem), .wb(wb), .hold(hold),
     .d_req(d_req), .d_we(d_we), .d_addr(d_addr), .d_wdata(d_wdata), .d_be(d_be),
     .avm_address(avm_address), .avm_read(avm_read), .avm_write(avm_write),
     .avm_writedata(avm_writedata), .avm_byteenable(avm_byteenable),
     .avm_readdata(avm_readdata), .avm_waitrequest(avm_waitrequest),
     .mem1(mem1), .wb1(wb1));

  task cycle;
    @(posedge clk); #1;
  endtask

  initial begin
    cycle;
    reset <= 0;
    cycle;
    check(wb.rd == 0 && wb.mem_rd == 0, "reset: NOP packet", fails);
    check(d_req == 0 && avm_read == 0 && avm_write == 0 && hold == 0, "idle: no access", fails);

    // ALU result passes through
    mem <= pkt(32'h00001234, 32'h00000000, 3'b000, 0, 0, 7);
    #1;
    check(d_req == 0 && avm_read == 0 && avm_write == 0, "alu op: no memory access", fails);
    cycle;
    check(wb.result == 32'h00001234 && wb.rd == 7 && wb.mem_rd == 0 && wb.ext == 0, "alu op: packet", fails);

    // SRAM word store
    mem <= pkt(32'h00001000, 32'hAABBCCDD, 3'b010, 0, 1, 0);
    #1;
    check(d_req == 1 && d_we == 1 && d_addr == 32'h00001000, "sw: SRAM write", fails);
    check(d_wdata == 32'hAABBCCDD && d_be == 4'b1111, "sw: data and byte enables", fails);
    check(avm_write == 0 && avm_read == 0 && hold == 0, "sw: nothing on the master", fails);

    // Byte and halfword stores: data moved to the right lanes
    mem <= pkt(32'h00001001, 32'h000000DD, 3'b000, 0, 1, 0);
    #1;
    check(d_be == 4'b0010 && d_wdata[15:8] == 8'hDD, "sb offset 1", fails);
    mem <= pkt(32'h00001003, 32'h000000DD, 3'b000, 0, 1, 0);
    #1;
    check(d_be == 4'b1000 && d_wdata[31:24] == 8'hDD, "sb offset 3", fails);
    mem <= pkt(32'h00001002, 32'h0000CCDD, 3'b001, 0, 1, 0);
    #1;
    check(d_be == 4'b1100 && d_wdata[31:16] == 16'hCCDD, "sh offset 2", fails);
    mem <= pkt(32'h00001000, 32'h0000CCDD, 3'b001, 0, 1, 0);
    #1;
    check(d_be == 4'b0011 && d_wdata[15:0] == 16'hCCDD, "sh offset 0", fails);

    // SRAM load: request now, packet tells writeback to take SRAM data
    mem <= pkt(32'h00001802, 32'h00000000, 3'b101, 1, 0, 9);
    #1;
    check(d_req == 1 && d_we == 0 && d_addr == 32'h00001802, "lhu: SRAM read", fails);
    cycle;
    check(wb.mem_rd == 1 && wb.ext == 0 && wb.funct3 == 3'b101 && wb.rd == 9, "lhu: packet", fails);
    check(wb.result == 32'h00001802, "lhu: address kept for alignment", fails);

    // Address bit 31 clear: SRAM even far above its size (wrap)
    mem <= pkt(32'h40001000, 32'h00000000, 3'b010, 1, 0, 9);
    #1;
    check(d_req == 1 && avm_read == 0, "bit 31 clear: SRAM", fails);

    // External load with wait states
    mem <= pkt(32'h80000010, 32'h00000000, 3'b010, 1, 0, 10);
    avm_waitrequest <= 1;
    #1;
    check(d_req == 0, "external: not on the SRAM port", fails);
    check(avm_read == 1 && avm_write == 0, "external lw: read", fails);
    check(avm_address == 32'h00000010 && avm_byteenable == 4'b1111, "external lw: system address (bit 31 cleared)", fails);
    check(hold == 1, "external lw: hold while waitrequest", fails);
    cycle;
    check(wb.rd == 9, "hold: MEM/WB register unchanged", fails);
    cycle;
    check(wb.rd == 9 && hold == 1, "hold: still waiting", fails);
    avm_waitrequest <= 0;
    avm_readdata    <= 32'h0BADF00D;
    #1;
    check(hold == 0, "accepted: hold released", fails);
    cycle;
    check(wb.ext == 1 && wb.data == 32'h0BADF00D && wb.rd == 10 && wb.mem_rd == 1, "external lw: data captured", fails);

    // External byte store
    mem <= pkt(32'h80000021, 32'h00000055, 3'b000, 0, 1, 0);
    #1;
    check(avm_write == 1 && avm_read == 0 && d_req == 0, "external sb: write", fails);
    check(avm_address == 32'h00000020 && avm_byteenable == 4'b0010, "external sb: word address, byte enable", fails);
    check(avm_writedata[15:8] == 8'h55, "external sb: data lane", fails);
    avm_waitrequest <= 1;
    #1;
    check(hold == 1, "external sb: hold", fails);
    avm_waitrequest <= 0;
    #1;
    check(hold == 0, "external sb: done", fails);

    // waitrequest without an external access must not hold the pipeline
    mem <= pkt(32'h00001000, 32'h00000000, 3'b010, 1, 0, 1);
    avm_waitrequest <= 1;
    #1;
    check(hold == 0, "SRAM access ignores waitrequest", fails);
    avm_waitrequest <= 0;

    //---------------------------------------------------------------------
    // Slot 1 (Lab 2, Assignment 1.7): the ALU result bypasses memory
    //---------------------------------------------------------------------
    mem  <= NOP_Mem;
    mem1 <= pkt(32'h80ABCDEF, 32'h12345678, 3'b010, 0, 0, 7);   // bit 31 set: still no access
    #1;
    check(d_req == 0 && avm_read == 0 && avm_write == 0 && hold == 0, "slot 1: no memory access", fails);
    cycle;
    check(wb1.result == 32'h80ABCDEF && wb1.rd == 7, "slot 1: result and rd in its MEM/WB register", fails);
    check(wb1.mem_rd == 0 && wb1.ext == 0, "slot 1: never a load", fails);

    // Both slots in the same cycle: slot 0 uses the SRAM port, slot 1 passes
    mem  <= pkt(32'h00000100, 32'h00000042, 3'b010, 0, 1, 0);
    mem1 <= pkt(32'h00000005, 32'h00000000, 3'b000, 0, 0, 3);
    #1;
    check(d_req == 1 && d_we == 1 && d_addr == 32'h00000100 && d_wdata == 32'h00000042,
          "slot 0 store not disturbed by slot 1", fails);
    cycle;
    check(wb1.result == 32'h00000005 && wb1.rd == 3, "slot 1 next to a store", fails);

    // An external access of slot 0 holds slot 1 too
    mem  <= pkt(32'h80000010, 32'h00000000, 3'b010, 1, 0, 10);
    mem1 <= pkt(32'h00000099, 32'h00000000, 3'b000, 0, 0, 8);
    avm_waitrequest <= 1;
    #1;
    check(hold == 1, "slot 0 external: hold", fails);
    cycle;
    check(wb1.result == 32'h00000005 && wb1.rd == 3, "hold: slot 1 MEM/WB register unchanged", fails);
    avm_waitrequest <= 0;
    avm_readdata    <= 32'h0BADF00D;
    cycle;
    check(wb1.result == 32'h00000099 && wb1.rd == 8, "accepted: slot 1 moves on with slot 0", fails);
    check(wb.rd == 10 && wb.data == 32'h0BADF00D, "accepted: slot 0 load data", fails);

    // Reset
    reset <= 1;
    cycle;
    reset <= 0;
    check(wb1.rd == 0, "reset: slot 1 bubble", fails);

    finish("memory", fails);
    done = 1;
  end
endmodule
