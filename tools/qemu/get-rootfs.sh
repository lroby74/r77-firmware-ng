#!/bin/sh
# This file is part of the RetroN 77 HD firmware.
# SPDX-License-Identifier: MIT
#
# Scarica una libc armhf con cui eseguire i binari dinamici della console
# sotto qemu-arm.
#
#   ./tools/qemu/get-rootfs.sh
#
# Serve perche' i binari del firmware (out/rootfs/usr/bin/stella, sjplay) sono
# dinamici: chiedono /lib/ld-linux-armhf.so.3, libc, libm, libdl, libpthread.
# qemu-arm sa cercarli in una directory al posto di "/" con -L, quindi basta
# un albero con dentro lib/ e usr/lib.
#
# In questo sandbox l'unica sorgente raggiungibile per una libc armhf completa
# e' GitHub: si prende il rootfs Yi 4K (branch 1.10.9), che e' glibc 2.19
# armhf hard-float, cioe' piu' vecchia della 2.33 della console ma con dentro
# tutte le librerie. I binari del firmware chiedono al massimo GLIBC_2.17
# (vedi tools/arm-toolchain/README.md) e quindi partono.
set -eu

HERE=$(cd "$(dirname "$0")" && pwd)
TOPDIR=$(cd "$HERE/../.." && pwd)
DEST="${DEST:-$TOPDIR/toolchain/rootfs-armhf}"
URL="https://codeload.github.com/psolyca/Yi_4k_ROOTFS/tar.gz/refs/heads/1.10.9"
TARBALL="$TOPDIR/toolchain/qemu/build/rootfs-armhf.tar.gz"

if [ -f "$DEST/lib/libc.so.6" ]; then
  echo "rootfs gia' presente: $DEST"
  exit 0
fi

mkdir -p "$(dirname "$TARBALL")" "$DEST"
if [ ! -s "$TARBALL" ]; then
  echo "scarico $URL"
  curl -fsSL --max-time 900 -o "$TARBALL" "$URL"
fi

# Nel tarball il rootfs sta in 1.10.9/ (dentro la radice del repository):
# si estrae prima a parte e poi si porta in cima, cosi' $DEST/lib e' la libc.
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
tar -xzf "$TARBALL" -C "$TMP" --strip-components=1
if [ -d "$TMP/1.10.9/lib" ]; then
  SRC="$TMP/1.10.9"
else
  SRC="$TMP"
fi
cp -a "$SRC"/. "$DEST"/

[ -f "$DEST/lib/libc.so.6" ] || {
  echo "errore: libc.so.6 non trovata in $DEST" >&2
  exit 1
}
echo "rootfs pronto: $DEST ($(strings "$DEST/lib/libc.so.6" | sed -n 's/^GNU C Library .* release version \([0-9.]*\).*/\1/p' | head -1))"
