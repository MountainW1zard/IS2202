library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.riscv_lib.all;
use work.unit_lib.all;

-- Unit test for the execute stage (Lab 1, Assignments 1.1 and 4.1), with
-- the forwarding sources of both slots (Lab 2, Assignment 1.10). The
-- testbench connects the slot 0 EX/MEM source to the stage's own output, as
-- riscv_top does for slot 0, and drives the other sources itself.
entity execute_tb is
  generic ( Selb : natural := 0 );        -- 1: also test selb (Assignment 4.1)
end entity;

architecture SIM of execute_tb is
  signal clk      : std_logic := '0';
  signal reset    : std_logic := '1';
  signal decoded  : ExecPacket := NOP_Exec;
  signal fwd      : FwdValues := (others => (others => '0'));
  signal fwd_rs1  : Forward_t := FWD_NONE;
  signal fwd_rs2  : Forward_t := FWD_NONE;
  signal hold     : std_logic := '0';
  signal mem      : MemPacket;
  signal redirect : Redirect;
  signal halt     : std_logic;
  signal done     : boolean := false;
begin
  clk <= not clk after 5 ns when not done;

  DUT: entity work.execute
    port map (clk, reset, decoded, fwd, fwd_rs1, fwd_rs2, hold, mem, redirect, halt);

  fwd.mem <= mem.result;

  process
    variable fails : natural := 0;
    procedure cycle is
    begin
      wait until rising_edge(clk);
      wait for 1 ns;
    end procedure;
    -- ALU test: rs1 op rs2 through the EX/MEM register
    procedure alu (name : string; a, b : integer; op : ALUOp; alt : std_logic; expect : Word) is
    begin
      decoded <= exec_pkt(0, a, b, 1, 2, OP1_RS1, OP2_RS2, 0, op, alt, "000", J_NONE, '0', '0', 3);
      wait for 1 ns;
      cycle;
      check(mem.result = expect, name & ": result " & to_hstring(mem.result), fails);
      check(mem.rd = 3 and mem.mem_rd = '0' and mem.mem_wr = '0', name & ": packet fields", fails);
    end procedure;
    -- Branch test: condition evaluated combinationally
    procedure branch (name : string; f3 : Funct3; a, b : integer; expect_taken : boolean) is
    begin
      decoded <= exec_pkt(16#100#, a, b, 1, 2, OP1_RS1, OP2_RS2, -32, aluADD, '0', f3, J_BRANCH, '0', '0', 0);
      wait for 1 ns;
      check((redirect.taken = '1') = expect_taken, name & ": taken", fails);
      if expect_taken then
        check(redirect.target = x"000000E0", name & ": target = pc + imm", fails);
      end if;
    end procedure;
  begin
    cycle;
    reset <= '0';
    cycle;
    check(mem.rd = 0 and mem.mem_rd = '0' and mem.mem_wr = '0', "reset: NOP packet", fails);
    check(redirect.taken = '0' and halt = '0', "reset: no redirect", fails);

    -- ALU operations
    alu("add",  3, 4,   aluADD,  '0', x"00000007");
    alu("add neg", -3, 1, aluADD, '0', x"FFFFFFFE");
    alu("sub",  3, 4,   aluADD,  '1', x"FFFFFFFF");
    alu("sll",  1, 36,  aluSLL,  '0', x"00000010");          -- shift amount mod 32
    alu("slt",  -1, 1,  aluSLT,  '0', x"00000001");
    alu("slt",  1, -1,  aluSLT,  '0', x"00000000");
    alu("sltu", 1, -1,  aluSLTU, '0', x"00000001");
    alu("sltu", -1, 1,  aluSLTU, '0', x"00000000");
    alu("xor",  16#F0F0#, 16#FF00#, aluXOR, '0', x"00000FF0");
    alu("srl",  -16, 2, aluSRL,  '0', x"3FFFFFFC");
    alu("sra",  -16, 2, aluSRL,  '1', x"FFFFFFFC");
    alu("or",   16#F0F0#, 16#FF00#, aluOR,  '0', x"0000FFF0");
    alu("and",  16#F0F0#, 16#FF00#, aluAND, '0', x"0000F000");
    if Selb /= 0 then                         -- Assignment 4.1 (make unit-execute SELB=1)
      alu("selb set",   5, 16#1234#, aluSELB, '0', x"00001234");
      alu("selb clear", 6, 16#1234#, aluSELB, '0', x"00000000");
    end if;

    -- Operand sources: pc + imm (auipc), pc + 4 (jal link), 0 + imm (lui), rs1 + imm
    decoded <= exec_pkt(16#200#, 0, 0, 0, 0, OP1_PC, OP2_IMM, 16#1000#, aluADD, '0', "000", J_NONE, '0', '0', 3);
    wait for 1 ns; cycle;
    check(mem.result = x"00001200", "auipc: pc + imm", fails);
    decoded <= exec_pkt(16#200#, 0, 0, 0, 0, OP1_PC, OP2_FOUR, 16#1000#, aluADD, '0', "000", J_NONE, '0', '0', 3);
    wait for 1 ns; cycle;
    check(mem.result = x"00000204", "link: pc + 4", fails);
    decoded <= exec_pkt(16#200#, 77, 0, 1, 0, OP1_ZERO, OP2_IMM, 16#1000#, aluADD, '0', "000", J_NONE, '0', '0', 3);
    wait for 1 ns; cycle;
    check(mem.result = x"00001000", "lui: 0 + imm", fails);
    decoded <= exec_pkt(16#200#, 77, 5, 1, 2, OP1_RS1, OP2_IMM, -7, aluADD, '0', "010", J_NONE, '1', '0', 3);
    wait for 1 ns; cycle;
    check(mem.result = 70 and mem.mem_rd = '1' and mem.funct3 = "010", "lw: rs1 + imm, flags", fails);
    check(mem.data = 5, "store data = rs2", fails);

    -- Branch conditions
    branch("beq taken",      brEQ,  5, 5,  true);
    branch("beq not taken",  brEQ,  5, 6,  false);
    branch("bne taken",      brNE,  5, 6,  true);
    branch("bne not taken",  brNE,  5, 5,  false);
    branch("blt taken",      brLT,  -1, 1, true);
    branch("blt not taken",  brLT,  1, -1, false);
    branch("bge taken",      brGE,  1, -1, true);
    branch("bge equal",      brGE,  3, 3,  true);
    branch("bge not taken",  brGE,  -1, 1, false);
    branch("bltu taken",     brLTU, 1, -1, true);
    branch("bltu not taken", brLTU, -1, 1, false);
    branch("bgeu taken",     brGEU, -1, 1, true);
    branch("bgeu not taken", brGEU, 1, -1, false);

    -- Jumps
    decoded <= exec_pkt(16#100#, 0, 0, 0, 0, OP1_PC, OP2_FOUR, 16#40#, aluADD, '0', "000", J_JAL, '0', '0', 1);
    wait for 1 ns;
    check(redirect.taken = '1' and redirect.target = x"00000140", "jal: target = pc + imm", fails);
    check(halt = '0', "jal: no halt", fails);
    decoded <= exec_pkt(16#100#, 16#1001#, 0, 5, 0, OP1_PC, OP2_FOUR, 8, aluADD, '0', "000", J_JALR, '0', '0', 1);
    wait for 1 ns;
    check(redirect.taken = '1' and redirect.target = x"00001008", "jalr: target = (rs1 + imm) & ~1", fails);
    decoded <= exec_pkt(16#100#, 0, 0, 0, 0, OP1_PC, OP2_FOUR, 4, aluADD, '0', "000", J_HALT, '0', '0', 0);
    wait for 1 ns;
    check(redirect.taken = '1' and redirect.target = x"00000104" and halt = '1', "ebreak: halt and flush", fails);
    decoded <= NOP_Exec;
    wait for 1 ns;
    check(redirect.taken = '0' and halt = '0', "nop: nothing", fails);

    -- Forwarding from EX/MEM: first produce x3 = 0x1234, then use it
    decoded <= exec_pkt(0, 16#1234#, 0, 0, 0, OP1_RS1, OP2_IMM, 0, aluADD, '0', "000", J_NONE, '0', '0', 3);
    wait for 1 ns; cycle;
    check(mem.result = x"00001234" and mem.rd = 3, "producer in EX/MEM", fails);
    decoded <= exec_pkt(0, 99, 99, 3, 3, OP1_RS1, OP2_IMM, 1, aluADD, '0', "000", J_NONE, '0', '0', 4);
    fwd_rs1 <= FWD_MEM;
    wait for 1 ns; cycle;
    check(mem.result = x"00001235", "forward rs1 from EX/MEM", fails);
    -- Forwarding from MEM/WB (slot 0 result being written back)
    fwd.wb <= x"00000050";
    decoded <= exec_pkt(0, 99, 99, 3, 3, OP1_RS1, OP2_RS2, 0, aluADD, '0', "000", J_NONE, '0', '0', 4);
    fwd_rs1 <= FWD_WB;
    fwd_rs2 <= FWD_NONE;
    wait for 1 ns; cycle;
    check(mem.result = x"000000B3", "forward rs1 from MEM/WB, rs2 from packet", fails);
    fwd_rs1 <= FWD_NONE;
    fwd_rs2 <= FWD_WB;
    wait for 1 ns; cycle;
    check(mem.result = x"000000B3" and mem.data = x"00000050", "forward rs2 (also store data)", fails);
    -- Forwarded operands are used by branches too
    decoded <= exec_pkt(0, 1, 99, 3, 3, OP1_RS1, OP2_RS2, 8, aluADD, '0', brEQ, J_BRANCH, '0', '0', 0);
    fwd_rs1 <= FWD_WB;
    fwd_rs2 <= FWD_WB;
    wait for 1 ns;
    check(redirect.taken = '1', "branch compares forwarded values", fails);
    fwd_rs1 <= FWD_NONE;
    fwd_rs2 <= FWD_NONE;

    -- Forwarding from slot 1 (Lab 2): its EX/MEM and MEM/WB results
    fwd.mem1 <= x"00000300";
    fwd.wb1  <= x"00004000";
    decoded <= exec_pkt(0, 99, 99, 3, 4, OP1_RS1, OP2_RS2, 0, aluADD, '0', "000", J_NONE, '0', '0', 5);
    fwd_rs1 <= FWD_MEM1;
    fwd_rs2 <= FWD_WB1;
    wait for 1 ns; cycle;
    check(mem.result = x"00004300", "rs1 from slot 1 EX/MEM, rs2 from slot 1 MEM/WB", fails);
    check(mem.data = x"00004000", "store data from slot 1 MEM/WB", fails);
    fwd_rs1 <= FWD_WB1;
    fwd_rs2 <= FWD_MEM1;
    wait for 1 ns; cycle;
    check(mem.result = x"00004300" and mem.data = x"00000300", "rs1 from slot 1 MEM/WB, rs2 from slot 1 EX/MEM", fails);
    -- All four sources are distinct
    fwd.wb  <= x"00000001";
    fwd_rs1 <= FWD_WB;
    fwd_rs2 <= FWD_WB1;
    wait for 1 ns; cycle;
    check(mem.result = x"00004001", "slot 0 MEM/WB and slot 1 MEM/WB", fails);
    -- Branches compare values forwarded from slot 1
    decoded <= exec_pkt(16#100#, 1, 2, 3, 4, OP1_RS1, OP2_RS2, 8, aluADD, '0', brEQ, J_BRANCH, '0', '0', 0);
    fwd.wb1 <= x"00000300";
    fwd_rs1 <= FWD_MEM1;
    fwd_rs2 <= FWD_WB1;
    wait for 1 ns;
    check(redirect.taken = '1', "branch compares values forwarded from slot 1", fails);
    fwd_rs1 <= FWD_NONE;
    fwd_rs2 <= FWD_NONE;
    wait for 1 ns;
    check(redirect.taken = '0', "same branch without forwarding: not taken", fails);

    -- Hold: the EX/MEM register keeps its value and no redirect is issued
    decoded <= exec_pkt(0, 1, 1, 1, 2, OP1_RS1, OP2_RS2, 8, aluADD, '0', brEQ, J_BRANCH, '0', '0', 0);
    hold <= '1';
    wait for 1 ns;
    check(redirect.taken = '0', "hold: branch not resolved", fails);
    cycle;
    check(mem.result = x"00004001", "hold: EX/MEM unchanged (last result above)", fails);
    hold <= '0';
    wait for 1 ns;
    check(redirect.taken = '1', "hold released: branch resolved", fails);

    finish("execute", fails);
    done <= true;
    wait;
  end process;
end architecture;
