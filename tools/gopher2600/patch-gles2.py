#!/usr/bin/env python3
"""Fa chiedere a Gopher2600 un contesto OpenGL ES 2.0, quando la variabile
d'ambiente GOPHER2600_GLES e' impostata.

Serve sulla RetroN 77: il driver video `mali-fbdev` del fork SDL in
lib/sdl2/sdl2 crea il contesto con EGL, e la Mali400 sa offrire solo OpenGL ES
2.0 ("OpenGL ES is the law here", SDL_malivideo.c). Senza questa patch SDL
prova a dare un contesto desktop GL 2.1 e la creazione fallisce.

gl4es, compilato NOX11, non crea contesti: si aggancia a quello corrente e
traduce le chiamate GL 2.1 (fixed function) che imgui_impl_opengl2 fa.

Uso:  patch-gles2.py <path>/gui/sdlimgui/platform.go
E' idempotente: se la patch c'e' gia', non tocca niente.
"""

import sys

ANCHOR = """\t\terr = sdl.GLSetAttribute(sdl.GL_CONTEXT_MINOR_VERSION, 1)
\t\tif err != nil {
\t\t\treturn nil, fmt.Errorf("sdl: %w", err)
\t\t}
\t}"""

PATCHED = """\t\terr = sdl.GLSetAttribute(sdl.GL_CONTEXT_MINOR_VERSION, 1)
\t\tif err != nil {
\t\t\treturn nil, fmt.Errorf("sdl: %w", err)
\t\t}
\t\t// con -tags gl21 su questa console: il contesto lo crea SDL sul
\t\t// driver mali-fbdev ed e' per forza OpenGL ES 2.0. gl4es (compilato
\t\t// NOX11) si aggancia a quello e traduce le chiamate GL 2.1.
\t\tif os.Getenv("GOPHER2600_GLES") != "" {
\t\t\terr = sdl.GLSetAttribute(sdl.GL_CONTEXT_PROFILE_MASK, sdl.GL_CONTEXT_PROFILE_ES)
\t\t\tif err != nil {
\t\t\t\treturn nil, fmt.Errorf("sdl: %w", err)
\t\t\t}
\t\t}
\t}"""


def main(path):
    s = open(path).read()
    if "GOPHER2600_GLES" in s:
        print("   platform.go: patch gia' presente")
        return
    if ANCHOR not in s:
        raise SystemExit("patch-gles2: ancora non trovata in %s" % path)
    s = s.replace(ANCHOR, PATCHED, 1)
    s = s.replace('\t"fmt"\n\t"runtime"', '\t"fmt"\n\t"os"\n\t"runtime"', 1)
    open(path, "w").write(s)
    print("   platform.go: contesto GLES 2.0 sotto GOPHER2600_GLES")


if __name__ == "__main__":
    main(sys.argv[1])
