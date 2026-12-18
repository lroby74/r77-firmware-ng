/*
 * This file is part of the RetroN 77 HD firmware.
 * SPDX-License-Identifier: MIT
 */

/*
 * play: riproduzione dei campioni su ALSA tramite dlopen (nessuna dipendenza in
 * fase di link). vedi play.c
 */

#ifndef SPEAKJET_PLAY_H
#define SPEAKJET_PLAY_H

#include <stddef.h>
#include <stdint.h>

/* riproduce n campioni mono 16 bit a 48 kHz. device puo' essere NULL, nel qual
 * caso si provano "default", "plughw:0,0" e "hw:0,0". ritorna 0 se ha
 * suonato tutto, -1 altrimenti con il motivo in err */
int sjp_play(const int16_t *mono, size_t n, const char *device, char *err,
             size_t errlen);

#endif /* SPEAKJET_PLAY_H */
