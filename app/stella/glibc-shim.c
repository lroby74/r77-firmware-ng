/* glibc 2.33 shims for GCC13 headers / Stella 7.0 (README step 5) */
#include <stdlib.h>
#include <stdint.h>
#include <sys/random.h>
unsigned long __isoc23_strtoul(const char* n, char** e, int b){ return strtoul(n,e,b); }
uint32_t arc4random(void){ uint32_t v=0; getrandom(&v,sizeof v,0); return v; }
