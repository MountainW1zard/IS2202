import riscv_lib::*;

// Dual-port SRAM of MemBytes bytes plus the core status register.
//
// Port A is read-only and belongs to the fetch stage: an instruction every
// cycle, never stalled. Port B is shared by the memory stage and the
// Avalon-MM slave (host): the memory stage can never be stalled, so it has
// priority and the host is held off with waitrequest.
//
// Avalon word address map (relative to the base address of the core):
//   0 .. MemWords-1 : SRAM (read latency 1)
//   MemWords        : status register
//                       write: bit 0 = run, bit 1 = reset the core
//                       read:  bit 0 = run
module scratchpad
  #( parameter int MemBytes = 8192 )
   ( input  logic                          clk,
     input  logic                          reset,
     // Port A: instruction fetch (read only)
     input  Word                           i_addr,
     output InstrPair                      instr,        // one cycle after i_addr
     // Port B: data port from the memory stage (priority over the host)
     input  logic                          d_req,
     input  logic                          d_we,
     input  Word                           d_addr,
     input  Word                           d_wdata,
     input  logic [3:0]                    d_be,
     // Port B read data, one cycle after the request (memory stage / host)
     output Word                           readdata,
     // Core control (status register)
     output logic                          run,
     output logic                          soft_reset,
     input  logic                          halt,
     // Avalon-MM slave (read latency 1)
     input  logic [$clog2(MemBytes/4):0]   avs_address,
     input  logic                          avs_read,
     input  logic                          avs_write,
     input  logic [31:0]                   avs_writedata,
     input  logic [3:0]                    avs_byteenable,
     output logic [31:0]                   avs_readdata,
     output logic                          avs_waitrequest );

  localparam int MemWords    = MemBytes/4;
  localparam int WordBits    = $clog2(MemWords);   // word address bits
  localparam int AvsAddrBits = WordBits+1;         // + status register select

  // Q_I MODDED FOR 1.2
  logic [63:0] q_i;            // port A read data, one cycle later
  logic [31:0] q;              // port B read data, one cycle later
  // Added for 1.2
  logic [31:0] q_0;
  logic [31:0] q_1;
  logic bank_sel;

  // Selected port
  logic [WordBits-1:0] addr;   // word address
  logic                we;
  logic [3:0]          be;
  Word                 wdata;

  // Avalon decode
  logic avs_ram;               // SRAM access requested
  logic avs_status;            // status register selected

  // Status register
  logic        run_reg = 1'b0;
  logic [31:0] status_q;
  logic        status_sel;     // last Avalon read was the status register

  assign avs_status = avs_address[AvsAddrBits-1];
  assign avs_ram    = (avs_read | avs_write) & ~avs_status;

  //---------------------------- Port B arbitration --------------------------
  assign avs_waitrequest = avs_ram & d_req;

  // Only the low address bits index the SRAM (it repeats through the
  // address space), both for the core and for the host.
  assign addr  = d_req ? d_addr[WordBits+1:2] : avs_address[WordBits-1:0];
  assign we    = d_req ? d_we    : (avs_write & avs_ram);
  assign be    = d_req ? d_be    : avs_byteenable;
  assign wdata = d_req ? d_wdata : avs_writedata;

  //---------------------------- RAM -----------------------------------------
  // One true dual-port RAM per byte lane: port B reads and writes, port A
  // only reads. A fetch of a word being written in the same cycle returns
  // old data; the FENCE.I flush makes sure code never relies on that.
  genvar i;
  generate
    for (i = 0; i < 4; i = i + 1) begin : LANES
      // MODDED FOR 1.2
      logic [7:0] lane_0 [0:(MemWords / 2) - 1];
      logic [7:0] lane_1 [0:(MemWords / 2) - 1];
      integer k;
      initial for (k = 0; k < MemWords / 2; k = k + 1) begin
        lane_0[k] = '0;
        lane_1[k] = '0;
      end

      always @(posedge clk) begin : PORT_B
        if (we && be[i])
          if (addr[0])
            lane_1[addr[WordBits-1:1]] <= wdata[8*i +: 8];
          else
            lane_0[addr[WordBits-1:1]] <= wdata[8*i +: 8];
        q_0[8*i +: 8] <= lane_0[addr[WordBits-1:1]];
        q_1[8*i +: 8] <= lane_1[addr[WordBits-1:1]];
      end

      always @(posedge clk) begin : PORT_A
        q_i[(32 + 8*i) +: 8] <= lane_1[i_addr[WordBits+1:3]];
        q_i[8*i +: 8] <= lane_0[i_addr[WordBits+1:3]];
      end
    end
  endgenerate

  // Save which bank to use for next cycle
  always @(posedge clk) begin : PORT_B_SEL
    bank_sel <= addr[0];
  end

  always_comb  begin
    q = bank_sel ? q_1 : q_0;
  end



  assign instr    = q_i;
  assign readdata = q;

  //---------------------------- Status register -----------------------------
  always_ff @(posedge clk) begin
    soft_reset <= 1'b0;
    if (reset)
      run_reg <= 1'b0;
    else begin
      if (avs_write && avs_status) begin
        run_reg    <= avs_writedata[0];
        soft_reset <= avs_writedata[1];
      end
      if (halt)
        run_reg <= 1'b0;
    end

    // Registered status read (same latency as the SRAM)
    status_q   <= {31'b0, run_reg};
    status_sel <= avs_read & avs_status;
  end

  assign run = run_reg;

  assign avs_readdata = status_sel ? status_q : q;

endmodule
