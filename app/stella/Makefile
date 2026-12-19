STELLA_CONFIG:=app/stella/stella/config.mak

stella:

app/stella/compile:
ifeq (,$(wildcard $(STELLA_CONFIG)))
	cp app/stella/config/config.mak $(STELLA_CONFIG)
endif
	touch $(STELLA_CONFIG)
	@if git -C app/stella/stella apply --check ../atarivox-auto.patch 2>/dev/null; then git -C app/stella/stella apply ../atarivox-auto.patch; elif git -C app/stella/stella apply --reverse --check ../atarivox-auto.patch 2>/dev/null; then true; else echo "AtariVox Auto patch does not apply cleanly" >&2; exit 1; fi
	$(GCC13_TOOLCHAIN)/bin/arm-none-linux-gnueabihf-gcc --sysroot=$(OLD_SYSROOT) -march=armv7-a -mtune=cortex-a7 -mfpu=neon-vfpv4 -ffile-prefix-map=$(TOPDIR)=. -c app/stella/glibc-shim.c -o app/stella/glibc-shim.o
	make -j$(CORES) -C ./app/stella/stella/ $(STELLA_BINARY)
	make app/stella/install

app/stella/install:
	mkdir -p $(BUILDDIR)/usr/bin $(ROOTFSDIR)/usr/bin
	cp app/stella/stella/$(STELLA_BINARY) $(BUILDDIR)/usr/bin/stella
	cp app/stella/stella/$(STELLA_BINARY) $(ROOTFSDIR)/usr/bin/stella
	$(STRIP) $(ROOTFSDIR)/usr/bin/stella

app/stella/menuconfig:

app/stella/clean:
ifeq (,$(wildcard $(STELLA_CONFIG)))
	cp app/stella/config/config.mak $(STELLA_CONFIG)
endif
	touch $(STELLA_CONFIG)
	make -C ./app/stella/stella/ clean

app/stella/distclean:
ifeq (,$(wildcard $(STELLA_CONFIG)))
	cp app/stella/config/config.mak $(STELLA_CONFIG)
endif
	touch $(STELLA_CONFIG)
	make -C ./app/stella/stella/ distclean
