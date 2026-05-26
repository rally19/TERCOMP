; =====================================================================
; TERCOMP External Program - hello.asm
; =====================================================================
[bits 16]
[org 0x0000]                ; Loaded at 0x1000:0000 (offset 0)

start:
    ; Reset segments to program segment (CS is 0x1000)
    mov ax, cs
    mov ds, ax
    mov es, ax

    ; Print greeting message
    mov si, greeting_msg
    call print_string

    ; Wait for any keypress before exiting
    mov si, wait_msg
    call print_string

    mov ah, 0x00
    int 0x16                ; BIOS Keyboard Service

    ; Print exit message
    mov si, exit_msg
    call print_string

    ; Return to kernel shell using Far Return
    retf

; ---------------------------------------------------------------------
; Helper: Print String
; ---------------------------------------------------------------------
print_string:
    push ax
    push bx
.loop:
    lodsb
    or al, al
    jz .done
    mov ah, 0x0E
    mov bh, 0
    mov bl, 0x0A            ; Light Green color in standard VGA
    int 0x10
    jmp .loop
.done:
    pop bx
    pop ax
    ret

; ---------------------------------------------------------------------
; Data
; ---------------------------------------------------------------------
greeting_msg db "==================================================", 0x0D, 0x0A
             db "   HELLO FROM USER SPACE!                         ", 0x0D, 0x0A
             db "   This program was loaded from disk into memory  ", 0x0D, 0x0A
             db "   at segment 0x1000 by the TERCOMP kernel.       ", 0x0D, 0x0A
             db "==================================================", 0x0D, 0x0A, 0
wait_msg     db "Press any key to return to shell...", 0x0D, 0x0A, 0
exit_msg     db "Exiting program. Returning to TERCOMP...", 0x0D, 0x0A, 0x0D, 0x0A, 0
