#!/bin/bash
#
# Rifà una Stella che parte sotto qemu-arm.
#
#   ./tools/qemu/build-stella-lazy.sh
#
# Perché serve: zig linka tutto con `-z now` (full RELRO) e il vecchio `ld.so`
# del rootfs armhf (glibc 2.19) va in SIGSEGV mentre riloca i binari così
# linkati. Con `-z lazy` la rilocazione passa. Qui non si tocca niente di
# quello che va sulla console: si ricostruiscono zlib, libpng e SDL2 in
# out-qemu/ (copia dei loro alberi di build) e si rilinka Stella contro quelli.
#
# Prerequisiti: un `make` del firmware già fatto (servono out/build/{zlib,
# libpng,sdl2} e la toolchain ARM in toolchain/), più qemu-arm
# (tools/qemu/install.sh) e il rootfs (tools/qemu/get-rootfs.sh).
#
# Produce: out-qemu/stella-qemu  (binario ARM, lazy, per qemu)
set -eu

HERE="$(cd "$(dirname "$0")" && pwd)"
TOPDIR="$(cd "$HERE/../.." && pwd)"
QROOT="$TOPDIR/out-qemu"
JOBS="${JOBS:-2}"

say() { printf '\n== %s\n' "$*"; }
die() { printf 'errore: %s\n' "$*" >&2; exit 1; }

for d in out/build/zlib out/build/libpng out/build/sdl2; do
  [ -d "$TOPDIR/$d" ] || die "$d non c'è: prima fai un 'make' del firmware"
done

export PATH="$TOPDIR/toolchain/toolchain/bin:$PATH"
export CROSS_COMPILE=arm-none-linux-gnueabihf-
export CC=${CROSS_COMPILE}gcc CXX=${CROSS_COMPILE}g++ LD=${CROSS_COMPILE}ld
export AR=${CROSS_COMPILE}ar RANLIB=${CROSS_COMPILE}ranlib
export STRIP=${CROSS_COMPILE}strip
export CFLAGS="-Os -Wall -march=armv7-a -mtune=cortex-a7 -mfpu=neon-vfpv4"
export CFLAGS_HP="-O2 -Wall -march=armv7-a -mtune=cortex-a7 -mfpu=neon-vfpv4 -funsafe-math-optimizations -flto"

mkdir -p "$QROOT/build_root/lib" "$QROOT/build_root/include"

# --- zlib --------------------------------------------------------------------
# Si riusa l'albero già configurato: -z lazy va passato al link della libreria
# condivisa, che zlib fa con $(LDSHARED) $(LDFLAGS).
say "zlib con -z lazy"
rm -rf "$QROOT/build/zlib"
cp -a "$TOPDIR/out/build/zlib" "$QROOT/build/zlib"
(
  cd "$QROOT/build/zlib"
  rm -f libz.so libz.so.1 libz.so.1.2.11 libz.a
  make -j"$JOBS" CROSS_COMPILE="$CROSS_COMPILE" LDFLAGS="-Wl,-z,lazy" >/dev/null
)
cp -a "$QROOT/build/zlib/libz.so.1.2.11" "$QROOT/build_root/lib/"
ln -sf libz.so.1.2.11 "$QROOT/build_root/lib/libz.so.1"
ln -sf libz.so.1 "$QROOT/build_root/lib/libz.so"

# --- libpng ------------------------------------------------------------------
say "libpng con -z lazy"
rm -rf "$QROOT/build/libpng"
cp -a "$TOPDIR/out/build/libpng" "$QROOT/build/libpng"
(
  cd "$QROOT/build/libpng"
  rm -f .libs/libpng12.so.0.56.0 libpng12.so
  make LDFLAGS="-Wl,-z,lazy -L$QROOT/build_root/lib" >/dev/null
)
cp -a "$QROOT/build/libpng/.libs/libpng12.so.0.56.0" "$QROOT/build_root/lib/"
ln -sf libpng12.so.0.56.0 "$QROOT/build_root/lib/libpng12.so.0"
ln -sf libpng12.so.0 "$QROOT/build_root/lib/libpng12.so"
ln -sf libpng12.so "$QROOT/build_root/lib/libpng.so"

# --- SDL2 -------------------------------------------------------------------
# Il .la è il vero target di make: se resta, libtool non rifà il link anche se
# i .so sono spariti.
say "SDL2 con -z lazy"
rm -rf "$QROOT/build/sdl2"
cp -a "$TOPDIR/out/build/sdl2" "$QROOT/build/sdl2"
(
  cd "$QROOT/build/sdl2"
  rm -f build/libSDL2.la build/libSDL2.a build/.libs/libSDL2.a build/.libs/libSDL2.lai
  rm -f build/libSDL2-2.0.so.0 build/libSDL2.so build/.libs/libSDL2-2.0.so.0.9.0 build/.libs/libSDL2.so
  make LDFLAGS="-Wl,-z,lazy -L$QROOT/build_root/lib" >/dev/null
)
cp -a "$QROOT/build/sdl2/build/.libs/libSDL2-2.0.so.0.9.0" "$QROOT/build_root/lib/"
ln -sf libSDL2-2.0.so.0.9.0 "$QROOT/build_root/lib/libSDL2-2.0.so.0"
ln -sf libSDL2-2.0.so.0 "$QROOT/build_root/lib/libSDL2.so"

# gli header sono gli stessi della build normale
cp -a "$TOPDIR/out/build_root/include/." "$QROOT/build_root/include/"

for f in libz.so.1.2.11 libpng12.so.0.56.0 libSDL2-2.0.so.0.9.0; do
  if readelf -dW "$QROOT/build_root/lib/$f" | grep -q BIND_NOW; then
    die "$f ha ancora BIND_NOW"
  fi
done

# --- Stella ------------------------------------------------------------------
# Il nome dell'eseguibile è fisso ("stella") e gli oggetti stanno in out/: si
# salva il binario buono, si linka quello per qemu e poi si rimette a posto.
say "Stella con -z lazy"
CONFIG="$TOPDIR/app/stella/stella/config.mak"
BINARY="$TOPDIR/app/stella/stella/stella"
cp "$CONFIG" "$QROOT/config.mak.bak"
cp "$BINARY" "$QROOT/stella.bak"

# qualunque cosa succeda, config.mak e il binario buono tornano a posto
restore() {
  cp "$QROOT/config.mak.bak" "$CONFIG" || true
  cp "$QROOT/stella.bak" "$BINARY" || true
  rm -f "$QROOT/config.mak.bak" "$QROOT/stella.bak"
}
trap restore EXIT INT TERM

sed -i 's/^LDFLAGS +=$/LDFLAGS += -Wl,-z,lazy/' "$CONFIG"
rm -f "$BINARY"
BUILDDIR="$QROOT/build_root" TOPDIR="$TOPDIR" \
  make -C "$TOPDIR/app/stella/stella" -j"$JOBS" stella >/dev/null
cp "$BINARY" "$QROOT/stella-qemu"

# ripristino subito, non solo all'uscita: il file buono non deve restare
# sovrascritto se qualcosa dopo va storto
restore
trap - EXIT INT TERM

say "fatto"
ls -l "$QROOT/stella-qemu"
printf 'prova:  ./tools/qemu/run-arm.sh %s -video software -rc joystick app/speakjet/vox-test/vox-test.bin\n' \
  "$QROOT/stella-qemu"
