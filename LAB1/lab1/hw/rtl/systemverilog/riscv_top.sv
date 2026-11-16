import riscv_lib::*;

// 5-stage RV32I core (IF, ID, EX, MEM, WB) with a dual-port scratchpad SRAM,
// an Avalon-MM slave for loading programs and controlling the core, and an
// Avalon-MM master for loads and stores outside the SRAM.
//
// The core (SRAM followed by the status register) is located at BaseAddress
// in the system; the Avalon slave sees word addresses relative to it.
// Execution starts at BaseAddress. Loads and stores with address bit 31
// clear go to the SRAM (which repeats through that half of the address
// space), those with bit 31 set go out through the master with bit 31
// cleared (the pipeline waits for them).
module riscv_top
  #( parameter int BaseAddress = 0,          // must be aligned to 2*MemBytes
     parameter int MemBytes    = 8192 )      // SRAM size, power of two
   ( input  logic                        clk,
     input  logic                        reset,
     input  logic [$clog2(MemBytes/4):0] avs_address,
     input  logic                        avs_read,
     input  logic                        avs_write,
     input  logic [31:0]                 avs_writedata,
     input  logic [3:0]                  avs_byteenable,
     output logic [31:0]                 avs_readdata,
     output logic                        avs_waitrequest,
     // Avalon-MM master
     output logic [31:0]                 avm_address,
     output logic                        avm_read,
     output logic                        avm_write,
     output logic [31:0]                 avm_writedata,
     output logic [3:0]                  avm_byteenable,
     input  logic [31:0]                 avm_readdata,
     input  logic                        avm_waitrequest );

  logic rst;                   // external or soft reset
  logic run;
  logic soft_reset;
  logic halt;

  // Pipeline registers / packets
  FetchPacket     fetched;
  ExecPacket      decoded;
  MemPacket       exec_to_mem;
  WritebackPacket mem_to_wb;
  RegWrite        regwrite;
  Redirect        redirect;

  // Hazard unit
  RegNr     id_rs1;
  RegNr     id_rs2;
  logic     stall;             // load-use
  Forward_t fwd_rs1;
  Forward_t fwd_rs2;
  logic     hold;              // external memory access in progress
  logic     fe_stall;          // fetch holds for either reason

  // SRAM ports
  Word        pc;
  Word        instr;           // scratchpad port A
  Word        readdata;        // scratchpad port B
  logic       d_req;
  logic       d_we;
  Word        d_addr;
  Word        d_wdata;
  logic [3:0] d_be;

  // synthesis translate_off
  initial begin
    if (2**$clog2(MemBytes) != MemBytes)
      $fatal(1, "MemBytes must be a power of two");
    if (BaseAddress % (2*MemBytes) != 0)
      $fatal(1, "BaseAddress must be aligned to 2*MemBytes");
  end
  // synthesis translate_on

  assign rst      = reset | soft_reset;
  assign fe_stall = stall | hold;

  fetch #(.BaseAddress(BaseAddress)) IF0
    (.clk(clk), .reset(rst), .run(run), .stall(fe_stall), .redirect(redirect),
     .pc(pc), .fetched(fetched));

  decode ID0
    (.clk(clk), .reset(rst), .fetched(fetched), .instr(instr), .flush(redirect.taken),
     .stall(stall), .hold(hold), .regwrite(regwrite), .decoded(decoded),
     .id_rs1(id_rs1), .id_rs2(id_rs2));

  execute EX0
    (.clk(clk), .reset(rst), .decoded(decoded), .regwrite(regwrite),
     .fwd_rs1(fwd_rs1), .fwd_rs2(fwd_rs2), .hold(hold),
     .mem(exec_to_mem), .redirect(redirect), .halt(halt));

  hazard HAZ0
    (.id_rs1(id_rs1), .id_rs2(id_rs2), .ex(decoded), .mem(exec_to_mem), .wb(regwrite),
     .stall(stall), .fwd_rs1(fwd_rs1), .fwd_rs2(fwd_rs2));

  memory MEM0
    (.clk(clk), .reset(rst), .mem(exec_to_mem), .wb(mem_to_wb), .hold(hold),
     .d_req(d_req), .d_we(d_we), .d_addr(d_addr), .d_wdata(d_wdata), .d_be(d_be),
     .avm_address(avm_address), .avm_read(avm_read), .avm_write(avm_write),
     .avm_writedata(avm_writedata), .avm_byteenable(avm_byteenable),
     .avm_readdata(avm_readdata), .avm_waitrequest(avm_waitrequest));

  writeback WB0
    (.clk(clk), .hold(hold), .wb(mem_to_wb), .readdata(readdata), .regwrite(regwrite));

  scratchpad #(.MemBytes(MemBytes)) RAM0
    (.clk(clk), .reset(reset),
     .i_addr(pc), .instr(instr),
     .d_req(d_req), .d_we(d_we), .d_addr(d_addr), .d_wdata(d_wdata), .d_be(d_be),
     .readdata(readdata),
     .run(run), .soft_reset(soft_reset), .halt(halt),
     .avs_address(avs_address), .avs_read(avs_read), .avs_write(avs_write),
     .avs_writedata(avs_writedata), .avs_byteenable(avs_byteenable),
     .avs_readdata(avs_readdata), .avs_waitrequest(avs_waitrequest));

endmodule
