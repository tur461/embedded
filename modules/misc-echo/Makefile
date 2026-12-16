obj-m += misc-echo.o
KDIR ?= $(HOME)/works/embedded/rpi-linux
all:
	$(MAKE) -C $(KDIR) ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- M=$(CURDIR) modules
clean:
	$(MAKE) -C $(KDIR) ARCH=arm64 M=$(CURDIR) clean
