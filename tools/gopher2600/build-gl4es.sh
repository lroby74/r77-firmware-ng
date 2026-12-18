#!/usr/bin/env bash
# Compila gl4es per armhf: un libGL.so.1 che traduce OpenGL 2.1 (fixed function)
# in OpenGL ES 2.0, cioe' l'unica API grafica accelerata che la Mali400 di questa
# console sa offrire. Serve al secondo emulatore, Gopher2600, che con il tag
# `gl21` disegna in GL 2.1.
#
# Costruito con NOX11 (niente X11: la console non ce l'ha e qui non ci sono
# nemmeno gli header) e GLX_STUBS (esporta comunque i nomi glX* che le
# applicazioni desktop si aspettano di trovare in libGL). Il contesto EGL/GLES
# lo crea SDL (video driver `mali-fbdev` del fork in lib/sdl2/sdl2), gl4es si
# aggancia a quello corrente: e' esattamente il caso d'uso di NOX11.
#
# Uso:  ./tools/gopher2600/build-gl4es.sh
# Esito: toolchain/gl4es/{lib/libGL.so.1, lib/pkgconfig/gl.pc, include/}
set -eu

TOPDIR=$(cd "$(dirname "$0")/../.." && pwd)
WORK=${GL4ES_WORK:-$TOPDIR/toolchain/gl4es}
SRC=$WORK/src
CROSS=$TOPDIR/toolchain/toolchain/bin

GL4ES_URL=${GL4ES_URL:-https://codeload.github.com/ptitSeb/gl4es/tar.gz/refs/heads/master}

say() { printf '== %s\n' "$*"; }

if [ ! -x "$CROSS/arm-none-linux-gnueabihf-gcc" ]; then
  echo "manca la toolchain ARM: lancia prima ./tools/arm-toolchain/install.sh" >&2
  exit 1
fi
export PATH=$CROSS:$HOME/.local/bin:$PATH

if [ ! -x "$WORK/lib/libGL.so.1" ]; then
  say "sorgenti gl4es"
  if [ ! -s "$WORK/gl4es.tar.gz" ]; then
    mkdir -p "$WORK"
    curl -fsSL --max-time 900 -o "$WORK/gl4es.tar.gz" "$GL4ES_URL"
  fi
  rm -rf "$SRC"
  mkdir -p "$SRC"
  tar -xzf "$WORK/gl4es.tar.gz" -C "$SRC" --strip-components=1

  say "cmake (NOX11, GLX stubs, niente ifunc)"
  # zig porta clang 22, che tratta come errore alcune violazioni che gl4es
  # commette tranquillamente (glx_stubs.c ritorna valori da funzioni void).
  # -Wno-* silenzia solo quello, non cambia il codice generato.
  cmake -S "$SRC" -B "$SRC/build" \
    -DCMAKE_SYSTEM_NAME=Linux -DCMAKE_SYSTEM_PROCESSOR=arm \
    -DCMAKE_C_COMPILER=arm-none-linux-gnueabihf-gcc \
    -DCMAKE_BUILD_TYPE=Release \
    -DNOX11=ON -DGLX_STUBS=ON \
    -DCMAKE_C_FLAGS="-Wno-error=date-time -Wno-date-time -Wno-int-conversion \
-Wno-return-mismatch -Wno-incompatible-pointer-types" >/dev/null

  say "make"
  make -C "$SRC/build" -j"$(nproc)" >/dev/null

  say "install"
  mkdir -p "$WORK/lib" "$WORK/include"
  cp -a "$SRC/lib/libGL.so.1" "$WORK/lib/"
  ln -sf libGL.so.1 "$WORK/lib/libGL.so"
  cp -a "$SRC/lib/libGL.so.1" "$WORK/lib/" 2>/dev/null || true
  cp -a "$SRC/include/GL" "$WORK/include/" 2>/dev/null || true
fi

say "pkg-config"
mkdir -p "$WORK/lib/pkgconfig"
cat > "$WORK/lib/pkgconfig/gl.pc" <<EOF
prefix=$WORK
libdir=\${prefix}/lib
includedir=\${prefix}/include
Name: gl
Description: gl4es - OpenGL 2.1 (fixed function) translated to OpenGL ES 2.0
Version: 1.1.4
Libs: -L\${libdir} -lGL
Cflags: -I$TOPDIR/tools/gopher2600/gl-stub -I\${includedir}
EOF

say "fatto"
ls -l "$WORK/lib/libGL.so.1"
readelf -h "$WORK/lib/libGL.so.1" | sed -n '/Class/p;/Machine/p'
printf '   funzioni esportate: %s\n' \
  "$(nm -D --defined-only "$WORK/lib/libGL.so.1" | grep -c ' T ')"
printf '   dipendenze: %s\n' \
  "$(readelf -dW "$WORK/lib/libGL.so.1" | sed -n 's/.*Shared library: \[\(.*\)\]/\1/p' | tr '\n' ' ')"
cat <<'EOF'

gl4es carica libEGL e libGLESv2 a runtime (dlopen), quindi qui non serve
nessuna GL: e' per questo che compila anche in un sandbox senza GPU.
Sulla console ci sono, le fornisce il driver Mali.
Vedi tools/gopher2600/README.md, sezione "gl4es".
EOF
