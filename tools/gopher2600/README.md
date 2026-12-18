# Gopher2600 per ARM (Cortex-A7)

[Gopher2600](https://github.com/JetSetIlly/Gopher2600) è l'altro emulatore Atari
2600 scritto in Go, con supporto **AtariVox / SpeakJet** nativo. Questa
directory contiene la ricetta per compilarlo per la console, accanto a Stella.

**Risultato onesto: compila, e sotto `qemu-arm` gira davvero — ma sulla console
non parte.** Non perché manchi qualcosa nella build, ma perché Gopher2600 vuole
OpenGL desktop (3.2 core, o 2.1 con il build tag `gl21`) e la Mali400 della
RetroN 77 espone solo OpenGL ES 2.0. Qui sotto il dettaglio, i numeri e cosa
servirebbe per andare oltre.

## Il binario

```
bin/gopher2600/armhf/gopher2600        23 368 560 B   (22,3 MB; gzip −9: 11,4 MB)
  sha256  0e3ddbf9909eaa9e6392dc9d66aeff015725d0131dd80059538205467bdf7328
  ELF 32-bit LSB, ARM, EABI5, hard-float ABI
  glibc massima richiesta: GLIBC_2.17   (la console ha 2.33: nessun problema)
  NEEDED: libGL.so, libSDL2-2.0.so.0, libc.so.6, ld-linux-armhf.so.3,
          libm/libresolv/libpthread/libdl
```

`bin/` è in `.gitignore` come gli altri artefatti (Stella, `sjplay`): il
binario si rigenera con un comando, e su questa console non serve a giocare.

## Compilare

```bash
./tools/arm-toolchain/install.sh        # toolchain zig per armhf (già fatto per Stella)
pip install --user meson ninja go-bin   # pkgconf si compila da sorgente; Go arriva da qui
./tools/gopher2600/build.sh             # ~5 min la prima volta, ~2 s dalla seconda
./tools/gopher2600/build.sh --tgz       # in più: gopher2600-armhf.tar.gz + SHA256SUMS
```

Serve rete verso `codeload.github.com` (sorgenti) e `pypi.org` (Go, meson,
ninja): `go.dev` e `proxy.golang.org` da qui non si raggiungono. Tutto quello
che lo script scarica o compila finisce in `toolchain/gopher2600/`
(git-ignored, ricreabile).

Lo script è idempotente: se `toolchain/gopher2600/bin/pkgconf` e
`toolchain/gopher2600/gopher2600/` ci sono già, salta i passi relativi.

### I nove passi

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
| 9 | riepilogo `readelf` | dimensioni, dipendenze, glibc |

## I tre ostacoli veri

**1. go-gl pretende `pkg-config: gl` e `<GL/glx.h>`.** Il pacchetto
`github.com/go-gl/gl` li vuole *a compilazione*, anche se a runtime la libreria
viene aperta con `dlopen`. Sulla console non c'è né l'uno né l'altro: lo stub in
`gl-stub/` esporta una sola funzione, `glXGetProcAddress`, che restituisce un
`no-op`, e basta a far linkare. Non è una scorciatoia: quel codice non viene
mai chiamato su ARM, perché senza un contesto GL la finestra non si crea proprio.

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
non è un problema — la glibc è la 2.33 e `BIND_NOW` è anzi desiderabile. Solo per
il test sotto qemu si rilinka con `-Wl,-z,lazy` (vedi sotto).

## Provarlo sotto qemu (senza OpenGL)

```bash
# 1. binario "lazy": necessario solo per la glibc 2.19 del rootfs qemu
cd toolchain/gopher2600/gopher2600
CGO_ENABLED=1 GOOS=linux GOARCH=arm GOARM=7 \
  CC=arm-none-linux-gnueabihf-gcc \
  CGO_LDFLAGS="-L$PWD/../../../../out/build_root/lib -L$PWD/../../gl/lib" \
  PKG_CONFIG=$PWD/../../bin/pkgconf \
  PKG_CONFIG_PATH=$PWD/../../gl/pkgconfig:$PWD/../../../../out/build_root/lib/pkgconfig \
  go build -ldflags "-s -w -extldflags=-Wl,-z,lazy" -o /tmp/gopher2600-lazy .

# 2. eseguirlo
QEMU=$PWD/toolchain/qemu/bin/qemu-arm
SYS=$PWD/toolchain/rootfs-armhf
export LD_LIBRARY_PATH=$PWD/toolchain/gopher2600/gl/lib:$PWD/out/build_root/lib
export GOMAXPROCS=1        # qemu-user e il runtime Go multithread: senza questo, crash
$QEMU -L $SYS /tmp/gopher2600-lazy VERSION        # -> "unreleased"
$QEMU -L $SYS /tmp/gopher2600-lazy                # -> elenco delle modalità
printf 'HELP\nQUIT\n' | $QEMU -L $SYS /tmp/gopher2600-lazy HEADLESS app/speakjet/vox-test/vox-test.bin
```

Quello che si vede, davvero:

```
$ qemu-arm -L rootfs-armhf gopher2600-lazy
Execution Modes: RUN, DEBUG, HEADLESS, DISASM, PERFORMANCE, REGRESS, VERSION

$ printf 'HELP\nQUIT\n' | qemu-arm -L rootfs-armhf gopher2600-lazy HEADLESS vox-test.bin
AUDIO    BALL     BREAK    BUS      CARTRIDGE
CLEAR    COMPARISON COPROC  CPU      DISASM
…        QUIT     RAM      RELOAD   RESET …
```

Cioè: la parte Go e cgo funziona, il debugger headless risponde, l'emulazione
è viva. `RUN` (la modalità con la finestra) invece si ferma subito: `SDL` apre
un video driver, `imgui_impl_opengl3` chiede un contesto GL 3.2 e non c'è.

`HEADLESS` è la modalità pensata per i test di regressione: emula, accetta
comandi da stdin, ma **non mostra niente** — non è un modo per giocare, né qui
né sulla console. Ed è anche il motivo per cui non basta per "far girare le ROM
su questa console": senza video, un emulatore non serve.

## Perché sulla console non parte

| | Gopher2600 | RetroN 77 (Mali400) |
|---|---|---|
| OpenGL desktop | 3.2 core (`gui/sdlimgui/gl32.go`) | assente |
| alternativa | 2.1 con `-tags gl21` | assente: solo GLES |
| OpenGL ES 2.0 | non supportato | **sì** |

La Mali400 di questa console (kernel 3.10, driver ARM proprietario) espone solo
OpenGL ES 2.0: non c'è nessun `libGL.so` desktop, e `glXGetProcAddress` non ha
senso. Per questo il binario linka il nostro stub: è la prova che il problema
non è la compilazione ma l'API grafica.

## Cosa servirebbe per andare oltre

Non fatto, e fuori dallo scope concordato (solo compilazione). In ordine di
costo crescente:

1. **`gl4es`** — traduttore OpenGL 1.x/2.x → GLES 2.0: è il candidato più
   realistico, perché Gopher2600 sa già renderizzare con GL 2.1 (`-tags gl21`).
   Andrebbe compilato per armhf insieme a un `libGL.so` che espone
   `glXGetProcAddress`, cioè esattamente l'API che il nostro stub finge.
2. **Mesa `softpipe`/`llvmpipe` + EGL** — GL desktop completo in software: più
   fedele, molto più lento (llvmpipe su un Cortex-A7 a 1,2 GHz non regge i
   60 fps a 1600×900), e Mesa non si compila in questo sandbox.
3. **Gopher2600 solo `HEADLESS`** — funziona (l'abbiamo visto), ma senza video.

Se in futuro una di queste strade si apre, il resto è già pronto: la build per
armhf, il pinnaggio del commit e il test sotto qemu sono qui.

## Provenienza

* Gopher2600 — [JetSetIlly/Gopher2600](https://github.com/JetSetIlly/Gopher2600),
  commit `ad4c8d52bc797dff10d2a2c8e95a0de679235fa2` (licenza GPL-3.0), sorgenti
  scaricati da `codeload.github.com` e tenuti in `toolchain/gopher2600/`.
* go-sdl2 v0.4.35 (MIT), patchato come descritto sopra.
* SDL2 — il fork già presente in `lib/sdl2/sdl2/` (`DirtyHairy/SDL`).
* Lo stub GLX è scritto qui (`gl-stub/`), 20 righe, e non fa nulla di proposito.
