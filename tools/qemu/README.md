# qemu-arm nel sandbox

Emulatore QEMU in user-mode per ARM, costruito **dai sorgenti** dentro il
repository, e script per eseguire i binari ARM del firmware sulla macchina che
compila.

Non e' QEMU per emulare la console (quello sarebbe `qemu-system-arm`, serve una
macchina completa e il kernel): e' `qemu-arm`, che esegue un singolo
eseguibile ARM come se fosse nativo. Serve a rispondere alla domanda che con
`readelf` non si puo' chiudere: *questo binario ARM parte e fa la cosa giusta?*

## Cosa c'e'

| file | cosa fa |
| --- | --- |
| `install.sh` | costruisce `qemu-arm` 9.2.0 (solo target arm) in `toolchain/qemu/` |
| `get-rootfs.sh` | scarica una libc armhf completa (`toolchain/rootfs-armhf/`) per i binari dinamici |
| `run-arm.sh` | esegue un binario ARM con `qemu-arm`, con `-L` e `LD_LIBRARY_PATH` gia' a posto |
| `self-test.sh` | verifica che l'emulatore esegua davvero codice ARM e che il risultato coincida con l'host |
| `ffi-stub/` | libffi minima: serve solo a far compilare glib (vedi sotto) |

Il binario finisce in `toolchain/qemu/bin/qemu-arm`, che sta in `.gitignore`
(19 MB): `toolchain/` e' la casa degli strumenti di terze parti, come per la
toolchain ARM.

## Perche' compilarlo

In questo ambiente si scarica soltanto da pypi, `registry.npmjs.org`,
`codeload.github.com` e `api.github.com`. I mirror Debian non rispondono
(`deb.debian.org`, `archive.debian.org` -> HTTP 000), quindi `apt-get install
qemu-user-static` non e' un'opzione, e i binari precompilati stanno su host
bloccati (`developer.arm.com`, gli asset delle release di GitHub). Le uniche
cose chiamate "qemu" raggiungibili sono finte:

* `@xpack-dev-tools/qemu-arm` (npm): 10 KB di `package.json`, i binari li
  scarica l'installer xpm a parte;
* `qemu-portable-linux-x64` (npm): solo `qemu-system-x86_64` e
  `qemu-system-aarch64`, nessun user-mode ARM;
* su pypi non esiste nessun pacchetto `qemu*` (`qiling` e `unicorn` non sono
  QEMU).

Restano i sorgenti su GitHub, e la catena che ne esce e' quella di
`install.sh`:

```
pip: meson, ninja, cmake      (ruote pronte, nessun compilatore richiesto)
pkgconf 2.3.0                 (meson)
zlib (lib/zlib del repo)      (cmake, versione host)
pcre2 10.44                   (cmake, statica; i tag non hanno meson.build)
libffi                        (stub: autotools non c'e', qemu non lo usa)
glib 2.74.7                   (meson, statica; sottomodulo gvdb scaricato a parte)
qemu 9.2.0                    (solo arm-linux-user, --disable-system)
```

Due punti che sono costati un tentativo a testa:

* **libffi**: si distribuisce solo con autotools, che qui non ci sono. glib lo
  vuole per GObject, ma QEMU in user-mode non usa ne' GObject ne' le chiusure
  `ffi_closure_*`: al suo posto c'e' `ffi-stub/`, header + libreria + `.pc`
  finti che accontentano il compilatore e non vengono mai eseguiti.
* **pixman non serve**: e' una dipendenza dei target di sistema, e con
  `--disable-system` + `--target-list=arm-linux-user` non viene mai chiesta.

QEMU 9.2 non si configura "liscio" per un altro motivo: `tests/fp` pretende i
sottomoduli `berkeley-softfloat-3` e `berkeley-testfloat-3`, e meson prova a
scaricarli con `git fetch` (rete assente). Sono test di QEMU, non parte
dell'emulatore: `install.sh` commenta quella `subdir()` e va avanti.

## Uso

```sh
./tools/qemu/install.sh          # una volta (10 minuti circa su 2 core)
./tools/qemu/get-rootfs.sh       # una volta, ~26 MB, serve per i binari dinamici
./tools/qemu/self-test.sh        # prova che tutto funzioni
```

Poi, per esempio:

```sh
# la versione di Stella (dinamica: le serve la libc del rootfs)
./tools/qemu/run-arm.sh out/rootfs/usr/bin/stella -version

# sjplay statico: nessuna dipendenza, parte e basta
./tools/qemu/run-arm.sh bin/speakjet/armhf-static/sjplay -l
./tools/qemu/run-arm.sh bin/speakjet/armhf-static/sjplay -o /tmp/arm.wav 183 7 159 146 164 4
```

## Il rootfs armhf

I binari del firmware sono dinamici (`PT_INTERP` = `/lib/ld-linux-armhf.so.3`)
e il kernel della console non c'e', quindi a qemu va detto dove stanno libc,
libm, libdl, libpthread: `-L toolchain/rootfs-armhf`, che e' esattamente quello
che fa `run-arm.sh`.

`get-rootfs.sh` prende il rootfs Yi 4K (branch `1.10.9` di
`psolyca/Yi_4k_ROOTFS`): glibc **2.19** armhf hard-float, con libm, libdl,
libpthread, librt, libutil, libgcc_s. Va bene per i nostri binari perche'
chiedono al massimo `GLIBC_2.17` (vedi `tools/arm-toolchain/README.md`), quindi
una libc piu' vecchia di quella della console (2.33) non e' un problema.

## Cosa e' stato verificato

* `qemu-arm --version` -> `qemu-arm version 9.2.0`.
* un "hello" ARM statico compilato con zig stampa `arm ok`;
* **`sjplay` armhf-static (musl) sotto qemu produce un WAV byte per byte
  identico a quello dell'x86_64** con gli stessi codici SpeakJet
  (`183 7 159 146 164 4`, 0,50 s, 47 660 byte,
  sha256 `19e990e2c8ab9f4e…`). Cioe': compilatore ARM, `lib/speakjet` e
  `app/speakjet/render.c` danno gli stessi campioni dell'host, non solo
  "compilano".
* `bin/speakjet/armhf-static/sjplay -l` stampa la tabella dei fonemi.

## Limiti, detti chiaramente

* **`out/rootfs/usr/bin/stella` (dinamico) non parte ancora.** Il difetto sta
  in `ld.so`: la rilocazione dei binari prodotti da zig (che linka con
  `BIND_NOW`, cioe' full RELRO) muore con `SIGSEGV` in `_dl_relocate_object`.
  Il rimedio l'abbiamo trovato: basta `-Wl,-z,lazy`. Ricompilato cosi',
  `sjplay` parte e stampa i fonemi, mentre la stessa Stella rilinkata arriva
  a `relocation processing: …/libz.so.1` e cade li': **anche le librerie
  condivise del firmware (zlib, libpng, SDL2) sono linkate da zig con
  `BIND_NOW`**, quindi per una Stella completa vanno rifatte tutte con
  `-z lazy`. Non l'abbiamo fatto perche' e' un binario di prova, non quello
  che va sulla console: li' l'`ld.so` e' glibc 2.33 e il full RELRO e' la
  scelta giusta.
* **Il rootfs e' glibc 2.19**, la console ha 2.33: l'emulazione non dice niente
  su SDL2, ALSA, joystick e driver video della console, che restano da provare
  sull'hardware.
* L'emulatore e' `qemu-arm` (user-mode), non `qemu-system-arm`: non c'e' nessun
  kernel o macchina da avviare, si esegue solo un eseguibile. Per far girare
  l'immagine completa del firmware servirebbe QEMU di sistema, cioe' un'altra
  build (`--target-list=arm-softmmu`) con pixman e senza `--disable-system`.

## Riferimenti

* QEMU user-mode: <https://www.qemu.org/docs/master/user/main.html>
* glib e pcre2 (dipendenze di QEMU): <https://gitlab.gnome.org/GNOME/glib>,
  <https://github.com/PCRE2Project/pcre2>
