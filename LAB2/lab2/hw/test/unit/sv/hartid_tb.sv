import riscv_lib::*;
import unit_lib::*;

// Unit test for reading the hart ID (Lab 2, Assignment 2.1). Two decoders
// with different HartId parameters get the same instructions (the testbench
// plays pre-decode and the register file): csrr rd, mhartid must give each
// its own number, and nothing else may read it.
module hartid_tb;
  localparam int IdA = 0;
  localparam int IdB = 13;

  logic       clk = 0;
  logic       reset = 1;
  Word        instr = '0;
  IssuePacket issued;
  ExecPacket  decA;
  ExecPacket  decB;
  RegNr       id_rs1A, id_rs2A, id_rs1B, id_rs2B;
  RegNr       rf_rs1A, rf_rs2A, rf_rs1B, rf_rs2B;
  bit         done = 0;
  int         fails = 0;

  // csrrs rd, csr, rs1 / csrrw rd, csr, rs1
  function automatic Word csr_insn(input Funct3 f3, input logic [11:0] csr, input int rd, rs1);
    return {csr, regn(rs1), f3, regn(rd), opSYSTEM};
  endfunction
  localparam logic [11:0] MHARTID = 12'hF14;

  initial while (!done) #5 clk = ~clk;

  assign issued = '{pc: 32'h00000040, instr: {32'h00000013, instr}, valid: 2'b10};

  decode #(.HartId(IdA)) DUT_A
    (.clk(clk), .reset(reset), .issued(issued), .flush(1'b0), .stall(1'b0), .hold(1'b0),
     .rf_rs1(rf_rs1A), .rf_rs2(rf_rs2A), .rf_rs1_val(32'h55555555), .rf_rs2_val(32'h55555555),
     .decoded(decA), .id_rs1(id_rs1A), .id_rs2(id_rs2A), .ex1_valid(1'b0));
  decode #(.HartId(IdB)) DUT_B
    (.clk(clk), .reset(reset), .issued(issued), .flush(1'b0), .stall(1'b0), .hold(1'b0),
     .rf_rs1(rf_rs1B), .rf_rs2(rf_rs2B), .rf_rs1_val(32'h55555555), .rf_rs2_val(32'h55555555),
     .decoded(decB), .id_rs1(id_rs1B), .id_rs2(id_rs2B), .ex1_valid(1'b0));

  task automatic decode_instr(input Word i);
    instr <= i;
    #1;
    @(posedge clk);
    #1;
  endtask

  initial begin
    @(posedge clk);
    reset <= 0;
    @(posedge clk);

    // csrr t0, mhartid = csrrs t0, mhartid, x0: rd = 0 + hart ID
    decode_instr(csr_insn(3'b010, MHARTID, 5, 0));
    check(decA.valid == 1'b1 && decA.rd == 5 && decA.op1_src == OP1_ZERO && decA.op2_src == OP2_IMM &&
          decA.imm == Word'(IdA), "mhartid: hart 0 reads 0", fails);
    check(decB.valid == 1'b1 && decB.rd == 5 && decB.op1_src == OP1_ZERO && decB.op2_src == OP2_IMM &&
          decB.imm == Word'(IdB), "mhartid: hart 13 reads 13", fails);
    check(decB.alu_op == aluADD && decB.alu_alt == 1'b0 && decB.jump == J_NONE &&
          decB.mem_rd == 1'b0 && decB.mem_wr == 1'b0, "mhartid: an addition, no side effects", fails);
    check(decB.rs1_nr == 0 && decB.rs2_nr == 0, "mhartid: no register operands", fails);
    instr <= csr_insn(3'b010, MHARTID, 5, 0);
    #1;
    check(id_rs1B == 0 && id_rs2B == 0, "mhartid: no registers reported to the hazard unit", fails);

    // Into another register
    decode_instr(csr_insn(3'b010, MHARTID, 31, 0));
    check(decB.rd == 31 && decB.imm == Word'(IdB), "mhartid into x31", fails);

    // Not a plain read: no register written (a nop, as for other CSRs)
    decode_instr(csr_insn(3'b010, MHARTID, 5, 6));       // csrrs t0, mhartid, t1
    check(decB.rd == 0, "csrrs with rs1 /= x0: nop", fails);
    decode_instr(csr_insn(3'b001, MHARTID, 5, 0));       // csrrw t0, mhartid, x0
    check(decB.rd == 0, "csrrw mhartid: nop", fails);
    decode_instr(csr_insn(3'b010, 12'hF11, 5, 0));       // csrr t0, mvendorid
    check(decB.rd == 0, "another machine CSR: nop", fails);
    decode_instr(csr_insn(3'b010, 12'hF15, 5, 0));       // the CSR number after mhartid
    check(decB.rd == 0, "CSR 0xF15: nop", fails);
    decode_instr(csr_insn(3'b010, 12'h314, 5, 0));       // same low bits, other CSR
    check(decB.rd == 0, "CSR 0x314: nop (all 12 bits of the CSR number count)", fails);
    decode_instr(csr_insn(3'b010, 12'hF04, 5, 0));
    check(decB.rd == 0, "CSR 0xF04: nop", fails);

    // The counters still work next to it
    decode_instr(csr_insn(3'b010, 12'hC00, 5, 0));       // rdcycle t0
    check(decB.rd == 5 && decB.imm > 5, "rdcycle unaffected", fails);

    finish("hartid", fails);
    done = 1;
  end
endmodule
