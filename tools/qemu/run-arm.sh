#!/bin/sh
# This file is part of the RetroN 77 HD firmware.
# SPDX-License-Identifier: MIT
#
# Esegue un binario ARM del firmware con qemu-arm, senza pensarci.
#
#   ./tools/qemu/run-arm.sh out/rootfs/usr/bin/stella -version
#   ./tools/qemu/run-arm.sh bin/speakjet/armhf-static/sjplay -l
#   ./tools/qemu/run-arm.sh out/rootfs/usr/bin/stella -rc joystick ROM.bin
#
# Se esiste toolchain/rootfs-armhf (vedi get-rootfs.sh) lo passa a qemu con -L
# cosi' l'ld.so della console trova libc/libm/libdl; in piu' mette in
# LD_LIBRARY_PATH le librerie ARM costruite dal firmware (SDL2, libpng, zlib).
# I binari statici (armhf-static) non hanno bisogno di niente di tutto questo.
set -eu

HERE=$(cd "$(dirname "$0")" && pwd)
TOPDIR=$(cd "$HERE/../.." && pwd)
QEMU="${QEMU:-$TOPDIR/toolchain/qemu/bin/qemu-arm}"
ROOTFS="${ROOTFS:-$TOPDIR/toolchain/rootfs-armhf}"

[ -x "$QEMU" ] || {
  echo "errore: $QEMU non c'e'.  ./tools/qemu/install.sh" >&2
  exit 1
}
[ $# -ge 1 ] || {
  echo "uso: $0 BINARIO_ARM [argomenti...]" >&2
  exit 2
}

BIN="$1"
shift

[ -f "$BIN" ] || {
  echo "errore: $BIN non esiste" >&2
  exit 1
}

# Librerie ARM del firmware (SDL2, libpng, zlib): prima l'albero qemu
# (out-qemu, quello linkato con -z lazy), poi quello normale, poi le librerie
# accanto al binario.
LIBS=""
for d in "$TOPDIR/out-qemu/build_root/lib" "$TOPDIR/out/build_root/lib" "$(dirname "$BIN")/../lib"; do
  [ -d "$d" ] && LIBS="${LIBS:+$LIBS:}$d"
done
[ -n "$LIBS" ] && export LD_LIBRARY_PATH="${LIBS}${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"

if [ -d "$ROOTFS/lib" ]; then
  exec "$QEMU" -L "$ROOTFS" "$BIN" "$@"
fi

exec "$QEMU" "$BIN" "$@"
