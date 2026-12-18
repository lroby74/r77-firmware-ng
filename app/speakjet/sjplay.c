/*
 * This file is part of the RetroN 77 HD firmware.
 * SPDX-License-Identifier: MIT
 */

/*
 * sjplay: pronuncia codici SpeakJet (AtariVox) sull'altoparlante della console
 *
 *   sjplay 183 7 159 146 164 4                 codici come argomenti
 *   echo "183, 7, 159, 146, 164, 4" | sjplay   codici da stdin
 *   sjplay -b < phrase.bin                     byte grezzi da stdin
 *   sjplay -o phrase.wav 183 7 159 146 164 4   scrive un WAV invece di suonare
 *   sjplay -r 183 7 159 146 164 4 > out.pcm    PCM grezzo su stdout
 *   sjplay -l                                  elenca i nomi dei suoni 128-254
 *
 * I codici sono gli stessi byte che un Atari 2600 manderebbe alla cartuccia
 * AtariVox; tools/text2speakjet del progetto SpeakJet converte testo inglese in
 * codici. Il suono esce via ALSA (libasound e' gia' nell'immagine del
 * firmware), quindi va lanciato quando Stella non sta usando la scheda audio.
 */

#ifndef _WIN32
#define _POSIX_C_SOURCE 200809L
#endif

#include "../../lib/speakjet/speakjet.h"
#include "play.h"
#include "render.h"

#include <ctype.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifdef _WIN32
#include <io.h>
#define stdin_is_terminal() _isatty(_fileno(stdin))
#else
#include <unistd.h>
#define stdin_is_terminal() isatty(fileno(stdin))
#endif

static void usage(int status) {
  fprintf(status ? stderr : stdout,
          "usage: sjplay [opzioni] [codice ...]\n"
          "  suona i codici SpeakJet (AtariVox) sull'altoparlante\n"
          "  i codici sono decimali 0-255, separati da virgola o spazio\n"
          "\n"
          "  -o file    scrive un WAV 16 bit mono 48 kHz invece di suonare\n"
          "  -r         scrive PCM grezzo S16_LE mono 48 kHz su stdout\n"
          "  -d device  dispositivo ALSA (default: default, plughw:0,0)\n"
          "  -g gain    guadagno di uscita (default %.1f)\n"
          "  -b         legge byte grezzi (non testo) da stdin\n"
          "  -l         elenca i nomi dei suoni 128-254\n"
          "  -q         non stampa la durata\n"
          "  -h         questo aiuto\n"
          "\n"
          "esempi:\n"
          "  sjplay 183 7 159 146 164 4\n"
          "  echo \"183, 7, 159, 146, 164, 4\" | sjplay\n"
          "  sjplay -o /tmp/phrase.wav 183 7 159 146 164 4\n",
          SJR_DEFAULT_GAIN);
  exit(status);
}

/* accoda un codice, crescendo l'array quando serve */
static void push(uint8_t **codes, size_t *n, size_t *cap, long v) {
  if (v < 0 || v > 255) {
    fprintf(stderr, "sjplay: codice %ld fuori dall'intervallo 0-255\n", v);
    exit(1);
  }
  if (*n == *cap) {
    *cap = *cap ? *cap * 2 : 256;
    *codes = (uint8_t *)realloc(*codes, *cap);
    if (*codes == NULL) {
      fprintf(stderr, "sjplay: memoria esaurita\n");
      exit(1);
    }
  }
  (*codes)[(*n)++] = (uint8_t)v;
}

static void parse_text(const char *s, uint8_t **codes, size_t *n, size_t *cap) {
  while (*s) {
    if (isdigit((unsigned char)*s)) {
      char *end;
      push(codes, n, cap, strtol(s, &end, 10));
      s = end;
    } else if (*s == ',' || isspace((unsigned char)*s) || *s == '(') {
      s++; /* separatori, e le graffe dei listati .byte */
    } else if (*s == '$' && isxdigit((unsigned char)s[1])) {
      /* listato assembler: $FF e' il terminatore di frase */
      char *end;
      push(codes, n, cap, strtol(s + 1, &end, 16));
      s = end;
    } else if (*s == ';') {
      while (*s && *s != '\n')
        s++; /* commento di riga */
    } else {
      s++; /* ".byte", etichette e altro: si ignora */
    }
  }
}

static void list_sounds(void) {
  for (int code = 128; code <= 254; code++) {
    const char *name = sj_sound_name((uint8_t)code);
    printf("%3d  %s\n", code, name != NULL ? name : "");
  }
}

static int write_raw(const int16_t *pcm, size_t n) {
  const unsigned char *p = (const unsigned char *)pcm;
  size_t bytes = n * 2;
#ifdef _WIN32
  _setmode(_fileno(stdout), _O_BINARY);
#endif
  while (bytes > 0) {
    size_t w = fwrite(p, 1, bytes, stdout);
    if (w == 0)
      return -1;
    p += w;
    bytes -= w;
  }
  return 0;
}

int main(int argc, char **argv) {
  const char *out = NULL;
  const char *device = NULL;
  double gain = SJR_DEFAULT_GAIN;
  bool binary = false, raw = false, quiet = false;
  uint8_t *codes = NULL;
  size_t n = 0, cap = 0;
  int i = 1;

  for (; i < argc && argv[i][0] == '-' && argv[i][1] != '\0'; i++) {
    if (strcmp(argv[i], "-o") == 0 && i + 1 < argc)
      out = argv[++i];
    else if (strcmp(argv[i], "-d") == 0 && i + 1 < argc)
      device = argv[++i];
    else if (strcmp(argv[i], "-g") == 0 && i + 1 < argc)
      gain = atof(argv[++i]);
    else if (strcmp(argv[i], "-b") == 0)
      binary = true;
    else if (strcmp(argv[i], "-r") == 0)
      raw = true;
    else if (strcmp(argv[i], "-q") == 0)
      quiet = true;
    else if (strcmp(argv[i], "-l") == 0)
      list_sounds(), exit(0);
    else if (strcmp(argv[i], "-h") == 0 || strcmp(argv[i], "--help") == 0)
      usage(0);
    else
      usage(2);
  }

  if (i < argc) {
    for (; i < argc; i++)
      parse_text(argv[i], &codes, &n, &cap);
  } else if (stdin_is_terminal()) {
    usage(2);
  } else if (binary) {
    int c;
    while ((c = getchar()) != EOF)
      push(&codes, &n, &cap, c);
  } else {
    char line[4096];
    while (fgets(line, sizeof(line), stdin) != NULL)
      parse_text(line, &codes, &n, &cap);
  }

  if (n == 0) {
    fprintf(stderr, "sjplay: nessun codice\n");
    return 2;
  }

  int16_t *pcm = NULL;
  const size_t samples = sjr_render(codes, n, gain, &pcm);
  free(codes);
  if (pcm == NULL) {
    fprintf(stderr, "sjplay: memoria esaurita\n");
    return 1;
  }
  if (samples == 0) {
    fprintf(stderr, "sjplay: i codici non producono audio\n");
    free(pcm);
    return 1;
  }

  int rc = 0;
  if (out != NULL) {
    if (!sjr_write_wav(out, pcm, samples)) {
      fprintf(stderr, "sjplay: impossibile scrivere %s\n", out);
      rc = 1;
    }
  } else if (raw) {
    if (write_raw(pcm, samples) != 0) {
      fprintf(stderr, "sjplay: impossibile scrivere su stdout\n");
      rc = 1;
    }
  } else {
    char err[256];
    if (sjp_play(pcm, samples, device, err, sizeof(err)) != 0) {
      fprintf(stderr, "sjplay: %s\n", err);
      rc = 1;
    }
  }

  if (rc == 0 && !quiet && out != NULL)
    fprintf(stderr, "%s: %.2fs\n", out, (double)samples / SJ_SAMPLE_RATE);

  free(pcm);
  return rc;
}
