#!/bin/bash
#
# Installa la toolchain ARM del firmware a partire da zig.
#
#   ./tools/arm-toolchain/install.sh            # installa in ./toolchain
#   TOOLCHAIN=/percorso ./tools/arm-toolchain/install.sh
#
# Il firmware si aspetta i binari in $(TOOLCHAIN)/toolchain/bin con i nomi
# arm-none-linux-gnueabihf-* (vedi build/main.mk). Qui non si scarica niente:
# zig (pacchetto python "ziglang", https://pypi.org/project/ziglang/) contiene
# gia' clang, lld, libc++ e i file di libreria di glibc per arm-linux-gnueabihf,
# quindi fa da cross-compilatore completo. Quello che manca rispetto a una
# toolchain GNU (objcopy, strip, as) viene coperto dai binutils dell'host, che
# sugli oggetti ARM funzionano per gli archivi e i simboli ma non per strip.
#
# Perche' zig e non la toolchain GNU: qui il sandbox puo' scaricare solo da
# github.com, pypi e pochi altri host, e le toolchain precompilate stanno su
# developer.arm.com o come asset delle release di GitHub (host bloccato).
# Il sysroot glibc lo mette zig, per cui $(TOOLCHAIN)/sysroot-glibc resta vuoto
# e la copia che fa build/main.mk non porta via niente.
#
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
TOPDIR="$(cd "$HERE/../.." && pwd)"
TOOLCHAIN="${TOOLCHAIN:-$TOPDIR/toolchain}"
BINDIR="$TOOLCHAIN/toolchain/bin"

# glibc piu' vecchia possibile: il rootfs della console e' datato e un binario
# compilato contro una glibc recente non partirebbe
GLIBC="2.17"
TARGET="arm-linux-gnueabihf.$GLIBC"

# --- trovo il binario di zig -------------------------------------------------
zigbin() {
  if [ -n "${ZIGBIN:-}" ] && [ -x "$ZIGBIN" ]; then echo "$ZIGBIN"; return 0; fi
  if command -v zig >/dev/null 2>&1; then command -v zig; return 0; fi
  local p
  p=$(python3 - <<'PY' 2>/dev/null
import os, sys
try:
    import ziglang
except ImportError:
    sys.exit(1)
p = os.path.join(os.path.dirname(ziglang.__file__), "zig")
print(p if os.access(p, os.X_OK) else "")
PY
)
  if [ -n "$p" ]; then echo "$p"; return 0; fi
  return 1
}

ZIGBIN="$(zigbin)" || {
  echo "errore: zig non c'e'. Installalo con:  pip install ziglang" >&2
  exit 1
}
echo "zig:        $ZIGBIN ($("$ZIGBIN" version))"

for t in ar ranlib nm objdump objcopy strip size; do
  command -v "$t" >/dev/null 2>&1 || echo "attenzione: '$t' dell'host non trovato" >&2
done

mkdir -p "$BINDIR"
mkdir -p "$TOOLCHAIN/sysroot-glibc"

# --- il guscio comune --------------------------------------------------------
# Ogni binario installato e' questo script con la variabile VIA impostata: cosi'
# le regole di traduzione dei flag stanno in un posto solo.
write_wrapper() {
  local name="$1" via="$2"
  cat > "$BINDIR/arm-none-linux-gnueabihf-$name" <<EOF
#!/bin/bash
# Generato da tools/arm-toolchain/install.sh: arm-none-linux-gnueabihf-$name -> zig
# Non modificare a mano, rilancia lo script.
# i tre parametri viaggiano come argomenti: nessuna variabile da esportare
exec "\$(dirname "\$0")/_zig-toolchain" "$via" "\${ZIGBIN_OVERRIDE:-$ZIGBIN}" "$TARGET" "$name" "\$@"
EOF
  chmod +x "$BINDIR/arm-none-linux-gnueabihf-$name"
}

for t in gcc g++ cpp cc c++ ar ranlib nm objdump objcopy readelf size ld as strip; do
  case "$t" in
    gcc|cc)      write_wrapper "$t" cc ;;
    g++|c++)     write_wrapper "$t" cxx ;;
    cpp)         write_wrapper "$t" cpp ;;
    ar)          write_wrapper "$t" zig-ar ;;
    ld)          write_wrapper "$t" zig-ld ;;
    readelf)     write_wrapper "$t" host ;;
    strip)       write_wrapper "$t" strip ;;
    as)          write_wrapper "$t" as ;;
    *)           write_wrapper "$t" host ;;
  esac
done

# --- il motore ---------------------------------------------------------------
cat > "$BINDIR/_zig-toolchain" <<'ENGINE'
#!/bin/bash
# Motore unico delle finte arm-none-linux-gnueabihf-*: guarda VIA e traduce.
set -u
VIA="$1"; ZIGBIN="$2"; TARGET="$3"; TOOL="$4"
shift 4

# --- traduzione dei flag GNU ARM -> clang/zig --------------------------------
# zig interpreta -march come il nome della CPU, quindi non accetta
# "-march=armv7-a"; cortex_a7 implica gia' armv7-a, neon e vfpv4.
translate() {
  for a in "$@"; do
    case "$a" in
      -march=armv7-a|-march=armv7a|-march=armv7-a+neon|-march=armv7*) printf '%s\0' -mcpu=cortex_a7 ;;
      -march=*)   : ;;                       # altre -march: le gestisce il target
      -mtune=*)   : ;;                       # -mtune non ha senso con -mcpu fisso
      -mfpu=*)    : ;;                       # implicito in cortex_a7
      -mfloat-abi=*) : ;;                    # implicito nel target gnueabihf
      -mabi=*)    : ;;
      # il firmware usa -flto: clang lo sa fare, ma con oggetti C e C++ misti
      # servono gli archivi LLVM; lo lasciamo passare e se il link si lamenta
      # si toglie -flto da build/main.mk (CFLAGS_HP)
      *) printf '%s\0' "$a" ;;
    esac
  done
}

# --- domande che il driver deve saper rispondere -----------------------------
# zig non accetta il suffisso di versione glibc del target quando il driver
# ripete la terna (-dumpmachine) e non conosce -print-multiarch, che invece
# configure e libtool usano per decidere nomi e percorsi.
for a in "$@"; do
  case "$a" in
    -dumpmachine)      echo arm-none-linux-gnueabihf; exit 0 ;;
    -print-multiarch)  echo arm-linux-gnueabihf; exit 0 ;;
    -dumpversion)      echo 12.3.0; exit 0 ;;
    -print-prog-name=ld) echo arm-none-linux-gnueabihf-ld; exit 0 ;;
    -print-sysroot)    echo /; exit 0 ;;
  esac
done

case "$VIA" in
  cc|cxx)
    mapfile -d '' ARGS < <(translate "$@")
    # lld, a differenza del vecchio ld delle toolchain GNU, tratta come errore
    # un version script che nomina simboli assenti: e' esattamente quello che fa
    # la prova "shared library support" di zlib (un oggetto di due righe contro
    # zlib.map). --undefined-version riporta lld al comportamento di ld.
    SHIM=()
    LINKING=1
    for a in "${ARGS[@]}"; do
      case "$a" in
        -shared) SHIM+=(-Wl,--undefined-version) ;;
        -c|-E|-S) LINKING=0 ;;
      esac
    done
    # zig produce sempre informazioni di debug: su un'eseguibile Stella sono
    # 32 MB su 39. Il firmware compila -O2 senza -g, quindi non servono a
    # nessuno: si tolgono in fase di link (binutils dell'host non sanno
    # strippare oggetti ARM e zig non ha uno strip).
    [ "$LINKING" = 1 ] && SHIM+=(-Wl,--strip-debug)
    if [ "$VIA" = cxx ]; then
      exec "$ZIGBIN" c++ -target "$TARGET" "${SHIM[@]}" "${ARGS[@]}"
    else
      exec "$ZIGBIN" cc -target "$TARGET" "${SHIM[@]}" "${ARGS[@]}"
    fi ;;
  cpp)  mapfile -d '' ARGS < <(translate "$@"); exec "$ZIGBIN" cc  -target "$TARGET" -E "${ARGS[@]}" ;;
  zig-ar)  exec "$ZIGBIN" ar "$@" ;;
  zig-ld)  exec "$ZIGBIN" ld.lld -m armelf_linux_eabi "$@" ;;
  host)
    # ar, ranlib, nm, objdump...: quelli dell'host lavorano bene sugli archivi e
    # sui simboli di qualunque architettura
    if ! command -v "$TOOL" >/dev/null 2>&1; then
      echo "arm-none-linux-gnueabihf-$TOOL: non disponibile" >&2
      exit 1
    fi
    exec "$TOOL" "$@" ;;
  as)   echo "arm-none-linux-gnueabihf-as: non c'e' in zig, usa il compilatore (.S via gcc)" >&2; exit 1 ;;
  strip)
    # binutils dell'host non conosce gli ELF ARM; llvm-strip nemmeno c'e'.
    # Il firmware usa -O2 senza -g, quindi i simboli sono l'unica cosa che
    # resta: si tolgono con objcopy di zig se disponibile, altrimenti niente.
    if command -v llvm-strip >/dev/null 2>&1; then exec llvm-strip "$@"; fi
    echo "arm-none-linux-gnueabihf-strip: salto (nessuno strip per ARM disponibile)" >&2
    exit 0 ;;
  *) echo "arm-none-linux-gnueabihf: modalita' sconosciuta '$VIA'" >&2; exit 1 ;;
esac
ENGINE
chmod +x "$BINDIR/_zig-toolchain"

# un segnaposto: build/main.mk fa  cp -raf $(TOOLCHAIN)/sysroot-glibc/*  e un
# glob vuoto lo farebbe fallire
cat > "$TOOLCHAIN/sysroot-glibc/LEGGIMI.txt" <<'EOF'
Il sysroot glibc lo mette zig: non serve copiarlo qui.
Questo file esiste solo perche' build/main.mk fa  cp -raf sysroot-glibc/*  e un
glob vuoto farebbe fallire la regola.
EOF

echo "installata in $BINDIR"
ls "$BINDIR" | head -20
echo
echo "prova:  printf '#include <stdio.h>\\nint main(void){puts(\"arm ok\");}\\n' > /tmp/h.c"
echo "        $BINDIR/arm-none-linux-gnueabihf-gcc -mcpu=cortex_a7 /tmp/h.c -o /tmp/h_arm"
