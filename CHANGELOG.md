# Changelog

# Unreleased

 * Add `libspeakjet` (SpeakJet / AtariVox speech synthesis) with two tools:
   `sjplay`, which speaks the codes on the console through ALSA, and `sjwav`,
   which renders them to a 48 kHz WAV.
 * `tools/qemu/install.sh`: builds `qemu-arm` (QEMU 9.2, linux-user, ARM only)
   from source into `toolchain/qemu/`, because this sandbox cannot reach the
   Debian mirrors and every prebuilt QEMU package on npm/pypi is a stub or
   ships only system emulators. glib and pcre2 are built here too, and libffi
   is replaced by a stub (QEMU user-mode never uses GObject closures).
   `get-rootfs.sh` fetches an armhf glibc for the dynamic binaries,
   `run-arm.sh` runs one, `self-test.sh` proves it: the ARM build of `sjplay`
   renders a WAV byte-identical to the x86_64 one.
 * `tools/qemu/build-stella-lazy.sh`: relinks zlib, libpng, SDL2 and Stella
   with `-z lazy` into `out-qemu/`, which is what makes Stella start under
   `qemu-arm` (zig's `BIND_NOW` trips the old `ld.so` of the armhf rootfs).
   With that, `out-qemu/stella-qemu -video software -rc joystick
   app/speakjet/vox-test/vox-test.bin` runs the test ROM and the AtariVox
   speaks; the capture is `app/speakjet/stella-hello-qemu.wav` (0,64 s, 0,82
   correlation with the x86_64 one).
 * `tools/arm-toolchain/install.sh`: installs an ARM toolchain for this
   firmware out of zig (no downloads beyond the `ziglang` package), enough to
   build libspeakjet, zlib, libpng, SDL2, the SpeakJet tools and Stella for the
   console: Cortex-A7 hard-float, `GLIBC_2.17` at most, static libc++. Kernel
   and u-boot still need the GNU toolchain.
 * Stella now emulates the **SpeakJet** chip of the AtariVox cartridge and mixes
   its voice into the console's audio, so the games that talk (Wizard of Wor
   Arcade, Galagon, Zoo Keeper …) finally speak on the RetroN 77. The right
   controller port becomes an AtariVox when it would be a joystick or a SaveKey;
   a joystick in that port keeps working and the existing SaveKey save file is
   reused. Verified with a test ROM: `app/speakjet/vox-test/`, and the audio the
   emulator produced is `app/speakjet/stella-hello.wav`.

# 6.6.0

 * Keep multiple dump files when dumping to SD.
 * Add opt-out for overclocking
 * Update Stella
 * Remove deadzone from joystick
 * Switch to GCC10

## 6.1.2

 * Update Stella to 6.1.2
 * Create directory "games" on the SD card if it is missing

## 6.1.1

 * Update Stella to 6.1.1

## 6.1.0

 * Update Stella to 6.1.0

## 6.1-beta2

Second beta release of Stella 6 on the R77. Major changes:

 * R77 mini settings UI for easy access to the most common settings
 * Quick in-game command menu by pressing "4:3 / 16:9"
 * Menus can now be navigated by both joysticks and the console buttons
   (see the [documentation](https://github.com/stella-emu/stella/blob/master/docs/R77_readme.txt)
   in Stella for details)
 * 16:9 mode is now available again (via the command menu)
 * All changes to the settings are now saved immediatelly.
 * Paddles connected to the 9 pin port of the R77 now work without additional mappings
 * "Dejitter" filter for cleaning paddle input (enabled by default)

## 6.1-beta1

Initial release of Stella 6 on the R77
