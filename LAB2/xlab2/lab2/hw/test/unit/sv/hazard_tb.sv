import riscv_lib::*;
import unit_lib::*;

// Unit test for the hazard unit (Lab 1, Assignment 1.5), with the second
// issue slot of Lab 2, Assignment 1.9.
module hazard_tb;
  RegNr      id_rs1 = '0, id_rs2 = '0;
  ExecPacket ex  = NOP_Exec;
  MemPacket  mem = NOP_Mem;
  RegWrite   wb  = '{rd: '0, data: '0};
  logic      stall;
  Forward_t  fwd_rs1;
  Forward_t  fwd_rs2;
  // Slot 1 (Lab 2)
  RegNr      id1_rs1 = '0, id1_rs2 = '0;
  ExecPacket ex1  = NOP_Exec;
  MemPacket  mem1 = NOP_Mem;
  RegWrite   wb1  = '{rd: '0, data: '0};
  Forward_t  fwd1_rs1;
  Forward_t  fwd1_rs2;
  int        fails = 0;

  hazard DUT (.id_rs1(id_rs1), .id_rs2(id_rs2), .ex(ex), .mem(mem), .wb(wb),
              .stall(stall), .fwd_rs1(fwd_rs1), .fwd_rs2(fwd_rs2),
              .id1_rs1(id1_rs1), .id1_rs2(id1_rs2), .ex1(ex1), .mem1(mem1), .wb1(wb1),
              .fwd1_rs1(fwd1_rs1), .fwd1_rs2(fwd1_rs2));

  initial begin
    #1;
    check(stall == 0 && fwd_rs1 == FWD_NONE && fwd_rs2 == FWD_NONE, "idle", fails);

    // Load-use: load in EX, dependent instruction in ID
    ex.mem_rd <= 1;
    ex.rd     <= regn(5);
    id_rs1    <= regn(5);
    #1;
    check(stall == 1, "load-use on rs1", fails);
    id_rs1 <= regn(6);
    id_rs2 <= regn(5);
    #1;
    check(stall == 1, "load-use on rs2", fails);
    id_rs2 <= regn(7);
    #1;
    check(stall == 0, "no dependency: no stall", fails);
    id_rs1 <= regn(5);
    ex.mem_rd <= 0;
    #1;
    check(stall == 0, "ALU result in EX: no stall (forwarded later)", fails);
    ex.mem_rd <= 1;
    ex.rd     <= regn(0);
    id_rs1    <= regn(0);
    #1;
    check(stall == 0, "x0 never stalls", fails);
    ex <= NOP_Exec;
    id_rs1 <= regn(0);

    // Forwarding from EX/MEM for ALU results
    ex.rs1_nr <= regn(3);
    ex.rs2_nr <= regn(4);
    mem.rd    <= regn(3);
    #1;
    check(fwd_rs1 == FWD_MEM && fwd_rs2 == FWD_NONE, "rs1 from EX/MEM", fails);
    mem.rd <= regn(4);
    #1;
    check(fwd_rs1 == FWD_NONE && fwd_rs2 == FWD_MEM, "rs2 from EX/MEM", fails);

    // Not for loads in MEM (data is not there yet)
    mem.mem_rd <= 1;
    #1;
    check(fwd_rs2 == FWD_NONE, "load in MEM: no EX/MEM forwarding", fails);
    mem <= NOP_Mem;

    // Forwarding from MEM/WB
    wb.rd <= regn(3);
    #1;
    check(fwd_rs1 == FWD_WB && fwd_rs2 == FWD_NONE, "rs1 from MEM/WB", fails);
    wb.rd <= regn(4);
    #1;
    check(fwd_rs1 == FWD_NONE && fwd_rs2 == FWD_WB, "rs2 from MEM/WB", fails);

    // Newest value wins
    mem.rd <= regn(4);
    #1;
    check(fwd_rs2 == FWD_MEM, "EX/MEM before MEM/WB", fails);

    // x0 is never forwarded
    ex.rs1_nr <= regn(0);
    ex.rs2_nr <= regn(0);
    mem.rd    <= regn(0);
    wb.rd     <= regn(0);
    #1;
    check(fwd_rs1 == FWD_NONE && fwd_rs2 == FWD_NONE, "x0 not forwarded", fails);

    //---------------------------------------------------------------------
    // Dual issue (Lab 2, Assignment 1.9)
    //---------------------------------------------------------------------
    ex <= NOP_Exec; mem <= NOP_Mem; wb <= '{rd: regn(0), data: '0};
    id_rs1 <= regn(0); id_rs2 <= regn(0);
    #1;
    check(stall == 0 && fwd1_rs1 == FWD_NONE && fwd1_rs2 == FWD_NONE, "dual: idle", fails);

    // Load-use: a load in EX (always slot 0) read by slot 1 in ID
    ex.mem_rd <= 1;
    ex.rd     <= regn(5);
    id1_rs1   <= regn(5);
    #1;
    check(stall == 1, "load-use on slot 1 rs1", fails);
    id1_rs1 <= regn(6);
    id1_rs2 <= regn(5);
    #1;
    check(stall == 1, "load-use on slot 1 rs2", fails);
    id1_rs2 <= regn(7);
    #1;
    check(stall == 0, "slot 1 independent of the load: no stall", fails);
    ex1.rd <= regn(6);                    // slot 1 in EX is never a load: never stalls
    id_rs1 <= regn(6);
    #1;
    check(stall == 0, "ALU result of slot 1 in EX: no stall", fails);
    ex <= NOP_Exec; ex1 <= NOP_Exec;
    id_rs1 <= regn(0); id1_rs1 <= regn(0); id1_rs2 <= regn(0);

    // Slot 1 operands forwarded from slot 0 producers
    ex1.rs1_nr <= regn(3);
    ex1.rs2_nr <= regn(4);
    mem.rd     <= regn(3);
    wb.rd      <= regn(4);
    #1;
    check(fwd1_rs1 == FWD_MEM && fwd1_rs2 == FWD_WB, "slot 1 operands from slot 0 EX/MEM and MEM/WB", fails);
    mem <= NOP_Mem; wb.rd <= regn(0);

    // Slot 0 operands forwarded from slot 1 producers
    ex.rs1_nr <= regn(8);
    ex.rs2_nr <= regn(9);
    mem1.rd   <= regn(8);
    wb1.rd    <= regn(9);
    #1;
    check(fwd_rs1 == FWD_MEM1 && fwd_rs2 == FWD_WB1, "slot 0 operands from slot 1 EX/MEM and MEM/WB", fails);
    // and slot 1 operands from slot 1 producers
    ex1.rs1_nr <= regn(9);
    ex1.rs2_nr <= regn(8);
    #1;
    check(fwd1_rs1 == FWD_WB1 && fwd1_rs2 == FWD_MEM1, "slot 1 operands from slot 1 producers", fails);
    mem1 <= NOP_Mem; wb1.rd <= regn(0);

    // Newest value wins: slot 1 of MEM, slot 0 of MEM, slot 1 of WB, slot 0 of WB
    ex.rs1_nr <= regn(10); ex1.rs2_nr <= regn(10);
    wb.rd     <= regn(10);
    #1;
    check(fwd_rs1 == FWD_WB && fwd1_rs2 == FWD_WB, "priority: only slot 0 of WB", fails);
    wb1.rd    <= regn(10);
    #1;
    check(fwd_rs1 == FWD_WB1 && fwd1_rs2 == FWD_WB1, "priority: slot 1 of WB before slot 0 of WB", fails);
    mem.rd    <= regn(10);
    #1;
    check(fwd_rs1 == FWD_MEM && fwd1_rs2 == FWD_MEM, "priority: slot 0 of MEM before WB", fails);
    mem1.rd   <= regn(10);
    #1;
    check(fwd_rs1 == FWD_MEM1 && fwd1_rs2 == FWD_MEM1, "priority: slot 1 of MEM before slot 0 of MEM", fails);
    mem1.rd   <= regn(0);
    mem.mem_rd <= 1;                      // a load in MEM is not forwarded...
    #1;
    check(fwd_rs1 == FWD_WB1 && fwd1_rs2 == FWD_WB1, "priority: load in MEM skipped, slot 1 of WB", fails);
    mem <= NOP_Mem;

    // x0 is never forwarded from slot 1 either
    ex.rs1_nr <= regn(0); ex1.rs1_nr <= regn(0); ex1.rs2_nr <= regn(0);
    mem1.rd <= regn(0); wb1.rd <= regn(0); wb.rd <= regn(0);
    #1;
    check(fwd_rs1 == FWD_NONE && fwd1_rs1 == FWD_NONE && fwd1_rs2 == FWD_NONE, "x0 not forwarded (slot 1)", fails);
    ex.mem_rd <= 1; ex.rd <= regn(0); id1_rs1 <= regn(0);
    #1;
    check(stall == 0, "x0 never stalls (slot 1)", fails);

    finish("hazard", fails);
  end
endmodule
