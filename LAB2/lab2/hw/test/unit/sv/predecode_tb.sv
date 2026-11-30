import riscv_lib::*;
import unit_lib::*;

// Unit test for the pre-decode stage (Lab 2, Assignment 1.4). The testbench
// plays the fetch stage (one block per cycle, only when 'full' is low) and
// the decode stage (stall, hold, flush). It checks the pairing rule, the
// order and addresses of the instructions through the shift register (one
// or two at a time), the stalls, 'full' and 'flush'.
module predecode_tb
  #( parameter int PairMem = 0 );          // 1: relaxed pairing rule of Assignment 1.13
  logic       clk = 0;
  logic       reset = 1;
  FetchPacket fetched = '{pc: '0, valid: 2'b00};
  InstrPair   instr = '0;
  logic       flush = 0;
  logic       stall = 0;
  logic       hold = 0;
  IssuePacket issued;
  logic       full;
  bit         done = 0;
  int         fails = 0;

  localparam logic [6:0] f7_0 = 7'b0000000;

  function automatic Word addi(input int rd, rs1, imm);
    return enc_i(opIMM, 3'b000, rd, rs1, imm);
  endfunction
  function automatic Word add(input int rd, rs1, rs2);
    return enc_r(opREG, 3'b000, f7_0, rd, rs1, rs2);
  endfunction

  initial while (!done) #5 clk = ~clk;

  predecode DUT
    (.clk(clk), .reset(reset), .fetched(fetched), .instr(instr), .flush(flush), .stall(stall),
     .hold(hold), .issued(issued), .full(full));

  task automatic cycle;
    @(posedge clk); #1;
  endtask

  // A block arrives from the scratchpad in this cycle
  task automatic send(input int pc, input SlotValid v, input Word i0, i1);
    fetched <= '{pc: Word'(pc), valid: v};
    instr   <= {i1, i0};
    #1;
  endtask

  task automatic no_block;
    fetched.valid <= 2'b00;
    #1;
  endtask

  // Send a two-instruction block at pc into an empty buffer, then let
  // decode take what is offered: both together when they pair (and
  // else one per cycle. Ends with the buffer empty.
  task automatic pair_test(input Word i0, i1, input bit pairs, input string msg, input int pc = 'h100);
    send(pc, 2'b11, i0, i1);
    check(issued.valid == 2'b00, {msg, ": nothing offered while the block arrives"}, fails);
    cycle;
    no_block;
    check(issued.valid[0] == 1'b1 && issued.instr[31:0] == i0 && issued.pc == Word'(pc),
          {msg, ": slot 0 offered"}, fails);
    if (pairs) begin
      check(issued.valid[1] == 1'b1 && issued.instr[63:32] == i1, {msg, ": pair offered"}, fails);
      cycle;
    end else begin
      check(issued.valid[1] == 1'b0, {msg, ": not paired"}, fails);
      cycle;
      check(issued.valid == 2'b10 && issued.instr[31:0] == i1 && issued.pc == Word'(pc + 4),
            {msg, ": then slot 1 alone"}, fails);
      cycle;
    end
    check(issued.valid == 2'b00, {msg, ": buffer empty"}, fails);
  endtask

  initial begin
    cycle;
    reset <= 0;
    cycle;
    check(issued.valid == 2'b00 && full == 1'b0, "reset: empty, not full", fails);

    //---------------------------------------------------------------------
    // The pairing rule
    //---------------------------------------------------------------------
    pair_test(addi(1, 0, 1), addi(2, 0, 2), 1, "independent addi, addi");
    pair_test(add(3, 1, 2),  add(4, 5, 6),  1, "independent add, add");
    pair_test(addi(1, 0, 1), add(2, 1, 0),  0, "RAW through rs1");
    pair_test(addi(1, 0, 1), add(2, 0, 1),  0, "RAW through rs2");
    pair_test(addi(1, 0, 1), addi(2, 3, 1), 1, "addi has no rs2: its imm field is not a register");
    pair_test(addi(0, 0, 0), addi(2, 0, 5), 1, "x0 is not a dependency");
    pair_test(addi(1, 0, 1), addi(1, 0, 2), 1, "WAW is allowed");
    pair_test(addi(1, 2, 1), addi(2, 0, 0), 1, "WAR is allowed");
    pair_test(enc_u(opLUI, 5, 1), addi(6, 5, 1), 0, "lui then a reader");
    pair_test(enc_u(opLUI, 5, 1), enc_u(opAUIPC, 6, 1), 1, "lui, auipc");
    pair_test(enc_r(opCUSTOM0, 3'b000, f7_0, 1, 2, 3), add(4, 5, 6), 1, "selb, add");
    pair_test(enc_r(opCUSTOM0, 3'b000, f7_0, 1, 2, 3), add(4, 1, 6), 0, "selb then a reader");
    pair_test(enc_i(opLOAD, 3'b010, 1, 2, 0), addi(3, 0, 1), PairMem == 1, "load in slot 0");
    if (PairMem == 1) begin                  // Assignment 1.13: a load or store in slot 0
      pair_test(enc_s(opSTORE, 3'b010, 2, 4, 0), addi(3, 0, 1), 1, "store in slot 0, independent addi");
      pair_test(enc_i(opLOAD, 3'b010, 1, 2, 0), addi(3, 1, 1), 0, "load in slot 0, then a reader");
      pair_test(enc_i(opLOAD, 3'b010, 1, 2, 0), enc_i(opLOAD, 3'b010, 3, 2, 4), 0, "two loads");
    end
    pair_test(addi(3, 0, 1), enc_i(opLOAD, 3'b010, 1, 2, 0), 0, "load in slot 1");
    pair_test(addi(3, 0, 1), enc_s(opSTORE, 3'b010, 2, 4, 0), 0, "store in slot 1");
    pair_test(addi(3, 0, 1), enc_b(brEQ, 1, 2, 8), 0, "branch in slot 1");
    pair_test(enc_j(0, 8), addi(3, 0, 1), 0, "jal in slot 0");
    pair_test(enc_i(opSYSTEM, 3'b000, 0, 0, 1), addi(3, 0, 1), 0, "ebreak in slot 0");

    //---------------------------------------------------------------------
    // A block entered at its second word: only slot 1 goes in
    //---------------------------------------------------------------------
    send('h200, 2'b01, addi(9, 0, 9), addi(7, 0, 7));
    cycle;
    no_block;
    check(issued.valid == 2'b10 && issued.instr[31:0] == addi(7, 0, 7) && issued.pc == 32'h00000204,
          "second-word entry: slot 1 of the block offered at pc + 4", fails);
    cycle;
    check(issued.valid == 2'b00, "second-word entry: buffer empty", fails);

    //---------------------------------------------------------------------
    // Stall and hold: nothing is taken, the same instructions stay offered
    //---------------------------------------------------------------------
    send('h300, 2'b11, addi(1, 0, 1), addi(2, 0, 2));
    cycle;
    no_block;
    stall <= 1;
    cycle;
    check(issued.valid[0] == 1'b1 && issued.pc == 32'h00000300, "stall: still offered", fails);
    stall <= 0;
    hold  <= 1;
    cycle;
    check(issued.valid[0] == 1'b1 && issued.pc == 32'h00000300, "hold: still offered", fails);
    hold  <= 0;
    cycle;
    check(issued.valid == 2'b00, "after stall and hold: both taken", fails);

    //---------------------------------------------------------------------
    // Filling the buffer while decode is stalled; 'full' and FIFO order
    //---------------------------------------------------------------------
    stall <= 1;
    send('h400, 2'b11, add(1, 0, 0), add(2, 0, 0));
    check(full == 1'b0, "fill: 2 entries after this cycle, not full", fails);
    cycle;
    send('h408, 2'b11, add(3, 0, 0), add(4, 0, 0));
    check(full == 1'b1, "fill: 4 entries after this cycle, full", fails);
    cycle;
    no_block;
    check(full == 1'b1, "fill: buffer of 4 stays full while stalled", fails);
    cycle;
    check(issued.instr[31:0] == add(1, 0, 0) && issued.pc == 32'h00000400, "fill: oldest first", fails);
    stall <= 0;
    #1;
    check(full == 1'b0, "fill: 4 - 2 taken = 2 entries, not full", fails);
    check(issued.valid == 2'b11, "fill: first pair", fails);
    cycle;
    check(issued.valid == 2'b11 && issued.instr == {add(4, 0, 0), add(3, 0, 0)} && issued.pc == 32'h00000408,
          "fill: second pair, shifted by 64 bits", fails);
    cycle;
    check(issued.valid == 2'b00 && full == 1'b0, "fill: drained", fails);

    // The same with a dependent chain: one instruction at a time (32 bits)
    stall <= 1;
    send('h480, 2'b11, add(1, 0, 0), add(2, 1, 0));
    cycle;
    send('h488, 2'b11, add(3, 2, 0), add(4, 3, 0));
    cycle;
    no_block;
    stall <= 0;
    #1;
    check(full == 1'b1, "chain: 4 - 1 taken = 3 entries, still full", fails);
    for (int k = 1; k <= 4; k++) begin
      check(issued.valid == 2'b10 && issued.instr[31:0] == add(k, k - 1, 0) &&
            issued.pc == Word'('h480 + 4 * (k - 1)), "chain: one at a time, in order", fails);
      cycle;
    end
    check(issued.valid == 2'b00 && full == 1'b0, "chain: drained", fails);

    // A block arriving while instructions are taken: it goes behind them
    send('h500, 2'b11, add(1, 0, 0), addi(1, 1, 1));    // dependent: never a pair
    cycle;
    send('h508, 2'b11, add(3, 1, 0), add(4, 0, 0));     // add x3 reads x1: no pair with addi x1
    check(issued.instr[31:0] == add(1, 0, 0), "append: head offered", fails);
    cycle;
    no_block;
    check(issued.valid[0] == 1'b1 && issued.instr[31:0] == addi(1, 1, 1) && issued.pc == 32'h00000504,
          "append: remaining entry first", fails);
    cycle;
    check(issued.instr[31:0] == add(3, 1, 0) && issued.pc == 32'h00000508,
          "append: then the appended block", fails);
    cycle;
    check(issued.valid == 2'b00, "append: drained", fails);

    // Three entries are already too many for another block
    stall <= 1;
    send('h580, 2'b11, add(1, 0, 0), add(2, 0, 0));
    cycle;
    send('h588, 2'b01, add(3, 0, 0), add(4, 0, 0));     // one instruction (second word)
    check(full == 1'b1, "three entries after this cycle: full", fails);
    cycle;
    no_block;
    check(full == 1'b1, "three entries: stays full while stalled", fails);
    check(issued.pc == 32'h00000580, "three entries: oldest first", fails);
    flush <= 1;                                         // clear for the next test
    cycle;
    flush <= 0;
    stall <= 0;

    //---------------------------------------------------------------------
    // Flush: buffer and the block in flight are dropped
    //---------------------------------------------------------------------
    stall <= 1;
    send('h600, 2'b11, add(1, 0, 0), add(2, 0, 0));
    cycle;
    send('h608, 2'b11, add(3, 0, 0), add(4, 0, 0));
    cycle;
    send('h610, 2'b11, add(5, 0, 0), add(6, 0, 0));     // not allowed by full, but flushed
    stall <= 0;
    flush <= 1;
    #1;
    check(full == 1'b0, "flush: never full", fails);
    cycle;
    flush <= 0;
    no_block;
    check(issued.valid == 2'b00, "flush: buffer empty, block in flight dropped", fails);
    send('h700, 2'b11, addi(1, 0, 1), addi(2, 0, 2));
    cycle;
    no_block;
    check(issued.valid[0] == 1'b1 && issued.pc == 32'h00000700, "flush: the target block comes next", fails);
    cycle;
    check(issued.valid == 2'b00, "flush: drained", fails);

    // Reset empties the buffer too
    send('h800, 2'b11, addi(1, 0, 1), addi(2, 0, 2));
    cycle;
    no_block;
    reset <= 1;
    cycle;
    reset <= 0;
    check(issued.valid == 2'b00, "reset: buffer empty", fails);

    finish("predecode", fails);
    done = 1;
  end
endmodule
