#
# Gopher2600: l'emulatore Atari 2600 in Go, piu' gl4es per la Mali400
#
# I binari NON si compilano qui. Per compilarli servono Go, meson/ninja,
# pkgconf e la rete verso github/pypi, cioe' niente che il resto del firmware
# richieda: vedi tools/gopher2600/README.md. Questo Makefile prende quello che
# c'e' gia' in bin/gopher2600/armhf/ e lo mette nel rootfs, e se non c'e' salta
# il passo senza far fallire la build. Cosi' la build "standard" resta identica
# a prima e chi vuole l'emulatore fa:
#
#   ./tools/gopher2600/build.sh --gl21     # una volta
#   make                                   # e finisce in /usr/bin
#
# Nel rootfs finiscono tre cose:
#
#   /usr/bin/gopher2600          renderer GL 3.2 core: su questa GPU non parte
#   /usr/bin/gopher2600-gl21     renderer GL 2.1 via gl4es: e' questo da provare
#   /usr/lib/gopher2600/libGL.so.1   gl4es (OpenGL 2.1 -> OpenGL ES 2.0)
#   /usr/bin/gopher2600-gl4es    script che imposta l'ambiente e lancia il -gl21
#
# libGL sta in /usr/lib/gopher2600 e non in /lib di proposito: nessun altro
# programma del firmware la usa, e non vogliamo che ci finisca per sbaglio un
# libGL desktop al posto di quella della Mali.
#

GOFER_BIN:=bin/gopher2600/armhf
GOFER_LIB:=toolchain/gl4es/lib/libGL.so.1

app/gopher2600/compile:
	@echo "gopher2600 app compile"
	@if [ ! -x $(GOFER_BIN)/gopher2600 ]; then \
		echo "   salto: manca $(GOFER_BIN)/gopher2600"; \
		echo "   per averlo: ./tools/gopher2600/build.sh --gl21"; \
	else \
		install -m 0755 $(GOFER_BIN)/gopher2600 $(ROOTFSDIR)/usr/bin/gopher2600; \
		echo "   /usr/bin/gopher2600"; \
	fi
	@if [ -x $(GOFER_BIN)/gopher2600-gl21 ] && [ -f $(GOFER_LIB) ]; then \
		install -m 0755 $(GOFER_BIN)/gopher2600-gl21 \
			$(ROOTFSDIR)/usr/bin/gopher2600-gl21; \
		mkdir -p $(ROOTFSDIR)/usr/lib/gopher2600; \
		install -m 0644 $(GOFER_LIB) $(ROOTFSDIR)/usr/lib/gopher2600/libGL.so.1; \
		install -m 0755 app/gopher2600/gopher2600-gl4es \
			$(ROOTFSDIR)/usr/bin/gopher2600-gl4es; \
		echo "   /usr/bin/gopher2600-gl21 + /usr/lib/gopher2600/libGL.so.1 (gl4es)"; \
		echo "   /usr/bin/gopher2600-gl4es (provalo con: gopher2600-gl4es)"; \
	elif [ -x $(GOFER_BIN)/gopher2600-gl21 ]; then \
		echo "   gl21: manca $(GOFER_LIB) (gl4es), salto la variante per la Mali"; \
	fi

app/gopher2600/install: app/gopher2600/compile

app/gopher2600/clean:
	@echo "gopher2600 app clean"
	@rm -f $(ROOTFSDIR)/usr/bin/gopher2600 $(ROOTFSDIR)/usr/bin/gopher2600-gl21 \
		$(ROOTFSDIR)/usr/bin/gopher2600-gl4es
	@rm -rf $(ROOTFSDIR)/usr/lib/gopher2600
