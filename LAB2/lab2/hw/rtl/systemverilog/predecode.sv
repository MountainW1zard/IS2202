import riscv_lib::*;

// Pre-decode stage (Lab 2, Assignment 1.4): sits between fetch and decode,
// buffers the fetched instructions and decides how many of them go to
// decode together.
//
// The buffer is a 128-bit shift register of four 32-bit entries; entry 0
// (bits 31:0) is the oldest instruction. The entries hold consecutive
// instructions, so only the address of entry 0 is kept (head_pc); entry i
// is at head_pc + 4*i.
//
// Output: the two oldest entries as an IssuePacket. Slot 0 is valid when the
// buffer holds an instruction; slot 1 is valid only when it can execute in
// the same cycle as slot 0:
//   * both are ALU instructions (OP, OP-IMM, LUI, AUIPC, custom-0), and
//   * slot 1 does not read the register that slot 0 writes (no RAW
//     dependency; x0 is not a dependency).
//
// Every cycle the buffer shifts out the instructions decode takes (32 or 64
// bits; none while decode is stalled or the pipeline holds) and appends the
// valid instructions of the block arriving from the scratchpad. The block
// in flight cannot be stopped (the SRAM output register is not held), so it
// must always fit: 'full' stops the fetch stage when the buffer, after this
// cycle, holds more than two instructions, i.e. when a block fetched now
// might not fit when it arrives next cycle.
//
// 'flush' (a taken branch or jump in execute) empties the buffer and drops
// the block in flight: they are all on the wrong path.
module predecode
   ( input  logic       clk,
     input  logic       reset,
     input  FetchPacket fetched,     // the block arriving in this cycle...
     input  InstrPair   instr,       // ...and its instructions (scratchpad)
     input  logic       flush,       // taken branch: empty the buffer
     input  logic       stall,       // load-use: decode keeps its instruction
     input  logic       hold,        // memory wait: decode holds
     output IssuePacket issued,      // to decode
     output logic       full );      // no room for another block: hold fetch

  localparam int Entries = 4;

  logic [32*Entries-1:0] buf_q = '0;
  logic [2:0]            count = '0;     // valid entries (0..Entries)
  Word                   head_pc = '0;   // address of entry 0

  Word         i0, i1;                   // the two oldest instructions
  logic        pair_ok;                  // they issue together
  logic [1:0]  n_issue;                  // instructions decode takes now (0..2)
  logic [1:0]  n_in;                     // valid instructions arriving now (0..2)
  logic [63:0] in_words;                 // them, the first in bits 31:0
  Word         in_pc;                    // address of the first
  int          n_after;                  // entries after this cycle (0..6)

  // Instruction classes for the pairing rule
  // TODO (Assignment 1.4): is i an ALU instruction (OP, OP-IMM, LUI, AUIPC
  // or custom-0)? These are the only instructions that may pair.
  function automatic logic is_alu(input Word i);
    Opcode opc = i[6:0];
    return (opc == opREG) || (opc == opIMM) || (opc == opLUI) 
      || (opc == opAUIPC) || (opc == opCUSTOM0);
  endfunction

  function automatic logic reads_rs1(input Word i);
    Opcode opc = i[6:0];
    return opc == opREG || opc == opIMM || opc == opCUSTOM0 || opc == opJALR ||
           opc == opBRANCH || opc == opLOAD || opc == opSTORE;
  endfunction

  function automatic logic reads_rs2(input Word i);
    Opcode opc = i[6:0];
    return opc == opREG || opc == opCUSTOM0 || opc == opBRANCH || opc == opSTORE;
  endfunction

  // Does instruction b read the register that instruction a writes?
  // TODO (Assignment 1.4): only the registers b actually reads count (use
  // reads_rs1 and reads_rs2), and x0 is never a dependency.
  function automatic logic depends(input Word a, input Word b);
    RegNr rd = a[11:7];
    if (rd == '0)
        return 1'b0;

    if (reads_rs1(b) && (b[19:15] == rd))
        return 1'b1;

    if (reads_rs2(b) && (b[24:20] == rd))
        return 1'b1;

    return 1'b0;
  endfunction

  assign i0 = buf_q[31:0];
  assign i1 = buf_q[63:32];

  //---------------------------- Pairing -------------------------------------
  // TODO (Assignment 1.4): the pairing rule. Entries 0 and 1 issue together
  // when the buffer holds both, both are ALU instructions and i1 does not
  // depend on i0.
  //assign pair_ok = 1'b0;
  assign pair_ok = (count >= 3'd2) && is_alu(i0) && is_alu(i1) && !depends(i0, i1);

  assign issued.pc       = head_pc;
  assign issued.instr    = buf_q[63:0];
  // TODO (Assignment 1.4): slot 0 is valid when the buffer holds an
  // instruction; slot 1 when the pair may issue.
  assign issued.valid[0] = count >= 3'd1;
  assign issued.valid[1] = pair_ok;

  // Decode takes what is offered unless it is stalled or held. (A flush
  // also discards it, but it empties the buffer anyway, so the shift does
  // not need to know: this keeps the late redirect signal off the shift
  // logic, which is on the critical path.)
  // TODO (Assignment 1.4): the number of instructions decode takes in this
  // cycle: none when decode is stalled or held or the buffer is empty, two
  // for a pair, otherwise one. Do not use flush here.
  assign n_issue = (!hold && !stall) ? 
    ({1'b0, issued.valid[0]} + {1'b0, issued.valid[1]}) : 0;

  //---------------------------- Block arriving from fetch -------------------
  // Slot 0 is invalid when the block was entered at its second word
  assign n_in     = (fetched.valid == 2'b11) ? 2 :
                    (fetched.valid != 2'b00) ? 1 : 0;
  assign in_words = fetched.valid[0] ? instr : {32'h0, instr[63:32]};
  assign in_pc    = fetched.valid[0] ? fetched.pc : fetched.pc + 4;

  assign n_after = int'(count) - int'(n_issue) + int'(n_in);

  // A block fetched now arrives next cycle with up to two instructions,
  // while decode may take none: it is only safe with at most two entries.
  // TODO (Assignment 1.4): raise full when the buffer will hold more than
  // two instructions after this cycle (n_after), except during a flush,
  // which empties it.
  //assign full = 1'b0;
  assign full = flush ? 0 : (n_after > 2);

  //---------------------------- Shift register ------------------------------
  always_ff @(posedge clk) begin
    logic [32*Entries-1:0] b;
    logic [2:0]            n;
    if (reset || flush)
      count <= 0;
    else begin
      // synthesis translate_off
      if (n_after > Entries)
        $fatal(1, "predecode: fetch block arrived with no room in the buffer");
      // synthesis translate_on

      // TODO (Assignment 1.4): shift and append.
      //  * Shift out what decode took: shift buf_q right by 32 * n_issue
      //    bits into b, and let n be the number of entries that remain.
      //  * Append the n_in arriving instructions (in_words, the first in
      //    bits 31:0) at entries n and n + 1 of b.
      //  * Update buf_q and count (n + n_in), and head_pc: the address of
      //    the new entry 0, which is in_pc when no entry remained and
      //    head_pc + 4 * n_issue otherwise.
      b = buf_q >> (32 * n_issue);
      n = count - n_issue;
      
      if (n_in >= 1)
        b[32 * n +: 32] = in_words[31:0];
      
      if (n_in == 2)
        b[32 * (n+1) +: 32] = in_words[63:32];

      buf_q <= b;
      count <= n + n_in;

      if (n > 0)
        head_pc <= head_pc + 4 * n_issue;
      else if (n_in > 0)
        head_pc <= in_pc;

    end
  end

endmodule
