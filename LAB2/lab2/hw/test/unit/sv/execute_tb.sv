import riscv_lib::*;
import unit_lib::*;

// Unit test for the execute stage (Lab 1, Assignments 1.1 and 4.1), with
// the forwarding sources of both slots (Lab 2, Assignment 1.10). The
// testbench connects the slot 0 EX/MEM source to the stage's own output, as
// riscv_top does for slot 0, and drives the other sources itself.
module execute_tb #(parameter int Selb = 0);    // 1: also test selb (Assignment 4.1)
  logic      clk = 0;
  logic      reset = 1;
  ExecPacket decoded = NOP_Exec;
  FwdValues  fwd;
  Word       fwd_wb = '0, fwd_mem1 = '0, fwd_wb1 = '0;   // the sources the testbench drives
  Forward_t  fwd_rs1 = FWD_NONE;
  Forward_t  fwd_rs2 = FWD_NONE;
  logic      hold = 0;
  MemPacket  mem;
  Redirect   redirect;
  logic      halt;
  bit        done = 0;
  int        fails = 0;

  initial while (!done) #5 clk = ~clk;

  execute DUT
    (.clk(clk), .reset(reset), .decoded(decoded), .fwd(fwd), .fwd_rs1(fwd_rs1),
     .fwd_rs2(fwd_rs2), .hold(hold), .mem(mem), .redirect(redirect), .halt(halt));

  assign fwd = '{mem: mem.result, wb: fwd_wb, mem1: fwd_mem1, wb1: fwd_wb1};

  task cycle;
    @(posedge clk); #1;
  endtask

  // ALU test: rs1 op rs2 through the EX/MEM register
  task alu(input string name, input int a, b, input ALUOp op, input logic alt, input Word expected);
    decoded <= exec_pkt(0, a, b, 1, 2, OP1_RS1, OP2_RS2, 0, op, alt, 3'b000, J_NONE, 0, 0, 3);
    #1;
    cycle;
    check(mem.result == expected, $sformatf("%s: result %08h", name, mem.result), fails);
    check(mem.rd == 3 && mem.mem_rd == 0 && mem.mem_wr == 0, $sformatf("%s: packet fields", name), fails);
  endtask

  // Branch test: condition evaluated combinationally
  task branch(input string name, input Funct3 f3, input int a, b, input bit expect_taken);
    decoded <= exec_pkt(32'h100, a, b, 1, 2, OP1_RS1, OP2_RS2, -32, aluADD, 0, f3, J_BRANCH, 0, 0, 0);
    #1;
    check((redirect.taken == 1) == expect_taken, $sformatf("%s: taken", name), fails);
    if (expect_taken)
      check(redirect.target == 32'h000000E0, $sformatf("%s: target = pc + imm", name), fails);
  endtask

  initial begin
    cycle;
    reset <= 0;
    cycle;
    check(mem.rd == 0 && mem.mem_rd == 0 && mem.mem_wr == 0, "reset: NOP packet", fails);
    check(redirect.taken == 0 && halt == 0, "reset: no redirect", fails);

    // ALU operations
    alu("add",  3, 4,   aluADD,  0, 32'h00000007);
    alu("add neg", -3, 1, aluADD, 0, 32'hFFFFFFFE);
    alu("sub",  3, 4,   aluADD,  1, 32'hFFFFFFFF);
    alu("sll",  1, 36,  aluSLL,  0, 32'h00000010);          // shift amount mod 32
    alu("slt",  -1, 1,  aluSLT,  0, 32'h00000001);
    alu("slt",  1, -1,  aluSLT,  0, 32'h00000000);
    alu("sltu", 1, -1,  aluSLTU, 0, 32'h00000001);
    alu("sltu", -1, 1,  aluSLTU, 0, 32'h00000000);
    alu("xor",  32'hF0F0, 32'hFF00, aluXOR, 0, 32'h00000FF0);
    alu("srl",  -16, 2, aluSRL,  0, 32'h3FFFFFFC);
    alu("sra",  -16, 2, aluSRL,  1, 32'hFFFFFFFC);
    alu("or",   32'hF0F0, 32'hFF00, aluOR,  0, 32'h0000FFF0);
    alu("and",  32'hF0F0, 32'hFF00, aluAND, 0, 32'h0000F000);
    if (Selb != 0) begin                      // Assignment 4.1 (make unit-execute SELB=1)
      alu("selb set",   5, 32'h1234, aluSELB, 0, 32'h00001234);
      alu("selb clear", 6, 32'h1234, aluSELB, 0, 32'h00000000);
    end

    // Operand sources: pc + imm (auipc), pc + 4 (jal link), 0 + imm (lui), rs1 + imm
    decoded <= exec_pkt(32'h200, 0, 0, 0, 0, OP1_PC, OP2_IMM, 32'h1000, aluADD, 0, 3'b000, J_NONE, 0, 0, 3);
    #1; cycle;
    check(mem.result == 32'h00001200, "auipc: pc + imm", fails);
    decoded <= exec_pkt(32'h200, 0, 0, 0, 0, OP1_PC, OP2_FOUR, 32'h1000, aluADD, 0, 3'b000, J_NONE, 0, 0, 3);
    #1; cycle;
    check(mem.result == 32'h00000204, "link: pc + 4", fails);
    decoded <= exec_pkt(32'h200, 77, 0, 1, 0, OP1_ZERO, OP2_IMM, 32'h1000, aluADD, 0, 3'b000, J_NONE, 0, 0, 3);
    #1; cycle;
    check(mem.result == 32'h00001000, "lui: 0 + imm", fails);
    decoded <= exec_pkt(32'h200, 77, 5, 1, 2, OP1_RS1, OP2_IMM, -7, aluADD, 0, 3'b010, J_NONE, 1, 0, 3);
    #1; cycle;
    check(mem.result == 70 && mem.mem_rd == 1 && mem.funct3 == 3'b010, "lw: rs1 + imm, flags", fails);
    check(mem.data == 5, "store data = rs2", fails);

    // Branch conditions
    branch("beq taken",      brEQ,  5, 5,  1);
    branch("beq not taken",  brEQ,  5, 6,  0);
    branch("bne taken",      brNE,  5, 6,  1);
    branch("bne not taken",  brNE,  5, 5,  0);
    branch("blt taken",      brLT,  -1, 1, 1);
    branch("blt not taken",  brLT,  1, -1, 0);
    branch("bge taken",      brGE,  1, -1, 1);
    branch("bge equal",      brGE,  3, 3,  1);
    branch("bge not taken",  brGE,  -1, 1, 0);
    branch("bltu taken",     brLTU, 1, -1, 1);
    branch("bltu not taken", brLTU, -1, 1, 0);
    branch("bgeu taken",     brGEU, -1, 1, 1);
    branch("bgeu not taken", brGEU, 1, -1, 0);

    // Jumps
    decoded <= exec_pkt(32'h100, 0, 0, 0, 0, OP1_PC, OP2_FOUR, 32'h40, aluADD, 0, 3'b000, J_JAL, 0, 0, 1);
    #1;
    check(redirect.taken == 1 && redirect.target == 32'h00000140, "jal: target = pc + imm", fails);
    check(halt == 0, "jal: no halt", fails);
    decoded <= exec_pkt(32'h100, 32'h1001, 0, 5, 0, OP1_PC, OP2_FOUR, 8, aluADD, 0, 3'b000, J_JALR, 0, 0, 1);
    #1;
    check(redirect.taken == 1 && redirect.target == 32'h00001008, "jalr: target = (rs1 + imm) & ~1", fails);
    decoded <= exec_pkt(32'h100, 0, 0, 0, 0, OP1_PC, OP2_FOUR, 4, aluADD, 0, 3'b000, J_HALT, 0, 0, 0);
    #1;
    check(redirect.taken == 1 && redirect.target == 32'h00000104 && halt == 1, "ebreak: halt and flush", fails);
    decoded <= NOP_Exec;
    #1;
    check(redirect.taken == 0 && halt == 0, "nop: nothing", fails);

    // Forwarding from EX/MEM: first produce x3 = 0x1234, then use it
    decoded <= exec_pkt(0, 32'h1234, 0, 0, 0, OP1_RS1, OP2_IMM, 0, aluADD, 0, 3'b000, J_NONE, 0, 0, 3);
    #1; cycle;
    check(mem.result == 32'h00001234 && mem.rd == 3, "producer in EX/MEM", fails);
    decoded <= exec_pkt(0, 99, 99, 3, 3, OP1_RS1, OP2_IMM, 1, aluADD, 0, 3'b000, J_NONE, 0, 0, 4);
    fwd_rs1 <= FWD_MEM;
    #1; cycle;
    check(mem.result == 32'h00001235, "forward rs1 from EX/MEM", fails);
    // Forwarding from MEM/WB (slot 0 result being written back)
    fwd_wb <= 32'h00000050;
    decoded <= exec_pkt(0, 99, 99, 3, 3, OP1_RS1, OP2_RS2, 0, aluADD, 0, 3'b000, J_NONE, 0, 0, 4);
    fwd_rs1 <= FWD_WB;
    fwd_rs2 <= FWD_NONE;
    #1; cycle;
    check(mem.result == 32'h000000B3, "forward rs1 from MEM/WB, rs2 from packet", fails);
    fwd_rs1 <= FWD_NONE;
    fwd_rs2 <= FWD_WB;
    #1; cycle;
    check(mem.result == 32'h000000B3 && mem.data == 32'h00000050, "forward rs2 (also store data)", fails);
    // Forwarded operands are used by branches too
    decoded <= exec_pkt(0, 1, 99, 3, 3, OP1_RS1, OP2_RS2, 8, aluADD, 0, brEQ, J_BRANCH, 0, 0, 0);
    fwd_rs1 <= FWD_WB;
    fwd_rs2 <= FWD_WB;
    #1;
    check(redirect.taken == 1, "branch compares forwarded values", fails);
    fwd_rs1 <= FWD_NONE;
    fwd_rs2 <= FWD_NONE;

    // Forwarding from slot 1 (Lab 2): its EX/MEM and MEM/WB results
    fwd_mem1 <= 32'h00000300;
    fwd_wb1  <= 32'h00004000;
    decoded <= exec_pkt(0, 99, 99, 3, 4, OP1_RS1, OP2_RS2, 0, aluADD, 0, 3'b000, J_NONE, 0, 0, 5);
    fwd_rs1 <= FWD_MEM1;
    fwd_rs2 <= FWD_WB1;
    #1; cycle;
    check(mem.result == 32'h00004300, "rs1 from slot 1 EX/MEM, rs2 from slot 1 MEM/WB", fails);
    check(mem.data == 32'h00004000, "store data from slot 1 MEM/WB", fails);
    fwd_rs1 <= FWD_WB1;
    fwd_rs2 <= FWD_MEM1;
    #1; cycle;
    check(mem.result == 32'h00004300 && mem.data == 32'h00000300, "rs1 from slot 1 MEM/WB, rs2 from slot 1 EX/MEM", fails);
    // All four sources are distinct
    fwd_wb  <= 32'h00000001;
    fwd_rs1 <= FWD_WB;
    fwd_rs2 <= FWD_WB1;
    #1; cycle;
    check(mem.result == 32'h00004001, "slot 0 MEM/WB and slot 1 MEM/WB", fails);
    // Branches compare values forwarded from slot 1
    decoded <= exec_pkt(32'h100, 1, 2, 3, 4, OP1_RS1, OP2_RS2, 8, aluADD, 0, brEQ, J_BRANCH, 0, 0, 0);
    fwd_wb1 <= 32'h00000300;
    fwd_rs1 <= FWD_MEM1;
    fwd_rs2 <= FWD_WB1;
    #1;
    check(redirect.taken == 1, "branch compares values forwarded from slot 1", fails);
    fwd_rs1 <= FWD_NONE;
    fwd_rs2 <= FWD_NONE;
    #1;
    check(redirect.taken == 0, "same branch without forwarding: not taken", fails);

    // Hold: the EX/MEM register keeps its value and no redirect is issued
    decoded <= exec_pkt(0, 1, 1, 1, 2, OP1_RS1, OP2_RS2, 8, aluADD, 0, brEQ, J_BRANCH, 0, 0, 0);
    hold <= 1;
    #1;
    check(redirect.taken == 0, "hold: branch not resolved", fails);
    cycle;
    check(mem.result == 32'h00004001, "hold: EX/MEM unchanged (last result above)", fails);
    hold <= 0;
    #1;
    check(redirect.taken == 1, "hold released: branch resolved", fails);

    finish("execute", fails);
    done = 1;
  end
endmodule
