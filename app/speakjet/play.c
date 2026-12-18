/*
 * This file is part of the RetroN 77 HD firmware.
 * SPDX-License-Identifier: MIT
 */

/*
 * play: riproduzione dei campioni su ALSA senza dipendere da libasound in fase
 * di link.
 *
 * L'immagine del firmware ha gia' /lib/libasound.so.2 (lo compila lib/alsa per
 * SDL2 e per Stella), quindi il binario la carica a runtime con dlopen: cosi'
 * resta un eseguibile indipendente, compilabile in un sandbox senza header ne'
 * libreria ALSA per ARM. Se la libreria o il dispositivo non ci sono, si dice
 * perche' e si suggerisce -o (file WAV).
 *
 * Le firme qui sotto sono il sottoinsieme di cui si ha bisogno; i valori degli
 * enum fanno parte dell'ABI di alsa-lib (pcm.h) e non sono cambiati dalla 0.9.
 */

#include "play.h"

#include <dlfcn.h>
#include <stdio.h>
#include <string.h>

typedef struct _snd_pcm snd_pcm_t;

enum { STREAM_PLAYBACK = 0 };        /* snd_pcm_stream_t */
enum { FORMAT_S16_LE = 2 };          /* snd_pcm_format_t */
enum { ACCESS_RW_INTERLEAVED = 3 };  /* snd_pcm_access_t */

#define EALSA_PIPE (-32) /* -EPIPE: underrun */

typedef int (*fn_open)(snd_pcm_t **, const char *, int, int);
typedef int (*fn_set_params)(snd_pcm_t *, int, int, unsigned, unsigned, int,
                             unsigned);
typedef long (*fn_writei)(snd_pcm_t *, const void *, unsigned long);
typedef int (*fn_handle)(snd_pcm_t *);
typedef const char *(*fn_strerror)(int);

typedef struct alsa {
  void *dl;
  fn_open open;
  fn_set_params set_params;
  fn_writei writei;
  fn_handle prepare, drain, close;
  fn_strerror strerror;
} alsa;

static int alsa_load(alsa *a) {
  static const char *const paths[] = {"libasound.so.2",
                                      "/lib/libasound.so.2",
                                      "/usr/lib/libasound.so.2",
                                      "libasound.so", NULL};
  memset(a, 0, sizeof(*a));

  for (int i = 0; paths[i] != NULL && a->dl == NULL; i++)
    a->dl = dlopen(paths[i], RTLD_NOW | RTLD_LOCAL);
  if (a->dl == NULL)
    return -1;

  *(void **)&a->open = dlsym(a->dl, "snd_pcm_open");
  *(void **)&a->set_params = dlsym(a->dl, "snd_pcm_set_params");
  *(void **)&a->writei = dlsym(a->dl, "snd_pcm_writei");
  *(void **)&a->prepare = dlsym(a->dl, "snd_pcm_prepare");
  *(void **)&a->drain = dlsym(a->dl, "snd_pcm_drain");
  *(void **)&a->close = dlsym(a->dl, "snd_pcm_close");
  *(void **)&a->strerror = dlsym(a->dl, "snd_strerror");
  if (!a->open || !a->set_params || !a->writei || !a->prepare || !a->drain ||
      !a->close)
    return -1;
  return 0;
}

static const char *alsa_error(const alsa *a, int err, char *buf, size_t len) {
  if (a->strerror != NULL) {
    const char *s = a->strerror(err);
    if (s != NULL) {
      snprintf(buf, len, "%s", s);
      return buf;
    }
  }
  snprintf(buf, len, "errore ALSA %d", err);
  return buf;
}

/* apre un dispositivo e lo configura: stereo 48 kHz S16_LE, con la conversione
 * di formato a carico del plugin di ALSA (soft_resample, 100 ms di latenza) */
static int alsa_open_dev(const alsa *a, const char *dev, snd_pcm_t **pcm,
                         char *err, size_t errlen) {
  int rc = a->open(pcm, dev, STREAM_PLAYBACK, 0 /* blocking */);
  if (rc < 0) {
    char b[160];
    snprintf(err, errlen, "apertura di \"%s\": %s", dev,
             alsa_error(a, rc, b, sizeof(b)));
    return rc;
  }

  rc = a->set_params(*pcm, FORMAT_S16_LE, ACCESS_RW_INTERLEAVED, 2, 48000, 1,
                     100000);
  if (rc < 0) {
    char b[160];
    snprintf(err, errlen, "configurazione di \"%s\": %s", dev,
             alsa_error(a, rc, b, sizeof(b)));
    a->close(*pcm);
    *pcm = NULL;
  }
  return rc;
}

int sjp_play(const int16_t *mono, size_t n, const char *device, char *err,
             size_t errlen) {
  /* "default" passa dal plugin plug (converte da solo); gli altri due sono la
   * scorciatoia quando /usr/share/alsa/alsa.conf non c'e' o e' diverso */
  static const char *const fallbacks[] = {"default", "plughw:0,0", "hw:0,0",
                                          NULL};
  enum { BLOCK = 2048 };
  int16_t stereo[BLOCK * 2];
  alsa a;
  snd_pcm_t *pcm = NULL;
  char why[160] = "nessun dispositivo provato";

  if (alsa_load(&a) != 0) {
    const char *e = dlerror();
    snprintf(err, errlen,
             "libasound non caricabile (%s): serve /lib/libasound.so.2, che "
             "l'immagine del firmware ha; in alternativa -o scrive un WAV",
             e != NULL ? e : "dlopen");
    return -1;
  }

  if (device != NULL && *device) {
    alsa_open_dev(&a, device, &pcm, why, sizeof(why));
  } else {
    for (int i = 0; fallbacks[i] != NULL && pcm == NULL; i++)
      alsa_open_dev(&a, fallbacks[i], &pcm, why, sizeof(why));
  }
  if (pcm == NULL) {
    snprintf(err, errlen, "%s", why);
    a.close(pcm); /* no-op su NULL, per sicurezza */
    dlclose(a.dl);
    return -1;
  }

  size_t off = 0;
  while (off < n) {
    size_t frames = n - off;
    if (frames > BLOCK)
      frames = BLOCK;
    for (size_t i = 0; i < frames; i++)
      stereo[i * 2] = stereo[i * 2 + 1] = mono[off + i];

    long w = a.writei(pcm, stereo, (unsigned long)frames);
    if (w == EALSA_PIPE) {
      a.prepare(pcm); /* underrun: riprepara e riscrive lo stesso blocco */
      continue;
    }
    if (w < 0) {
      char b[160];
      snprintf(err, errlen, "scrittura su ALSA: %s",
               alsa_error(&a, (int)w, b, sizeof(b)));
      a.close(pcm);
      dlclose(a.dl);
      return -1;
    }
    off += (size_t)w;
  }

  a.drain(pcm);
  a.close(pcm);
  dlclose(a.dl);
  return 0;
}
