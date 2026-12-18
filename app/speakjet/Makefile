#
# Strumenti SpeakJet per la console
#
#   sjplay: pronuncia i codici SpeakJet sull'altoparlante (ALSA via dlopen)
#   sjwav:  li rende in un file WAV, senza toccare la scheda audio
#
# I codici sono i byte che un Atari 2600 manderebbe alla cartuccia AtariVox:
#
#   sjplay 183 7 159 146 164 4
#   echo "183, 7, 159, 146, 164, 4" | sjplay
#   sjplay -l                      # nomi dei suoni 128-254
#   sjplay -o /tmp/frase.wav 183 7 159 146 164 4
#
# sjplay carica libasound a runtime, quindi non va linkato con -lasound: basta
# che il rootfs abbia /lib/libasound.so.2, che ci mette lib/alsa.
#
# Per un binario autonomo (senza la toolchain del firmware) vedere
# app/speakjet/build-standalone.sh: costruisce sjplay anche per armhf con zig.
#

SPEAKJET_TOOLS:=app/speakjet/sjwav app/speakjet/sjplay

app/speakjet/compile: app/speakjet/sjwav.c app/speakjet/sjplay.c \
		app/speakjet/render.c app/speakjet/render.h \
		app/speakjet/play.c app/speakjet/play.h \
		lib/speakjet/libspeakjet.a
	@echo "speakjet app compile"
	cd app/speakjet && \
	$(GCC) -o sjwav sjwav.c render.c $(CFLAGS) -I../../lib/speakjet \
		../../lib/speakjet/libspeakjet.a -lm
	cd app/speakjet && \
	$(GCC) -o sjplay sjplay.c render.c play.c $(CFLAGS) -I../../lib/speakjet \
		../../lib/speakjet/libspeakjet.a -lm -ldl

app/speakjet/install:
	@echo "speakjet app install"
	@cp app/speakjet/sjwav app/speakjet/sjplay $(ROOTFSDIR)/usr/bin
	@$(STRIP) $(ROOTFSDIR)/usr/bin/sjwav $(ROOTFSDIR)/usr/bin/sjplay

app/speakjet/clean:
	@echo "speakjet app clean"
	@rm -f $(SPEAKJET_TOOLS)

app/speakjet/distclean: app/speakjet/clean
	@echo "speakjet app distclean"
	@rm -rf bin/speakjet
