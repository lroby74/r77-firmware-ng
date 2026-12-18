#
# sjwav: trasforma codici SpeakJet in un file WAV 16 bit mono a 48 kHz
#
# Utile per provare la libreria sulla console senza ricompilare Stella:
#
#   sjwav -o /tmp/frase.wav 183 135 199
#   echo "183, 135, 199" | sjwav -o /tmp/frase.wav
#
# I codici arrivano da tools/text2speakjet del repository SpeakJet (oppure
# dall'AtariVox stesso), il WAV si ascolta con aplay o si copia sulla SD.
#

app/speakjet/compile: app/speakjet/sjwav.c app/speakjet/render.c app/speakjet/render.h lib/speakjet/libspeakjet.a
	@echo "speakjet app compile"
	cd app/speakjet && \
	$(GCC) -o sjwav sjwav.c render.c $(CFLAGS) -I../../lib/speakjet \
		../../lib/speakjet/libspeakjet.a -lm

app/speakjet/install:
	@echo "speakjet app install"
	@cp app/speakjet/sjwav $(ROOTFSDIR)/usr/bin
	@$(STRIP) $(ROOTFSDIR)/usr/bin/sjwav

app/speakjet/clean:
	@echo "speakjet app clean"
	@rm -f app/speakjet/sjwav

app/speakjet/distclean: app/speakjet/clean
	@echo "speakjet app distclean"
