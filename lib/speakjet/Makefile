#
# libspeakjet: emulazione del chip vocale SpeakJet (AtariVox)
#
# Sorgenti presi da https://github.com/lroby74/SpeakJet (v0.5.10,
# commit 5e00b801e8ddbf0ebf6e8d858f0cc2a61dace930), licenza MIT.
# speakjet_tables.c viene incluso da speakjet.c, quindi non si compila a parte.
#
# Il risultato e' un archivio statico: chi lo usa (per esempio una build di
# Stella con il supporto AtariVox) lo linka con "-lspeakjet -lm".
#

SPEAKJET_SRC:=lib/speakjet/speakjet.c lib/speakjet/speakjet_tables.c
SPEAKJET_HDR:=lib/speakjet/speakjet.h
SPEAKJET_LIB:=lib/speakjet/libspeakjet.a
SPEAKJET_OBJ:=lib/speakjet/speakjet.o

# -ffp-contract=off: la libreria e' tarata per avere gli stessi campioni su
# tutte le macchine; lasciare che il compilatore fonda mul+add (FMA) cambia il
# risultato in virgola mobile.
SPEAKJET_CFLAGS:=-std=c99 -ffp-contract=off -fno-fast-math

speakjet:
	@echo "speakjet config"

$(SPEAKJET_LIB): $(SPEAKJET_SRC) $(SPEAKJET_HDR)
	@echo "speakjet compile"
	$(GCC) $(CFLAGS) $(SPEAKJET_CFLAGS) -Ilib/speakjet -c lib/speakjet/speakjet.c -o $(SPEAKJET_OBJ)
	$(AR) rcs $(SPEAKJET_LIB) $(SPEAKJET_OBJ)

lib/speakjet/compile: $(SPEAKJET_LIB)

lib/speakjet/menuconfig:
	@echo "speakjet menuconfig"

lib/speakjet/install:
	@echo "speakjet install"
	@mkdir -p $(ROOTFSDIR)/usr/lib $(ROOTFSDIR)/usr/include
	@cp $(SPEAKJET_LIB) $(ROOTFSDIR)/usr/lib
	@cp $(SPEAKJET_HDR) $(ROOTFSDIR)/usr/include

lib/speakjet/clean:
	@echo "speakjet clean"
	@rm -f $(SPEAKJET_OBJ) $(SPEAKJET_LIB)

lib/speakjet/distclean: lib/speakjet/clean
	@echo "speakjet distclean"
