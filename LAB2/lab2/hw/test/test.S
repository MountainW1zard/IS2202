# RV32I test program for the 5-stage core.
#
# A few checks place a consumer directly after its producer and so also
# exercise forwarding and the load-use stall; the riscv-tests cover all
# dependency distances systematically.
#
# Each CHECK stores (actual, expected) at the result pointer s0 (starts at
# 0x1400; the code must stay below that). The final pointer is saved at
# 0x1FFC and EBREAK stops the core.
# The two stores after EBREAK must never execute (shadow check).
# The testbench reads the pairs back over Avalon and compares them.
#
# All addresses are relative to _start so the program can be linked at the
# core's base address (make BASE=...).
#
# Register use: s0 = result pointer, s1 = _start+0x2000, t6 = scratch for CHECK.

#ifndef HARTID
#define HARTID 0                         /* the core's mhartid (make sim HARTID=n) */
#endif

        .macro CHECK reg, expected       # reg may be produced right before
        nop
        lui   t6, %hi(\expected)
        sw    \reg, 0(s0)
        nop
        addi  t6, t6, %lo(\expected)
        nop
        nop
        sw    t6, 4(s0)
        addi  s0, s0, 8
        .endm

        .macro SET reg, value            # 32-bit constant, ready 2 instr later
        lui   \reg, %hi(\value)
        nop
        nop
        addi  \reg, \reg, %lo(\value)
        .endm

        .macro BR_NT op, x, y            # branch not taken: fall-through runs
        addi  t0, x0, 0
        nop
        nop
        \op   \x, \y, 1f
        addi  t0, x0, 1
1:      CHECK t0, 1
        .endm

        .macro BR_T op, x, y             # branch taken: shadow must be flushed
        addi  t0, x0, 0
        nop
        nop
        \op   \x, \y, 1f
        addi  t0, x0, 1
        addi  t0, x0, 2
        addi  t0, x0, 3
1:      CHECK t0, 0
        .endm

        .text
        .globl _start
_start:
        lui   s1, %hi(_start+0x2000)     # s1 = end of memory
        lui   s0, %hi(_start+0x1400)     # s0 = results (code must end below)
        addi  s0, s0, 0x400

        # ---------------- Immediates: ADDI, LUI, AUIPC --------------------
        addi  t0, x0, 5
        CHECK t0, 5
        addi  t0, x0, -5
        CHECK t0, 0xFFFFFFFB
        lui   t0, 0xDEADB
        CHECK t0, 0xDEADB000
L_auipc:
        auipc t0, 0
        CHECK t0, L_auipc

        # ---------------- Register-register ALU ---------------------------
        addi  a0, x0, 100
        addi  a1, x0, -7
        SET   a2, 0x12345678
        SET   a3, 0xF0F0F0F0
        nop
        nop
        add   t0, a0, a1
        CHECK t0, 93
        sub   t0, a0, a1
        CHECK t0, 107
        sub   t0, a1, a0
        CHECK t0, 0xFFFFFF95
        and   t0, a2, a3
        CHECK t0, 0x10305070
        or    t0, a2, a3
        CHECK t0, 0xF2F4F6F8
        xor   t0, a2, a3
        CHECK t0, 0xE2C4A688
        sll   t0, a2, a0                 # shift amount = 100 mod 32 = 4
        CHECK t0, 0x23456780
        srl   t0, a3, a0
        CHECK t0, 0x0F0F0F0F
        sra   t0, a3, a0
        CHECK t0, 0xFF0F0F0F
        slt   t0, a1, a0
        CHECK t0, 1
        slt   t0, a0, a1
        CHECK t0, 0
        sltu  t0, a1, a0
        CHECK t0, 0
        sltu  t0, a0, a1
        CHECK t0, 1

        # ---------------- Register-immediate ALU --------------------------
        addi  t0, a1, 10
        CHECK t0, 3
        andi  t0, a2, 0xFF
        CHECK t0, 0x78
        ori   t0, a2, 0x0F
        CHECK t0, 0x1234567F
        xori  t0, a2, -1
        CHECK t0, 0xEDCBA987
        slli  t0, a2, 8
        CHECK t0, 0x34567800
        srli  t0, a3, 8
        CHECK t0, 0x00F0F0F0
        srai  t0, a3, 8
        CHECK t0, 0xFFF0F0F0
        slti  t0, a1, 0
        CHECK t0, 1
        sltiu t0, a1, 0
        CHECK t0, 0
        sltiu t0, a0, -1
        CHECK t0, 1

        # ---------------- Loads and stores (data area at 0x1800) ----------
        addi  t1, s1, -2048              # t1 = data area (end - 0x800)
        nop
        nop
        sw    a2, 0(t1)                  # 0x12345678
        lw    t0, 0(t1)
        CHECK t0, 0x12345678
        lb    t0, 0(t1)
        CHECK t0, 0x78
        lb    t0, 1(t1)
        CHECK t0, 0x56
        lb    t0, 2(t1)
        CHECK t0, 0x34
        lb    t0, 3(t1)
        CHECK t0, 0x12
        lh    t0, 0(t1)
        CHECK t0, 0x5678
        lh    t0, 2(t1)
        CHECK t0, 0x1234
        sb    a3, 4(t1)                  # byte 0xF0 -> word 0x1804
        lw    t0, 4(t1)
        CHECK t0, 0x000000F0
        lb    t0, 4(t1)
        CHECK t0, 0xFFFFFFF0
        lbu   t0, 4(t1)
        CHECK t0, 0x000000F0
        sb    a3, 7(t1)
        lw    t0, 4(t1)
        CHECK t0, 0xF00000F0
        sh    a3, 10(t1)                 # half 0xF0F0 -> upper half of 0x1808
        lw    t0, 8(t1)
        CHECK t0, 0xF0F00000
        lh    t0, 10(t1)
        CHECK t0, 0xFFFFF0F0
        lhu   t0, 10(t1)
        CHECK t0, 0x0000F0F0
        lhu   t0, 8(t1)
        CHECK t0, 0
        sw    a0, 12(t1)
        lw    t0, 12(t1)
        CHECK t0, 100
        sw    a1, -4(t1)                 # negative offset: 0x17FC
        lw    t0, -4(t1)
        CHECK t0, 0xFFFFFFF9

        # ---------------- Conditional branches (a0 = 100, a1 = -7) --------
        BR_T  beq, a0, a0
        BR_NT beq, a0, a1
        BR_T  bne, a0, a1
        BR_NT bne, a0, a0
        BR_T  blt, a1, a0
        BR_NT blt, a0, a1
        BR_T  bge, a0, a1
        BR_T  bge, a0, a0
        BR_NT bge, a1, a0
        BR_T  bltu, a0, a1               # 100 < 0xFFFFFFF9 unsigned
        BR_NT bltu, a1, a0
        BR_T  bgeu, a1, a0
        BR_NT bgeu, a0, a1

        # ---------------- Backward branch: sum 1..10 ----------------------
        addi  a4, x0, 0                  # sum
        addi  a5, x0, 10                 # i
        nop
        nop
L_loop:
        add   a4, a4, a5
        addi  a5, a5, -1
        nop
        nop
        bne   a5, x0, L_loop
        CHECK a4, 55

        # ---------------- JAL / JALR --------------------------------------
        addi  t1, x0, 0
        addi  t2, x0, 0
        nop
        jal   ra, func1
L_ret1:
        addi  t1, t1, 1                  # runs once, after the return
        CHECK t1, 1
        CHECK t2, 42
        CHECK ra, L_ret1

        addi  t4, x0, 0
        SET   t3, L_j1
        nop
        nop
        addi  t3, t3, 5                  # t3 = L_j1 + 5 (bit 0 set)
        nop
        nop
        jalr  ra, t3, -4                 # target = (L_j1 + 1) & ~1 = L_j1
L_ret2:
        addi  t4, x0, 1                  # shadow, must be flushed
        addi  t4, x0, 2
L_j1:
        addi  t4, t4, 8
        CHECK t4, 8
        CHECK ra, L_ret2

        # ---------------- SRAM repeats through the lower 2 GB -------------
        lw    t0, 0(s1)                  # s1 = end of SRAM -> wraps to word 0
        lw    t2, 0(x0)                  # word 0 (also wraps when BASE != 0)
        xor   t0, t0, t2
        CHECK t0, 0
        lui   t1, 0x40002                # 0x40002000 - 2048 = 0x40001800 -> same as 0x1800
        lw    t0, -2048(t1)
        CHECK t0, 0x12345678
        addi  t3, x0, 99
        sw    t3, -2044(t1)              # 0x40001804
        addi  t4, s1, -2044              # 0x1804
        lw    t0, 0(t4)
        CHECK t0, 99

        # ---------------- External memory through the Avalon master -------
        # The testbench models 64 words at system address 0 (core address
        # 0x80000000) with varying wait states.
        lui   t1, 0x80000
        sw    a2, 0(t1)                  # 0x12345678
        lw    t0, 0(t1)
        CHECK t0, 0x12345678
        lw    t0, 0(t1)                  # load-use on an external load
        addi  t0, t0, 1
        CHECK t0, 0x12345679
        sb    a3, 5(t1)                  # 0xF0 -> byte 1 of word 1
        lw    t0, 4(t1)
        CHECK t0, 0x0000F000
        lbu   t0, 5(t1)
        CHECK t0, 0xF0
        lb    t0, 5(t1)
        CHECK t0, 0xFFFFFFF0
        sh    a2, 10(t1)                 # 0x5678 -> upper half of word 2
        lhu   t0, 10(t1)
        CHECK t0, 0x5678
        lh    t0, 10(t1)
        CHECK t0, 0x5678
        lw    t0, 8(t1)
        CHECK t0, 0x56780000
        addi  t3, x0, 77                 # store a value produced just before
        sw    t3, 12(t1)
        lw    t0, 12(t1)
        CHECK t0, 77
        lw    t0, 0(t1)                  # branch right after an external load
        addi  t2, x0, 0
        beq   t0, a2, 1f
        addi  t2, x0, 1
        addi  t2, x0, 2
1:      CHECK t2, 0
        sw    x0, 0(s0)                  # external load, SRAM load, external store
        lw    t0, 12(t1)
        lw    t2, 0(s0)                  # (the next result slot, just zeroed)
        add   t0, t0, t2
        sw    t0, 16(t1)
        lw    t2, 16(t1)
        CHECK t2, 77
        addi  t2, x0, 8                  # a loop of external stores and loads
        addi  t3, x0, 0
2:      sw    t2, 20(t1)
        lw    t0, 20(t1)
        add   t3, t3, t0
        addi  t2, t2, -1
        bne   t2, x0, 2b
        CHECK t3, 36

#ifdef WITH_SELB
        # ---------------- Assignment 4.1: selb (make sim SELB=1) ----------
        .macro SELB rd, rs1, rs2
        .insn r 0x0b, 0, 0, \rd, \rs1, \rs2
        .endm
        addi  t2, x0, 5                  # bit 0 set
        SELB  t0, t2, a2                 # -> a2 = 0x12345678
        CHECK t0, 0x12345678
        addi  t2, x0, 6                  # bit 0 clear
        SELB  t0, t2, a2
        CHECK t0, 0
        SELB  t0, a1, a3                 # a1 = -7 (odd) -> a3
        CHECK t0, 0xF0F0F0F0
        SELB  t0, a0, a3                 # a0 = 100 (even) -> 0
        CHECK t0, 0
        addi  t2, x0, 1                  # forwarded operands
        addi  t3, x0, 42
        SELB  t0, t2, t3
        CHECK t0, 42
#endif

        # ---------------- Performance counters ----------------------------
        rdcycle   t0
        rdcycle   t1
        sltu  t0, t0, t1                 # the second read is later
        CHECK t0, 1
        rdinstret t0
        nop
        nop
        nop
        nop
        nop
        rdinstret t1
        sub   t0, t1, t0                 # the first read itself + 5 nops
        CHECK t0, 6
        rdcycleh t0                      # the high halves are not 0 on a board that
        rdcycleh t1                      # has run for a while, but two reads agree
        sub   t0, t1, t0
        CHECK t0, 0
        rdinstreth t0
        rdinstreth t1
        sub   t0, t1, t0
        CHECK t0, 0

        # ---------------- Hart ID (Lab 2, Assignment 2.1) -----------------
        csrr  t0, mhartid                # HARTID is given by make (default 0)
        CHECK t0, HARTID
        csrr  t1, mhartid                # used right away by the next instruction
        addi  t0, t1, 1
        CHECK t0, HARTID+1
        csrrs t0, mhartid, t1            # rs1 != x0: not a plain read, a nop
        CHECK t0, HARTID+1               # (t0 unchanged)

        # ---------------- ECALL is a nop ----------------------------------
        addi  t0, x0, 0x77
        ecall
        CHECK t0, 0x77

        # ---------------- Done ---------------------------------------------
        sw    s0, -4(s1)                 # final pointer for the testbench
        ebreak                           # stop the core
        sw    s1, 0(s0)                  # shadow, must be flushed
        sw    s1, 4(s0)

func1:
        addi  t2, x0, 42
        nop
        jalr  x0, ra, 0
