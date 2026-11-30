/* Recursive Fibonacci: calls, returns, stack traffic, branches. */
#include "bench.h"
volatile int n_in = 15;
static int fib(int n) { return n < 2 ? n : fib(n - 1) + fib(n - 2); }
uint32_t bench(void) { return fib(n_in); }
