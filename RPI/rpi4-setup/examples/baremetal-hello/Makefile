CROSS ?= aarch64-linux-gnu-
CFLAGS = -O2 -Wall -ffreestanding -nostdlib -mgeneral-regs-only -mcpu=cortex-a72

all: kernel8.bin

start.o: start.S
	$(CROSS)gcc $(CFLAGS) -c $< -o $@
main.o: main.c
	$(CROSS)gcc $(CFLAGS) -c $< -o $@
kernel8.elf: start.o main.o link.ld
	$(CROSS)ld -nostdlib -T link.ld start.o main.o -o $@
kernel8.bin: kernel8.elf
	$(CROSS)objcopy -O binary $< $@

# copy into the live TFTP root so U-Boot can `tftpboot ${kernel_addr_r} baremetal.bin; booti ${kernel_addr_r} - ${fdt_addr}`
install: kernel8.bin
	sudo install -m 644 kernel8.bin /srv/rpi4/tftp/baremetal.bin
clean:
	rm -f *.o *.elf *.bin
