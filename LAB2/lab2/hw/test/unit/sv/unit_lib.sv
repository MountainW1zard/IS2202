// Helpers shared by the per-stage unit tests: a check function that counts
// failures, RV32I instruction encoders and packet constructors
// (SystemVerilog version of unit_lib.vhdl).
package unit_lib;
  import riscv_lib::*;

  // A check fails when the condition is not 1, so an X counts as a failure
  function automatic void check(input logic ok, input string msg, ref int fails);
    if (ok !== 1'b1) begin
      fails++;
      $display("** Error: FAILED: %s", msg);
    end
  endfunction

  function automatic void finish(input string name, input int fails);
    if (fails == 0)
      $display("** Note: %s: PASS", name);
    else
      $display("** Error: %s: FAIL, %0d check(s) failed", name, fails);
  endfunction

  function automatic RegNr regn(input int n);
    return RegNr'(n);
  endfunction

  // Instruction encoders (immediates as signed integers)
  function automatic Word enc_r(input Opcode opc, input Funct3 f3, input logic [6:0] f7,
                                input int rd, rs1, rs2);
    return {f7, regn(rs2), regn(rs1), f3, regn(rd), opc};
  endfunction

  function automatic Word enc_i(input Opcode opc, input Funct3 f3, input int rd, rs1, imm);
    logic [11:0] i = imm[11:0];
    return {i, regn(rs1), f3, regn(rd), opc};
  endfunction

  function automatic Word enc_s(input Opcode opc, input Funct3 f3, input int rs1, rs2, imm);
    logic [11:0] i = imm[11:0];
    return {i[11:5], regn(rs2), regn(rs1), f3, i[4:0], opc};
  endfunction

  function automatic Word enc_b(input Funct3 f3, input int rs1, rs2, imm);
    logic [12:0] i = imm[12:0];
    return {i[12], i[10:5], regn(rs2), regn(rs1), f3, i[4:1], i[11], opBRANCH};
  endfunction

  function automatic Word enc_u(input Opcode opc, input int rd, imm20);
    return {imm20[19:0], regn(rd), opc};
  endfunction

  function automatic Word enc_j(input int rd, imm);
    logic [20:0] i = imm[20:0];
    return {i[20], i[10:1], i[11], i[19:12], regn(rd), opJAL};
  endfunction

  // ExecPacket with the given fields, everything else as in NOP_Exec
  function automatic ExecPacket exec_pkt(input int pc, rs1, rs2, rs1_nr, rs2_nr,
                                         input Op1_t op1, input Op2_t op2, input int imm,
                                         input ALUOp alu, input logic alt, input Funct3 f3,
                                         input Jump_t jump, input logic mem_rd, mem_wr,
                                         input int rd);
    ExecPacket p = NOP_Exec;
    p.valid   = 1'b1;
    p.pc      = pc;
    p.rs1     = rs1;
    p.rs2     = rs2;
    p.rs1_nr  = regn(rs1_nr);
    p.rs2_nr  = regn(rs2_nr);
    p.op1_src = op1;
    p.op2_src = op2;
    p.imm     = imm;
    p.alu_op  = alu;
    p.alu_alt = alt;
    p.funct3  = f3;
    p.jump    = jump;
    p.mem_rd  = mem_rd;
    p.mem_wr  = mem_wr;
    p.rd      = regn(rd);
    return p;
  endfunction

endpackage
