#!/bin/bash
#
# Compila Gopher2600 (l'emulatore Atari 2600 in Go di JetSetIlly) per la CPU
# della console: ARM Cortex-A7, hard-float.
#
#   ./tools/gopher2600/build.sh
#
# ATTENZIONE: il binario che esce **non e' eseguibile sulla console**. Non e'
# un problema di compilazione, e' OpenGL: Gopher2600 disegna la sua interfaccia
# con imgui su OpenGL 3.2 core (o 2.1 con il tag `gl21`) e la Mali400 del
# RetroN 77 parla solo OpenGL ES 2.0 tramite libMali. Qui si dimostra che tutta
# la catena (Go + cgo + SDL2 + glibc 2.17) produce davvero un ELF ARM; per
# farlo girare servirebbe una GL software per ARM (Mesa), che non c'e'.
#
# Cosa serve, e cosa fa lo script se manca:
#   go ............ pacchetto pypi `go-bin` (ruota con il toolchain gia' pronto)
#   toolchain ARM .. tools/arm-toolchain/install.sh (zig)
#   SDL2 per ARM ... make lib/zlib/compile lib/png/compile lib/sdl2/compile
#                    (prima: git submodule update --init lib/sdl2/sdl2)
#   pkgconf ........ costruito qui, perche' i .pc del prefisso non stanno in /usr
#   libGL .......... stub: vedi gl-stub/, go-gl la vuole solo al link
#
# Il risultato va in bin/gopher2600/armhf/.
#
#   --tgz    impacchetta il binario (gopher2600-armhf.tar.gz + SHA256SUMS)
#   --gl21   in piu': compila gl4es (OpenGL 2.1 -> OpenGL ES 2.0) e produce
#            gopher2600-gl21, cioe' la variante fatta apposta per la Mali.
#            Vedi "gl4es" in tools/gopher2600/README.md.
set -eu

HERE="$(cd "$(dirname "$0")" && pwd)"
TOPDIR="$(cd "$HERE/../.." && pwd)"
WORK="${WORK:-$TOPDIR/toolchain/gopher2600}"
OUT="${OUT:-$TOPDIR/bin/gopher2600/armhf}"

MODE_TGZ=0
MODE_GL21=0
for a in "$@"; do
  case "$a" in
    --tgz) MODE_TGZ=1 ;;
    --gl21) MODE_GL21=1 ;;
    *) printf 'opzione sconosciuta: %s\n' "$a" >&2; exit 2 ;;
  esac
done

# commit su cui e' tarata questa ricetta: con master che si muove, i replace di
# go.mod (sotto) potrebbero non bastare piu'
GOFER_COMMIT="${GOFER_COMMIT:-ad4c8d52bc797dff10d2a2c8e95a0de679235fa2}"
GOFER_URL="https://codeload.github.com/JetSetIlly/Gopher2600/tar.gz/$GOFER_COMMIT"
PKGCONF_URL="https://codeload.github.com/pkgconf/pkgconf/tar.gz/refs/tags/pkgconf-2.3.0"
JOBS="${JOBS:-2}"

say() { printf '\n== %s\n' "$*"; }
die() { printf 'errore: %s\n' "$*" >&2; exit 1; }

mkdir -p "$WORK" "$OUT"
export PATH="$HOME/.local/bin:$PATH"

# --- 1. Go -------------------------------------------------------------------
say "toolchain Go"
if ! command -v go >/dev/null 2>&1; then
  pip install --quiet --user go-bin 2>/dev/null ||
    pip install --quiet --user --break-system-packages go-bin
fi
command -v go >/dev/null 2>&1 || die "go non installato (pip install go-bin)"
printf '   %s\n' "$(go version)"

# --- 2. toolchain ARM --------------------------------------------------------
say "toolchain ARM (zig)"
CROSS="$TOPDIR/toolchain/toolchain/bin"
if [ ! -x "$CROSS/arm-none-linux-gnueabihf-gcc" ]; then
  "$TOPDIR/tools/arm-toolchain/install.sh" >/dev/null
fi
[ -x "$CROSS/arm-none-linux-gnueabihf-gcc" ] || die "toolchain ARM non installata"
export PATH="$CROSS:$PATH"
export CC=arm-none-linux-gnueabihf-gcc CXX=arm-none-linux-gnueabihf-g++

# --- 3. SDL2 per ARM ---------------------------------------------------------
# Gopher2600 la linka dinamicamente (go-sdl2), quindi servono header e .so.
say "SDL2 per ARM"
SDLINC="$TOPDIR/out/build_root/include/SDL2"
SDLLIB="$TOPDIR/out/build_root/lib"
if [ ! -f "$SDLINC/SDL.h" ]; then
  [ -f "$TOPDIR/lib/sdl2/sdl2/configure" ] ||
    git -C "$TOPDIR" submodule update --init lib/sdl2/sdl2 >/dev/null
  make -C "$TOPDIR" lib/zlib/compile lib/png/compile lib/sdl2/compile >/dev/null
fi
[ -f "$SDLINC/SDL.h" ] || die "SDL2 per ARM non costruita"

# --- 4. pkgconf --------------------------------------------------------------
# go-sdl2 e go-gl si fanno dire da pkg-config dove stanno le cose; quello di
# sistema non c'e' e comunque non guarderebbe nel prefisso del firmware.
say "pkgconf"
if [ ! -x "$WORK/bin/pkgconf" ]; then
  [ -s "$WORK/pkgconf.tar.gz" ] || curl -fsSL --max-time 600 \
    -o "$WORK/pkgconf.tar.gz" "$PKGCONF_URL"
  rm -rf "$WORK/pkgconf-src"
  mkdir -p "$WORK/pkgconf-src"
  tar -xzf "$WORK/pkgconf.tar.gz" -C "$WORK/pkgconf-src" --strip-components=1
  # ATTENZIONE: CC e CXX puntano gia' alla toolchain ARM (servono a Go piu'
  # sotto). pkgconf invece e' uno strumento per la macchina che compila, e
  # meson verifica il compilatore *eseguendo* un programma: con CC ARM la
  # verifica fallisce. Da qui in poi si forza il compilatore dell'host.
  (
    cd "$WORK/pkgconf-src"
    CC=cc CXX=c++ meson setup _b --prefix="$WORK" --default-library=static \
      -Dtests=disabled >/dev/null
    ninja -C _b >/dev/null
    ninja -C _b install >/dev/null
  )
fi
export PKG_CONFIG="$WORK/bin/pkgconf"

# --- 5. stub di libGL + gl.pc ------------------------------------------------
# go-gl su Linux fa `pkg-config: gl` e poi dlopen("libGL.so.1"): per compilare
# basta un .pc che dica dove sta una libGL che esporta glXGetProcAddress.
say "stub libGL"
GL="$WORK/gl"
mkdir -p "$GL/lib" "$GL/pkgconfig"
if [ ! -f "$GL/lib/libGL.so" ]; then
  arm-none-linux-gnueabihf-gcc -shared -fPIC -O2 -I"$HERE/gl-stub" \
    -o "$GL/lib/libGL.so" "$HERE/gl-stub/glx_stub.c"
fi
cp "$HERE/gl-stub/GL/glx.h" "$GL/GL/glx.h" 2>/dev/null || {
  mkdir -p "$GL/GL"
  cp "$HERE/gl-stub/GL/glx.h" "$GL/GL/glx.h"
}
cat >"$GL/pkgconfig/gl.pc" <<EOF
prefix=$GL
Name: gl
Description: stub ARM di libGL (nessun OpenGL desktop sul RetroN 77)
Version: 3.3.0
Libs: -L\${prefix}/lib -lGL
Cflags: -I\${prefix}
EOF
export PKG_CONFIG_PATH="$GL/pkgconfig:$SDLLIB/pkgconfig"

# --- 6. sorgenti -------------------------------------------------------------
say "sorgenti Gopher2600 ($GOFER_COMMIT)"
SRC="$WORK/gopher2600"
if [ ! -f "$SRC/gopher2600.go" ]; then
  [ -s "$WORK/gopher2600.tar.gz" ] || curl -fsSL --max-time 900 \
    -o "$WORK/gopher2600.tar.gz" "$GOFER_URL"
  rm -rf "$SRC"
  mkdir -p "$SRC"
  tar -xzf "$WORK/gopher2600.tar.gz" -C "$SRC" --strip-components=1
fi

# --- 7. moduli Go ------------------------------------------------------------
# Da qui la rete arriva solo a github.com: niente proxy.golang.org (GOPROXY=direct
# usa git) e niente sumdb. golang.org/x/* sta su github.com/golang/*, quindi va
# sostituito; go-sdl2 va patchato per il fork SDL 2.0.9 del firmware (sotto).
say "moduli Go"
export GOFLAGS=-mod=mod GOPROXY=direct GOSUMDB=off GOPRIVATE='*' GOTOOLCHAIN=local
cd "$SRC"
python3 - "$SRC" <<'PY'
import sys
path = sys.argv[1] + "/go.mod"
s = open(path).read()
add = []
if "golang.org/x/image =>" not in s:
    add.append("replace golang.org/x/image => github.com/golang/image v0.45.0")
if "golang.org/x/sys =>" not in s:
    add.append("replace golang.org/x/sys => github.com/golang/sys v0.47.0")
if "golang.org/x/term =>" not in s:
    add.append("replace golang.org/x/term => github.com/golang/term v0.45.0")
if "github.com/veandco/go-sdl2 =>" not in s:
    add.append("replace github.com/veandco/go-sdl2 => " + sys.argv[1] + "/gosdl2")
if add:
    open(path, "w").write(s.rstrip() + "\n\n" + "\n".join(add) + "\n")
PY

go mod download >/dev/null 2>&1 || true

# copia patchabile di go-sdl2
SDLMOD="$SRC/gosdl2"
if [ ! -d "$SDLMOD" ]; then
  MODCACHE="$(go env GOMODCACHE)"
  SRC_SDL="${MODCACHE}/github.com/veandco/go-sdl2@v0.4.35"
  [ -d "$SRC_SDL" ] || die "go-sdl2 non scaricato"
  cp -a "$SRC_SDL" "$SDLMOD"
  chmod -R u+w "$SDLMOD"
  # Il fork SDL del firmware si dichiara 2.0.9 ma ha gia' le API float della
  # 2.0.10 (SDL_FPoint, SDL_RenderDrawPointF, SDL_GetTouchDeviceType): le shim
  # di go-sdl2 per le versioni vecchie entrano in conflitto, quindi si spengono
  # solo quei tre blocchi. Tutte le altre restano (SDL_SIMD*, SDL_ResetHint...).
  python3 - "$SDLMOD" <<'PY'
import sys
base = sys.argv[1]
guard = "#if !(SDL_VERSION_ATLEAST(2,0,10))"
for f in ("sdl/sdl_wrapper.h", "sdl/render.go", "sdl/touch.go"):
    p = base + "/" + f
    s = open(p).read()
    if guard in s:
        open(p, "w").write(s.replace(guard, "#if 0", 1))
PY
fi

# --- 8. build ----------------------------------------------------------------
say "go build (linux/arm, CGO)"
export CGO_ENABLED=1 GOOS=linux GOARCH=arm GOARM=7
export CGO_CFLAGS="-I$GL -I$SDLLIB/include"
export CGO_LDFLAGS="-L$SDLLIB -L$GL/lib"
go build -ldflags "-s -w" -o "$OUT/gopher2600" . || die "build fallita"

# --- 8b. variante gl21: OpenGL 2.1 tradotto in OpenGL ES 2.0 da gl4es --------
# Il binario principale (sopra) e' compilato con il renderer GL 3.2 core, che
# sulla Mali non ha speranza. Con il tag `gl21` Gopher2600 usa imgui_impl_opengl2
# (fixed function, GL 2.1): quella API gl4es la sa tradurre in GLES 2.0, che e'
# l'unica cosa che la Mali400 sa fare. Il contesto pero' deve crearlo SDL, e per
# questo la patch qui sotto fa chiedere a SDL un profilo OpenGL ES.
if [ "$MODE_GL21" = 1 ]; then
  say "gl4es (OpenGL 2.1 -> OpenGL ES 2.0)"
  GL4ES="$TOPDIR/toolchain/gl4es"
  [ -x "$GL4ES/lib/libGL.so.1" ] || "$HERE/build-gl4es.sh" >/dev/null
  [ -x "$GL4ES/lib/libGL.so.1" ] || die "gl4es non compilato"

  say "patch: contesto GLES 2.0 se GOPHER2600_GLES e' impostato"
  python3 "$HERE/patch-gles2.py" "$SRC/gui/sdlimgui/platform.go"

  say "go build -tags gl21"
  (
    export PKG_CONFIG_PATH="$GL4ES/lib/pkgconfig:$SDLLIB/pkgconfig"
    export CGO_CFLAGS="-I$HERE/gl-stub -I$GL4ES/include -I$SDLLIB/include"
    export CGO_LDFLAGS="-L$SDLLIB -L$GL4ES/lib"
    go build -tags gl21 -ldflags "-s -w" -o "$OUT/gopher2600-gl21" . ||
      die "build gl21 fallita"
  )
fi

# --- 9. riepilogo ------------------------------------------------------------
say "fatto"
ls -l "$OUT/gopher2600"
readelf -h "$OUT/gopher2600" | sed -n '/Class/p;/Machine/p;/Flags/p'
readelf -dW "$OUT/gopher2600" | sed -n 's/.*Shared library: \[\(.*\)\]/   serve: \1/p'
printf '   glibc massima richiesta: %s\n' \
  "$(readelf -V "$OUT/gopher2600" | grep -oE 'GLIBC_2\.[0-9]+' | sort -uV | tail -1)"

if [ "$MODE_GL21" = 1 ]; then
  ls -l "$OUT/gopher2600-gl21"
  readelf -dW "$OUT/gopher2600-gl21" |
    sed -n 's/.*Shared library: \[\(libGL[^]]*\)\]/   gl21: usa \1 (gl4es)/p'
  printf '   glibc massima richiesta: %s\n' \
    "$(readelf -V "$OUT/gopher2600-gl21" | grep -oE 'GLIBC_2\.[0-9]+' | sort -uV | tail -1)"
fi

if [ "$MODE_TGZ" = 1 ]; then
  if [ "$MODE_GL21" = 1 ]; then FILES="gopher2600 gopher2600-gl21"; else FILES="gopher2600"; fi
  ( cd "$OUT" && tar czf gopher2600-armhf.tar.gz $FILES &&
    sha256sum gopher2600-armhf.tar.gz > SHA256SUMS )
  echo "   pacchetto: $OUT/gopher2600-armhf.tar.gz"
fi

cat <<'EOF'

Ricorda: e' un ELF ARM valido, ma non serve a giocare.
Sulla console non parte: Gopher2600 vuole OpenGL 3.2 core (o 2.1 con -tags
gl21), la Mali400 ha solo OpenGL ES 2.0.
Sotto qemu-arm il binario gira davvero, ma solo in modalita' HEADLESS (il
debugger senza video): per quello serve un rilink con -Wl,-z,lazy, vedi
tools/gopher2600/README.md.
EOF
