/* Host harness: prints the checksum the core must produce. */
#include <stdio.h>
#include "bench.h"
int main(void) { printf("%08x\n", bench()); return 0; }
