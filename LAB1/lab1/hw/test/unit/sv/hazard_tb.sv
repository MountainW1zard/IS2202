import riscv_lib::*;
import unit_lib::*;

// Unit test for the hazard unit (Assignment 1.5).
module hazard_tb;
  RegNr      id_rs1 = '0, id_rs2 = '0;
  ExecPacket ex  = NOP_Exec;
  MemPacket  mem = NOP_Mem;
  RegWrite   wb  = '{rd: '0, data: '0};
  logic      stall;
  Forward_t  fwd_rs1, fwd_rs2;
  int        fails = 0;

  hazard DUT (.id_rs1(id_rs1), .id_rs2(id_rs2), .ex(ex), .mem(mem), .wb(wb),
              .stall(stall), .fwd_rs1(fwd_rs1), .fwd_rs2(fwd_rs2));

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

    finish("hazard", fails);
  end
endmodule
