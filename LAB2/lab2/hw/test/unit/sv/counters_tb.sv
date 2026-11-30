import riscv_lib::*;
import unit_lib::*;

// Unit test for the instruction counter of the dual-issue core (Lab 2,
// Assignment 1.5), in the decode stage. The testbench plays pre-decode and
// the register file, and drives ex1_valid as if an instruction of slot 1
// were in the execute stage. It checks that instret counts both slots and
// that rdinstret is exact: it returns the number of instructions older than
// the read, including those still in execute.
module counters_tb;
  logic       clk = 0;
  logic       reset = 1;
  Word        instr = '0;
  logic       fv = 0;
  IssuePacket issued;
  logic       flush = 0;
  logic       stall = 0;
  logic       hold = 0;
  logic       ex1_valid = 0;
  ExecPacket  decoded;
  RegNr       id_rs1;
  RegNr       id_rs2;
  RegNr       rf_rs1, rf_rs2;
  bit         done = 0;
  int         fails = 0;
  Word        n1;

  localparam Word RDINSTRET = {12'hC02, 5'b00000, 3'b010, 5'b00101, opSYSTEM};   // rdinstret x5
  localparam Word ADDI      = enc_i(opIMM, 3'b000, 1, 0, 1);

  initial while (!done) #5 clk = ~clk;

  assign issued = '{pc: 32'h00000040, instr: {32'h00000013, instr}, valid: {fv, 1'b0}};

  decode DUT
    (.clk(clk), .reset(reset), .issued(issued), .flush(flush), .stall(stall), .hold(hold),
     .rf_rs1(rf_rs1), .rf_rs2(rf_rs2), .rf_rs1_val('0), .rf_rs2_val('0),
     .decoded(decoded), .id_rs1(id_rs1), .id_rs2(id_rs2), .ex1_valid(ex1_valid));

  task automatic cycle;
    @(posedge clk); #1;
  endtask

  // Decode instruction i; ex1 says whether a slot 1 instruction is in EX
  // during this decode cycle (next to the instruction decoded before)
  task automatic decode_instr(input Word i, input logic ex1 = 1'b0);
    instr     <= i;
    fv        <= 1;
    ex1_valid <= ex1;
    #1;
    cycle;
    ex1_valid <= 0;
  endtask

  initial begin
    cycle;
    reset <= 0;
    cycle;
    decode_instr(ADDI);                                  // something in EX

    // Single issue, as in Lab 1: the read itself plus one instruction
    decode_instr(RDINSTRET);
    n1 = decoded.imm;
    decode_instr(ADDI);
    decode_instr(RDINSTRET);
    check(decoded.imm == Word'(n1 + 2), "single issue: first read + 1 instruction", fails);

    // Pairs in EX are counted twice
    decode_instr(RDINSTRET);
    n1 = decoded.imm;
    decode_instr(ADDI, 1'b1);                            // the read with a slot 1 partner
    decode_instr(ADDI, 1'b1);                            // pairs: addi + slot 1
    decode_instr(ADDI, 1'b1);
    decode_instr(ADDI, 1'b1);
    decode_instr(RDINSTRET);
    check(decoded.imm == Word'(n1 + 9), "pairs: read + 4 instructions + 4 in slot 1", fails);

    // Exact: a slot 1 instruction in EX while the read is decoded is older
    // than the read and must be included
    decode_instr(RDINSTRET);
    n1 = decoded.imm;
    decode_instr(ADDI);
    decode_instr(RDINSTRET, 1'b1);                       // addi and a slot 1 instruction in EX
    check(decoded.imm == Word'(n1 + 3), "exact: instructions in EX (both slots) included", fails);

    // Exact: the instruction in EX is included whether or not it has left
    // yet; a memory wait (hold) changes nothing
    decode_instr(RDINSTRET);
    n1 = decoded.imm;
    decode_instr(ADDI);
    instr <= RDINSTRET;
    hold  <= 1;
    cycle; cycle; cycle;                                 // addi stays in EX, not counted
    hold  <= 0;
    cycle;                                               // read decoded after the hold
    check(decoded.imm == Word'(n1 + 2), "exact: a hold does not change the count", fails);

    // Bubbles are not counted
    decode_instr(RDINSTRET);
    n1 = decoded.imm;
    fv <= 0;
    cycle; cycle;                                        // two bubbles
    decode_instr(RDINSTRET);
    check(decoded.imm == Word'(n1 + 1), "bubbles are not instructions", fails);

    finish("counters", fails);
    done = 1;
  end
endmodule
