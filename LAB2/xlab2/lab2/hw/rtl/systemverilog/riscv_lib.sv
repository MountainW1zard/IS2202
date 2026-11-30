// Shared types, constants and pipeline records for the dual-issue RV32I core
// (SystemVerilog version of riscv_lib.vhdl).
package riscv_lib;

  typedef logic [31:0] Word;
  typedef logic [4:0]  RegNr;
  typedef logic [2:0]  Funct3;
  typedef logic [6:0]  Opcode;
  typedef logic [3:0]  ALUOp;      // {1'b0, funct3}, or a custom operation

  // Lab 2, Assignments 1.2 and 1.3: the fetch stage reads two instructions per cycle,
  // an aligned 8-byte fetch block. Slot 0 (bits 31:0) is the instruction at
  // the lower address, slot 1 (bits 63:32) the one at the higher address.
  typedef logic [63:0] InstrPair;
  typedef logic [0:1]  SlotValid;  // [0] = slot 0, [1] = slot 1

  // RV32I opcodes (instr[6:0])
  localparam Opcode opLUI     = 7'b0110111;
  localparam Opcode opAUIPC   = 7'b0010111;
  localparam Opcode opJAL     = 7'b1101111;
  localparam Opcode opJALR    = 7'b1100111;
  localparam Opcode opBRANCH  = 7'b1100011;
  localparam Opcode opLOAD    = 7'b0000011;
  localparam Opcode opSTORE   = 7'b0100011;
  localparam Opcode opIMM     = 7'b0010011;
  localparam Opcode opREG     = 7'b0110011;
  localparam Opcode opFENCE   = 7'b0001111;
  localparam Opcode opSYSTEM  = 7'b1110011;
  localparam Opcode opCUSTOM0 = 7'b0001011;  // Assignment 4.1: custom instructions

  // ALU operation ({1'b0, funct3} of the OP / OP-IMM instructions)
  localparam ALUOp aluADD  = 4'b0000;  // SUB when alt = 1
  localparam ALUOp aluSLL  = 4'b0001;
  localparam ALUOp aluSLT  = 4'b0010;
  localparam ALUOp aluSLTU = 4'b0011;
  localparam ALUOp aluXOR  = 4'b0100;
  localparam ALUOp aluSRL  = 4'b0101;  // SRA when alt = 1
  localparam ALUOp aluOR   = 4'b0110;
  localparam ALUOp aluAND  = 4'b0111;
  // Assignment 4.1: selb rd, rs1, rs2  ->  rd = rs2 if rs1[0] else 0
  // Encoding: custom-0 opcode, funct3 = 000, funct7 = 0000000 (R-type)
  localparam ALUOp aluSELB = 4'b1000;

  // Branch conditions (= funct3 of the BRANCH instructions)
  localparam Funct3 brEQ  = 3'b000;
  localparam Funct3 brNE  = 3'b001;
  localparam Funct3 brLT  = 3'b100;
  localparam Funct3 brGE  = 3'b101;
  localparam Funct3 brLTU = 3'b110;
  localparam Funct3 brGEU = 3'b111;

  // Memory access width (= funct3 of LOAD / STORE), bit 2 = unsigned load
  localparam logic [1:0] memBYTE = 2'b00;
  localparam logic [1:0] memHALF = 2'b01;
  localparam logic [1:0] memWORD = 2'b10;

  // Control flow changes resolved in the execute stage
  typedef enum logic [2:0] {J_NONE, J_BRANCH, J_JAL, J_JALR, J_HALT} Jump_t;

  // Forwarding sources, chosen by the hazard unit. FWD_MEM and FWD_WB are
  // the results of slot 0 in the EX/MEM and MEM/WB registers, FWD_MEM1 and
  // FWD_WB1 those of slot 1 (Lab 2, Assignments 1.9 and 1.10).
  typedef enum logic [2:0] {FWD_NONE, FWD_MEM, FWD_WB, FWD_MEM1, FWD_WB1} Forward_t;

  // ALU operand sources (selected in the execute stage, after forwarding).
  // The NOP values come first so that an all-zero packet is a NOP.
  typedef enum logic [1:0] {OP1_ZERO, OP1_RS1, OP1_PC}  Op1_t;
  typedef enum logic [1:0] {OP2_IMM,  OP2_RS2, OP2_FOUR} Op2_t;

  //--------------------------------------------------------------------------
  // Pipeline records
  //--------------------------------------------------------------------------

  // IF -> PD: one fetch block of two instructions. The instructions
  // themselves arrive from the SRAM read port as an InstrPair (the SRAM
  // output register is the IF/ID instruction register). pc is the address
  // of the block (bits 2:0 zero), so slot i is at pc + 4*i. After a jump to
  // the second word of a block only slot 1 is valid.
  typedef struct packed {
    Word      pc;
    SlotValid valid;
  } FetchPacket;

  // PD -> ID (Lab 2, Assignment 1.4): the two oldest instructions in the
  // pre-decode buffer. Slot 1 is only valid when it may execute together
  // with slot 0.
  typedef struct packed {
    Word      pc;        // address of slot 0; slot 1 is at pc + 4
    InstrPair instr;     // slot 0 in bits 31:0, slot 1 in bits 63:32
    SlotValid valid;
  } IssuePacket;

  // ID -> EX
  typedef struct packed {
    logic  valid;      // 0 = bubble
    Word   pc;
    Word   rs1;        // register values as read in decode
    Word   rs2;
    RegNr  rs1_nr;     // register numbers for forwarding, 0 = not used
    RegNr  rs2_nr;
    Op1_t  op1_src;    // ALU operand selection
    Op2_t  op2_src;
    Word   imm;        // immediate (ALU operand or branch/jump offset)
    ALUOp  alu_op;
    logic  alu_alt;    // 1 = SUB / SRA
    Funct3 funct3;     // branch condition or memory width
    Jump_t jump;
    logic  mem_rd;
    logic  mem_wr;
    RegNr  rd;         // 0 = no register result
  } ExecPacket;

  // EX -> MEM
  typedef struct packed {
    Word   result;     // ALU result or memory address
    Word   data;       // store data
    Funct3 funct3;
    logic  mem_rd;
    logic  mem_wr;
    RegNr  rd;
  } MemPacket;

  // MEM -> WB. SRAM load data arrives from the SRAM read port in the WB
  // stage; external (Avalon) load data is already in 'data'.
  typedef struct packed {
    Word   result;     // ALU result or memory address
    Word   data;       // external load data
    logic  ext;        // 1 = load data is in 'data'
    Funct3 funct3;
    logic  mem_rd;
    RegNr  rd;
  } WritebackPacket;

  // WB -> register file
  typedef struct packed {
    RegNr rd;
    Word  data;
  } RegWrite;

  // Register file ports (Lab 2, Assignment 1.1): four reads and two writes,
  // enough for two instructions per cycle. Read ports 0/1 are rs1/rs2 of the
  // first issue slot, 2/3 those of the second; write port 1 is the younger.
  localparam int RF_READ_PORTS  = 4;
  localparam int RF_WRITE_PORTS = 2;
  typedef RegNr    [0:RF_READ_PORTS-1]  RegNrArray;
  typedef Word     [0:RF_READ_PORTS-1]  WordArray;
  typedef RegWrite [0:RF_WRITE_PORTS-1] RegWriteArray;

  localparam RegWrite NO_RegWrite = '0;

  // The values the execute stages can forward (Lab 2, Assignment 1.10): the
  // ALU results in the EX/MEM registers and the results being written back,
  // of both slots. Selected by Forward_t.
  typedef struct packed {
    Word mem;            // slot 0, EX/MEM   (FWD_MEM)
    Word wb;             // slot 0, MEM/WB   (FWD_WB)
    Word mem1;           // slot 1, EX/MEM   (FWD_MEM1)
    Word wb1;            // slot 1, MEM/WB   (FWD_WB1)
  } FwdValues;

  // EX -> IF/ID: a taken branch or jump
  typedef struct packed {
    logic taken;
    Word  target;
  } Redirect;

  // A NOP in every stage is the all-zero packet: valid = 0, no register
  // result, ALU operation ADD on 0 + imm (imm = 0), no jump, no memory access.
  localparam ExecPacket      NOP_Exec = '0;
  localparam MemPacket       NOP_Mem  = '0;
  localparam WritebackPacket NOP_Wb   = '0;

endpackage
