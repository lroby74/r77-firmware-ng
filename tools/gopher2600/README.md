# Gopher2600 per ARM (Cortex-A7)

[Gopher2600](https://github.com/JetSetIlly/Gopher2600) è l'altro emulatore Atari
2600 scritto in Go, con supporto **AtariVox / SpeakJet** nativo. Questa
directory contiene la ricetta per compilarlo per la console, accanto a Stella.

Il risultato è in due varianti:

| binario | renderer | stato |
|---|---|---|
| `gopher2600` | OpenGL 3.2 core (default) | compila, **non può** funzionare su questa GPU |
| `gopher2600-gl21` | OpenGL 2.1 fixed function + **gl4es** | compila, la catena grafica è completa: serve solo l'hardware per provarla |

Il primo è la prova che Go + cgo + SDL2 producono un vero ELF ARM per la
console. Il secondo è il tentativo di renderlo *possibile*: Gopher2600 sa
disegnare anche in GL 2.1 (`-tags gl21`, cioè `imgui_impl_opengl2`), e GL 2.1
gl4es lo traduce in **OpenGL ES 2.0**, l'unica API accelerata che la Mali400
sa offrire. Quello che manca non è più "un'API che non esiste": è il collaudo su
una console vera.

**Onestà per prima cosa: nessuno dei due è stato visto disegnare un frame.**
Qui non c'è né una GPU né una GLES: quello che è stato verificato è la
compilazione, il link e la struttura della catena, non il risultato a schermo.

## I binari

```
bin/gopher2600/armhf/gopher2600        23 368 560 B   GL 3.2 core, stub libGL
bin/gopher2600/armhf/gopher2600-gl21   24 833 768 B   GL 2.1 via gl4es (libGL.so.1)
  entrambi:  ELF 32-bit LSB, ARM, EABI5, hard-float ABI
             glibc massima richiesta GLIBC_2.17   (la console ha 2.33)
  gopher2600-gl21 importa da libGL una sola funzione, glXGetProcAddress:
             tutte le altre (674 slot PLT) gl4es le fornisce a runtime
```

`bin/` è in `.gitignore` come gli altri artefatti (Stella, `sjplay`): si
rigenerano con un comando.

## Compilare

```bash
./tools/arm-toolchain/install.sh        # toolchain zig per armhf (già fatto per Stella)
pip install --user meson ninja go-bin   # pkgconf si compila da sorgente; Go arriva da qui

./tools/gopher2600/build.sh             # ~5 min la prima volta: il binario "ufficiale"
./tools/gopher2600/build.sh --tgz       # + gopher2600-armhf.tar.gz e SHA256SUMS
./tools/gopher2600/build.sh --gl21      # + gl4es e gopher2600-gl21 (~2 min in più)
./tools/gopher2600/build.sh --gl21 --tgz
```

Serve rete verso `codeload.github.com` (sorgenti Gopher2600, pkgconf, gl4es) e
`pypi.org` (Go, meson, ninja): `go.dev` e `proxy.golang.org` da qui non si
raggiungono. Tutto quello che viene scaricato o compilato finisce in
`toolchain/` (git-ignored, ricreabile).

Lo script è idempotente: se `toolchain/gopher2600/bin/pkgconf`,
`toolchain/gopher2600/gopher2600/` e `toolchain/gl4es/lib/libGL.so.1` ci sono
già, salta i passi relativi.

### I passi

| # | passo | perché |
|---|---|---|
| 1 | Go 1.27.5 dalla wheel `go-bin` | `go.dev` irraggiungibile |
| 2 | toolchain ARM (zig + wrapper `arm-none-linux-gnueabihf-gcc`) | cgo |
| 3 | SDL2 armhf (`make lib/sdl2/compile`) + zlib/libpng | è il fork SDL 2.0.9 del firmware |
| 4 | pkgconf 2.3.0 compilato per l'host | in `$PATH` non c'è, e `glib`/SDL lo vogliono |
| 5 | stub `libGL.so` + `GL/glx.h` + `gl.pc` | vedi sotto |
| 6 | sorgenti Gopher2600 al commit `ad4c8d5` | pinnato, non "master" |
| 7 | `go mod download` + 4 `replace` | `proxy.golang.org` irraggiungibile |
| 8 | `go build` `GOOS=linux GOARCH=arm GOARM=7 CGO_ENABLED=1` | |
| 8b | con `--gl21`: gl4es, patch del contesto GLES, `go build -tags gl21` | il renderer GL 2.1 |
| 9 | riepilogo `readelf` | dimensioni, dipendenze, glibc |

## I tre ostacoli veri

**1. go-gl pretende `pkg-config: gl` e `<GL/glx.h>`.** Il pacchetto
`github.com/go-gl/gl` li vuole *a compilazione*, anche se a runtime la libreria
viene aperta con `dlopen`. Sulla console non c'è né l'uno né l'altro: lo stub in
`gl-stub/` esporta una sola funzione, `glXGetProcAddress`, che restituisce un
`no-op`, e basta a far linkare.

**2. go-sdl2 assume SDL ≥ 2.0.10, il fork del firmware dichiara 2.0.9.** Il fork
(DirtyHairy/SDL, commit `06fb1b6f`) ha già `SDL_FPoint` e
`SDL_RenderDrawPointF`, quindi i blocchi `#if !(SDL_VERSION_ATLEAST(2,0,10))`
di `sdl/sdl_wrapper.h`, `sdl/render.go` e `sdl/touch.go` li *ridefiniscono* e la
compilazione si ferma. Sono messi a `#if 0` su una copia di go-sdl2 dentro
`toolchain/gopher2600/gopher2600/gosdl2/`, e `go.mod` la sostituisce con un
`replace`. Due trappole, per chi ci riprova: `-DSDL_2_0_10` non basta (le shim
sono `static inline`, non solo tipi), e **non si può mettere un commento C
`/* … */` davanti al `#if 0` nei file `.go`**: chiude il preambolo cgo e il `#`
diventa un carattere Go non valido.

**3. zig mette `-z now` dappertutto.** Il binario che ne esce chiede `BIND_NOW`,
e la glibc 2.19 del rootfs che usa `qemu-arm` va in segmentation fault su quello
(stessa storia di Stella, vedi `tools/qemu/build-stella-lazy.sh`). Sulla console
non è un problema — la glibc è la 2.33 e `BIND_NOW` è anzi desiderabile.

## gl4es: la variante `gl21`

`--gl21` fa due cose in più.

**Compila gl4es per armhf** (`build-gl4es.sh`, sorgenti da github, ~50 s):

```
toolchain/gl4es/lib/libGL.so.1      1,3 MB, ELF32 ARM, soname libGL.so.1
  1274 funzioni esportate (glBegin, glVertex2f, glMatrixMode, glOrtho, …)
  dipendenze: solo libc/libm/libdl — libEGL e libGLESv2 le carica a runtime
  opzioni: -DNOX11=ON -DGLX_STUBS=ON
```

`NOX11` vuol dire "il contesto non lo creo io, agganciati a quello corrente": è
esattamente il caso nostro. `GLX_STUBS` aggiunge i nomi `glX*` che
un'applicazione desktop si aspetta di trovare in `libGL` (e che go-gl usa per
caricare tutto il resto).

**Ricompila Gopher2600 con il renderer GL 2.1 e lo patcha** in un punto solo
(`patch-gles2.py`, idempotente):

```go
// gui/sdlimgui/platform.go, dentro il ramo requiresOpenGL21
if os.Getenv("GOPHER2600_GLES") != "" {
        err = sdl.GLSetAttribute(sdl.GL_CONTEXT_PROFILE_MASK, sdl.GL_CONTEXT_PROFILE_ES)
}
```

Perché serve: il contesto lo crea **SDL**, non gl4es. Il driver `mali-fbdev` del
fork SDL (`lib/sdl2/sdl2/src/video/mali-fbdev/`) è scritto apposta per questa
GPU — `SDL_maliopengles.c` fa `SDL_EGL_LoadLibrary` e il codice commenta
letteralmente *"OpenGL ES is the law here"* — quindi SDL può creare solo un
contesto **OpenGL ES**. Senza la patch SDL chiede GL desktop 2.1 e fallisce
prima ancora di arrivare a gl4es.

### La catena, quando ci sarà l'hardware

```
Gopher2600 (tag gl21, imgui_impl_opengl2: GL 1.x/2.x fixed function)
   ↓ chiamate GL 2.1 (glBegin, glVertex2f, glTexCoord2f, …)
gl4es  →  traduce in OpenGL ES 2.0 (shader generati al volo)
   ↓ EGL + libGLESv2 (l'unico contesto corrente, creato da SDL)
SDL 2.0.9 (fork DirtyHairy, video driver mali-fbdev)  →  /dev/fb0
   ↓
Mali400
```

Ogni anello esiste in questo repository o è stato compilato qui; quello che non
esiste è il collaudo. Da provare sulla console:

```bash
# copiare libGL.so.1 e il binario, poi
export LD_LIBRARY_PATH=/path/dove/sta/gl4es:$LD_LIBRARY_PATH
export GOPHER2600_GLES=1        # la patch: contesto ES 2.0 invece di GL desktop
export SDL_VIDEODRIVER=mali     # o lasciare che SDL scelga: è l'unico driver GL
./gopher2600-gl21
```

Cosa può andare storto, in ordine di probabilità: (1) gl4es vuole sapere dove
stanno `libEGL`/`libGLESv2` (`LIBGL_EGL`, `LIBGL_GLES`; oppure `-DDEFAULT_EGL` /
`-DDEFAULT_GLES` in compilazione, da rifare con i percorsi della console);
(2) il driver `mali-fbdev` non accetta il flag `SDL_WINDOW_HIDDEN` che
Gopher2600 passa a `CreateWindow`; (3) le prestazioni: gl4es genera shader per
ogni stato GL e un Cortex-A7 a 1,2 GHz non è una GPU — l'interfaccia di imgui
potrebbe risultare lenta anche se l'emulazione va a 60 fps.

### Perché non si può provare qui, nemmeno con gl4es

Sotto `qemu-arm` il binario `gl21` **non si carica nemmeno**:

```
$ qemu-arm -L rootfs-armhf ./gopher2600-gl21
./gopher2600-gl21: error while loading shared libraries:
  /path/libGL.so.1: unexpected reloc type 0xbc
```

Non è un difetto della libreria: è la glibc **2.19** del rootfs armhf che non
conosce alcuni tipi di rilocazione che una toolchain moderna produce. Sulla
console la glibc è la 2.33 e il problema non c'è. A valle di quello mancherebbe
comunque tutto il resto: qui non esistono `/dev/fb0`, driver Mali, né libEGL.

## Provare la parte non grafica sotto qemu

Il binario *senza* `-tags gl21` invece gira: la modalità `HEADLESS` (il
debugger senza video, quella dei test di regressione) risponde ai comandi.

```bash
QEMU=$PWD/toolchain/qemu/bin/qemu-arm
SYS=$PWD/toolchain/rootfs-armhf
export LD_LIBRARY_PATH=$PWD/toolchain/gopher2600/gl/lib:$PWD/out/build_root/lib
export GOMAXPROCS=1        # qemu-user + runtime Go multithread: senza questo, crash
$QEMU -L $SYS ./gopher2600 VERSION                 # -> "unreleased"
printf 'HELP\nQUIT\n' | $QEMU -L $SYS ./gopher2600 HEADLESS app/speakjet/vox-test/vox-test.bin
```

quello che si vede:

```
Execution Modes: RUN, DEBUG, HEADLESS, DISASM, PERFORMANCE, REGRESS, VERSION

AUDIO    BALL     BREAK    BUS      CARTRIDGE
CLEAR    COMPARISON COPROC  CPU      DISASM
…        QUIT     RAM      RELOAD   RESET …
```

Nota: sotto qemu serve un rilink con `-Wl,-z,lazy` (glibc 2.19 + `BIND_NOW` di
zig, come per Stella):

```bash
cd toolchain/gopher2600/gopher2600
CGO_ENABLED=1 GOOS=linux GOARCH=arm GOARM=7 \
  CC=arm-none-linux-gnueabihf-gcc \
  CGO_LDFLAGS="-L$PWD/../../../../out/build_root/lib -L$PWD/../../gl/lib" \
  PKG_CONFIG=$PWD/../../bin/pkgconf \
  PKG_CONFIG_PATH=$PWD/../../gl/pkgconfig:$PWD/../../../../out/build_root/lib/pkgconfig \
  go build -ldflags "-s -w -extldflags=-Wl,-z,lazy" -o /tmp/gopher2600-lazy .
```

`HEADLESS` non mostra niente: non è un modo per giocare, né qui né sulla
console.

## Perché il binario "ufficiale" non parte

| | Gopher2600 default | RetroN 77 (Mali400) |
|---|---|---|
| OpenGL desktop 3.2 core | richiesto (`gl32.go`) | assente |
| OpenGL 2.1 desktop | con `-tags gl21` (`gl21.go`) | assente |
| OpenGL ES 2.0 | non supportato da Gopher2600 | **sì** |
| GL 2.1 → GL ES 2.0 | **gl4es** (variante `--gl21`) | è la strada |

Sulla console non c'è nessun `libGL.so` desktop e `glXGetProcAddress` non ha
senso: il binario principale linka il nostro stub proprio per dimostrare che il
problema non è la compilazione ma l'API grafica. La variante `gl21` invece la
`libGL` ce l'ha, ed è gl4es.

## Dentro il firmware (la uImage)

Una precisazione, perché la parola "uImage" si presta a confusione: in questo
progetto la uImage **è il firmware intero**. Il kernel 3.4.113 la costruisce con
`CONFIG_INITRAMFS_SOURCE="./rootfs.cpio.lzma"`, quindi si porta dentro il
rootfs: Stella, busybox, dropbear, le librerie. Non è un file di Stella né di
Gopher2600 — cambiare emulatore significa cambiare il contenuto dell'initramfs.

Per questo esiste `app/gopher2600/Makefile`: quando i binari sono in
`bin/gopher2600/armhf/`, un normale `make` li mette nel rootfs e da lì nella
uImage:

Il modo più corto per arrivarci, su una macchina che sa già costruire il
firmware, è un comando solo:

```bash
./tools/gopher2600/make-firmware-image.sh            # -> out/uImage
./tools/gopher2600/make-firmware-image.sh --sdcard   # -> anche out/sdcard.img
```

che poi è questo, se preferisci i passi separati:

```bash
./tools/gopher2600/build.sh --gl21     # una volta (qui o su un'altra macchina)
make                                   # uImage + sdcard.img con dentro:
#   /usr/bin/gopher2600                renderer GL 3.2 core
#   /usr/bin/gopher2600-gl21           renderer GL 2.1 via gl4es
#   /usr/lib/gopher2600/libGL.so.1     gl4es (NOX11 + GLX_STUBS)
#   /usr/bin/gopher2600-gl4es          wrapper: GOPHER2600_GLES=1 + LD_LIBRARY_PATH
```

Se i binari non ci sono il passo si salta e la build resta quella di sempre:
non scarica niente e non chiede Go. Per questo `make app/gopher2600/install`
sta in `install:` e non in `all:` come dipendenza obbligatoria.

**La uImage non è stata costruita qui**, e non per pigrizia. La build del kernel
ha bisogno di un `arm-none-linux-gnueabihf-gcc` vero — Kbuild 3.4 non conosce
clang, e la toolchain di questo repository (quella di Stella) è zig/clang — e
servono `cpio`, `mkimage`, `mtools`, `sfdisk`, `dtc`. In questo sandbox non ci
sono e non si possono installare: niente apt, mirror Debian irraggiungibili.
Il tentativo, per la cronaca:

```
$ make kernel/armbian-linux/compile
make[2]: arm-none-linux-gnueabihf-gcc: No such file or directory
make[4]: *** [scripts/Makefile.build:308: scripts/mod/empty.o] Error 127
make[3]: *** [scripts/Makefile.build:443: scripts/mod] Error 2
```

Quindi: la uImage la produce `make` su una macchina con il toolchain del
firmware. Qui si producono i pezzi che ci finiscono dentro, e si documenta come
provarli.

## Cosa resta da fare

1. **Provare `gopher2600-gl21` su una console** (`GOPHER2600_GLES=1`), con i
   percorsi EGL/GLES della Mali passati a gl4es. È l'unica verifica che conta e
   non si può fare da qui.
2. Se il driver `mali-fbdev` rifiuta `SDL_WINDOW_HIDDEN` o la finestra a
   80% dello schermo, aggiustare `gui/sdlimgui/platform.go` (le due righe sono
   lì, si vedono).
3. Se le prestazioni non bastano: gl4es ha `LIBGL_BATCH`, `LIBGL_NOTEXMAT`,
   `LIBGL_FASTMATH` e altri hint in `include/gl4eshint.h`; il rendering di
   imgui è comunque poco esigente.

## Provenienza

* Gopher2600 — [JetSetIlly/Gopher2600](https://github.com/JetSetIlly/Gopher2600),
  commit `ad4c8d52bc797dff10d2a2c8e95a0de679235fa2` (licenza GPL-3.0), sorgenti
  da `codeload.github.com`, tenuti in `toolchain/gopher2600/`.
* [gl4es](https://github.com/ptitSeb/gl4es) (MIT), master, in
  `toolchain/gl4es/`; compilato `NOX11` + `GLX_STUBS`.
* go-sdl2 v0.4.35 (MIT), patchato come descritto sopra.
* SDL2 — il fork già presente in `lib/sdl2/sdl2/` (`DirtyHairy/SDL`).
* Lo stub GLX è scritto qui (`gl-stub/`), 20 righe, e non fa nulla di proposito.
