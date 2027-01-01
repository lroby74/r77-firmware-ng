#VERSION:=OrangePiH3_uboot
KERNEL_CONFIG:=$(OUTDIR)/kernel/.config

kernel:
	@echo "kernel config"

kernel/armbian-linux/compile:
	@echo "kernel compile"
	@mkdir -p $(OUTDIR)/kernel
	@# The configuration is copied when there is none, and again whenever the one in
	@# this repository has changed (config.used is the one it comes from)
	@{ test -f $(KERNEL_CONFIG) && \
	   cmp -s kernel/armbian-linux/config/config $(OUTDIR)/kernel/config.used; } || { \
		echo "create kernel .config"; \
		cp kernel/armbian-linux/config/config $(KERNEL_CONFIG) && \
		cp kernel/armbian-linux/config/config $(OUTDIR)/kernel/config.used; \
	}
	@ln -fs ../rootfs.cpio.lzma $(OUTDIR)/kernel
	@mkdir -p $(OUTDIR)/kernel/arch/arm/mach-sunxi/power/brom/
	@ln -fs $(TOPDIR)/kernel/armbian-linux/linux-3.4.113/arch/arm/mach-sunxi/power/brom/sun8i_brom_scatter.scat $(OUTDIR)/kernel/arch/arm/mach-sunxi/power/brom/sun8i_brom_scatter.scat
	@ln -fs $(TOPDIR)/kernel/armbian-linux/linux-3.4.113/arch/arm/mach-sunxi/power/brom/gen_check_code $(OUTDIR)/kernel/arch/arm/mach-sunxi/power/brom/gen_check_code
	@mkdir -p $(OUTDIR)/kernel/drivers/arisc/binary/
	@ln -fs $(TOPDIR)/kernel/armbian-linux/linux-3.4.113/drivers/arisc/binary/arisc_sun8iw7p1.bin $(OUTDIR)/kernel/drivers/arisc/binary/arisc_sun8iw7p1.bin
	@ln -fs $(OUTDIR)/kernel/arch/arm/boot/uImage $(OUTDIR)/uImage
	@echo "Compiling kernel"
	cd kernel/armbian-linux/linux-3.4.113/ && \
	make -j$(CORES) O=$(OUTDIR)/kernel/ ARCH=arm CROSS_COMPILE=${CROSS_COMPILE} KCFLAGS="-Wno-attributes -ffile-prefix-map=$(TOPDIR)=." uImage V=$(VERBOSE)
	@# The U-Boot that is on the cards refuses a kernel larger than 8 MiB
	@# (CONFIG_SYS_BOOTM_LEN): it says so on the serial port and starts again, for
	@# ever, with a black screen. 64 bytes are the header.
	@size=$$(wc -c < $(OUTDIR)/kernel/arch/arm/boot/uImage); \
	echo "uImage: $$size bytes, $$((8388672 - size)) to spare"; \
	test $$size -le 8388672 || { echo "uImage is too large for U-Boot" >&2; exit 1; }

kernel/armbian-linux/menuconfig:
	@echo "kernel menuconfig"
	cd kernel/armbian-linux/linux-3.4.113/ && \
	make O=$(OUTDIR)/kernel/ ARCH=arm CROSS_COMPILE=${CROSS_COMPILE} menuconfig

kernel/armbian-linux/modules:
	@echo "kernel modules"
	cd kernel/armbian-linux/linux-3.4.113/ && \
	make -j$(CORES) O=$(OUTDIR)/kernel/ ARCH=arm CROSS_COMPILE=${CROSS_COMPILE} modules
	cd kernel/armbian-linux/linux-3.4.113/ && \
	make -j$(CORES) O=$(OUTDIR)/kernel/ ARCH=arm CROSS_COMPILE=$(CROSS_COMPILE) -C modules/mali LICHEE_MODE_DIR=$(OUTDIR)/kernel/out LICHEE_KDIR=$(TOPDIR)/kernel/armbian-linux/linux-3.4.113/ LICHEE_PLATFORM=linux

kernel/armbian-linux/clean:
	@echo "kernel clean"
	cd kernel/armbian-linux/linux-3.4.113/ && \
	make O=$(OUTDIR)/kernel/ ARCH=arm CROSS_COMPILE=${CROSS_COMPILE} clean

kernel/armbian-linux/install:
	@echo "install kernel"
#	@cp $(OUTDIR)/kernel/arch/arm/boot/uImage $(OUTDIR)

kernel/armbian-linux/distclean:
	@echo "kernel distclean"
	cd kernel/armbian-linux/linux-3.4.113/ && \
	make O=$(OUTDIR)/kernel/ ARCH=arm CROSS_COMPILE=${CROSS_COMPILE} mrproper
