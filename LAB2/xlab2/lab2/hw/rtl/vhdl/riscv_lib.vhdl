library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- Shared types, constants, pipeline records and component declarations
-- for the 5-stage RV32I core.
package riscv_lib is

  subtype Word   is unsigned(31 downto 0);
  subtype RegNr  is unsigned(4 downto 0);
  subtype Funct3 is unsigned(2 downto 0);
  subtype Opcode is unsigned(6 downto 0);
  subtype ALUOp  is unsigned(3 downto 0);   -- '0' & funct3, or a custom operation

  -- Lab 2, Assignments 1.2 and 1.3: the fetch stage reads two instructions per cycle,
  -- an aligned 8-byte fetch block. Slot 0 (bits 31..0) is the instruction at
  -- the lower address, slot 1 (bits 63..32) the one at the higher address.
  subtype InstrPair is unsigned(63 downto 0);
  subtype SlotValid is std_logic_vector(0 to 1);

  function log2 (n : natural) return natural;        -- n must be a power of two

  -- RV32I opcodes (instr(6 downto 0))
  constant opLUI    : Opcode := "0110111";
  constant opAUIPC  : Opcode := "0010111";
  constant opJAL    : Opcode := "1101111";
  constant opJALR   : Opcode := "1100111";
  constant opBRANCH : Opcode := "1100011";
  constant opLOAD   : Opcode := "0000011";
  constant opSTORE  : Opcode := "0100011";
  constant opIMM    : Opcode := "0010011";
  constant opREG    : Opcode := "0110011";
  constant opFENCE  : Opcode := "0001111";
  constant opSYSTEM : Opcode := "1110011";
  constant opCUSTOM0: Opcode := "0001011";  -- Assignment 4.1: custom instructions

  -- ALU operation ('0' & funct3 of the OP / OP-IMM instructions)
  constant aluADD  : ALUOp := "0000";  -- SUB when alt = '1'
  constant aluSLL  : ALUOp := "0001";
  constant aluSLT  : ALUOp := "0010";
  constant aluSLTU : ALUOp := "0011";
  constant aluXOR  : ALUOp := "0100";
  constant aluSRL  : ALUOp := "0101";  -- SRA when alt = '1'
  constant aluOR   : ALUOp := "0110";
  constant aluAND  : ALUOp := "0111";
  -- Assignment 4.1: selb rd, rs1, rs2  ->  rd = rs2 if rs1(0) = '1' else 0
  -- Encoding: custom-0 opcode, funct3 = 000, funct7 = 0000000 (R-type)
  constant aluSELB : ALUOp := "1000";

  -- Branch conditions (= funct3 of the BRANCH instructions)
  constant brEQ  : Funct3 := "000";
  constant brNE  : Funct3 := "001";
  constant brLT  : Funct3 := "100";
  constant brGE  : Funct3 := "101";
  constant brLTU : Funct3 := "110";
  constant brGEU : Funct3 := "111";

  -- Memory access width (= funct3 of LOAD / STORE), bit 2 = unsigned load
  constant memBYTE : unsigned(1 downto 0) := "00";
  constant memHALF : unsigned(1 downto 0) := "01";
  constant memWORD : unsigned(1 downto 0) := "10";

  -- Control flow changes resolved in the execute stage
  type Jump_t is (J_NONE, J_BRANCH, J_JAL, J_JALR, J_HALT);

  -- Forwarding sources, chosen by the hazard unit. FWD_MEM and FWD_WB are
  -- the results of slot 0 in the EX/MEM and MEM/WB registers, FWD_MEM1 and
  -- FWD_WB1 those of slot 1 (Lab 2, Assignments 1.9 and 1.10).
  type Forward_t is (FWD_NONE, FWD_MEM, FWD_WB, FWD_MEM1, FWD_WB1);

  -- ALU operand sources (selected in the execute stage, after forwarding)
  type Op1_t is (OP1_RS1, OP1_PC, OP1_ZERO);
  type Op2_t is (OP2_RS2, OP2_IMM, OP2_FOUR);

  ---------------------------------------------------------------------------
  -- Pipeline records
  ---------------------------------------------------------------------------

  -- IF -> ID: one fetch block of two instructions. The instructions
  -- themselves arrive from the SRAM read port as an InstrPair (the SRAM
  -- output register is the IF/ID instruction register). pc is the address
  -- of the block (bits 2..0 zero), so slot i is at pc + 4*i. After a jump to
  -- the second word of a block only slot 1 is valid.
  type FetchPacket is record
    pc    : Word;
    valid : SlotValid;
  end record;

  -- PD -> ID (Lab 2, Assignment 1.4): the two oldest instructions in the
  -- pre-decode buffer. Slot 1 is only valid when it may execute together
  -- with slot 0.
  type IssuePacket is record
    pc    : Word;        -- address of slot 0; slot 1 is at pc + 4
    instr : InstrPair;   -- slot 0 in bits 31..0, slot 1 in bits 63..32
    valid : SlotValid;
  end record;

  -- ID -> EX
  type ExecPacket is record
    valid   : std_logic;  -- '0' = bubble
    pc      : Word;
    rs1     : Word;       -- register values as read in decode
    rs2     : Word;
    rs1_nr  : RegNr;      -- register numbers for forwarding, 0 = not used
    rs2_nr  : RegNr;
    op1_src : Op1_t;      -- ALU operand selection
    op2_src : Op2_t;
    imm     : Word;       -- immediate (ALU operand or branch/jump offset)
    alu_op  : ALUOp;
    alu_alt : std_logic;  -- '1' = SUB / SRA
    funct3  : Funct3;     -- branch condition or memory width
    jump    : Jump_t;
    mem_rd  : std_logic;
    mem_wr  : std_logic;
    rd      : RegNr;      -- 0 = no register result
  end record;

  -- EX -> MEM
  type MemPacket is record
    result : Word;        -- ALU result or memory address
    data   : Word;        -- store data
    funct3 : Funct3;
    mem_rd : std_logic;
    mem_wr : std_logic;
    rd     : RegNr;
  end record;

  -- MEM -> WB. SRAM load data arrives from the SRAM read port in the WB
  -- stage; external (Avalon) load data is already in 'data'.
  type WritebackPacket is record
    result : Word;        -- ALU result or memory address
    data   : Word;        -- external load data
    ext    : std_logic;   -- '1' = load data is in 'data'
    funct3 : Funct3;
    mem_rd : std_logic;
    rd     : RegNr;
  end record;

  -- WB -> register file (in ID)
  type RegWrite is record
    rd   : RegNr;
    data : Word;
  end record;

  -- Register file ports (Lab 2, Assignment 1.1): four reads and two writes,
  -- enough for two instructions per cycle. Read ports 0/1 are rs1/rs2 of the
  -- first issue slot, 2/3 those of the second; write port 1 is the younger.
  constant RF_READ_PORTS  : natural := 4;
  constant RF_WRITE_PORTS : natural := 2;
  type RegNrArray    is array (natural range <>) of RegNr;
  type WordArray     is array (natural range <>) of Word;
  type RegWriteArray is array (natural range <>) of RegWrite;

  constant NO_RegWrite : RegWrite := (rd => (others => '0'), data => (others => '0'));

  -- The values the execute stages can forward (Lab 2, Assignment 1.10): the
  -- ALU results in the EX/MEM registers and the results being written back,
  -- of both slots. Selected by Forward_t.
  type FwdValues is record
    mem  : Word;         -- slot 0, EX/MEM   (FWD_MEM)
    wb   : Word;         -- slot 0, MEM/WB   (FWD_WB)
    mem1 : Word;         -- slot 1, EX/MEM   (FWD_MEM1)
    wb1  : Word;         -- slot 1, MEM/WB   (FWD_WB1)
  end record;

  -- EX -> IF/ID: a taken branch or jump
  type Redirect is record
    taken  : std_logic;
    target : Word;
  end record;

  constant NOP_Exec : ExecPacket := (valid => '0', pc => (others => '0'), rs1 => (others => '0'),
                                     rs2 => (others => '0'), rs1_nr => (others => '0'),
                                     rs2_nr => (others => '0'), op1_src => OP1_ZERO,
                                     op2_src => OP2_IMM, imm => (others => '0'),
                                     alu_op => aluADD, alu_alt => '0', funct3 => "000",
                                     jump => J_NONE, mem_rd => '0', mem_wr => '0',
                                     rd => (others => '0'));

  constant NOP_Mem : MemPacket := (result => (others => '0'), data => (others => '0'),
                                   funct3 => "000", mem_rd => '0', mem_wr => '0',
                                   rd => (others => '0'));

  constant NOP_Wb : WritebackPacket := (result => (others => '0'), data => (others => '0'),
                                        ext => '0', funct3 => "000", mem_rd => '0',
                                        rd => (others => '0'));

  ---------------------------------------------------------------------------
  -- Components
  ---------------------------------------------------------------------------

  component fetch
    generic ( BaseAddress : natural := 0 );
    port ( clk      : in  std_logic;
           reset    : in  std_logic;
           run      : in  std_logic;
           stall    : in  std_logic;      -- pre-decode buffer full: do not fetch
           redirect : in  Redirect;
           pc       : out Word;           -- fetch address to the SRAM
           fetched  : out FetchPacket);
  end component;

  component regfile
    port ( clk   : in  std_logic;
           raddr : in  RegNrArray(0 to RF_READ_PORTS - 1);
           rdata : out WordArray(0 to RF_READ_PORTS - 1);
           wr    : in  RegWriteArray(0 to RF_WRITE_PORTS - 1));
  end component;

  component predecode
    port ( clk     : in  std_logic;
           reset   : in  std_logic;
           fetched : in  FetchPacket;
           instr   : in  InstrPair;
           flush   : in  std_logic;
           stall   : in  std_logic;
           hold    : in  std_logic;
           issued  : out IssuePacket;
           full    : out std_logic);
  end component;

  component decode
    generic ( HartId : natural := 0 );    -- mhartid (Lab 2, Assignment 2.1)
    port ( clk      : in  std_logic;
           reset    : in  std_logic;
           issued   : in  IssuePacket;    -- from pre-decode (slot 0 is decoded)
           flush    : in  std_logic;
           stall    : in  std_logic;      -- load-use: bubble into EX
           hold     : in  std_logic;      -- memory wait: hold everything
           rf_rs1   : out RegNr;          -- register file read (in riscv_top)
           rf_rs2   : out RegNr;
           rf_rs1_val : in Word;
           rf_rs2_val : in Word;
           decoded  : out ExecPacket;
           id_rs1   : out RegNr;
           id_rs2   : out RegNr;
           ex1_valid : in std_logic);     -- slot 1 in EX, for instret (Lab 2, 1.5)
  end component;

  -- Lab 2, Assignment 1.6: decoder of slot 1, ALU instructions only
  component decode_simple
    port ( clk        : in  std_logic;
           reset      : in  std_logic;
           issued     : in  IssuePacket;  -- slot 1 is decoded
           flush      : in  std_logic;
           stall      : in  std_logic;
           hold       : in  std_logic;
           rf_rs1     : out RegNr;        -- register file read ports 2 and 3
           rf_rs2     : out RegNr;
           rf_rs1_val : in  Word;
           rf_rs2_val : in  Word;
           decoded    : out ExecPacket;
           id_rs1     : out RegNr;
           id_rs2     : out RegNr);
  end component;

  component execute
    port ( clk      : in  std_logic;
           reset    : in  std_logic;
           decoded  : in  ExecPacket;
           fwd      : in  FwdValues;      -- forwarding sources of both slots
           fwd_rs1  : in  Forward_t;
           fwd_rs2  : in  Forward_t;
           hold     : in  std_logic;      -- memory wait: hold everything
           mem      : out MemPacket;
           redirect : out Redirect;
           halt     : out std_logic);
  end component;

  component hazard
    port ( id_rs1   : in  RegNr;
           id_rs2   : in  RegNr;
           ex       : in  ExecPacket;
           mem      : in  MemPacket;
           wb       : in  RegWrite;
           stall    : out std_logic;
           fwd_rs1  : out Forward_t;
           fwd_rs2  : out Forward_t;
           -- slot 1 (Lab 2, Assignment 1.9)
           id1_rs1  : in  RegNr;
           id1_rs2  : in  RegNr;
           ex1      : in  ExecPacket;
           mem1     : in  MemPacket;
           wb1      : in  RegWrite;
           fwd1_rs1 : out Forward_t;
           fwd1_rs2 : out Forward_t);
  end component;

  component memory
    port ( clk             : in  std_logic;
           reset           : in  std_logic;
           mem             : in  MemPacket;
           wb              : out WritebackPacket;
           hold            : out std_logic;   -- waiting for an external access
           -- SRAM data port
           d_req           : out std_logic;
           d_we            : out std_logic;
           d_addr          : out Word;
           d_wdata         : out Word;
           d_be            : out std_logic_vector(3 downto 0);
           -- Avalon-MM master for everything outside the SRAM
           avm_address     : out std_logic_vector(31 downto 0);
           avm_read        : out std_logic;
           avm_write       : out std_logic;
           avm_writedata   : out std_logic_vector(31 downto 0);
           avm_byteenable  : out std_logic_vector(3 downto 0);
           avm_readdata    : in  std_logic_vector(31 downto 0);
           avm_waitrequest : in  std_logic;
           -- slot 1: ALU result passed on to writeback (Lab 2, Assignment 1.7)
           mem1            : in  MemPacket;
           wb1             : out WritebackPacket);
  end component;

  component writeback
    port ( clk       : in  std_logic;
           hold      : in  std_logic;
           wb        : in  WritebackPacket;
           readdata  : in  Word;
           -- slot 1 (Lab 2, Assignment 1.8); before 'regwrite', whose name
           -- would hide the type RegWrite for the ports after it
           wb1       : in  WritebackPacket;
           regwrite1 : out RegWrite;
           regwrite  : out RegWrite);
  end component;

  component scratchpad
    generic ( MemBytes : natural := 8192 );
    port ( clk             : in  std_logic;
           reset           : in  std_logic;
           -- Port A: instruction fetch (read only)
           i_addr          : in  Word;
           instr           : out InstrPair;
           -- Port B: data port from the memory stage (priority over the host)
           d_req           : in  std_logic;
           d_we            : in  std_logic;
           d_addr          : in  Word;
           d_wdata         : in  Word;
           d_be            : in  std_logic_vector(3 downto 0);
           -- Port B read data, one cycle after the request
           readdata        : out Word;
           -- Core control (status register)
           run             : out std_logic;
           soft_reset      : out std_logic;
           halt            : in  std_logic;
           -- Avalon-MM slave (read latency 1)
           avs_address     : in  std_logic_vector(log2(MemBytes/4) downto 0);
           avs_read        : in  std_logic;
           avs_write       : in  std_logic;
           avs_writedata   : in  std_logic_vector(31 downto 0);
           avs_byteenable  : in  std_logic_vector(3 downto 0);
           avs_readdata    : out std_logic_vector(31 downto 0);
           avs_waitrequest : out std_logic);
  end component;

end package riscv_lib;

package body riscv_lib is

  function log2 (n : natural) return natural is
    variable r : natural := 0;
  begin
    while 2**r < n loop
      r := r + 1;
    end loop;
    return r;
  end function;

end package body riscv_lib;
