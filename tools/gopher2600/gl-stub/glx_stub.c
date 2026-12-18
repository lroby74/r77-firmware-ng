/* vedi GL/glx.h: libGL.so finta, solo per il linker. */
#include "GL/glx.h"

static void nothing(void) { }

__GLXextFuncPtr glXGetProcAddress(const GLubyte *procName)
{
  (void)procName;
  return (__GLXextFuncPtr)nothing;
}
