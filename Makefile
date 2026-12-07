ASM = nasm
CC = gcc
LD = ld
OBJCOPY = objcopy

CC_FLAGS = -c -ffreestanding -fno-pic -fno-pie -mcmodel=kernel \
           -mno-red-zone -nostdlib -m64 -Iinclude -O2 -Wall -Wextra
LD_FLAGS = -m elf_x86_64 -T linker.ld -nostdlib

B = boot
K = kernel
D = drivers
L = lib

IMAGE = os-image.bin
KERNEL_SECTORS = 100
IMAGE_SIZE = $(shell echo $$((1 + $(KERNEL_SECTORS))))

all: $(IMAGE)

# --- Образ: загрузчик (LBA 0) + ядро (LBA 1) + дополнение нулями ---
$(IMAGE): boot.bin kernel.bin
	dd if=/dev/zero of=$(IMAGE) bs=512 count=$(IMAGE_SIZE)
	dd if=boot.bin   of=$(IMAGE) bs=512 count=1 conv=notrunc
	dd if=kernel.bin of=$(IMAGE) bs=512 seek=1  conv=notrunc
	@echo "Image size: $$(stat -c%s $(IMAGE)) bytes"

boot.bin: $B/boot.asm
	$(ASM) -f bin $B/boot.asm -o boot.bin
	@test $$(stat -c%s boot.bin) -eq 512 || (echo "boot.bin must be 512 bytes!"; exit 1)

# --- Ядро: ELF -> flat binary ---
KERNEL_OBJS = $B/kernel_entry.o $K/kernel.o $K/idt.o $K/pic.o \
              $D/keyboard.o $K/allocator.o $K/pmm.o $K/vmm.o \
              $K/gdt.o $K/proc.o $K/scheluder.o $L/string.o $L/vector.o

kernel.elf: $(KERNEL_OBJS) linker.ld
	$(LD) $(LD_FLAGS) $(KERNEL_OBJS) -o kernel.elf

kernel.bin: kernel.elf
	$(OBJCOPY) -O binary kernel.elf kernel.bin
	@echo "Kernel size: $$(stat -c%s kernel.bin) bytes"
	@test $$(stat -c%s kernel.bin) -le $$(( $(KERNEL_SECTORS) * 512 )) || \
	    (echo "ERROR: kernel.bin > $(KERNEL_SECTORS)*512 bytes. Increase KERNEL_SECTORS in boot.asm and Makefile"; exit 1)

# --- Объекты ---
$B/kernel_entry.o: $B/kernel_entry.asm $B/macros.inc
	$(ASM) -f elf64 -I $B/ $B/kernel_entry.asm -o $B/kernel_entry.o

$K/%.o: $K/%.c
	$(CC) $(CC_FLAGS) $< -o $@

$D/%.o: $D/%.c
	$(CC) $(CC_FLAGS) $< -o $@

$L/%.o: $L/%.c
	$(CC) $(CC_FLAGS) $< -o $@

run: $(IMAGE)
	qemu-system-x86_64 -drive format=raw,file=$(IMAGE) -m 1024M \
	    -no-reboot -no-shutdown -d int,cpu_reset -D qemu.log

clean:
	rm -f $(B)/*.o $(K)/*.o $(D)/*.o $(L)/*.o kernel.elf kernel.bin boot.bin $(IMAGE)
