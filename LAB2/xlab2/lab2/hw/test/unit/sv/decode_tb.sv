import riscv_lib::*;
import unit_lib::*;

// Unit test for the decode stage (Lab 1, Assignment 1.4), as changed in
// Lab 2, Assignment 1.5: the register file is outside decode and the
// instructions come from the pre-decode stage. The
// testbench plays pre-decode (one instruction in slot 0 of the
// IssuePacket) and the register file (a plain array it writes itself), so
// the test depends on no other unit. The register file's own behavior (x0,
// read-through) is tested by regfile_tb, and the slot 1 instruction count
// by counters_tb.
module decode_tb #(parameter int Selb = 0);     // 1: also test selb (Assignment 4.1)
  logic       clk = 0;
  logic       reset = 1;
  // The instruction offered by pre-decode (slot 0), its PC and valid bit
  Word        instr = '0;
  Word        pc_in = '0;
  logic       fv = 0;
  IssuePacket issued;
  logic       ex1_valid = 0;                     // slot 1 in EX: tested in counters_tb
  logic       flush = 0;
  logic       stall = 0;
  logic       hold = 0;
  ExecPacket  decoded;
  RegNr       id_rs1;
  RegNr       id_rs2;
  bit         done = 0;
  int         fails = 0;
  Word        n1;
  // The register file, played by the testbench: decode reads it on read
  // ports 0 and 1 (asynchronous read)
  Word        regs [0:31] = '{default: '0};
  RegNr       rf_rs1, rf_rs2;
  Word        rf_rs1_val, rf_rs2_val;

  localparam logic [6:0] f7_0   = 7'b0000000;
  localparam logic [6:0] f7_alt = 7'b0100000;

  initial while (!done) #5 clk = ~clk;

  // slot 1: a nop, never valid here
  assign issued = '{pc: pc_in, instr: {32'h00000013, instr}, valid: {fv, 1'b0}};

  decode DUT
    (.clk(clk), .reset(reset), .issued(issued), .flush(flush), .stall(stall), .hold(hold),
     .rf_rs1(rf_rs1), .rf_rs2(rf_rs2), .rf_rs1_val(rf_rs1_val), .rf_rs2_val(rf_rs2_val),
     .decoded(decoded), .id_rs1(id_rs1), .id_rs2(id_rs2), .ex1_valid(ex1_valid));

  assign rf_rs1_val = regs[rf_rs1];
  assign rf_rs2_val = regs[rf_rs2];

  task automatic cycle;
    @(posedge clk); #1;
  endtask

  // Present an instruction at the given PC and let decode register it
  task automatic decode_instr(input Word i, input int pc = 'h40);
    instr <= i;
    pc_in <= Word'(pc);
    fv    <= 1;
    #1;
    cycle;
  endtask

  // Set a register of the testbench's register file
  task automatic write_reg(input int rd, input int v);
    regs[rd] <= Word'(v);
    #1;
  endtask

  initial begin
    cycle;
    reset <= 0;
    cycle;
    check(decoded.valid == 1'b0 && decoded.rd == 0, "reset: NOP packet", fails);

    write_reg(5, 100);
    write_reg(6, -7);

    // ADDI x7, x5, -3
    decode_instr(enc_i(opIMM, 3'b000, 7, 5, -3));
    check(decoded.valid == 1'b1, "addi: valid", fails);
    check(decoded.pc == 32'h00000040, "addi: pc", fails);
    check(decoded.op1_src == OP1_RS1 && decoded.op2_src == OP2_IMM, "addi: operand sources", fails);
    check(decoded.imm == 32'hFFFFFFFD, "addi: imm_i sign extended", fails);
    check(decoded.rs1 == 100 && decoded.rs1_nr == 5, "addi: rs1 value and number", fails);
    check(decoded.rs2_nr == 0, "addi: rs2 not used", fails);
    check(decoded.alu_op == aluADD && decoded.alu_alt == 1'b0, "addi: ALU op", fails);
    check(decoded.rd == 7 && decoded.jump == J_NONE && decoded.mem_rd == 1'b0 && decoded.mem_wr == 1'b0,
          "addi: rd and no side effects", fails);

    // SRAI x7, x6, 3 (funct7 bit 5 selects the arithmetic shift)
    decode_instr({f7_alt, 5'b00011, regn(6), 3'b101, regn(7), opIMM});
    check(decoded.alu_op == aluSRL && decoded.alu_alt == 1'b1, "srai: ALU op with alt", fails);
    check(decoded.imm[4:0] == 3, "srai: shift amount", fails);
    check(decoded.rs1 == 32'hFFFFFFF9, "srai: rs1 = x6 = -7", fails);

    // SUB x8, x5, x6 and AND x8, x5, x6
    decode_instr(enc_r(opREG, 3'b000, f7_alt, 8, 5, 6));
    check(decoded.op1_src == OP1_RS1 && decoded.op2_src == OP2_RS2, "sub: operand sources", fails);
    check(decoded.alu_op == aluADD && decoded.alu_alt == 1'b1, "sub: ALU op with alt", fails);
    check(decoded.rs1 == 100 && decoded.rs2 == 32'hFFFFFFF9, "sub: register values", fails);
    check(decoded.rs1_nr == 5 && decoded.rs2_nr == 6, "sub: register numbers", fails);
    decode_instr(enc_r(opREG, 3'b111, f7_0, 8, 5, 6));
    check(decoded.alu_op == aluAND && decoded.alu_alt == 1'b0, "and: ALU op", fails);

    // The register fields go to the register file read ports (combinational)
    instr <= enc_r(opREG, 3'b000, f7_0, 8, 5, 6);
    #1;
    check(rf_rs1 == 5 && rf_rs2 == 6, "rs1/rs2 fields on the register file read ports", fails);
    instr <= enc_s(opSTORE, 3'b010, 9, 10, 0);
    #1;
    check(rf_rs1 == 9 && rf_rs2 == 10, "rs1/rs2 fields of a store", fails);

    // LUI x9, 0x12345 and AUIPC x9, 0x12345
    decode_instr(enc_u(opLUI, 9, 'h12345));
    check(decoded.op1_src == OP1_ZERO && decoded.op2_src == OP2_IMM, "lui: 0 + imm", fails);
    check(decoded.imm == 32'h12345000 && decoded.rd == 9, "lui: imm_u", fails);
    check(decoded.rs1_nr == 0 && decoded.rs2_nr == 0, "lui: no register operands", fails);
    decode_instr(enc_u(opAUIPC, 9, 'h12345), 'h80);
    check(decoded.op1_src == OP1_PC && decoded.op2_src == OP2_IMM, "auipc: pc + imm", fails);
    check(decoded.pc == 32'h00000080, "auipc: pc", fails);

    // JAL x1, -8 and JALR x0, x5, 4
    decode_instr(enc_j(1, -8));
    check(decoded.jump == J_JAL && decoded.rd == 1, "jal: jump type and link", fails);
    check(decoded.imm == 32'hFFFFFFF8, "jal: imm_j", fails);
    check(decoded.op1_src == OP1_PC && decoded.op2_src == OP2_FOUR, "jal: link = pc + 4", fails);
    decode_instr(enc_j(0, 'h100));
    check(decoded.imm == 32'h00000100 && decoded.rd == 0, "jal: positive imm_j", fails);
    decode_instr(enc_i(opJALR, 3'b000, 0, 5, 4));
    check(decoded.jump == J_JALR && decoded.imm == 4 && decoded.rs1_nr == 5, "jalr", fails);

    // BLT x5, x6, -16
    decode_instr(enc_b(3'b100, 5, 6, -16));
    check(decoded.jump == J_BRANCH && decoded.funct3 == 3'b100, "blt: jump type and condition", fails);
    check(decoded.imm == 32'hFFFFFFF0, "blt: imm_b", fails);
    check(decoded.rs1_nr == 5 && decoded.rs2_nr == 6 && decoded.rd == 0, "blt: operands, no rd", fails);
    decode_instr(enc_b(3'b000, 5, 6, 'h7FE));
    check(decoded.imm == 32'h000007FE, "beq: positive imm_b", fails);

    // LW x8, 8(x5) and SW x6, -4(x5)
    decode_instr(enc_i(opLOAD, 3'b010, 8, 5, 8));
    check(decoded.mem_rd == 1'b1 && decoded.mem_wr == 1'b0 && decoded.rd == 8, "lw: load flags", fails);
    check(decoded.op1_src == OP1_RS1 && decoded.op2_src == OP2_IMM && decoded.imm == 8, "lw: address", fails);
    check(decoded.funct3 == 3'b010 && decoded.rs2_nr == 0, "lw: width, no rs2", fails);
    decode_instr(enc_s(opSTORE, 3'b001, 5, 6, -4));
    check(decoded.mem_wr == 1'b1 && decoded.mem_rd == 1'b0 && decoded.rd == 0, "sh: store flags", fails);
    check(decoded.imm == 32'hFFFFFFFC, "sh: imm_s", fails);
    check(decoded.rs2 == 32'hFFFFFFF9 && decoded.rs2_nr == 6, "sh: store data from rs2", fails);

    // System and fence instructions
    decode_instr(32'h00100073);          // EBREAK
    check(decoded.jump == J_HALT && decoded.imm == 4, "ebreak: halt", fails);
    decode_instr(32'h00000073);          // ECALL
    check(decoded.jump == J_NONE && decoded.rd == 0, "ecall: nop", fails);
    decode_instr(32'h0000000F);          // FENCE
    check(decoded.jump == J_NONE && decoded.rd == 0, "fence: nop", fails);
    decode_instr(32'h0000100F);          // FENCE.I
    check(decoded.jump == J_JAL && decoded.imm == 4 && decoded.rd == 0, "fence.i: refetch", fails);

    // Performance counters: rdcycle x5 / rdinstret x5 (csrrs rd, csr, x0)
    decode_instr({12'hC00, regn(0), 3'b010, regn(5), opSYSTEM});     // rdcycle
    check(decoded.op1_src == OP1_ZERO && decoded.op2_src == OP2_IMM && decoded.rd == 5, "rdcycle: 0 + counter", fails);
    check(decoded.imm > 10, "rdcycle: cycles have passed", fails);
    decode_instr({12'hC02, regn(0), 3'b010, regn(5), opSYSTEM});     // rdinstret
    check(decoded.imm > 10 && decoded.imm < 200, "rdinstret: plausible count", fails);
    n1 = decoded.imm;
    decode_instr(enc_i(opIMM, 3'b000, 1, 0, 1));                     // one instruction in between
    decode_instr({12'hC02, regn(0), 3'b010, regn(5), opSYSTEM});
    // the difference counts the first read itself plus the instructions in between
    check(decoded.imm == Word'(n1 + 2), "rdinstret: counts the instructions in between", fails);
    decode_instr({12'hC82, regn(0), 3'b010, regn(5), opSYSTEM});     // rdinstreth
    check(decoded.imm == 0, "rdinstreth: high half is zero", fails);
    decode_instr({12'hC01, regn(0), 3'b001, regn(5), opSYSTEM});     // csrrw: not a counter read
    check(decoded.rd == 0, "csrrw: nop", fails);

    if (Selb != 0) begin                      // Assignment 4.1 (make unit-decode SELB=1)
      // SELB x7, x5, x6
      decode_instr(enc_r(opCUSTOM0, 3'b000, f7_0, 7, 5, 6));
      check(decoded.alu_op == aluSELB && decoded.rd == 7, "selb: ALU op", fails);
      check(decoded.rs1_nr == 5 && decoded.rs2_nr == 6, "selb: register operands", fails);
    end

    // Registers read are reported to the hazard unit (combinational)
    instr <= enc_r(opREG, 3'b000, f7_0, 8, 5, 6);
    pc_in <= Word'(0);
    fv    <= 1;
    #1;
    check(id_rs1 == 5 && id_rs2 == 6, "id_rs1/id_rs2 for add", fails);
    instr <= enc_i(opLOAD, 3'b010, 8, 5, 8);
    #1;
    check(id_rs1 == 5 && id_rs2 == 0, "id_rs1/id_rs2 for lw", fails);
    instr <= enc_u(opLUI, 9, 1);
    #1;
    check(id_rs1 == 0 && id_rs2 == 0, "id_rs1/id_rs2 for lui", fails);
    fv    <= 0;
    instr <= enc_r(opREG, 3'b000, f7_0, 8, 5, 6);
    #1;
    check(id_rs1 == 0 && id_rs2 == 0, "id_rs1/id_rs2 for a bubble", fails);

    // The values are taken from the register file in the decode cycle
    write_reg(5, 55);
    decode_instr(enc_r(opREG, 3'b000, f7_0, 8, 5, 5));
    check(decoded.rs1 == 55 && decoded.rs2 == 55, "register values as read in the decode cycle", fails);

    // Bubble, flush and stall all produce a NOP packet
    fv <= 0;
    cycle;
    check(decoded.valid == 1'b0 && decoded.rd == 0 && decoded.mem_wr == 1'b0, "bubble in: NOP out", fails);
    flush <= 1;
    decode_instr(enc_s(opSTORE, 3'b010, 5, 6, 0));
    flush <= 0;
    check(decoded.valid == 1'b0 && decoded.mem_wr == 1'b0, "flush: NOP out", fails);

    // Stall: NOP out; pre-decode keeps offering the same instruction, which
    // is decoded once the stall is over
    stall <= 1;
    decode_instr(enc_s(opSTORE, 3'b010, 5, 6, 0));
    check(decoded.valid == 1'b0 && decoded.mem_wr == 1'b0, "stall: NOP out", fails);
    stall <= 0;
    decode_instr(enc_s(opSTORE, 3'b010, 5, 6, 0));
    check(decoded.mem_wr == 1'b1 && decoded.rs2_nr == 6, "after stall: the instruction is decoded", fails);
    decode_instr(enc_i(opIMM, 3'b000, 1, 0, 1));
    check(decoded.mem_wr == 1'b0 && decoded.rd == 1, "then the next instruction", fails);

    // Hold: the ID/EX register does not change
    hold <= 1;
    decode_instr(enc_s(opSTORE, 3'b010, 5, 6, 0));
    check(decoded.mem_wr == 1'b0 && decoded.rd == 1, "hold: ID/EX register unchanged", fails);
    hold <= 0;
    cycle;
    check(decoded.mem_wr == 1'b1, "after hold: decode continues", fails);

    // Slot 1 is ignored by decode (single-issue back end)
    instr <= enc_i(opIMM, 3'b000, 3, 0, 3);
    pc_in <= 32'h00000104;
    fv    <= 1;
    cycle;
    check(decoded.rd == 3 && decoded.pc == 32'h00000104, "slot 0 decoded at its own PC (second word of a block)", fails);

    finish("decode", fails);
    done = 1;
  end
endmodule
