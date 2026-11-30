library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.riscv_lib.all;

-- Helpers shared by the per-stage unit tests: a check procedure that counts
-- failures, RV32I instruction encoders and packet constructors.
package unit_lib is

  procedure check (ok : boolean; msg : string; fails : inout natural);
  procedure finish (name : string; fails : natural);

  function to_word (v : integer) return Word;
  function reg (n : natural) return RegNr;

  -- Instruction encoders (immediates as signed integers)
  function enc_r (opc : Opcode; f3 : Funct3; f7 : unsigned(6 downto 0);
                  rd, rs1, rs2 : natural) return Word;
  function enc_i (opc : Opcode; f3 : Funct3; rd, rs1 : natural; imm : integer) return Word;
  function enc_s (opc : Opcode; f3 : Funct3; rs1, rs2 : natural; imm : integer) return Word;
  function enc_b (f3 : Funct3; rs1, rs2 : natural; imm : integer) return Word;
  function enc_u (opc : Opcode; rd : natural; imm20 : natural) return Word;
  function enc_j (rd : natural; imm : integer) return Word;

  -- ExecPacket with the given fields, everything else as in NOP_Exec
  function exec_pkt (pc : integer; rs1, rs2 : integer; rs1_nr, rs2_nr : natural;
                     op1 : Op1_t; op2 : Op2_t; imm : integer; alu : ALUOp;
                     alt : std_logic; f3 : Funct3; jump : Jump_t;
                     mem_rd, mem_wr : std_logic; rd : natural) return ExecPacket;

end package unit_lib;

package body unit_lib is

  procedure check (ok : boolean; msg : string; fails : inout natural) is
  begin
    if not ok then
      fails := fails + 1;
      report "FAILED: " & msg severity error;
    end if;
  end procedure;

  procedure finish (name : string; fails : natural) is
  begin
    if fails = 0 then
      report name & ": PASS";
    else
      report name & ": FAIL, " & integer'image(fails) & " check(s) failed" severity error;
    end if;
  end procedure;

  function to_word (v : integer) return Word is
  begin
    return unsigned(to_signed(v, 32));
  end function;

  function reg (n : natural) return RegNr is
  begin
    return to_unsigned(n, 5);
  end function;

  function enc_r (opc : Opcode; f3 : Funct3; f7 : unsigned(6 downto 0);
                  rd, rs1, rs2 : natural) return Word is
  begin
    return f7 & reg(rs2) & reg(rs1) & f3 & reg(rd) & opc;
  end function;

  function enc_i (opc : Opcode; f3 : Funct3; rd, rs1 : natural; imm : integer) return Word is
    constant i : unsigned(11 downto 0) := unsigned(to_signed(imm, 12));
  begin
    return i & reg(rs1) & f3 & reg(rd) & opc;
  end function;

  function enc_s (opc : Opcode; f3 : Funct3; rs1, rs2 : natural; imm : integer) return Word is
    constant i : unsigned(11 downto 0) := unsigned(to_signed(imm, 12));
  begin
    return i(11 downto 5) & reg(rs2) & reg(rs1) & f3 & i(4 downto 0) & opc;
  end function;

  function enc_b (f3 : Funct3; rs1, rs2 : natural; imm : integer) return Word is
    constant i : unsigned(12 downto 0) := unsigned(to_signed(imm, 13));
  begin
    return i(12) & i(10 downto 5) & reg(rs2) & reg(rs1) & f3 & i(4 downto 1) & i(11) & opBRANCH;
  end function;

  function enc_u (opc : Opcode; rd : natural; imm20 : natural) return Word is
  begin
    return to_unsigned(imm20, 20) & reg(rd) & opc;
  end function;

  function enc_j (rd : natural; imm : integer) return Word is
    constant i : unsigned(20 downto 0) := unsigned(to_signed(imm, 21));
  begin
    return i(20) & i(10 downto 1) & i(11) & i(19 downto 12) & reg(rd) & opJAL;
  end function;

  function exec_pkt (pc : integer; rs1, rs2 : integer; rs1_nr, rs2_nr : natural;
                     op1 : Op1_t; op2 : Op2_t; imm : integer; alu : ALUOp;
                     alt : std_logic; f3 : Funct3; jump : Jump_t;
                     mem_rd, mem_wr : std_logic; rd : natural) return ExecPacket is
    variable p : ExecPacket := NOP_Exec;
  begin
    p.valid   := '1';
    p.pc      := to_word(pc);
    p.rs1     := to_word(rs1);
    p.rs2     := to_word(rs2);
    p.rs1_nr  := reg(rs1_nr);
    p.rs2_nr  := reg(rs2_nr);
    p.op1_src := op1;
    p.op2_src := op2;
    p.imm     := to_word(imm);
    p.alu_op  := alu;
    p.alu_alt := alt;
    p.funct3  := f3;
    p.jump    := jump;
    p.mem_rd  := mem_rd;
    p.mem_wr  := mem_wr;
    p.rd      := reg(rd);
    return p;
  end function;

end package body unit_lib;
