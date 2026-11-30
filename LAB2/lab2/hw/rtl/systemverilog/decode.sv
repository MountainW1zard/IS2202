import riscv_lib::*;

// Decode stage: register file, immediate generation and instruction
// decoding into an ExecPacket for the execute stage.
//
// The register file is written at the clock edge by the writeback stage and
// is read-through (a value written in this cycle is visible to the
// instruction being decoded). The registers the instruction reads are
// reported to the hazard unit, which may stall this stage for one cycle
// (a bubble goes to EX). While the memory stage waits for an external
// access the whole pipeline holds, including the ID/EX register.
//
// The stage also owns the two performance counters of the RISC-V
// unprivileged ISA, cycle and instret (64 bits each), readable with
// rdcycle, rdcycleh, rdinstret and rdinstreth. A counter read is turned
// into "rd = 0 + counter", the same path LUI uses. The value is sampled
// when the read is decoded, so the difference of two rdinstret reads is
// the number of instructions between them plus one (the first read).
module decode
   ( input  logic       clk,
     input  logic       reset,
     input  logic       flush,
     input  logic       stall,       // load-use: hold IF/ID, bubble into EX
     input  logic       hold,        // memory wait: hold everything
     output ExecPacket  decoded,
     output RegNr       id_rs1,      // registers read by this instruction
     output RegNr       id_rs2,     // (0 = not used)
     // New
     input IssuePacket issued, 
     input Word rf_rs1_val,   // Values in registers, presented by RF
     input Word rf_rs2_val,
     output RegNr rf_rs1,     // registers to read, presented to RF
     output RegNr rf_rs2,
     input logic ex1_valid //  Valid instr in S1's EX (?)
   );

  // Instruction fields
  Opcode opc;
  RegNr  rd, rs1, rs2;
  Funct3 funct3;

  Word       imm_i, imm_s, imm_b, imm_u, imm_j;
  Word       rs1_val, rs2_val;
  logic      uses_rs1, uses_rs2;
  ExecPacket ex;                     // = decoded

  // Performance counters (CSRs 0xC00/0xC80 cycle, 0xC02/0xC82 instret)
  logic [11:0] csr;
  logic [63:0] cycle_cnt   = '0;
  logic [63:0] instret_cnt = '0;
  Word         csr_value;
  logic [1:0]  csr_sel;              // high half, instret

  Word cur;
  assign cur     = issued.instr[31:0];
  assign decoded = ex;

  assign opc    = cur[6:0];
  assign rd     = cur[11:7];
  assign rs1    = cur[19:15];
  assign rs2    = cur[24:20];
  assign funct3 = cur[14:12];
  assign csr    = cur[31:20];

  //---------------------------- Immediates ----------------------------------
  assign imm_i = {{20{cur[31]}}, cur[31:20]};
  assign imm_u = {cur[31:12], 12'h000};
  // TODO (Assignment 1.4): the S, B and J immediates (see the instruction
  // formats in the lab text; imm_i and imm_u above show the two patterns).
  assign imm_s = {{20{cur[31]}}, cur[31:25], cur[11:7]};
  assign imm_b = {{19{cur[31]}}, cur[31], cur[7], cur[30:25], cur[11:8], 1'b0};
  assign imm_j = {{12{cur[31]}}, cur[19:12], cur[20], cur[30:21], 1'b0};

  //---------------------------- Register file read --------------------------
  // TODO (Assignment 1.4): x0 must always read as zero, and a value being
  // written back in this cycle (regwrite) must be read through.
  //assign rs1_val = (rs1 == 0) ? '0 : RegisterFile[rs1];
  //assign rs2_val = (rs2 == 0) ? '0 : RegisterFile[rs2];

  assign rf_rs1 = rs1;
  assign rf_rs2 = rs2;

  assign rs1_val = rf_rs1_val;
  assign rs2_val = rf_rs2_val;
  //always_comb begin
  //  if(rs1 == 0)
  //    rs1_val = '0;
  //  else if(regwrite.rd == rs1)
  //    rs1_val = regwrite.data;
  //  else
  //    rs1_val = RegisterFile[rs1];
  //  
  //  if(rs2 == 0)
  //    rs2_val = '0;
  //  else if(regwrite.rd == rs2)
  //    rs2_val = regwrite.data;
  //  else
  //    rs2_val = RegisterFile[rs2];
  //end


  //---------------------------- Counter selected by a CSR read -------------
  logic [63:0] instret_value;
  always_comb begin
    instret_value = instret_cnt;

    if(ex.valid)
      instret_value = instret_value + 64'd1;

    if(ex1_valid)
      instret_value = instret_value + 64'd1;

  end

  assign csr_sel = {csr[7], csr[1]};
  always_comb begin
    case (csr_sel)
      2'b00:   csr_value = cycle_cnt[31:0];       // cycle, time
      2'b01:   csr_value = instret_value[31:0];     // instret
      2'b10:   csr_value = cycle_cnt[63:32];      // cycleh, timeh
      default: csr_value = instret_value[63:32];    // instreth
    endcase
  end

  //---------------------------- Registers read (to the hazard unit) ---------
  // TODO (Assignment 4.1): the custom-0 instruction reads rs1 and rs2 too
  assign uses_rs1 = (opc == opJALR || opc == opBRANCH || opc == opLOAD ||
                     opc == opSTORE || opc == opIMM || opc == opREG 
                    || opc == opCUSTOM0);
  assign uses_rs2 = (opc == opBRANCH || opc == opSTORE || opc == opREG 
                    || opc == opCUSTOM0);

  assign id_rs1 = (issued.valid[0] && uses_rs1) ? rs1 : '0;
  assign id_rs2 = (issued.valid[0] && uses_rs2) ? rs2 : '0;

  //---------------------------- Register file write (from the writeback stage)
  //always @(posedge clk)
  //  if (regwrite.rd != 0)
  //    RegisterFile[regwrite.rd] <= regwrite.data;

  //---------------------------- Decode --------------------------------------
  always_ff @(posedge clk) begin

    // Performance counters: every clock, and every instruction leaving EX
    cycle_cnt <= cycle_cnt + 1;
    //if (ex.valid && !hold)
    //  instret_cnt <= instret_cnt + 1;

    if(!hold) begin
      if(ex.valid) begin
        if(ex1_valid) 
          instret_cnt <= instret_cnt + 64'd2;
        else
          instret_cnt <= instret_cnt + 64'd1;
      end
      else if (ex1_valid) begin
        instret_cnt <= instret_cnt + 64'd1;
      end
    end
    // Keep the instruction while stalled
    // removed

    if (reset)
      ex <= NOP_Exec;
    else if (hold)
      ;                                // ID/EX register holds
    else if(flush || stall || !issued.valid[0])
      ex <= NOP_Exec;
    // TODO (Assignment 1.4): an invalid instruction, a flush or a stall
    // must send a bubble (NOP_Exec) into the execute stage.
    else begin
      ex        <= NOP_Exec;
      ex.valid  <= 1'b1;
      ex.pc     <= issued.pc;
      ex.rs1    <= rs1_val;
      ex.rs2    <= rs2_val;
      ex.funct3 <= funct3;
      if (uses_rs1) ex.rs1_nr <= rs1;
      if (uses_rs2) ex.rs2_nr <= rs2;

      case (opc)
        opLUI: begin                   // rd = imm
          ex.op1_src <= OP1_ZERO;
          ex.op2_src <= OP2_IMM;
          ex.imm     <= imm_u;
          ex.rd      <= rd;
        end

        opAUIPC: begin                 // rd = pc + imm
          ex.op1_src <= OP1_PC;
          ex.op2_src <= OP2_IMM;
          ex.imm     <= imm_u;
          ex.rd      <= rd;
        end

        opJAL: begin                   // rd = pc + 4, pc = pc + imm
          ex.op1_src <= OP1_PC;
          ex.op2_src <= OP2_FOUR;
          ex.imm     <= imm_j;
          ex.jump    <= J_JAL;
          ex.rd      <= rd;
        end

        // TODO (Assignment 1.4): decode opJALR (rd = pc + 4, pc = rs1 + imm),
        // opBRANCH (pc = pc + imm if condition), opLOAD (rd = mem[rs1 + imm]),
        // opSTORE (mem[rs1 + imm] = rs2), opIMM (rd = rs1 op imm; the ALU
        // operation is funct3, SRAI is selected by bit 30) and opREG
        // (rd = rs1 op rs2; the alternative operation is bit 30).

        opJALR: begin
          ex.op1_src  <= OP1_PC;
          ex.op2_src  <= OP2_FOUR;
          ex.imm      <= imm_i;
          ex.jump     <= J_JALR;
          ex.rd       <= rd;
        end

        opBRANCH: begin
          ex.op1_src  <= OP1_PC;
          ex.op2_src  <= OP2_IMM;
          ex.imm      <= imm_b;
          ex.jump     <= J_BRANCH;
          //ex.rd       <= rd;
        end

        opLOAD: begin
          ex.op1_src  <= OP1_RS1;
          ex.op2_src  <= OP2_IMM;
	  ex.alu_op   <= aluADD;
          ex.imm      <= imm_i;
          ex.rd       <= rd;
	  ex.mem_rd   <= 1'b1;
        end

        opSTORE: begin
          ex.op1_src  <= OP1_RS1;
          ex.op2_src  <= OP2_IMM;
          ex.imm      <= imm_s;
	  ex.alu_op   <= aluADD;
	  ex.mem_wr   <= 1'b1;
          //ex.rd       <= rd;
        end

        opIMM: begin
          ex.op1_src  <= OP1_RS1;
          ex.op2_src  <= OP2_IMM;
          ex.imm      <= imm_i;
	  ex.alu_op   <= {1'b0, funct3};
	  ex.alu_alt  <= (funct3 == 3'b101) ? cur[30] : 1'b0;
          ex.rd       <= rd;
        end

        opREG: begin
          ex.op1_src  <= OP1_RS1;
          ex.op2_src  <= OP2_RS2;
	  ex.alu_op   <= {1'b0, funct3};
	  ex.alu_alt  <= cur[30];
          ex.rd       <= rd;
        end

        // TODO (Assignment 4.1): decode the custom-0 opcode (selb, R-type,
        // funct3 = 0): operands rs1 and rs2, ALU operation aluSELB, writes rd.
        opCUSTOM0: begin
          ex.op1_src  <= OP1_RS1;
          ex.op2_src  <= OP2_RS2;
          ex.rd       <= rd;
          ex.alu_op   <= aluSELB;
        end

        opSYSTEM: begin
          if (funct3 == 3'b000 && cur[20]) begin      // EBREAK: stop the core
            ex.jump <= J_HALT;
            ex.imm  <= 32'd4;
          end else if (funct3 == 3'b010 && rs1 == 0 && csr[11:8] == 4'hC) begin
            ex.op1_src <= OP1_ZERO;    // rdcycle/rdinstret (csrrs rd, csr, x0):
            ex.op2_src <= OP2_IMM;     // rd = 0 + counter
            ex.imm     <= csr_value;
            ex.rd      <= rd;
          end                          // ECALL and other CSR instructions: nop
        end

        opFENCE: begin
          if (funct3 == 3'b001) begin  // FENCE.I: refetch what follows, so
            ex.jump <= J_JAL;          // that stores to code are visible
            ex.imm  <= 32'd4;
          end                          // FENCE: nop
        end

        default: ;                     // unknown: nop
      endcase
    end
  end

endmodule
