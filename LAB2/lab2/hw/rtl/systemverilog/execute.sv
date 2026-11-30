import riscv_lib::*;

// Execute stage: operand selection (with forwarding as decided by the
// hazard unit), ALU, branch resolution and jump target computation.
// A taken branch/jump is reported combinationally through
// 'redirect' so that the fetch and decode stages can flush the two
// wrong-path instructions in the same cycle.
module execute
   ( input  logic      clk,
     input  logic      reset,
     input  ExecPacket decoded,
     //input  RegWrite   regwrite,     // MEM/WB result, for forwarding
     input FwdValues  fwd,
     input  Forward_t  fwd_rs1,
     input  Forward_t  fwd_rs2,
     input  logic      hold,         // memory wait: hold everything
     output MemPacket  mem,
     output Redirect   redirect,
     output logic      halt );

  MemPacket exmem;       // = mem (instruction now in MEM)
  Word      rs1, rs2;    // register values after forwarding
  Word      A, B;        // ALU operands
  Word      alu_res;
  logic     cond;        // branch condition true
  logic     taken;
  Word      base;        // jump target base

  assign mem = exmem;

  //---------------------------- Forwarding ----------------------------------
  always_comb begin
    case (fwd_rs1)
      FWD_MEM: rs1 = fwd.mem;
      FWD_WB:  rs1 = fwd.wb;
      FWD_MEM1: rs1 = fwd.mem1;
      FWD_WB1:  rs1 = fwd.wb1;
      default: rs1 = decoded.rs1;
    endcase
    case (fwd_rs2)
      FWD_MEM: rs2 = fwd.mem;
      FWD_WB:  rs2 = fwd.wb;
      FWD_MEM1: rs2 = fwd.mem1;
      FWD_WB1:  rs2 = fwd.wb1;
      default: rs2 = decoded.rs2;
    endcase
    case (decoded.op1_src)
      OP1_RS1: A = rs1;
      OP1_PC:  A = decoded.pc;
      default: A = '0;                 // OP1_ZERO
    endcase
    case (decoded.op2_src)
      OP2_RS2: B = rs2;
      OP2_IMM: B = decoded.imm;
      default: B = 32'd4;              // OP2_FOUR
    endcase
  end

  //---------------------------- ALU -----------------------------------------
  always_comb begin
    case (decoded.alu_op)
      // TODO (Assignment 1.1): implement aluADD (A - B when alu_alt = 1),
      // aluSLL, aluSLT, aluSLTU, aluXOR, aluOR and aluAND according to the
      // table in the lab text. aluSRL below shows how the operands are read
      // and how the result is written.
      // DONE
      aluADD:   alu_res = decoded.alu_alt ? (A - B) : (A + B);
      aluSLL:   alu_res = A << B[4:0];         // << is logical, <<< is arithmetic
      aluSLT:   alu_res = $signed(A) < $signed(B);
      aluSLTU:  alu_res = $unsigned(A) < $unsigned(B);
      aluXOR:   alu_res = A ^ B;
      aluSRL:   alu_res = decoded.alu_alt ? Word'($signed(A) >>> B[4:0]) : A >> B[4:0];
      aluOR:    alu_res = A | B;
      aluAND:   alu_res = A & B;
      // TODO (Assignment 4.1): aluSELB, rd = rs2 if rs1[0] else 0
      //aluSELB:  alu_res = B & {32{A[0]}};
      aluSELB:  alu_res = A[0] ? B : 0;
      default: alu_res = '0;
    endcase
  end // taken = J_BRANCH & !J_NONE

  //---------------------------- Branches and jumps --------------------------
  // TODO (Assignment 1.1): evaluate the branch condition selected by
  // decoded.funct3 (brEQ, brNE, brLT, brGE, brLTU, brGEU) on the forwarded
  // register values rs1 and rs2.
  // DONE
  //assign cond = 1'b0;
  always_comb begin
    case (decoded.funct3)
      brEQ: cond = rs1 == rs2;
      brNE: cond = rs1 != rs2;
      brLT: cond = $signed(rs1) < $signed(rs2);
      brGE: cond = $signed(rs1) >= $signed(rs2);
      brLTU: cond = $unsigned(rs1) < $unsigned(rs2);
      brGEU: cond = $unsigned(rs1) >= $unsigned(rs2);
      default: cond = 1'b0;
    endcase
  end

  assign base  = (decoded.jump == J_JALR) ? rs1 : decoded.pc;
  assign taken = (decoded.jump == J_BRANCH) ? cond :
                 (decoded.jump == J_NONE)   ? 1'b0 : 1'b1;

  always_comb begin
    redirect.target = (decoded.jump == J_JALR) ? (base + decoded.imm) & 32'hFFFFFFFE
                                               :  base + decoded.imm;
    // Resolved only once the pipeline moves again
    redirect.taken  = taken & ~hold;
  end

  assign halt = (decoded.jump == J_HALT) && !hold;

  //---------------------------- EX/MEM register -----------------------------
  always_ff @(posedge clk) begin
    if (reset)
      exmem <= NOP_Mem;
    else if (!hold) begin
      exmem.result <= alu_res;
      exmem.data   <= rs2;
      exmem.funct3 <= decoded.funct3;
      exmem.mem_rd <= decoded.mem_rd;
      exmem.mem_wr <= decoded.mem_wr;
      exmem.rd     <= decoded.rd;
    end
  end

endmodule
