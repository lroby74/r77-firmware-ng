#!/bin/sh
# This file is part of the RetroN 77 HD firmware.
# SPDX-License-Identifier: MIT
#
# Prova che su questa macchina si esegue davvero codice ARM, non solo che lo
# si compila:
#
#   1. compila un "hello" ARM statico con zig e lo esegue con qemu-arm
#   2. costruisce sjplay per armhf-static (musl, nessuna dipendenza) e per
#      x86_64, rende gli stessi codici SpeakJet in due WAV e confronta i file
#
# Il secondo passo e' il senso di tutto: se i due WAV sono identici, il
# percorso ARM (compilatore + libreria + render) produce esattamente gli stessi
# campioni dell'x86_64 che avevamo gia' verificato.
#
#   ./tools/qemu/self-test.sh
set -eu

HERE=$(cd "$(dirname "$0")" && pwd)
TOPDIR=$(cd "$HERE/../.." && pwd)
QEMU="${QEMU:-$TOPDIR/toolchain/qemu/bin/qemu-arm}"
WORK="${WORK:-$TOPDIR/toolchain/qemu/build/selftest}"
ZIG="${ZIG:-python3 -m ziglang cc}"
CODES="183 7 159 146 164 4"

[ -x "$QEMU" ] || {
  echo "errore: $QEMU non c'e'.  ./tools/qemu/install.sh" >&2
  exit 1
}
mkdir -p "$WORK"

echo "== qemu:"
"$QEMU" --version | head -1

echo
echo "== 1. hello ARM statico"
cat >"$WORK/hello.c" <<'EOF'
#include <stdio.h>
int main(void) { printf("arm ok\n"); return 0; }
EOF
$ZIG -target arm-linux-musleabihf -static -O2 "$WORK/hello.c" -o "$WORK/hello"
out=$("$QEMU" "$WORK/hello")
[ "$out" = "arm ok" ] || {
  echo "errore: il binario ARM non ha stampato 'arm ok' ($out)" >&2
  exit 1
}
echo "   eseguito: $out"

echo
echo "== 2. sjplay ARM contro x86_64, stessi codici SpeakJet"
OUT="$WORK/bin"; export OUT
"$TOPDIR/app/speakjet/build-standalone.sh" x86_64 armhf-static >/dev/null
"$QEMU" "$OUT/armhf-static/sjplay" -o "$WORK/arm.wav" $CODES
"$OUT/x86_64/sjplay" -o "$WORK/host.wav" $CODES
if cmp -s "$WORK/arm.wav" "$WORK/host.wav"; then
  echo "   WAV identici: $(sha256sum "$WORK/arm.wav" | cut -c1-16)…  ($(wc -c <"$WORK/arm.wav") byte)"
  echo
  echo "ok: qemu-arm esegue il codice ARM e il risultato e' bit per bit quello dell'host"
else
  echo "errore: i due WAV differiscono ($WORK/arm.wav, $WORK/host.wav)" >&2
  exit 1
fi
