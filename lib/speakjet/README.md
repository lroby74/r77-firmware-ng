# libspeakjet — SpeakJet (AtariVox) speech chip emulation

C99 library that emulates the **SpeakJet**, the speech and sound synthesizer on
the **AtariVox** cartridge for the Atari 2600. It needs nothing but `libm`, keeps
no global state and supports save states, so it can drive either offline
rendering or an emulator.

* Source: <https://github.com/lroby74/SpeakJet> (fork of Andrew Davie's project)
* Version: 0.5.10 — commit `5e00b801e8ddbf0ebf6e8d858f0cc2a61dace930`
* License: MIT (see `LICENSE`). The original project's documentation and
  dictionaries keep their own copyrights and are not included here.

Only the library files are vendored, without the rest of the upstream repository
(Python tools, WAV samples, tests):

| File | Contents |
|---|---|
| `speakjet.c` | the chip: serial byte stream parser, allophones, synthesis |
| `speakjet_tables.c` | the 72 allophone and effect tables, `#include`d by `speakjet.c` |
| `speakjet.h` | public API |
| `LICENSE` | MIT license of the original project |

## Building

```
make lib/speakjet/compile        # produces lib/speakjet/libspeakjet.a
make lib/speakjet/install        # copies archive and header into the rootfs
```

The archive lands in `/usr/lib/libspeakjet.a` and the header in
`/usr/include/speakjet.h` of the image; whoever links it adds `-lm`.

Two flags are not optional: `-std=c99` and `-ffp-contract=off`. The library is
tuned to produce the same samples on every machine, and the
multiply-add fusion (FMA) a compiler would do on its own changes the floating
point result.

## Using it

```c
#include <speakjet.h>

sj_chip *sj = sj_new();
float buf[256];

sj_write_byte(sj, 183);          /* /EH/ ... */
sj_write_byte(sj, 7);            /* ... at the default speed */

while (sj_render(sj, buf, 256))  /* fills buf with 256 mono samples */
    play(buf, 256);              /* 48 kHz, float in -1..1, peaks ~0.5 */

sj_free(sj);
```

Main entry points: `sj_new()`/`sj_free()`, `sj_write()`/`sj_write_byte()` (a
command byte plus its optional data byte, exactly as on the chip's serial bus),
`sj_render()` (fills a block of samples, returns `false` once the chip falls
silent), `sj_buffered()`, `sj_speaking()`, `sj_reset()`, `sj_power_on()`,
`sj_get_controls()`/`sj_set_controls()`, `sj_sound_name()`, `sj_set_output()`
(`SJ_OUTPUT_CLEAN`, the default, or `SJ_OUTPUT_ATARIVOX` with the real
hardware's clock images).

The byte order is what an Atari 2600 would send to the cartridge. Codes come
from the upstream project's `tools/text2speakjet` (English text to codes) or
from the tables in the SpeakJet manual.

## The tools in `app/speakjet/`

Two small programs, both installed in `/usr/bin` of the image:

* **`sjplay`** — synthesizes the codes and plays them on the console's speaker
  through ALSA. It loads `libasound.so.2` with `dlopen()` at run time, so it is
  not linked against ALSA and does not need alsa-lib headers to build; the
  library is already in the firmware image (built by `lib/alsa`, the same one
  Stella uses).
* **`sjwav`** — renders the codes to a 16 bit mono 48 kHz WAV file, without
  touching the sound card. Useful when Stella is running, or to get the audio
  off the console.

```
sjplay 183 7 159 146 164 4                    # speak
echo "183, 7, 159, 146, 164, 4" | sjplay      # codes on stdin
sjplay -l                                     # sound names 128-254
sjplay -d plughw:0,0 183 7 159 146 164 4      # pick the ALSA device
sjplay -o /tmp/phrase.wav 183 7 159 146 164 4 # WAV instead of playback
sjplay -r 183 7 159 146 164 4 > phrase.pcm    # raw S16_LE mono on stdout

sjwav -o /tmp/phrase.wav 183 7 159 146 164 4
sjwav -b -o /tmp/phrase.wav < phrase.bin      # raw bytes from stdin
aplay /tmp/phrase.wav
```

Both accept codes as decimal numbers, comma or space separated, and also the
`.byte 183, 7, $FF` form that `text2speakjet` prints, so its output can be
pasted straight in. Byte 255 is the end-of-phrase marker and is ignored.

`sjwav.c` and `render.c`/`render.h` come from the upstream project's tools;
`sjplay.c` and `play.c`/`play.h` are this firmware's own.

## Standalone binaries

`app/speakjet/build-standalone.sh` builds `sjplay` with `zig cc`
(`pip install ziglang`), which knows how to target `arm-linux-gnueabihf` with
the glibc 2.33 stubs of the console, so no firmware toolchain is needed:

```
./app/speakjet/build-standalone.sh            # all targets
./app/speakjet/build-standalone.sh armhf      # one target
```

Output goes to `bin/speakjet/<target>/sjplay`:

| Target | What it is |
|---|---|
| `x86_64` | host build, to try the synthesis on a PC |
| `armhf` | console: ARM EABI5 hard-float, dynamic, needs only glibc ≤ 2.33, `libm` and `libdl`, all already in the image |
| `armhf-static` | console: static musl, no dependencies, but without a dynamic loader it cannot `dlopen` ALSA, so only `-o` and `-r` work |

The rendering is bit-identical between compilers: the WAV produced by the gcc
build and by the zig/clang build compare equal byte for byte, which is what
`-ffp-contract=off` is there for.
