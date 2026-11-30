library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.riscv_lib.all;
use work.unit_lib.all;

-- Unit test for the hazard unit (Lab 1, Assignment 1.5), with the second
-- issue slot of Lab 2, Assignment 1.9.
entity hazard_tb is
end entity;

architecture SIM of hazard_tb is
  signal id_rs1, id_rs2 : RegNr := (others => '0');
  signal ex             : ExecPacket := NOP_Exec;
  signal mem            : MemPacket := NOP_Mem;
  signal wb             : RegWrite := ((others => '0'), (others => '0'));
  signal stall          : std_logic;
  signal fwd_rs1        : Forward_t;
  signal fwd_rs2        : Forward_t;
  -- Slot 1 (Lab 2)
  signal id1_rs1, id1_rs2 : RegNr := (others => '0');
  signal ex1            : ExecPacket := NOP_Exec;
  signal mem1           : MemPacket := NOP_Mem;
  signal wb1            : RegWrite := ((others => '0'), (others => '0'));
  signal fwd1_rs1       : Forward_t;
  signal fwd1_rs2       : Forward_t;
begin
  DUT: entity work.hazard port map (id_rs1, id_rs2, ex, mem, wb, stall, fwd_rs1, fwd_rs2,
                                    id1_rs1, id1_rs2, ex1, mem1, wb1, fwd1_rs1, fwd1_rs2);

  process
    variable fails : natural := 0;
  begin
    wait for 1 ns;
    check(stall = '0' and fwd_rs1 = FWD_NONE and fwd_rs2 = FWD_NONE, "idle", fails);

    -- Load-use: load in EX, dependent instruction in ID
    ex.mem_rd <= '1';
    ex.rd     <= reg(5);
    id_rs1    <= reg(5);
    wait for 1 ns;
    check(stall = '1', "load-use on rs1", fails);
    id_rs1 <= reg(6);
    id_rs2 <= reg(5);
    wait for 1 ns;
    check(stall = '1', "load-use on rs2", fails);
    id_rs2 <= reg(7);
    wait for 1 ns;
    check(stall = '0', "no dependency: no stall", fails);
    id_rs1 <= reg(5);
    ex.mem_rd <= '0';
    wait for 1 ns;
    check(stall = '0', "ALU result in EX: no stall (forwarded later)", fails);
    ex.mem_rd <= '1';
    ex.rd     <= reg(0);
    id_rs1    <= reg(0);
    wait for 1 ns;
    check(stall = '0', "x0 never stalls", fails);
    ex <= NOP_Exec;
    id_rs1 <= reg(0);

    -- Forwarding from EX/MEM for ALU results
    ex.rs1_nr <= reg(3);
    ex.rs2_nr <= reg(4);
    mem.rd    <= reg(3);
    wait for 1 ns;
    check(fwd_rs1 = FWD_MEM and fwd_rs2 = FWD_NONE, "rs1 from EX/MEM", fails);
    mem.rd <= reg(4);
    wait for 1 ns;
    check(fwd_rs1 = FWD_NONE and fwd_rs2 = FWD_MEM, "rs2 from EX/MEM", fails);

    -- Not for loads in MEM (data is not there yet)
    mem.mem_rd <= '1';
    wait for 1 ns;
    check(fwd_rs2 = FWD_NONE, "load in MEM: no EX/MEM forwarding", fails);
    mem <= NOP_Mem;

    -- Forwarding from MEM/WB
    wb.rd <= reg(3);
    wait for 1 ns;
    check(fwd_rs1 = FWD_WB and fwd_rs2 = FWD_NONE, "rs1 from MEM/WB", fails);
    wb.rd <= reg(4);
    wait for 1 ns;
    check(fwd_rs1 = FWD_NONE and fwd_rs2 = FWD_WB, "rs2 from MEM/WB", fails);

    -- Newest value wins
    mem.rd <= reg(4);
    wait for 1 ns;
    check(fwd_rs2 = FWD_MEM, "EX/MEM before MEM/WB", fails);

    -- x0 is never forwarded
    ex.rs1_nr <= reg(0);
    ex.rs2_nr <= reg(0);
    mem.rd    <= reg(0);
    wb.rd     <= reg(0);
    wait for 1 ns;
    check(fwd_rs1 = FWD_NONE and fwd_rs2 = FWD_NONE, "x0 not forwarded", fails);

    ---------------------------------------------------------------------
    -- Dual issue (Lab 2, Assignment 1.9)
    ---------------------------------------------------------------------
    ex <= NOP_Exec; mem <= NOP_Mem; wb <= (reg(0), (others => '0'));
    id_rs1 <= reg(0); id_rs2 <= reg(0);
    wait for 1 ns;
    check(stall = '0' and fwd1_rs1 = FWD_NONE and fwd1_rs2 = FWD_NONE, "dual: idle", fails);

    -- Load-use: a load in EX (always slot 0) read by slot 1 in ID
    ex.mem_rd <= '1';
    ex.rd     <= reg(5);
    id1_rs1   <= reg(5);
    wait for 1 ns;
    check(stall = '1', "load-use on slot 1 rs1", fails);
    id1_rs1 <= reg(6);
    id1_rs2 <= reg(5);
    wait for 1 ns;
    check(stall = '1', "load-use on slot 1 rs2", fails);
    id1_rs2 <= reg(7);
    wait for 1 ns;
    check(stall = '0', "slot 1 independent of the load: no stall", fails);
    ex1.rd <= reg(6);                     -- slot 1 in EX is never a load: never stalls
    id_rs1 <= reg(6);
    wait for 1 ns;
    check(stall = '0', "ALU result of slot 1 in EX: no stall", fails);
    ex <= NOP_Exec; ex1 <= NOP_Exec;
    id_rs1 <= reg(0); id1_rs1 <= reg(0); id1_rs2 <= reg(0);

    -- Slot 1 operands forwarded from slot 0 producers
    ex1.rs1_nr <= reg(3);
    ex1.rs2_nr <= reg(4);
    mem.rd     <= reg(3);
    wb.rd      <= reg(4);
    wait for 1 ns;
    check(fwd1_rs1 = FWD_MEM and fwd1_rs2 = FWD_WB, "slot 1 operands from slot 0 EX/MEM and MEM/WB", fails);
    mem <= NOP_Mem; wb.rd <= reg(0);

    -- Slot 0 operands forwarded from slot 1 producers
    ex.rs1_nr <= reg(8);
    ex.rs2_nr <= reg(9);
    mem1.rd   <= reg(8);
    wb1.rd    <= reg(9);
    wait for 1 ns;
    check(fwd_rs1 = FWD_MEM1 and fwd_rs2 = FWD_WB1, "slot 0 operands from slot 1 EX/MEM and MEM/WB", fails);
    -- and slot 1 operands from slot 1 producers
    ex1.rs1_nr <= reg(9);
    ex1.rs2_nr <= reg(8);
    wait for 1 ns;
    check(fwd1_rs1 = FWD_WB1 and fwd1_rs2 = FWD_MEM1, "slot 1 operands from slot 1 producers", fails);
    mem1 <= NOP_Mem; wb1.rd <= reg(0);

    -- Newest value wins: slot 1 of MEM, slot 0 of MEM, slot 1 of WB, slot 0 of WB
    ex.rs1_nr <= reg(10); ex1.rs2_nr <= reg(10);
    wb.rd     <= reg(10);
    wait for 1 ns;
    check(fwd_rs1 = FWD_WB and fwd1_rs2 = FWD_WB, "priority: only slot 0 of WB", fails);
    wb1.rd    <= reg(10);
    wait for 1 ns;
    check(fwd_rs1 = FWD_WB1 and fwd1_rs2 = FWD_WB1, "priority: slot 1 of WB before slot 0 of WB", fails);
    mem.rd    <= reg(10);
    wait for 1 ns;
    check(fwd_rs1 = FWD_MEM and fwd1_rs2 = FWD_MEM, "priority: slot 0 of MEM before WB", fails);
    mem1.rd   <= reg(10);
    wait for 1 ns;
    check(fwd_rs1 = FWD_MEM1 and fwd1_rs2 = FWD_MEM1, "priority: slot 1 of MEM before slot 0 of MEM", fails);
    mem1.rd   <= reg(0);
    mem.mem_rd <= '1';                    -- a load in MEM is not forwarded...
    wait for 1 ns;
    check(fwd_rs1 = FWD_WB1 and fwd1_rs2 = FWD_WB1, "priority: load in MEM skipped, slot 1 of WB", fails);
    mem <= NOP_Mem;

    -- x0 is never forwarded from slot 1 either
    ex.rs1_nr <= reg(0); ex1.rs1_nr <= reg(0); ex1.rs2_nr <= reg(0);
    mem1.rd <= reg(0); wb1.rd <= reg(0); wb.rd <= reg(0);
    wait for 1 ns;
    check(fwd_rs1 = FWD_NONE and fwd1_rs1 = FWD_NONE and fwd1_rs2 = FWD_NONE, "x0 not forwarded (slot 1)", fails);
    ex.mem_rd <= '1'; ex.rd <= reg(0); id1_rs1 <= reg(0);
    wait for 1 ns;
    check(stall = '0', "x0 never stalls (slot 1)", fails);

    finish("hazard", fails);
    wait;
  end process;
end architecture;
