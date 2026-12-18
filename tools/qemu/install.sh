#!/bin/bash
#
# Costruisce qemu-arm (QEMU in user-mode, solo target arm) dentro ./toolchain.
#
#   ./tools/qemu/install.sh              # build completa
#   JOBS=8 ./tools/qemu/install.sh       # piu' parallelo
#   PREFIX=/percorso ./tools/qemu/install.sh
#
# Perche' si compila da zero: questo sandbox puo' scaricare soltanto da
# pypi, registry.npmjs.org, codeload.github.com e api.github.com. I mirror
# Debian non rispondono (apt inutilizzabile) e i binari precompilati di QEMU
# stanno su developer.arm.com o come asset delle release, host bloccati: gli
# unici pacchetti "qemu" raggiungibili (npm @xpack-dev-tools/qemu-arm,
# qemu-portable-*, pypi) sono stub o contengono solo gli emulatori di sistema.
# Restano i sorgenti da GitHub, che funzionano: da qui la catena qui sotto.
#
# Dipendenze di QEMU in user-mode: glib (>= 2.66), pcre2, zlib, pixman/libffi
# solo per i target di sistema. glib vuole pcre2 e libffi; libffi si
# distribuisce solo con autotools, che qui non ci sono, quindi al suo posto si
# compila uno stub (tools/qemu/ffi-stub): va bene perche' QEMU user-mode non
# usa GObject ne' le chiusure. Pixman non serve se si disabilitano i target di
# sistema (--disable-system).
#
# Ordine della catena:
#   pip ............ meson, ninja, cmake (nessun compilatore di sistema per loro)
#   pkgconf ........ trova le librerie del prefisso
#   zlib ........... lo zlib del repo, versione host
#   pcre2 .......... regex usate da glib (statico, solo API a 8 bit)
#   libffi ......... stub (header + libreria + .pc)
#   glib ........... 2.74.7, statica; serve il sottomodulo gvdb (lo scarichiamo)
#   qemu ........... 9.2.0, solo arm-linux-user, niente test softfloat
#
# Il risultato e' $(PREFIX)/bin/qemu-arm. Per eseguire i binari della console:
#   ./tools/qemu/get-rootfs.sh      # una volta sola: libc armhf in toolchain/
#   ./tools/qemu/run-arm.sh out/rootfs/usr/bin/stella -rc joystick ROM.bin
#
set -eu

HERE="$(cd "$(dirname "$0")" && pwd)"
TOPDIR="$(cd "$HERE/../.." && pwd)"
PREFIX="${PREFIX:-$TOPDIR/toolchain/qemu}"
BUILD="${BUILD:-$PREFIX/build}"
JOBS="${JOBS:-2}"

MESON_VERSION="1.12.1"
PCRE2_VERSION="10.44"
GLIB_VERSION="2.74.7"
QEMU_VERSION="9.2.0"

GLIB_TARBALL="https://codeload.github.com/GNOME/glib/tar.gz/refs/tags/$GLIB_VERSION"
GVDB_TARBALL="https://codeload.github.com/GNOME/gvdb/tar.gz/refs/heads/main"
PCRE2_TARBALL="https://codeload.github.com/PCRE2Project/pcre2/tar.gz/refs/tags/pcre2-$PCRE2_VERSION"
QEMU_TARBALL="https://codeload.github.com/qemu/qemu/tar.gz/refs/tags/v$QEMU_VERSION"
PKGCONF_TARBALL="https://codeload.github.com/pkgconf/pkgconf/tar.gz/refs/tags/pkgconf-2.3.0"

say() { printf '\n== %s\n' "$*"; }
die() { printf 'errore: %s\n' "$*" >&2; exit 1; }

mkdir -p "$PREFIX/bin" "$BUILD"

# --- 1. meson, ninja, cmake --------------------------------------------------
# pypi si raggiunge, quindi i tre strumenti arrivano da li' come ruote gia'
# pronte: nessun compilatore richiesto, nessun pacchetto di sistema.
export PATH="$HOME/.local/bin:$PATH"
say "strumenti di build (meson, ninja, cmake)"
if ! command -v meson >/dev/null 2>&1 || ! command -v ninja >/dev/null 2>&1; then
  pip install --quiet --user meson ninja 2>/dev/null ||
    pip install --quiet --user --break-system-packages meson ninja
fi
if ! command -v cmake >/dev/null 2>&1; then
  pip install --quiet --user cmake 2>/dev/null ||
    pip install --quiet --user --break-system-packages cmake
fi
command -v meson >/dev/null 2>&1 || die "meson non installato"
command -v ninja >/dev/null 2>&1 || die "ninja non installato"
command -v cmake >/dev/null 2>&1 || die "cmake non installato"
printf '   meson %s, ninja %s, cmake %s\n' \
  "$(meson --version)" "$(ninja --version)" "$(cmake --version | head -1 | awk '{print $3}')"

fetch() { # fetch URL DEST
  [ -s "$2" ] && return 0
  printf '   scarico %s\n' "$1"
  curl -fsSL --max-time 900 -o "$2" "$1" || die "download fallito: $1"
}

untar() { # untar TARBALL DIR [sottodirectory da estrarre]
  rm -rf "$2"
  mkdir -p "$2"
  if [ $# -ge 3 ]; then
    tar -xzf "$1" -C "$2" --strip-components=1 "$3"
  else
    tar -xzf "$1" -C "$2" --strip-components=1
  fi
}

# --- 2. pkgconf --------------------------------------------------------------
# Le .pc delle librerie che installiamo nel prefisso devono essere lette da un
# pkg-config che non cerchi solo in /usr: pkgconf si costruisce in un minuto.
say "pkgconf 2.3.0"
if [ ! -x "$PREFIX/libexec/pkgconf" ] && [ ! -x "$PREFIX/bin/pkgconf" ]; then
  fetch "$PKGCONF_TARBALL" "$BUILD/pkgconf.tar.gz"
  untar "$BUILD/pkgconf.tar.gz" "$BUILD/pkgconf"
  (
    cd "$BUILD/pkgconf"
    meson setup _b --prefix="$PREFIX" --default-library=static \
      -Dtests=disabled >/dev/null
    ninja -C _b >/dev/null
    ninja -C _b install >/dev/null
  )
fi
PKGCONF="$PREFIX/bin/pkgconf"
[ -x "$PKGCONF" ] || die "pkgconf non installato"

export PKG_CONFIG="$PKGCONF"
export PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig:$PREFIX/lib/x86_64-linux-gnu/pkgconfig:$PREFIX/share/pkgconfig"
# glib e qemu prendono gli header/librerie del prefisso da qui
export CFLAGS="-I$PREFIX/include"
export LDFLAGS="-L$PREFIX/lib -L$PREFIX/lib/x86_64-linux-gnu"

# --- 3. zlib (versione host) -------------------------------------------------
# qemu legge i kernel compressi e glib puo' usare zlib: qui serve la zlib per
# la macchina che compila, non quella ARM del firmware (che e' in lib/zlib ma
# e' compilata per la console).
say "zlib (host, statica)"
if [ ! -f "$PREFIX/include/zlib.h" ] || [ ! -f "$PREFIX/lib/libz.a" ]; then
  # La CMakeLists di zlib 1.2.11 dichiara cmake_minimum_required(2.4): le
  # cmake >= 4 la rifiutano, da qui CMAKE_POLICY_VERSION_MINIMUM.
  cmake -S "$TOPDIR/lib/zlib/zlib-1.2.11" -B "$BUILD/zlib" \
    -DCMAKE_INSTALL_PREFIX="$PREFIX" -DBUILD_SHARED_LIBS=OFF \
    -DCMAKE_POLICY_VERSION_MINIMUM=3.5 >/dev/null
  cmake --build "$BUILD/zlib" -j"$JOBS" >/dev/null
  cmake --install "$BUILD/zlib" >/dev/null
fi
[ -f "$PREFIX/include/zlib.h" ] || die "zlib non installata"

# --- 4. pcre2 ----------------------------------------------------------------
# glib cerca libpcre2-8 >= 10.32. Le versioni con meson.build non esistono nei
# tag (10.44/10.45/10.46 ne sono privi), quindi si usa la CMakeLists: statica,
# solo API a 8 bit, senza grep e senza JIT.
say "pcre2 $PCRE2_VERSION"
if [ ! -f "$PREFIX/lib/libpcre2-8.a" ]; then
  fetch "$PCRE2_TARBALL" "$BUILD/pcre2.tar.gz"
  untar "$BUILD/pcre2.tar.gz" "$BUILD/pcre2"
  cmake -S "$BUILD/pcre2" -B "$BUILD/pcre2/build" \
    -DCMAKE_INSTALL_PREFIX="$PREFIX" -DBUILD_SHARED_LIBS=OFF \
    -DPCRE2_BUILD_PCRE2_16=OFF -DPCRE2_BUILD_PCRE2_32=OFF \
    -DPCRE2_BUILD_TESTS=OFF -DPCRE2_BUILD_PCRE2GREP=OFF \
    -DPCRE2_SUPPORT_JIT=OFF >/dev/null
  cmake --build "$BUILD/pcre2/build" -j"$JOBS" >/dev/null
  cmake --install "$BUILD/pcre2/build" >/dev/null
fi
[ -f "$PREFIX/lib/libpcre2-8.a" ] || die "pcre2 non installata"

# --- 5. libffi stub ----------------------------------------------------------
# libffi (default branch) e' solo autotools e qui non ci sono autoconf,
# automake ne' libtool. glib usa libffi soltanto per GObject: header, libreria
# e .pc finti bastano per compilare, e qemu non li esegue mai.
say "libffi (stub)"
if [ ! -f "$PREFIX/lib/libffi.a" ]; then
  cc -O2 -fPIC -I"$HERE/ffi-stub" -c "$HERE/ffi-stub/ffi_stub.c" \
    -o "$BUILD/ffi_stub.o"
  ar rcs "$PREFIX/lib/libffi.a" "$BUILD/ffi_stub.o"
fi
cp "$HERE/ffi-stub/ffi.h" "$PREFIX/include/ffi.h"
mkdir -p "$PREFIX/lib/pkgconfig"
cat >"$PREFIX/lib/pkgconfig/libffi.pc" <<EOF
prefix=$PREFIX
exec_prefix=\${prefix}
libdir=\${exec_prefix}/lib
includedir=\${prefix}/include

Name: libffi
Description: libffi minima (stub, vedi tools/qemu/ffi-stub)
Version: 3.4.4
Libs: -L\${libdir} -lffi
Cflags: -I\${includedir}
EOF

# --- 6. glib ----------------------------------------------------------------
# Statica: qemu-arm diventa un solo eseguibile senza dipendenze da librerie
# glib di sistema. I test e i tool di glib non ci servono; gvdb (usato da
# GResource) non e' incluso nel tarball di codeload, quindi lo si scarica a
# parte e lo si mette in subprojects/.
say "glib $GLIB_VERSION (statica)"
if [ ! -f "$PREFIX/lib/x86_64-linux-gnu/libglib-2.0.a" ]; then
  fetch "$GLIB_TARBALL" "$BUILD/glib.tar.gz"
  untar "$BUILD/glib.tar.gz" "$BUILD/glib"
  fetch "$GVDB_TARBALL" "$BUILD/gvdb.tar.gz"
  untar "$BUILD/gvdb.tar.gz" "$BUILD/glib/subprojects/gvdb"
  (
    cd "$BUILD/glib"
    meson setup _b --prefix="$PREFIX" --default-library=static \
      --buildtype=release \
      -Dtests=false -Dgvdb:tests=false -Dnls=disabled -Dlibmount=disabled \
      -Dselinux=disabled -Dxattr=false -Dman=false -Dgtk_doc=false \
      -Dlibelf=disabled -Dsysprof=disabled -Dglib_debug=disabled >/dev/null
    ninja -C _b -j"$JOBS" >/dev/null
    ninja -C _b install >/dev/null
  )
fi
[ -f "$PREFIX/lib/x86_64-linux-gnu/libglib-2.0.a" ] || die "glib non installata"

# --- 7. qemu ----------------------------------------------------------------
# Solo linux-user per arm: niente pixman, niente softmmu, niente strumenti.
# tests/fp pretende i sottomoduli berkeley-softfloat-3/testfloat-3 (meson prova
# a scaricarli con git, che qui non ha rete): si toglie quella sottodirectory,
# sono test di QEMU, non parte dell'emulatore.
say "qemu $QEMU_VERSION (arm-linux-user)"
if [ ! -x "$PREFIX/bin/qemu-arm" ]; then
  fetch "$QEMU_TARBALL" "$BUILD/qemu.tar.gz"
  untar "$BUILD/qemu.tar.gz" "$BUILD/qemu"
  sed -i "s|^  subdir('fp')|  # subdir('fp')  # niente test softfloat: servono i sottomoduli|" \
    "$BUILD/qemu/tests/meson.build"
  (
    cd "$BUILD/qemu"
    # --extra-cflags/-ldflags: zlib sta nel prefisso e senza .pc la sua
    # posizione non arriva al compilatore (zlib.h manca, vedi il primo
    # tentativo: target/arm/helper.c).
    ./configure --target-list=arm-linux-user \
      --disable-system --disable-tools --disable-docs --disable-werror \
      --without-default-features \
      --extra-cflags="-I$PREFIX/include" \
      --extra-ldflags="-L$PREFIX/lib -L$PREFIX/lib/x86_64-linux-gnu" \
      --prefix="$PREFIX" >/dev/null
    ninja -C build -j"$JOBS" >/dev/null
  )
  cp "$BUILD/qemu/build/qemu-arm" "$PREFIX/bin/qemu-arm"
fi
[ -x "$PREFIX/bin/qemu-arm" ] || die "qemu-arm non costruito"

say "fatto"
"$PREFIX/bin/qemu-arm" --version | head -2
printf '\nbinario: %s\n' "$PREFIX/bin/qemu-arm"
printf 'prossimo passo:  ./tools/qemu/get-rootfs.sh   (libc armhf per i binari dinamici)\n'
printf '                 ./tools/qemu/self-test.sh    (prova ARM contro x86_64)\n'
