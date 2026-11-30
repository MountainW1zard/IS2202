import riscv_lib::*;

// Testbench acting as the Avalon master: loads a program into the SRAM,
// starts the core, waits for it to stop (EBREAK) and checks the result
// (SystemVerilog version of riscv_tb.vhdl, used with make HDL=sv).
//
// TestMode "pairs":  compares the (actual, expected) pairs left in memory
//                    by test/test.S.
// TestMode "tohost": riscv-tests convention, reads the 'tohost' word in the
//                    last 16 bytes of the SRAM: 1 = pass, else testnum*2+1.
// TestMode "bench":  prints the 'tohost' word as RESULT and the pipeline
//                    statistics as STATS (instructions, cycles, stall sources).
module riscv_tb
  #( parameter string HexFile     = "test/test.hex",
     parameter string TestMode    = "pairs",
     parameter int    Trace       = 0,          // 1: print every executed instruction
     parameter int    ExtWait     = 3,          // external slave: wait states cycle 0..ExtWait
     parameter int    BaseAddress = 0,
     parameter int    MemBytes    = 8192,
     parameter int    HartId      = 0 );        // mhartid of the core

  localparam int AvsAddrBits = $clog2(MemBytes/4) + 1;
  localparam int ResultBase  = BaseAddress + 32'h1400;   // first (actual, expected) pair
  localparam int PointerAdr  = BaseAddress + 32'h1FFC;   // program stores final pointer here
  localparam int StatusAdr   = BaseAddress + MemBytes;   // status register (byte address)
  localparam int ToHostAdr   = BaseAddress + MemBytes - 16;
  localparam int Period      = 10;                       // ns

  logic                   clk = 0;
  logic                   reset = 1;
  logic [AvsAddrBits-1:0] avs_address = '0;
  logic                   avs_read = 0;
  logic                   avs_write = 0;
  logic [31:0]            avs_writedata = '0;
  logic [3:0]             avs_byteenable = 4'b1111;
  logic [31:0]            avs_readdata;
  logic                   avs_waitrequest;

  // Avalon master side: a small external memory at system address ExtBase
  // (core address 0x80000000 + ExtBase) with 0..3 wait states per access.
  localparam logic [31:0] ExtBase = 32'h00000000;
  logic [31:0] ext_mem [0:63];
  logic [31:0] avm_address;
  logic        avm_read;
  logic        avm_write;
  logic [31:0] avm_writedata;
  logic [3:0]  avm_byteenable;
  logic [31:0] avm_readdata;
  logic        avm_waitrequest;
  int          ext_wait = 2;                 // wait states left
  int          ext_pattern = 0;              // wait states of the next access
  int          ext_accesses = 0;
  logic [31:0] leds_q = '0;

  bit done = 0;

  // Pipeline statistics, counted while the core runs
  int st_cycles  = 0;    // clock cycles with run = 1
  int st_instr   = 0;    // instructions leaving the execute stage
  int st_loaduse = 0;    // load-use stall cycles
  int st_branch  = 0;    // taken branches/jumps (3 bubbles each)
  int st_extwait = 0;    // cycles waiting for the Avalon master
  int st_pairs   = 0;    // instruction pairs the pre-decode rule allows

  initial while (!done) #(Period/2) clk = ~clk;

  riscv_top #(.BaseAddress(BaseAddress), .MemBytes(MemBytes), .HartId(HartId)) DUT
    (.clk(clk), .reset(reset),
     .avs_address(avs_address), .avs_read(avs_read), .avs_write(avs_write),
     .avs_writedata(avs_writedata), .avs_byteenable(avs_byteenable),
     .avs_readdata(avs_readdata), .avs_waitrequest(avs_waitrequest),
     .avm_address(avm_address), .avm_read(avm_read), .avm_write(avm_write),
     .avm_writedata(avm_writedata), .avm_byteenable(avm_byteenable),
     .avm_readdata(avm_readdata), .avm_waitrequest(avm_waitrequest));

  //---------------------------- External slave model ------------------------
  // 64 words of memory at ExtBase, plus a few board peripherals at their
  // system addresses so that the example programs run: LEDs (0x04000000),
  // the JTAG UART (0x04000040 data, 0x04000044 control: always write space)
  // and the hex displays (0x04000050..0xA0, ignored).
  initial for (int i = 0; i < 64; i++) ext_mem[i] = '0;

  assign avm_waitrequest = (ext_wait != 0);
  always_comb begin
    if      (avm_address == 32'h04000000)      avm_readdata = leds_q;
    else if (avm_address == 32'h04000044)      avm_readdata = 32'hFFFF0000;
    else if (avm_address[31:8] == 24'h040000)  avm_readdata = 32'h00000000;
    else                                       avm_readdata = ext_mem[avm_address[7:2]];
  end

  logic [31:0] prev_adr, prev_data;
  logic [3:0]  prev_be;
  logic [1:0]  prev_rw;
  bit          pending = 0;

  always @(posedge clk) begin
    if ((avm_read || avm_write) && avm_address[31:8] == 24'h040000) begin
      if (avm_write && ext_wait == 0) begin
        if (avm_address == 32'h04000000)
          leds_q <= avm_writedata;
        else if (avm_address == 32'h04000040)
          $write("%c", avm_writedata[7:0]);
      end
    end
    if (avm_read || avm_write) begin
      if (!(avm_address[31:8] == ExtBase[31:8] || avm_address[31:8] == 24'h040000))
        $error("External access outside the model: %08h", avm_address);
      if (avm_read == avm_write)
        $error("Read and write at the same time");

      // A master must keep its signals stable while waitrequest is high
      if (pending) begin
        if (!(avm_address == prev_adr && avm_byteenable == prev_be &&
              {avm_read, avm_write} == prev_rw &&
              (!avm_write || avm_writedata == prev_data)))
          $error("Master changed signals during waitrequest");
      end
      prev_adr  = avm_address; prev_be   = avm_byteenable;
      prev_rw   = {avm_read, avm_write}; prev_data = avm_writedata;

      if (ext_wait == 0) begin           // access accepted this cycle
        pending = 0;
        if (avm_write && avm_address[31:8] == ExtBase[31:8])
          for (int i = 0; i < 4; i++)
            if (avm_byteenable[i])
              ext_mem[avm_address[7:2]][8*i +: 8] <= avm_writedata[8*i +: 8];
        ext_accesses <= ext_accesses + 1;
        ext_wait     <= ext_pattern;     // wait states for the next access
        ext_pattern  <= (ext_pattern + 1) % (ExtWait + 1);
      end else begin
        pending  = 1;
        ext_wait <= ext_wait - 1;
      end
    end
  end

  //---------------------------- Statistics ---------------------------------
  always @(posedge clk) begin
    if (DUT.run) begin
      st_cycles <= st_cycles + 1;
      if (!DUT.hold)                      st_instr   <= st_instr + DUT.decoded.valid + DUT.decoded1.valid;
      if (DUT.hold)                       st_extwait <= st_extwait + 1;
      if (DUT.stall && !DUT.hold)         st_loaduse <= st_loaduse + 1;
      if (DUT.redirect.taken)             st_branch  <= st_branch + 1;
      // slot 0 taken by decode while the pairing rule holds: the pairs issued
      if (DUT.PD0.pair_ok && DUT.PD0.n_issue > 0 && !DUT.redirect.taken)
                                          st_pairs   <= st_pairs + 1;
    end
  end

  // Instruction trace: PC of every instruction leaving the execute stages
  // (slot 1 marked with "+")
  if (Trace != 0) begin : TRACE0
    always @(posedge clk) begin
      if (DUT.decoded.valid)
        $display("** Note: pc=%08h rs1=%08h rs2=%08h alu=%08h rd=%0d",
                 DUT.decoded.pc, DUT.EX0.rs1, DUT.EX0.rs2, DUT.EX0.alu_res, DUT.decoded.rd);
      if (DUT.decoded1.valid)
        $display("** Note: +pc=%08h rs1=%08h rs2=%08h alu=%08h rd=%0d",
                 DUT.decoded1.pc, DUT.EX1.rs1, DUT.EX1.rs2, DUT.EX1.alu_res, DUT.decoded1.rd);
    end
  end

  //---------------------------- Avalon slave access -------------------------
  // Avalon write of one word (system byte address)
  task bus_write(input int adr, input logic [31:0] value);
    avs_address   <= (adr - BaseAddress) / 4;
    avs_writedata <= value;
    avs_write     <= 1;
    do @(posedge clk); while (avs_waitrequest);
    avs_write <= 0;
  endtask

  // Avalon read of one word (system byte address), read latency 1
  task bus_read(input int adr, output logic [31:0] value);
    avs_address <= (adr - BaseAddress) / 4;
    avs_read    <= 1;
    do @(posedge clk); while (avs_waitrequest);
    avs_read <= 0;
    @(negedge clk);
    value = avs_readdata;
  endtask

  //---------------------------- Test sequence ------------------------------
  initial begin
    int          fd;
    string       line;
    logic [31:0] data;
    logic [31:0] actual, expected;
    int          words;
    int          cycles;
    int          ptr, ntests;
    int          failed;

    words = 0; cycles = 0; failed = 0;
    #(3*Period);
    @(posedge clk);
    reset <= 0;

    // Load the program
    fd = $fopen(HexFile, "r");
    if (fd == 0) $fatal(1, "Cannot open %s", HexFile);
    while ($fgets(line, fd)) begin
      if ($sscanf(line, "%h", data) == 1) begin
        bus_write(BaseAddress + words*4, data);
        words++;
      end
    end
    $fclose(fd);
    $display("** Note: Loaded %0d words from %s", words, HexFile);

    // Start the core and wait until it stops itself (EBREAK)
    bus_write(StatusAdr, 32'h00000001);
    forever begin
      bus_read(StatusAdr, data);
      if (TestMode != "bench")
        bus_read(BaseAddress, actual);   // also exercise SRAM arbitration while running
      cycles += 4;
      if (data[0] == 0) break;
      if (cycles >= 2000000) $fatal(1, "Timeout: core did not stop");
    end
    $display("** Note: Core stopped after %0d cycles, %0d instructions, %0d external accesses",
             st_cycles, st_instr, ext_accesses);

    if (TestMode == "bench") begin
      bus_read(ToHostAdr, data);
      $display("** Note: RESULT %08h", data);
      $display("** Note: STATS %0d %0d %0d %0d %0d %0d", st_instr, st_cycles,
               st_loaduse, st_branch, st_extwait, st_pairs);
      done = 1;
    end else if (TestMode == "tohost") begin
      bus_read(ToHostAdr, data);
      if (data == 32'h00000001)
        $display("** Note: PASS");
      else
        $display("** Error: FAIL: test %0d", data[31:1]);
      done = 1;
    end else begin
      // Compare the result pairs
      bus_read(PointerAdr, data);
      ptr    = data;
      ntests = (ptr - ResultBase) / 8;
      for (int i = 0; i < ntests; i++) begin
        bus_read(ResultBase + 8*i,     actual);
        bus_read(ResultBase + 8*i + 4, expected);
        if (actual !== expected) begin
          failed++;
          $display("** Error: Test %0d FAILED: got %08h expected %08h", i, actual, expected);
        end
      end

      // The slots after the pointer must be untouched (flushed EBREAK shadows)
      for (int i = 0; i < 2; i++) begin
        bus_read(ptr + 4*i, actual);
        if (actual !== 32'h00000000) begin
          failed++;
          $display("** Error: Shadow instruction after EBREAK was executed");
        end
      end

      if (failed == 0)
        $display("** Note: PASS: all %0d tests passed", ntests);
      else
        $display("** Error: FAIL: %0d of %0d tests failed", failed, ntests);
      done = 1;
    end
  end

endmodule
