/*
 * GL/glx.h minimale: serve solo a far compilare go-gl (la libreria OpenGL che
 * usa Gopher2600) per ARM con questa toolchain.
 *
 * Il RetroN 77 non ha GLX ne' OpenGL desktop: la Mali400 parla solo OpenGL ES
 * 2.0 tramite libMali, mentre Gopher2600 chiede OpenGL 3.2 core (o 2.1 con il
 * tag `gl21`). Questo header, piu' libGL.so costruita da glx_stub.c, servono a
 * far passare il link: il binario che ne esce NON e' eseguibile.
 */
#ifndef GLX_STUB_H
#define GLX_STUB_H

typedef unsigned char GLubyte;
typedef void (*__GLXextFuncPtr)(void);

extern __GLXextFuncPtr glXGetProcAddress(const GLubyte *procName);

#endif
