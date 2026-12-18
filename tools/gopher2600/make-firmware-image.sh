#!/usr/bin/env bash
#
# Un comando solo: produce la uImage del firmware con Gopher2600 dentro.
#
#   ./tools/gopher2600/make-firmware-image.sh
#
# Alla fine stampa il percorso di out/uImage (e di out/sdcard.img se lo chiedi
# con --sdcard). Va lanciato da una macchina che sa gia' costruire questo
# firmware: servono gcc/zig per ARM, cpio, lzma, mkimage/mtools. Le stesse cose
# che servono a `make` insomma.
#
# Perche' non basta `make`: il passo che porta Gopher2600 nel rootfs e' in
# app/gopher2600/Makefile e prende i binari da bin/gopher2600/armhf/, che
# esistono solo dopo tools/gopher2600/build.sh. Questo script fa i due passi
# nell'ordine giusto e si ferma al primo errore, dicendo quale.
#
# Nota: il PRIMO passo (build.sh --gl21) vuole rete verso github/pypi e
# installa Go via pip se non c'e'. Il secondo (make) e' la build del firmware
# come sempre.
set -eu

HERE="$(cd "$(dirname "$0")" && pwd)"
TOPDIR="$(cd "$HERE/../.." && pwd)"
cd "$TOPDIR"

WITH_SDCARD=0
[ "${1:-}" = "--sdcard" ] && WITH_SDCARD=1

say() { printf '\n== %s\n' "$*"; }
die() { printf 'errore: %s\n' "$*" >&2; exit 1; }

for t in cpio lzma make; do
  command -v "$t" >/dev/null 2>&1 ||
    printf 'attenzione: manca %s (serve a make, non a questo script)\n' "$t"
done

# 1. toolchain ARM, se non c'e'
say "toolchain ARM"
if [ ! -x "$TOPDIR/toolchain/toolchain/bin/arm-none-linux-gnueabihf-gcc" ]; then
  "$TOPDIR/tools/arm-toolchain/install.sh"
else
  echo "   gia' installata"
fi

# 2. i binari di Gopher2600 (+ gl4es)
say "Gopher2600 e gl4es"
"$TOPDIR/tools/gopher2600/build.sh" --gl21

# 3. il firmware vero e proprio: e' il make di sempre
say "firmware (make)"
make -j"$(nproc)" \
  || die "make fallito: l'errore e' sopra (spesso manca cpio, mkimage o mtools)"

[ -f "$TOPDIR/out/uImage" ] || die "make e' finito ma out/uImage non c'e': guarda l'output di make"
say "pronto"
ls -l "$TOPDIR/out/uImage"
printf '\nDentro la uImage (copia dal rootfs che ci e\047 finito dentro):\n'
find "$TOPDIR/out/rootfs" -name 'gopher2600*' -o -name 'libGL.so.1' 2>/dev/null |
  sed 's|'"$TOPDIR"'/out/rootfs|  |'

cat <<'EOF'

Per provarla: copia out/uImage sulla partizione FAT della microSD al posto di
quella che c'e', rimetti la SD nella console e accendi. Per tornare indietro
basta rimettere la uImage di prima (tienila da parte).

Dentro c'e' anche /usr/bin/gopher2600-gl4es: uno script che imposta
GOPHER2600_GLES=1, LD_LIBRARY_PATH=/usr/lib/gopher2600 e SDL_VIDEODRIVER=mali,
e lancia la variante GL 2.1. Da provare via ssh (dropbear e' nel firmware):

    gopher2600-gl4es
EOF

if [ "$WITH_SDCARD" = 1 ]; then
  say "immagine SD (make sdcard)"
  make sdcard
  ls -l "$TOPDIR/out/sdcard.img"
fi
