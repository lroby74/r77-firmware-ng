/* glibc 2.33 shims for GCC13 headers / Stella 7.0 (README step 5) */
#include <stdlib.h>
#include <stdint.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/random.h>
unsigned long __isoc23_strtoul(const char* n, char** e, int b){ return strtoul(n,e,b); }
/* This kernel is older than getrandom(), which fails: without the second way the answer would always be 0 */
uint32_t arc4random(void){
  uint32_t v=0;
  if(getrandom(&v,sizeof v,0)!=(ssize_t)sizeof v){
    const int fd=open("/dev/urandom",O_RDONLY|O_CLOEXEC);
    if(fd>=0){ if(read(fd,&v,sizeof v)!=(ssize_t)sizeof v) v=0; close(fd); }
  }
  return v;
}
