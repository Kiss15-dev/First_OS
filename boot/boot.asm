[org 0x7c00]

KERNEL_OFFSET   equ 0x10000
KERNEL_SECTORS  equ 100
CHUNK_SECTORS   equ 32

; Таблицы страниц размещаем с 0x100000 (1 МБ) — выше VGA/BIOS
PML4_ADDR       equ 0x100000
PDPT_ADDR       equ 0x101000
PD_ADDR         equ 0x102000
PT_ADDR         equ 0x103000

[bits 16]
start:
    mov [boot_drive], dl

    xor ax, ax
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 0x7c00

    cli

    ; ------------------------------------------------------------------
    ; Чтение ядра с диска порциями
    ; ------------------------------------------------------------------
    mov word  [dap_count],   CHUNK_SECTORS
    mov word  [dap_offset],  0x0000
    mov word  [dap_segment], 0x1000
    mov dword [dap_lba_lo],  1
    mov dword [dap_lba_hi],  0

    mov cx, KERNEL_SECTORS
.read_loop:
    cmp cx, CHUNK_SECTORS
    jae .full_chunk
    mov [dap_count], cx
    jmp .do_read
.full_chunk:
    mov word [dap_count], CHUNK_SECTORS
.do_read:
    mov ah, 0x42
    mov dl, [boot_drive]
    mov si, dap
    int 0x13
    jc disk_error

    mov ax, [dap_count]
    add dword [dap_lba_lo], eax
    adc dword [dap_lba_hi], 0

    shl ax, 5
    add [dap_segment], ax

    sub cx, [dap_count]
    jnz .read_loop

    ; ------------------------------------------------------------------
    ; A20
    ; ------------------------------------------------------------------
    in  al, 0x92
    and al, 0xFE
    or  al, 0x02
    out 0x92, al

    ; ------------------------------------------------------------------
    ; Protected Mode
    ; ------------------------------------------------------------------
    cli
    lgdt [gdt_descriptor]

    mov eax, cr0
    or  eax, 0x1
    mov cr0, eax

    jmp PM_CODE_SEG:init_pm

disk_error:
    mov si, msg_disk_error
.print:
    lodsb
    test al, al
    jz .hang
    mov ah, 0x0E
    mov bx, 0x0007
    int 0x10
    jmp .print
.hang:
    cli
    hlt
    jmp $

boot_drive      db 0
msg_disk_error  db "Disk read error!", 0

align 4
dap:
    db 0x10
    db 0x00
dap_count:
    dw CHUNK_SECTORS
dap_offset:
    dw 0x0000
dap_segment:
    dw 0x1000
dap_lba_lo:
    dd 1
dap_lba_hi:
    dd 0

; ======================================================================
[bits 32]
init_pm:
    mov ax, DATA_SEG
    mov ds, ax
    mov ss, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov esp, 0x500000
    mov ebp, esp

    ; ------------------------------------------------------------------
    ; Очистка области под таблицы страниц: 0x100000 .. 0x100000+515*4096
    ; = 0x100000 .. 0x303000. VGA (0xB8000) НЕ задевается.
    ; ------------------------------------------------------------------
    mov edi, PML4_ADDR
    xor eax, eax
    mov ecx, 515 * 1024
    rep stosd

    ; ------------------------------------------------------------------
    ; 1. PML4 (0x100000)
    ; ------------------------------------------------------------------
    mov dword [PML4_ADDR],           PDPT_ADDR | 0x03
    mov dword [PML4_ADDR + 4],       0
    mov dword [PML4_ADDR + 511*8],   PDPT_ADDR | 0x03
    mov dword [PML4_ADDR + 511*8+4], 0

    ; ------------------------------------------------------------------
    ; 2. PDPT (0x101000)
    ; ------------------------------------------------------------------
    mov dword [PDPT_ADDR],           PD_ADDR | 0x03
    mov dword [PDPT_ADDR + 4],       0
    mov dword [PDPT_ADDR + 510*8],   PD_ADDR | 0x03
    mov dword [PDPT_ADDR + 510*8+4], 0

    ; ------------------------------------------------------------------
    ; 3. PD (0x102000) — 512 записей по 2 МБ
    ; ------------------------------------------------------------------
    mov edi, PD_ADDR
    mov ebx, PT_ADDR | 0x03
    mov ecx, 512
.loop_fill_pd:
    mov dword [edi],     ebx
    mov dword [edi + 4], 0
    add ebx, 4096
    add edi, 8
    loop .loop_fill_pd

    ; ------------------------------------------------------------------
    ; 4. PT (0x103000) — 512*512 записей по 4 КБ = 1 ГБ
    ; ------------------------------------------------------------------
    mov edi, PT_ADDR
    mov ebx, 0x00000003
    mov ecx, 512 * 512
.loop_fill_pt:
    mov dword [edi],     ebx
    mov dword [edi + 4], 0
    add ebx, 4096
    add edi, 8
    loop .loop_fill_pt

    ; ------------------------------------------------------------------
    ; PAE
    ; ------------------------------------------------------------------
    mov eax, cr4
    or  eax, 1 << 5
    mov cr4, eax

    ; ------------------------------------------------------------------
    ; Long Mode EFER
    ; ------------------------------------------------------------------
    mov ecx, 0xC0000080
    rdmsr
    or  eax, 1 << 8
    wrmsr

    ; ------------------------------------------------------------------
    ; CR3 + paging
    ; ------------------------------------------------------------------
    mov eax, PML4_ADDR
    mov cr3, eax

    mov eax, cr0
    or  eax, 1 << 31
    mov cr0, eax

    jmp LM_CODE_SEG:init_lm

; ======================================================================
[bits 64]
init_lm:
    mov ax, DATA_SEG
    mov ds, ax
    mov es, ax
    mov ss, ax

    mov rsp, 0xFFFFFFFF80500000
    mov rbp, rsp

    mov rbx, 0xFFFFFFFF80000000 + KERNEL_OFFSET
    jmp rbx

; ======================================================================
align 8
gdt_start:
    dq 0x0

gdt_pm_code:
    dw 0xFFFF
    dw 0x0000
    db 0x00
    db 10011010b
    db 11001111b
    db 0x00

gdt_data:
    dw 0xFFFF
    dw 0x0000
    db 0x00
    db 10010010b
    db 11001111b
    db 0x00

gdt_lm_code:
    dw 0xFFFF
    dw 0x0000
    db 0x00
    db 10011010b
    db 00101111b
    db 0x00

gdt_end:

gdt_descriptor:
    dw gdt_end - gdt_start - 1
    dd gdt_start

PM_CODE_SEG equ gdt_pm_code - gdt_start
DATA_SEG    equ gdt_data    - gdt_start
LM_CODE_SEG equ gdt_lm_code - gdt_start

times 510 - ($ - $$) db 0
dw 0xaa55
