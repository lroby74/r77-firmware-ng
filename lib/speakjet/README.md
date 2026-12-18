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

## `sjwav`

The small program in `app/speakjet/` renders a list of codes to a 16 bit mono
48 kHz WAV, which is the easy way to hear the result on the console:

```
sjwav -o /tmp/phrase.wav 183 7 159 146 164 4
echo "183, 7, 159, 146, 164, 4" | sjwav -o /tmp/phrase.wav
sjwav -b -o /tmp/phrase.wav < phrase.bin     # raw bytes from stdin
aplay /tmp/phrase.wav
```

It lives in `app/speakjet/`: `sjwav.c` (command line front end) and
`render.c`/`render.h` (renders a whole phrase to PCM), both taken from the
upstream project's tools.
