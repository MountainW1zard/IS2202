import riscv_lib::*;
import unit_lib::*;

// Unit test for the slot 1 decoder (Lab 2, Assignment 1.6). The testbench
// plays pre-decode and offers an instruction in slot 1 of the IssuePacket
// (slot 0 holds a load, which decode_simple must ignore). It also plays the
// register file (a plain array it writes itself, read on ports 2 and 3), so
// the test depends on no other unit.
module decode_simple_tb;
  logic       clk = 0;
  logic       reset = 1;
  Word        instr = '0;              // slot 1 instruction
  Word        pc_in = 32'h00000100;    // address of slot 0
  logic       v1 = 0;                  // slot 1 valid
  IssuePacket issued;
  logic       flush = 0;
  logic       stall = 0;
  logic       hold = 0;
  ExecPacket  decoded;
  RegNr       id_rs1;
  RegNr       id_rs2;
  bit         done = 0;
  int         fails = 0;
  // The register file, played by the testbench (read ports 2 and 3)
  Word        regs [0:31] = '{default: '0};
  RegNr       rf_rs1, rf_rs2;
  Word        rf_rs1_val, rf_rs2_val;

  localparam logic [6:0] f7_0   = 7'b0000000;
  localparam logic [6:0] f7_alt = 7'b0100000;
  localparam Word        LW     = enc_i(opLOAD, 3'b010, 1, 2, 0);

  initial while (!done) #5 clk = ~clk;

  assign issued.pc    = pc_in;
  assign issued.instr = {instr, LW};
  assign issued.valid = {1'b1, v1};

  decode_simple DUT
    (.clk(clk), .reset(reset), .issued(issued), .flush(flush), .stall(stall), .hold(hold),
     .rf_rs1(rf_rs1), .rf_rs2(rf_rs2), .rf_rs1_val(rf_rs1_val), .rf_rs2_val(rf_rs2_val),
     .decoded(decoded), .id_rs1(id_rs1), .id_rs2(id_rs2));

  assign rf_rs1_val = regs[rf_rs1];
  assign rf_rs2_val = regs[rf_rs2];

  task cycle;
    @(posedge clk); #1;
  endtask

  task decode_instr(input Word i);
    instr <= i;
    v1    <= 1;
    #1;
    cycle;
  endtask

  task write_reg(input int rd, input int v);
    regs[rd] <= v;
    #1;
  endtask

  // An OP instruction: rd = rs1 op rs2
  task check_op(input Funct3 f3, input logic [6:0] f7, input logic alt, input string name);
    decode_instr(enc_r(opREG, f3, f7, 8, 5, 6));
    check(decoded.valid == 1 && decoded.alu_op == {1'b0, f3} && decoded.alu_alt == alt,
          {name, ": ALU operation"}, fails);
    check(decoded.op1_src == OP1_RS1 && decoded.op2_src == OP2_RS2 && decoded.rd == 8,
          {name, ": operands and rd"}, fails);
  endtask

  initial begin
    cycle;
    reset <= 0;
    cycle;
    check(decoded.valid == 0 && decoded.rd == 0, "reset: NOP", fails);
    write_reg(5, 50);
    write_reg(6, 60);

    // OP: every operation, register operands and values, slot 1 address
    decode_instr(enc_r(opREG, 3'b000, f7_0, 8, 5, 6));
    check(decoded.valid == 1 && decoded.pc == 32'h00000104, "add: valid, pc of slot 1 (pc + 4)", fails);
    check(decoded.rs1 == 50 && decoded.rs2 == 60, "add: register values from read ports 2 and 3", fails);
    check(decoded.rs1_nr == 5 && decoded.rs2_nr == 6, "add: register numbers for forwarding", fails);
    check(decoded.jump == J_NONE && decoded.mem_rd == 0 && decoded.mem_wr == 0, "add: no jump, no memory", fails);
    check_op(3'b000, f7_0,   0, "add");
    check_op(3'b000, f7_alt, 1, "sub");
    check_op(3'b001, f7_0,   0, "sll");
    check_op(3'b010, f7_0,   0, "slt");
    check_op(3'b011, f7_0,   0, "sltu");
    check_op(3'b100, f7_0,   0, "xor");
    check_op(3'b101, f7_0,   0, "srl");
    check_op(3'b101, f7_alt, 1, "sra");
    check_op(3'b110, f7_0,   0, "or");
    check_op(3'b111, f7_0,   0, "and");

    // OP-IMM: immediate operand, sign extended; only SRAI uses bit 30
    decode_instr(enc_i(opIMM, 3'b000, 9, 5, -3));
    check(decoded.op1_src == OP1_RS1 && decoded.op2_src == OP2_IMM && decoded.imm == 32'hFFFFFFFD,
          "addi: rs1 + sign-extended immediate", fails);
    check(decoded.alu_op == aluADD && decoded.rd == 9 && decoded.rs1_nr == 5 && decoded.rs2_nr == 0,
          "addi: operation, rd, only rs1 read", fails);
    decode_instr(enc_i(opIMM, 3'b101, 9, 5, 'h400 + 3));        // srai x9, x5, 3
    check(decoded.alu_op == aluSRL && decoded.alu_alt == 1, "srai: arithmetic shift", fails);
    decode_instr(enc_i(opIMM, 3'b101, 9, 5, 3));                // srli
    check(decoded.alu_op == aluSRL && decoded.alu_alt == 0, "srli: logical shift", fails);
    decode_instr(enc_i(opIMM, 3'b111, 9, 5, 'h400));            // andi with bit 30 set
    check(decoded.alu_op == aluAND && decoded.alu_alt == 0, "andi: bit 30 is part of the immediate", fails);

    // LUI and AUIPC
    decode_instr(enc_u(opLUI, 10, 'h12345));
    check(decoded.op1_src == OP1_ZERO && decoded.op2_src == OP2_IMM && decoded.imm == 32'h12345000 &&
          decoded.rd == 10 && decoded.rs1_nr == 0 && decoded.rs2_nr == 0, "lui: 0 + upper immediate", fails);
    decode_instr(enc_u(opAUIPC, 11, 1));
    check(decoded.op1_src == OP1_PC && decoded.imm == 32'h00001000 && decoded.pc == 32'h00000104 &&
          decoded.rd == 11, "auipc: pc of slot 1 + upper immediate", fails);

    // selb (custom-0)
    decode_instr(enc_r(opCUSTOM0, 3'b000, f7_0, 7, 5, 6));
    check(decoded.alu_op == aluSELB && decoded.rd == 7 && decoded.rs1_nr == 5 && decoded.rs2_nr == 6,
          "selb: custom ALU operation, both registers", fails);

    // Registers reported to the hazard unit (combinational)
    instr <= enc_r(opREG, 3'b000, f7_0, 8, 5, 6);
    #1;
    check(id_rs1 == 5 && id_rs2 == 6 && rf_rs1 == 5 && rf_rs2 == 6, "id_rs1/id_rs2 and read ports for add", fails);
    instr <= enc_i(opIMM, 3'b000, 8, 5, 6);                     // imm field = 6: not a register
    #1;
    check(id_rs1 == 5 && id_rs2 == 0, "id_rs1/id_rs2 for addi", fails);
    instr <= enc_u(opLUI, 9, 1);
    #1;
    check(id_rs1 == 0 && id_rs2 == 0, "id_rs1/id_rs2 for lui", fails);
    instr <= enc_r(opREG, 3'b000, f7_0, 8, 5, 6);
    v1    <= 0;
    #1;
    check(id_rs1 == 0 && id_rs2 == 0, "id_rs1/id_rs2 for an empty slot", fails);

    // The values are taken from the register file in the decode cycle
    write_reg(5, 55);
    write_reg(6, 66);
    decode_instr(enc_r(opREG, 3'b000, f7_0, 8, 5, 6));
    check(decoded.rs1 == 55 && decoded.rs2 == 66, "register values as read in the decode cycle", fails);

    // Not an ALU instruction (pre-decode never sends one): bubble
    decode_instr(LW);
    check(decoded.valid == 0 && decoded.mem_rd == 0 && decoded.rd == 0, "load: bubble", fails);
    decode_instr(enc_s(opSTORE, 3'b010, 5, 6, 0));
    check(decoded.valid == 0 && decoded.mem_wr == 0, "store: bubble", fails);
    decode_instr(enc_b(brEQ, 5, 6, 8));
    check(decoded.valid == 0 && decoded.jump == J_NONE, "branch: bubble", fails);
    decode_instr(enc_j(1, 8));
    check(decoded.valid == 0 && decoded.jump == J_NONE && decoded.rd == 0, "jal: bubble", fails);
    decode_instr(enc_i(opSYSTEM, 3'b000, 0, 0, 1));
    check(decoded.valid == 0 && decoded.jump == J_NONE, "ebreak: bubble", fails);

    // Empty slot, flush and stall: bubble
    v1 <= 0;
    instr <= enc_i(opIMM, 3'b000, 1, 0, 1);
    cycle;
    check(decoded.valid == 0 && decoded.rd == 0, "empty slot 1: bubble", fails);
    flush <= 1;
    decode_instr(enc_i(opIMM, 3'b000, 1, 0, 1));
    flush <= 0;
    check(decoded.valid == 0 && decoded.rd == 0, "flush: bubble", fails);
    stall <= 1;
    decode_instr(enc_i(opIMM, 3'b000, 1, 0, 1));
    stall <= 0;
    check(decoded.valid == 0 && decoded.rd == 0, "stall: bubble", fails);

    // Hold: the ID/EX register does not change
    decode_instr(enc_i(opIMM, 3'b000, 12, 0, 1));
    hold <= 1;
    decode_instr(enc_i(opIMM, 3'b000, 13, 0, 1));
    check(decoded.rd == 12, "hold: ID/EX register unchanged", fails);
    hold <= 0;
    cycle;
    check(decoded.rd == 13, "after hold: decode continues", fails);

    finish("decode_simple", fails);
    done = 1;
  end
endmodule
