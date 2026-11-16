// Test environment for riscv-tests on the IS2202 core.
//
// No CSRs, traps or tohost polling: a test reports its result by writing
// the standard riscv-tests code to the 'tohost' word (1 = pass, otherwise
// (testnum << 1) | 1) and then executes EBREAK, which stops the core. The
// testbench reads the word back over Avalon.
#ifndef _ENV_IS2202_RISCV_TEST_H
#define _ENV_IS2202_RISCV_TEST_H

#define RVTEST_RV32U
#define RVTEST_RV64U

#define TESTNUM gp

#define RVTEST_CODE_BEGIN                                               \
        .section .text.init;                                            \
        .align  2;                                                      \
        .globl _start;                                                  \
_start:

#define RVTEST_CODE_END                                                 \
        unimp

#define RVTEST_PASS                                                     \
        fence;                                                          \
        li   TESTNUM, 1;                                                \
        la   t0, tohost;                                                \
        sw   TESTNUM, 0(t0);                                            \
        ebreak

#define RVTEST_FAIL                                                     \
        fence;                                                          \
1:      beqz TESTNUM, 1b;                                               \
        sll  TESTNUM, TESTNUM, 1;                                       \
        or   TESTNUM, TESTNUM, 1;                                       \
        la   t0, tohost;                                                \
        sw   TESTNUM, 0(t0);                                            \
        ebreak

#define EXTRA_DATA

#define RVTEST_DATA_BEGIN                                               \
        EXTRA_DATA                                                      \
        .align 4; .global begin_signature; begin_signature:

#define RVTEST_DATA_END                                                 \
        .align 4; .global end_signature; end_signature:

#endif
