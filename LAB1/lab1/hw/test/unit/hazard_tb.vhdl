library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.riscv_lib.all;
use work.unit_lib.all;

-- Unit test for the hazard unit (Assignment 1.5).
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
begin
  DUT: entity work.hazard port map (id_rs1, id_rs2, ex, mem, wb, stall, fwd_rs1, fwd_rs2);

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

    finish("hazard", fails);
    wait;
  end process;
end architecture;
