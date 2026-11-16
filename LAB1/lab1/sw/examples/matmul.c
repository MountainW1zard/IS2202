/* Matrix multiply benchmark: C = A x B, N x N 32-bit words, i-k-j loop
   order, run on data in the scratchpad and in SDRAM. */
#include "roofline_common.h"
#define N 16
static uint32_t A[N * N], B[N * N], C[N * N];

#ifdef USE_SELB
static inline uint32_t selb(uint32_t x, uint32_t m)
{ uint32_t r; __asm__ (".insn r 0x0b, 0, 0, %0, %1, %2" : "=r"(r) : "r"(x), "r"(m)); return r; }
static inline uint32_t mul(uint32_t a, uint32_t b)    /* 16-bit operands, selb select */
{ uint32_t r = 0; for (int i = 0; i < 16; i++) { r += selb(b, a); a <<= 1; b >>= 1; } return r; }
#else
static inline uint32_t mul(uint32_t a, uint32_t b)    /* 16-bit operands, plain shift-add */
{ uint32_t r = 0; for (int i = 0; i < 16; i++) { if (b & 1) r += a; a <<= 1; b >>= 1; } return r; }
#endif

static void matmul(volatile uint32_t *C, volatile uint32_t *A, volatile uint32_t *B)
{
    for (int i = 0; i < N; i++) {
        for (int j = 0; j < N; j++) C[i * N + j] = 0;
        for (int k = 0; k < N; k++) {
            uint32_t aik = A[i * N + k];
            for (int j = 0; j < N; j++) C[i * N + j] += mul(aik, B[k * N + j]);
        }
    }
}

uint32_t bench(void)
{
    uart_puts("matmul 16x16: 2 ops (mul, add) per inner step, 32 ops and 132 bytes per output element\r\n");
    for (int i = 0; i < N * N; i++) { A[i] = i & 0xFF; B[i] = (i * 3) & 0xFF; }
    tic(); matmul(C, A, B); toc();
    report("scratchpad", N * N, 2 * N, 8 * N + 4);
    for (int i = 0; i < N * N; i++) { SDRAM_A[i] = i & 0xFF; SDRAM_B[i] = (i * 3) & 0xFF; }
    tic(); matmul(SDRAM_C, SDRAM_A, SDRAM_B); toc();
    report("sdram     ", N * N, 2 * N, 8 * N + 4);
    uint32_t check = 0;
    for (int i = 0; i < N * N; i++) check += C[i] ^ SDRAM_C[i];
    uart_puts(check == 0 ? "results match\r\n" : "results DIFFER\r\n");
    return C[N * N - 1];
}
