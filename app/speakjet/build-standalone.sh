#!/bin/sh
# This file is part of the RetroN 77 HD firmware.
# SPDX-License-Identifier: MIT
#
# Costruisce sjplay come binario autonomo, senza la toolchain del firmware.
#
#   ./app/speakjet/build-standalone.sh [target ...]
#
# Target: x86_64 (per provare sul PC), armhf (console, glibc 2.33),
# armhf-static (console, statico musl, solo -o/-r: senza ld.so non c'e' dlopen
# per libasound). Senza argomenti li costruisce tutti.
#
# Il compilatore e' zig (pip install ziglang): e' un clang che sa compilare per
# arm-linux-gnueabihf con le stub di glibc 2.33, cioe' la versione che gira
# sulla console. I binari finiscono in bin/speakjet/<target>/ (ignorati da git).

set -e

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
cd "$ROOT"

ZIG=${ZIG:-python3 -m ziglang cc}
OUT=${OUT:-$ROOT/bin/speakjet}
SRC="app/speakjet/sjplay.c app/speakjet/render.c app/speakjet/play.c lib/speakjet/speakjet.c"

# -ffp-contract=off: la libreria e' tarata per dare gli stessi campioni su ogni
# macchina; -I: speakjet.h e render.h/play.h
CFLAGS="-Os -Wall -std=c99 -ffp-contract=off -fno-fast-math -Ilib/speakjet -Iapp/speakjet"

build_x86_64() {
  dir=$OUT/x86_64
  mkdir -p "$dir"
  echo "== x86_64 (host, per provare)"
  $ZIG $CFLAGS -o "$dir/sjplay" $SRC -lm -ldl
  "$dir/sjplay" -l >/dev/null && echo "   ok: $dir/sjplay"
}

build_armhf() {
  dir=$OUT/armhf
  mkdir -p "$dir"
  echo "== armhf, dinamico, glibc 2.33 (RetroN 77)"
  # cortex_a7: la CPU della console; hard float, come il resto del rootfs
  $ZIG $CFLAGS --target=arm-linux-gnueabihf.2.33 -mcpu=cortex_a7 \
    -o "$dir/sjplay" $SRC -lm -ldl
  echo "   ok: $dir/sjplay"
}

build_armhf_static() {
  dir=$OUT/armhf-static
  mkdir -p "$dir"
  echo "== armhf, statico musl (nessuna dipendenza; suona solo con -o/-r)"
  $ZIG $CFLAGS --target=arm-linux-musleabihf -mcpu=cortex_a7 -static \
    -o "$dir/sjplay" $SRC -lm -ldl
  echo "   ok: $dir/sjplay"
}

targets=${*:-x86_64 armhf armhf-static}
for t in $targets; do
  case $t in
    x86_64 | x86-64 | host) build_x86_64 ;;
    armhf | arm) build_armhf ;;
    armhf-static | static | musl) build_armhf_static ;;
    *)
      echo "target sconosciuto: $t (x86_64, armhf, armhf-static)" >&2
      exit 2
      ;;
  esac
done
