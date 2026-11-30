import riscv_lib::*;

// Memory stage: addresses with bit 31 clear go to the shared SRAM
// (synchronous, data returned in the writeback cycle; only the low address
// bits are used, so the SRAM repeats through that half of the address
// space). Addresses with bit 31 set go out through the Avalon-MM master
// with bit 31 cleared, so core address 0x80000000 + X is system address X,
// even if the system routes it back to this core. The master may take
// any number of cycles, so 'hold' freezes the pipeline until the access is
// accepted; read data is captured into the MEM/WB register in that cycle.
module memory
   ( input  logic           clk,
     input  logic           reset,
     input  MemPacket       mem,
     output WritebackPacket wb,
     output logic           hold,            // waiting for an external access
     // SRAM data port
     output logic           d_req,
     output logic           d_we,
     output Word            d_addr,
     output Word            d_wdata,
     output logic [3:0]     d_be,
     // Avalon-MM master for everything outside the SRAM
     output logic [31:0]    avm_address,
     output logic           avm_read,
     output logic           avm_write,
     output logic [31:0]    avm_writedata,
     output logic [3:0]     avm_byteenable,
     input  logic [31:0]    avm_readdata,
     input  logic           avm_waitrequest,

     // Slot 1
     input MemPacket mem1,
     output WritebackPacket wb1
   );

  logic [1:0] width, offset;
  logic       internal;     // address is in the SRAM
  logic       req;          // any memory access
  logic       ext_req;      // access through the master
  logic       wait_ext;
  Word        wdata;
  logic [3:0] be;

  assign width    = mem.funct3[1:0];
  assign offset   = mem.result[1:0];

  assign internal = ~mem.result[31];
  assign req      = mem.mem_rd | mem.mem_wr;
  assign ext_req  = req & ~internal;
  assign wait_ext = ext_req & avm_waitrequest;
  assign hold     = wait_ext;

  // Place the store data in the right byte lanes
  assign wdata = mem.data << (8 * offset);

  // TODO (Assignment 1.2): byte enables for bytes (any offset), halfwords
  // (offset 0 and 2) and words. Only an aligned halfword is handled so far.
  always_comb begin
    if(width == memHALF && offset == 2'b00)       be = 4'b0011;
    else if(width == memHALF && offset == 2'b10)  be = 4'b1100;
    else if(width == memBYTE)                     be = 4'b0001 << offset;
    else if(width == memWORD)                     be = 4'b1111;
    else                                          be = 4'b0000;
    //if (width == memHALF && offset == 2'b00) be = 4'b0011 << {offset[1:1], 0'b0};
    //else if(width == memBYTE && 
    //else                                     be = 4'b0000;
  end

  //---------------------------- SRAM port -----------------------------------
  assign d_req   = req & internal;
  assign d_we    = mem.mem_wr;
  assign d_addr  = mem.result;
  assign d_wdata = wdata;
  assign d_be    = be;

  //---------------------------- Avalon master -------------------------------
  // TODO (Assignment 1.2): drive the master for accesses outside the SRAM
  // (ext_req): the word-aligned address with bit 31 cleared, read and write
  // strobes, the lane-aligned store data and the byte enables.
  // internal: ~mem.result[31]; high when the address is in internal SRAM.
  // req: high when load or store
  // ext_req = req & ~internal;
  // Look up wait_ext and hold
  assign avm_address    = {1'b0, mem.result[30:2], 2'b00}; 
  assign avm_read       = mem.mem_rd & ext_req;
  assign avm_write      = mem.mem_wr & ext_req;
  assign avm_writedata  = wdata;
  assign avm_byteenable = be;

  //---------------------------- MEM/WB register -----------------------------
  always_ff @(posedge clk) begin
    if (reset) begin
      wb <= NOP_Wb;
      wb1 <= NOP_Wb;
    end
    else if (!wait_ext) begin
      wb.result <= mem.result;
      wb.data   <= avm_readdata;
      wb.ext    <= ext_req;
      wb.funct3 <= mem.funct3;
      wb.mem_rd <= mem.mem_rd;
      wb.rd     <= mem.rd;
      //
      wb1.result <= mem1.result;
      wb1.data   <= '0;
      wb1.ext    <= 1'b0;
      wb1.funct3 <= '0;
      wb1.mem_rd <= 1'b0;
      wb1.rd     <= mem1.rd;
    end
  end

endmodule
