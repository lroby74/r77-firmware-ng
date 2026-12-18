# Toolchain ARM per il firmware

Il firmware si compila con `arm-none-linux-gnueabihf-*` cercati in
`$(TOOLCHAIN)/toolchain/bin` (vedi `build/main.mk`). Questo script li installa
partendo da **zig**, senza scaricare niente da fuori:

```
./tools/arm-toolchain/install.sh
```

Crea `./toolchain/toolchain/bin/arm-none-linux-gnueabihf-{gcc,g++,cc,c++,cpp,ar,ranlib,ld,nm,objdump,objcopy,readelf,size,strip,as}`
e `./toolchain/sysroot-glibc/` (il segnaposto che `build/main.mk` si aspetta di
poter copiare).

`./toolchain` è già in `.gitignore`: quello che si versiona è lo script.

## Perché zig

Zig è un compilatore completo che porta con sé clang, lld, la sua libc++ e i
file di libreria di **glibc per arm-linux-gnueabihf**: è quindi già un
cross-compilatore, non serve una toolchain GNU preconfezionata.

Serve perché in questo ambiente si può scaricare solo da github.com, pypi e
pochi altri host: le toolchain ARM stanno su `developer.arm.com` o come asset
delle release GitHub, e nessuno dei due è raggiungibile. `ziglang` invece è su
pypi:

```
pip install ziglang          # oppure: pip install ziglang==0.17.1
```

Se `zig` è nel `PATH`, lo script usa quello; altrimenti il binario del pacchetto
Python.

## Le scelte che contano

| Scelta | Perché |
|---|---|
| `-target arm-linux-gnueabihf.2.17` | glibc 2.17 come base: la console ne ha una più recente (2.33), e un binario compilato contro una glibc *più vecchia* gira, uno compilato contro una più nuova no. Il `readelf -V` del risultato chiede al massimo `GLIBC_2.17` |
| `-mcpu=cortex_a7` al posto di `-march=armv7-a -mfpu=neon-vfpv4` | zig interpreta `-march` come *nome della CPU* e rifiuta `armv7-a`; cortex_a7 è armv7-a con neon e vfpv4, cioè esattamente il bersaglio |
| `-Wl,--undefined-version` sui link `-shared` | lld tratta come errore un version script che nomina simboli assenti, e la prova "shared library support" di zlib fa proprio questo: senza lo shim zlib si costruisce senza `.so` e la build si ferma su `cp libz*so*` |
| `-Wl,--strip-debug` sui link | zig emette sempre informazioni di debug: 32 MB di `.debug_*` su 39 di eseguibile Stella. Tolte al link, Stella scende a 5.4 MB. Serve perché i binutils dell'host non sanno strippare oggetti ARM e zig non ha `strip` |
| `-dumpmachine`, `-print-multiarch`, … | risposte che configure e libtool si aspettano e che zig non dà |

## Cosa è stato verificato

Con questa toolchain, sull'albero di questo repository:

```
make lib/speakjet/compile     # libspeakjet.a ARM, cortex-a7, VFPv4, EABI5 hard-float
make lib/zlib/compile         # libz.so.1.2.11 + libz.a
make lib/png/compile          # libpng12.so.0.56.0 + libpng12.a
make lib/sdl2/compile         # libSDL2-2.0.so.0
make app/speakjet/compile     # sjwav e sjplay ARM
make app/stella/compile       # Stella ARM, 5.4 MB
```

Il binario prodotto:

```
$ readelf -h out/rootfs/usr/bin/stella | grep Machine
  Machine:                           ARM
$ readelf -V out/rootfs/usr/bin/stella | grep -o 'GLIBC_[0-9.]*' | sort -uV | tail -1
GLIBC_2.17
$ readelf -d out/rootfs/usr/bin/stella | grep -c 'libstdc++\|libc++'
0
```

Cioè: Cortex-A7, hard float, C++ statico (nessuna dipendenza da libstdc++ della
console) e niente simboli più nuovi di glibc 2.17. Il `README` documenta la
strada con GCC 13 (sysroot vecchio, `pthread.h` da spostare, `__isoc23_strtoul`
e `arc4random` da fornire a mano): con zig non serve nessuno di quei passaggi,
perché la sua libc++ è statica e i suoi header sono più vecchi di quelli della
console.

## Cosa non fa

* **Kernel e u-boot**: usano `as`, script di link e flag specifici che questa
  toolchain non copre (`arm-none-linux-gnueabihf-as` esce con un errore
  esplicito). Per rifare l'immagine completa da zero serve una toolchain GNU
  vera; per rifare Stella, le librerie e i tool SpeakJet basta questa.
* **`strip`**: non esiste uno strip per ARM in casa; il debug viene già tolto al
  link, quindi il passo `$(STRIP)` del firmware è un no-op che lo dice.
* **Esecuzione dei binari dinamici**: con `tools/qemu/` i binari ARM si possono
  eseguire sulla macchina che compila. I statici funzionano subito; quelli
  dinamici (Stella compresa) hanno bisogno di una libc armhf in
  `toolchain/rootfs-armhf` e con quella disponibile qui (glibc 2.19) Stella
  arriva al caricamento dei simboli e poi muore in `ld.so`: il dettaglio è in
  `tools/qemu/README.md`, sezione "Limiti". Sugli altri binari la verifica è
  `readelf`/`nm` (architettura, ABI, versioni glibc, simboli); la prova vera
  resta la console.
