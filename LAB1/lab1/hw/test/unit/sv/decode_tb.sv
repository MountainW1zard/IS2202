import riscv_lib::*;
import unit_lib::*;

// Unit test for the decode stage (Assignment 1.4).
module decode_tb #(parameter int Selb = 0);     // 1: also test selb (Assignment 4.1)
  logic       clk = 0;
  logic       reset = 1;
  FetchPacket fetched = '{pc: '0, valid: 1'b0};
  Word        instr = '0;
  logic       flush = 0;
  logic       stall = 0;
  logic       hold = 0;
  RegWrite    regwrite = '{rd: '0, data: '0};
  ExecPacket  decoded;
  RegNr       id_rs1;
  RegNr       id_rs2;
  bit         done = 0;
  int         fails = 0;
  Word        n1;

  localparam logic [6:0] f7_0   = 7'b0000000;
  localparam logic [6:0] f7_alt = 7'b0100000;

  initial while (!done) #5 clk = ~clk;

  decode DUT
    (.clk(clk), .reset(reset), .fetched(fetched), .instr(instr), .flush(flush), .stall(stall),
     .hold(hold), .regwrite(regwrite), .decoded(decoded), .id_rs1(id_rs1), .id_rs2(id_rs2));

  task cycle;
    @(posedge clk); #1;
  endtask

  // Present an instruction at the given PC and let decode register it
  task decode_instr(input Word i, input int pc = 32'h40);
    instr   <= i;
    fetched <= '{pc: Word'(pc), valid: 1'b1};
    #1;
    cycle;
  endtask

  // Write a register through the writeback port
  task write_reg(input int rd, v);
    regwrite <= '{rd: regn(rd), data: Word'(v)};
    cycle;
    regwrite <= '{rd: regn(0), data: '0};
  endtask

  initial begin
    cycle;
    reset <= 0;
    cycle;
    check(decoded.valid == 0 && decoded.rd == 0, "reset: NOP packet", fails);

    write_reg(5, 100);
    write_reg(6, -7);
    write_reg(0, 12345);                 // must be ignored

    // ADDI x7, x5, -3
    decode_instr(enc_i(opIMM, 3'b000, 7, 5, -3));
    $display("ADDI: funct3=%b alu_op=%b alu_alt=%b expected alu_op=%b",
         3'b000, decoded.alu_op, decoded.alu_alt, aluADD);
    check(decoded.valid == 1, "addi: valid", fails);
    check(decoded.pc == 32'h00000040, "addi: pc", fails);
    check(decoded.op1_src == OP1_RS1 && decoded.op2_src == OP2_IMM, "addi: operand sources", fails);
    check(decoded.imm == 32'hFFFFFFFD, "addi: imm_i sign extended", fails);
    check(decoded.rs1 == 100 && decoded.rs1_nr == 5, "addi: rs1 value and number", fails);
    check(decoded.rs2_nr == 0, "addi: rs2 not used", fails);
    check(decoded.alu_op == aluADD && decoded.alu_alt == 0, "addi: ALU op", fails);
    check(decoded.rd == 7 && decoded.jump == J_NONE && decoded.mem_rd == 0 && decoded.mem_wr == 0,
          "addi: rd and no side effects", fails);

    // SRAI x7, x6, 3 (funct7 bit 5 selects the arithmetic shift)
    decode_instr({f7_alt, 5'b00011, regn(6), 3'b101, regn(7), opIMM});
    check(decoded.alu_op == aluSRL && decoded.alu_alt == 1, "srai: ALU op with alt", fails);
    check(decoded.imm[4:0] == 3, "srai: shift amount", fails);
    check(decoded.rs1 == 32'hFFFFFFF9, "srai: rs1 = x6 = -7", fails);

    // SUB x8, x5, x6 and AND x8, x5, x6
    decode_instr(enc_r(opREG, 3'b000, f7_alt, 8, 5, 6));
    check(decoded.op1_src == OP1_RS1 && decoded.op2_src == OP2_RS2, "sub: operand sources", fails);
    check(decoded.alu_op == aluADD && decoded.alu_alt == 1, "sub: ALU op with alt", fails);
    check(decoded.rs1 == 100 && decoded.rs2 == 32'hFFFFFFF9, "sub: register values", fails);
    check(decoded.rs1_nr == 5 && decoded.rs2_nr == 6, "sub: register numbers", fails);
    decode_instr(enc_r(opREG, 3'b111, f7_0, 8, 5, 6));
    check(decoded.alu_op == aluAND && decoded.alu_alt == 0, "and: ALU op", fails);

    // x0 reads as zero even if someone tried to write it
    decode_instr(enc_r(opREG, 3'b000, f7_0, 8, 0, 0));
    check(decoded.rs1 == 0 && decoded.rs2 == 0, "x0 reads as zero", fails);

    // LUI x9, 0x12345 and AUIPC x9, 0x12345
    decode_instr(enc_u(opLUI, 9, 32'h12345));
    check(decoded.op1_src == OP1_ZERO && decoded.op2_src == OP2_IMM, "lui: 0 + imm", fails);
    check(decoded.imm == 32'h12345000 && decoded.rd == 9, "lui: imm_u", fails);
    check(decoded.rs1_nr == 0 && decoded.rs2_nr == 0, "lui: no register operands", fails);
    decode_instr(enc_u(opAUIPC, 9, 32'h12345), 32'h80);
    check(decoded.op1_src == OP1_PC && decoded.op2_src == OP2_IMM, "auipc: pc + imm", fails);
    check(decoded.pc == 32'h00000080, "auipc: pc", fails);

    // JAL x1, -8 and JALR x0, x5, 4
    decode_instr(enc_j(1, -8));
    check(decoded.jump == J_JAL && decoded.rd == 1, "jal: jump type and link", fails);
    check(decoded.imm == 32'hFFFFFFF8, "jal: imm_j", fails);
    check(decoded.op1_src == OP1_PC && decoded.op2_src == OP2_FOUR, "jal: link = pc + 4", fails);
    decode_instr(enc_j(0, 32'h100));
    check(decoded.imm == 32'h00000100 && decoded.rd == 0, "jal: positive imm_j", fails);
    decode_instr(enc_i(opJALR, 3'b000, 0, 5, 4));
    check(decoded.jump == J_JALR && decoded.imm == 4 && decoded.rs1_nr == 5, "jalr", fails);

    // BLT x5, x6, -16
    decode_instr(enc_b(3'b100, 5, 6, -16));
    check(decoded.jump == J_BRANCH && decoded.funct3 == 3'b100, "blt: jump type and condition", fails);
    check(decoded.imm == 32'hFFFFFFF0, "blt: imm_b", fails);
    check(decoded.rs1_nr == 5 && decoded.rs2_nr == 6 && decoded.rd == 0, "blt: operands, no rd", fails);
    decode_instr(enc_b(3'b000, 5, 6, 32'h7FE));
    check(decoded.imm == 32'h000007FE, "beq: positive imm_b", fails);

    // LW x8, 8(x5) and SW x6, -4(x5)
    decode_instr(enc_i(opLOAD, 3'b010, 8, 5, 8));
    check(decoded.mem_rd == 1 && decoded.mem_wr == 0 && decoded.rd == 8, "lw: load flags", fails);
    check(decoded.op1_src == OP1_RS1 && decoded.op2_src == OP2_IMM && decoded.imm == 8, "lw: address", fails);
    check(decoded.funct3 == 3'b010 && decoded.rs2_nr == 0, "lw: width, no rs2", fails);
    decode_instr(enc_s(opSTORE, 3'b001, 5, 6, -4));
    check(decoded.mem_wr == 1 && decoded.mem_rd == 0 && decoded.rd == 0, "sh: store flags", fails);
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
    decode_instr({12'hC00, regn(0), 3'b010, regn(5), opSYSTEM});       // rdcycle
    check(decoded.op1_src == OP1_ZERO && decoded.op2_src == OP2_IMM && decoded.rd == 5, "rdcycle: 0 + counter", fails);
    check(decoded.imm > 10, "rdcycle: cycles have passed", fails);
    decode_instr({12'hC02, regn(0), 3'b010, regn(5), opSYSTEM});       // rdinstret
    check(decoded.imm > 10 && decoded.imm < 200, "rdinstret: plausible count", fails);
    n1 = decoded.imm;
    decode_instr(enc_i(opIMM, 3'b000, 1, 0, 1));                       // one instruction in between
    decode_instr({12'hC02, regn(0), 3'b010, regn(5), opSYSTEM});
    // the difference counts the first read itself plus the instructions in between
    check(decoded.imm == n1 + 2, "rdinstret: counts the instructions in between", fails);
    decode_instr({12'hC82, regn(0), 3'b010, regn(5), opSYSTEM});       // rdinstreth
    check(decoded.imm == 0, "rdinstreth: high half is zero", fails);
    decode_instr({12'hC01, regn(0), 3'b001, regn(5), opSYSTEM});       // csrrw: not a counter read
    check(decoded.rd == 0, "csrrw: nop", fails);

    if (Selb != 0) begin                 // Assignment 4.1 (make unit-decode SELB=1)
      // SELB x7, x5, x6
      decode_instr(enc_r(opCUSTOM0, 3'b000, f7_0, 7, 5, 6));
      check(decoded.alu_op == aluSELB && decoded.rd == 7, "selb: ALU op", fails);
      check(decoded.rs1_nr == 5 && decoded.rs2_nr == 6, "selb: register operands", fails);
    end

    // Registers read are reported to the hazard unit (combinational)
    instr   <= enc_r(opREG, 3'b000, f7_0, 8, 5, 6);
    fetched <= '{pc: '0, valid: 1'b1};
    #1;
    check(id_rs1 == 5 && id_rs2 == 6, "id_rs1/id_rs2 for add", fails);
    instr <= enc_i(opLOAD, 3'b010, 8, 5, 8);
    #1;
    check(id_rs1 == 5 && id_rs2 == 0, "id_rs1/id_rs2 for lw", fails);
    instr <= enc_u(opLUI, 9, 1);
    #1;
    check(id_rs1 == 0 && id_rs2 == 0, "id_rs1/id_rs2 for lui", fails);
    fetched.valid <= 0;
    instr <= enc_r(opREG, 3'b000, f7_0, 8, 5, 6);
    #1;
    check(id_rs1 == 0 && id_rs2 == 0, "id_rs1/id_rs2 for a bubble", fails);

    // Read-through: a register written this cycle is seen by the decode
    regwrite <= '{rd: regn(5), data: Word'(55)};
    decode_instr(enc_r(opREG, 3'b000, f7_0, 8, 5, 5));
    regwrite <= '{rd: regn(0), data: '0};
    check(decoded.rs1 == 55 && decoded.rs2 == 55, "read-through from writeback", fails);
    decode_instr(enc_r(opREG, 3'b000, f7_0, 8, 5, 5));
    check(decoded.rs1 == 55, "register file keeps the written value", fails);

    // Bubble, flush and stall all produce a NOP packet
    fetched.valid <= 0;
    cycle;
    check(decoded.valid == 0 && decoded.rd == 0 && decoded.mem_wr == 0, "bubble in: NOP out", fails);
    flush <= 1;
    decode_instr(enc_s(opSTORE, 3'b010, 5, 6, 0));
    flush <= 0;
    check(decoded.valid == 0 && decoded.mem_wr == 0, "flush: NOP out", fails);

    // Stall: NOP out, and the instruction is kept for the next cycle even
    // though the SRAM output (instr) has moved on
    stall <= 1;
    decode_instr(enc_s(opSTORE, 3'b010, 5, 6, 0));
    check(decoded.valid == 0 && decoded.mem_wr == 0, "stall: NOP out", fails);
    stall <= 0;
    decode_instr(enc_i(opIMM, 3'b000, 1, 0, 1));     // a different instruction on the port
    check(decoded.mem_wr == 1 && decoded.rs2_nr == 6, "after stall: held instruction decoded", fails);
    decode_instr(enc_i(opIMM, 3'b000, 1, 0, 1));
    check(decoded.mem_wr == 0 && decoded.rd == 1, "then the next instruction", fails);

    // Hold: the ID/EX register does not change
    hold <= 1;
    decode_instr(enc_s(opSTORE, 3'b010, 5, 6, 0));
    check(decoded.mem_wr == 0 && decoded.rd == 1, "hold: ID/EX register unchanged", fails);
    hold <= 0;
    cycle;
    check(decoded.mem_wr == 1, "after hold: decode continues", fails);

    finish("decode", fails);
    done = 1;
  end
endmodule
