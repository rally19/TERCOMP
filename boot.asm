; =====================================================================
; TERCOMP Bootloader (Stage 1) - boot.asm
; =====================================================================
[bits 16]
[org 0x7C00]

; Memory Location for Kernel
KERNEL_SEG  equ 0x0800      ; Segment 0x0800 (physical 0x8000)
KERNEL_OFF  equ 0x0000      ; Offset 0x0000

start:
    ; Reset segments and stack
    cli                     ; Disable interrupts
    xor ax, ax
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 0x7C00          ; Stack grows down from bootloader
    sti                     ; Enable interrupts

    ; Save boot drive number passed by BIOS in DL
    mov [boot_drive], dl

    ; Print greeting
    mov si, boot_msg
    call print_string

    ; Load kernel from disk
    mov si, load_msg
    call print_string

    ; BIOS Read Sectors: INT 13h, AH=02h
    mov ax, KERNEL_SEG
    mov es, ax              ; ES = KERNEL_SEG
    xor bx, bx              ; ES:BX = 0x0800:0000 (0x8000)

    mov ah, 0x02            ; BIOS Read Sectors function
    mov al, 16              ; Number of sectors to read (16 sectors = 8192 bytes)
    mov ch, 0               ; Cylinder 0
    mov cl, 2               ; Sector 2 (Sector 1 is this bootloader)
    mov dh, 0               ; Head 0
    mov dl, [boot_drive]    ; Use the boot drive BIOS gave us
    int 0x13                ; Call BIOS interrupt

    jc disk_error           ; If Carry Flag (CF) is set, there was an error

    ; Print success
    mov si, run_msg
    call print_string

    ; Jump to Kernel (Far jump to KERNEL_SEG:KERNEL_OFF)
    mov dl, [boot_drive]    ; Pass boot drive in DL
    jmp KERNEL_SEG:KERNEL_OFF

disk_error:
    mov si, error_msg
    call print_string
    cli
    hlt                     ; Halt the CPU

; ---------------------------------------------------------------------
; Helper: Print string using BIOS INT 10h, AH=0Eh (Teletype Output)
; SI = points to null-terminated string
; ---------------------------------------------------------------------
print_string:
    push ax
    push bx
.loop:
    lodsb                   ; Load byte from DS:SI into AL and increment SI
    or al, al               ; Check if AL is 0 (null terminator)
    jz .done
    mov ah, 0x0E            ; Teletype output
    mov bh, 0               ; Page 0
    mov bl, 0x07            ; Light grey text color
    int 0x10                ; BIOS Video Interrupt
    jmp .loop
.done:
    pop bx
    pop ax
    ret

; ---------------------------------------------------------------------
; Data
; ---------------------------------------------------------------------
boot_drive  db 0
boot_msg    db "TERCOMP Bootloader v1.0.0 Loading...", 0x0D, 0x0A, 0
load_msg    db "Reading Kernel sectors...", 0x0D, 0x0A, 0
run_msg     db "Jumping to Kernel...", 0x0D, 0x0A, 0
error_msg   db "DISK READ ERROR! Boot halted.", 0x0D, 0x0A, 0

; Pad boot sector to 446 bytes for partition table
times 446-($-$$) db 0

; MBR Partition Table (64 bytes total)
; Partition 1 (Drive C:) - 16 bytes
db 0x80 ; Bootable
db 0x00 ; Start Head
db 0x12 ; Start Sector 18
db 0x00 ; Start Cylinder 0
db 0x1F ; Partition Type (custom TerFS)
db 0x01 ; End Head
db 0x0C ; End Sector 12
db 0x27 ; End Cylinder 39
dd 17   ; Start LBA
dd 1399 ; Total Sectors (699.5 KB)

; Partition 2 (Drive D:) - 16 bytes
db 0x00 ; Non-bootable
db 0x01 ; Start Head
db 0x0D ; Start Sector 13
db 0x27 ; Start Cylinder 39
db 0x1F ; Partition Type (custom TerFS)
db 0x01 ; End Head
db 0x09 ; End Sector 9
db 0x4F ; End Cylinder 79
dd 1416 ; Start LBA
dd 1440 ; Total Sectors (720 KB)

; Partition entries 3 and 4 (empty)
times 32 db 0

; Signature (2 bytes)
dw 0xAA55
