; =====================================================================
; TERCOMP Kernel (Stage 2) - kernel.asm
; =====================================================================
[bits 16]
[org 0x0000]                ; Loaded at 0x0800:0000 (offset 0)

_start:
    ; Setup segments to match CS (0x0800)
    mov ax, cs
    mov ds, ax
    mov es, ax

    ; Save boot drive passed by bootloader in DL
    mov [boot_drive], dl

    ; Query drive geometry for CHS translation
    call query_geometry
    
    ; Setup kernel stack (0x8000:0xFFFF)
    mov ax, 0x9000          ; Put stack segment safely above kernel
    mov ss, ax
    mov sp, 0xFFFE          ; Set stack pointer to top of segment

    ; Clear screen
    call clear_screen

    ; Print welcome banner
    mov si, welcome_msg
    call print_string

shell_loop:
    ; Print prompt
    mov si, prompt_msg
    call print_string

    ; Read command line input
    call read_line

    ; If command buffer is empty, loop back
    mov si, cmd_buffer
    cmp byte [si], 0
    je shell_loop

    ; Parse and execute command
    call execute_command
    jmp shell_loop

; ---------------------------------------------------------------------
; Command: Read Line
; Reads keyboard input into cmd_buffer, echoes to screen.
; ---------------------------------------------------------------------
read_line:
    push ax
    push di
    mov di, cmd_buffer
    xor cx, cx              ; Characters counter

.read_char:
    mov ah, 0x00            ; BIOS Read Key
    int 0x16                ; Key ASCII in AL, scan code in AH

    cmp al, 0x0D            ; Enter key?
    je .enter_pressed

    cmp al, 0x08            ; Backspace?
    je .backspace_pressed

    ; Check printable ASCII range [32, 126]
    cmp al, 32
    jl .read_char
    cmp al, 126
    jg .read_char

    ; Check buffer overflow (max 63 characters + null)
    cmp cx, 63
    jae .read_char

    ; Store and print
    stosb                   ; Store AL at ES:DI, increments DI
    inc cx
    mov ah, 0x0E            ; Print key
    mov bh, 0
    int 0x10
    jmp .read_char

.backspace_pressed:
    jcxz .read_char         ; If buffer is empty, do nothing
    dec di                  ; Move pointer back
    dec cx                  ; Decrement length
    mov byte [di], 0        ; Null out the character
    
    ; Erase from screen (backspace, space, backspace)
    mov ah, 0x0E
    mov al, 0x08
    int 0x10
    mov al, ' '
    int 0x10
    mov al, 0x08
    int 0x10
    jmp .read_char

.enter_pressed:
    mov byte [di], 0        ; Null terminate command string
    ; Print newline
    mov si, newline
    call print_string
    pop di
    pop ax
    ret

; ---------------------------------------------------------------------
; Helper: Clear screen
; ---------------------------------------------------------------------
clear_screen:
    push ax
    push bx
    push cx
    push dx
    mov ax, 0x0600          ; Scroll window up
    mov bh, 0x07            ; Attribute: Light grey on Black
    xor cx, cx              ; Top-left (0,0)
    mov dx, 0x194F          ; Bottom-right (25,79)
    int 0x10                ; BIOS Video Interrupt

    ; Move cursor to (0,0)
    mov ah, 0x02
    mov bh, 0
    xor dx, dx
    int 0x10
    pop dx
    pop cx
    pop bx
    pop ax
    ret

; ---------------------------------------------------------------------
; Helper: Print String
; SI = Null-terminated string address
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
    mov bl, 0x07
    int 0x10
    jmp .loop
.done:
    pop bx
    pop ax
    ret

; ---------------------------------------------------------------------
; Command Parser and Executor
; ---------------------------------------------------------------------
execute_command:
    push ax
    push bx
    push si
    push di

    ; Find first word (command name)
    mov si, cmd_buffer
    call get_first_word     ; Copies first word to cmd_name, SI points to arguments
    mov [cmd_args], si      ; Save argument pointer

    ; Compare command name with lists
    mov di, cmd_name
    
    ; Check "help"
    mov si, str_help
    call strcmp
    jz .do_help

    ; Check "ver"
    mov si, str_ver
    call strcmp
    jz .do_ver

    ; Check "clear"
    mov si, str_clear
    call strcmp
    jz .do_clear

    ; Check "echo"
    mov si, str_echo
    call strcmp
    jz .do_echo

    ; Check "calc"
    mov si, str_calc
    call strcmp
    jz .do_calc

    ; Check "dir"
    mov si, str_dir
    call strcmp
    jz .do_dir

    ; Check "type"
    mov si, str_type
    call strcmp
    jz .do_type

    ; Check "run"
    mov si, str_run
    call strcmp
    jz .do_run

    ; Check "reboot"
    mov si, str_reboot
    call strcmp
    jz .do_reboot

    ; Check "shutdown"
    mov si, str_shutdown
    call strcmp
    jz .do_shutdown

    ; Unknown command
    mov si, err_unknown
    call print_string
    jmp .exit

.do_help:
    call cmd_help
    jmp .exit
.do_ver:
    call cmd_ver
    jmp .exit
.do_clear:
    call clear_screen
    jmp .exit
.do_echo:
    ; SI points to arguments (passed from get_first_word)
    call cmd_echo
    jmp .exit
.do_calc:
    call cmd_calc
    jmp .exit
.do_dir:
    call cmd_dir
    jmp .exit
.do_type:
    call cmd_type
    jmp .exit
.do_run:
    call cmd_run
    jmp .exit
.do_reboot:
    ; Reboot using BIOS interrupt 19h
    int 0x19
    jmp .exit
.do_shutdown:
    call cmd_shutdown
    jmp .exit

.exit:
    pop di
    pop si
    pop bx
    pop ax
    ret

; ---------------------------------------------------------------------
; Command implementation: help
; ---------------------------------------------------------------------
cmd_help:
    mov si, help_text
    call print_string
    ret

; ---------------------------------------------------------------------
; Command implementation: ver
; ---------------------------------------------------------------------
cmd_ver:
    mov si, ver_text
    call print_string
    ret

; ---------------------------------------------------------------------
; Command implementation: echo
; SI = Pointer to arguments
; ---------------------------------------------------------------------
cmd_echo:
    mov si, [cmd_args]      ; Load argument pointer
    ; Print arguments and a newline
    call print_string
    mov si, newline
    call print_string
    ret

; ---------------------------------------------------------------------
; Command implementation: shutdown (via APM BIOS)
; ---------------------------------------------------------------------
cmd_shutdown:
    mov si, shutdown_msg
    call print_string

    ; 1. APM Installation Check
    mov ax, 0x5300
    xor bx, bx
    int 0x15
    jc .apm_error

    ; 2. APM Connect
    mov ax, 0x5301
    xor bx, bx
    int 0x15
    jc .apm_error

    ; 3. Enable Power Management
    mov ax, 0x5308
    mov bx, 0x0001          ; All devices managed by APM
    mov cx, 0x0001          ; Enable
    int 0x15
    jc .apm_error

    ; 4. Shutdown
    mov ax, 0x5307
    mov bx, 0x0001          ; All devices
    mov cx, 0x0003          ; Power off state
    int 0x15

.apm_error:
    mov si, err_shutdown
    call print_string
    ret

; ---------------------------------------------------------------------
; Command implementation: calc <num1> <op> <num2>
; ---------------------------------------------------------------------
cmd_calc:
    mov si, [cmd_args]      ; Load argument pointer
    ; SI points to arguments
    call skip_spaces
    
    ; Parse num1
    call atoi                ; AX = num1, SI = char after num1
    push ax                 ; Save num1
    
    call skip_spaces
    lodsb                   ; AL = operator character
    push ax                 ; Save operator
    
    call skip_spaces
    call atoi                ; AX = num2
    mov bx, ax              ; BX = num2
    
    pop ax                  ; AL = operator
    pop dx                  ; DX = num1
    
    cmp al, '+'
    je .add
    cmp al, '-'
    je .sub
    cmp al, '*'
    je .mul
    cmp al, '/'
    je .div
    
    mov si, err_calc_op
    call print_string
    ret

.add:
    add dx, bx
    mov ax, dx
    jmp .print_result

.sub:
    sub dx, bx
    mov ax, dx
    jmp .print_result

.mul:
    mov ax, dx
    imul bx
    jmp .print_result

.div:
    cmp bx, 0
    je .div_zero
    mov ax, dx
    cwd
    idiv bx
    jmp .print_result

.div_zero:
    mov si, err_div_zero
    call print_string
    ret

.print_result:
    call itoa               ; SI points to decimal string
    call print_string
    mov si, newline
    call print_string
    ret

; ---------------------------------------------------------------------
; Command implementation: dir (Lists MicroFS directory contents)
; ---------------------------------------------------------------------
cmd_dir:
    ; Load Directory table (Sector 10) into memory buffer
    call read_directory_sector
    jc .read_err

    mov si, dir_header
    call print_string

    ; Loop over 16 directory entries
    mov cx, 0               ; entry index
    mov bx, dir_buffer      ; base address

.loop:
    cmp byte [bx], 0        ; Null filename? End of files.
    je .done

    push cx                 ; Save entry index

    ; Print index
    mov ax, cx
    inc ax
    push ax                 ; Save index number for digit check
    call itoa
    call print_string
    pop ax

    cmp ax, 10
    jl .one_digit
    mov si, dot_space       ; ". " (2 chars)
    call print_string
    jmp .index_done
.one_digit:
    mov si, dot_two_spaces  ; ".  " (3 chars)
    call print_string
.index_done:

    ; Print filename (offset 0, up to 12 bytes null-terminated)
    mov si, bx
    call print_string

    ; Align spacing
    mov si, bx              ; Restore SI to start of filename pointer
    call get_strlen         ; AX = string length
    mov dx, 16              ; Total width of filename column to align size at column 20
    sub dx, ax
    mov cx, dx
.space_loop:
    cmp cx, 0
    jle .print_size
    push cx
    mov ah, 0x0E
    mov al, ' '
    int 0x10
    pop cx
    dec cx
    jmp .space_loop

.print_size:
    ; Print size (offset 16, 2 bytes)
    mov ax, [bx + 16]
    call itoa
    call print_string
    mov si, bytes_str
    call print_string

    ; Move to next entry (32 bytes per entry)
    pop cx                  ; Restore entry index
    add bx, 32
    inc cx
    cmp cx, 16
    jl .loop

.done:
    ret

.read_err:
    mov si, err_disk_read
    call print_string
    ret

; ---------------------------------------------------------------------
; Command implementation: type <filename>
; ---------------------------------------------------------------------
cmd_type:
    mov si, [cmd_args]      ; Load argument pointer
    ; SI points to arguments (filename)
    call skip_spaces
    ; Save filename pointer
    mov di, si              ; DI = target filename
    
    ; Load Directory Sector
    call read_directory_sector
    jc .read_err

    ; Search for file
    call find_file_entry    ; Returns BX = entry address, sets CF if not found
    jc .file_not_found

    ; Load file sectors into buffer
    mov ax, [bx + 12]       ; AX = start sector
    mov cx, [bx + 14]       ; CX = size in sectors
    mov dx, file_buffer     ; ES:DX = destination
    call read_sectors       ; Read file sectors
    jc .read_err

    ; Print file content (ensure null terminator or print byte by byte)
    ; For type, we print size bytes
    mov si, file_buffer
    mov cx, [bx + 16]       ; CX = size in bytes
.print_loop:
    jcxz .type_done
    lodsb
    cmp al, 0x0A            ; Line Feed?
    jne .print_char
    
    ; Print Carriage Return (0x0D) before Line Feed (0x0A)
    push ax
    mov ah, 0x0E
    mov al, 0x0D
    mov bh, 0
    int 0x10
    pop ax

.print_char:
    mov ah, 0x0E
    mov bh, 0
    int 0x10
    dec cx
    jmp .print_loop
.type_done:
    mov si, newline
    call print_string
    ret

.file_not_found:
    mov si, err_file_not_found
    call print_string
    ret

.read_err:
    mov si, err_disk_read
    call print_string
    ret

; ---------------------------------------------------------------------
; Command implementation: run <filename>
; ---------------------------------------------------------------------
cmd_run:
    mov si, [cmd_args]      ; Load argument pointer
    ; SI points to arguments (program filename)
    call skip_spaces
    mov di, si              ; DI = target filename

    ; Load directory
    call read_directory_sector
    jc .run_read_err

    ; Find file
    call find_file_entry
    jc .run_not_found

    ; Load program sectors into memory segment 0x1000:0000 (phys 0x10000)
    push bx
    mov ax, 0x1000          ; Program segment
    mov es, ax
    xor dx, dx              ; ES:DX = 0x1000:0000
    
    pop bx
    mov ax, [bx + 12]       ; Start sector
    mov cx, [bx + 14]       ; Size in sectors
    call read_sectors
    jc .run_read_err

    ; Far call to 0x1000:0000
    push ds
    push es
    
    ; Execute far call: push CS, push IP (dummy far call using retf style or indirect)
    ; A simple way in x86 real mode to call 0x1000:0000:
    mov ax, 0x1000
    mov es, ax
    
    ; We can do a far call by pushing segment and offset, then calling retf
    ; Wait, a neat way to call is to push our return DS/CS on stack and then jump
    ; Or write: call 0x1000:0000. But NASM compiles far calls easily:
    ; db 0x9A, 0x00, 0x00, 0x00, 0x10 (call far 0x1000:0000)
    db 0x9A, 0x00, 0x00, 0x00, 0x10

    ; Restore segment registers after program exits
    pop es
    pop ds
    
    ; Reset segments to be safe
    mov ax, cs
    mov ds, ax
    mov es, ax
    ret

.run_not_found:
    mov si, err_file_not_found
    call print_string
    ret

.run_read_err:
    mov si, err_disk_read
    call print_string
    ret

; ---------------------------------------------------------------------
; Helper: Read Directory Sector (Sector 10) to dir_buffer
; ---------------------------------------------------------------------
read_directory_sector:
    mov ax, cs
    mov es, ax
    mov dx, dir_buffer      ; ES:DX = dir_buffer
    mov ax, 9               ; Sector 10 (LBA 9)
    mov cx, 1               ; 1 sector
    call read_sectors
    ret

; ---------------------------------------------------------------------
; Helper: Find File Entry
; DI = Filename to search for
; Returns BX = pointer to directory entry inside dir_buffer, clears CF.
; Sets CF if file not found.
; ---------------------------------------------------------------------
find_file_entry:
    mov bx, dir_buffer
    mov cx, 0               ; index

.loop:
    cmp byte [bx], 0        ; Empty entry?
    je .not_found

    ; Compare filename
    push si
    push di
    mov si, bx              ; SI = entry filename
    call strcmp
    pop di
    pop si
    jz .found

    add bx, 32              ; Next entry
    inc cx
    cmp cx, 16
    jl .loop

.not_found:
    stc                     ; Set carry flag (not found)
    ret

.found:
    clc                     ; Clear carry flag (found)
    ret

; ---------------------------------------------------------------------
; Helper: Read Sectors from Disk
; AX = Start sector number (1-based LBA)
; CX = Number of sectors to read
; ES:DX = Destination buffer pointer
; ---------------------------------------------------------------------
read_sectors:
    push ax
    push bx
    push cx
    push dx

    ; Translate LBA to CHS using queried geometry
    push cx                 ; Save sector count
    push dx                 ; Save destination offset
    
    xor dx, dx
    xor bh, bh
    mov bl, [sectors_per_track]
    div bx                  ; AX = LBA / sectors_per_track, DX = LBA % sectors_per_track
    inc dx                  ; DX = sector number (CL)
    mov cx, dx              ; Save CL in CX

    xor dx, dx
    mov bl, [num_heads]
    div bx                  ; AX = Cylinder, DX = Head (DH)
    
    mov dh, dl              ; Head in DH
    mov ch, al              ; Cylinder in CH (assuming cylinder < 256)
    
    and cl, 0x3F            ; Sector is low 6 bits
    
    pop bx                  ; BX = destination offset (ES:BX)
    pop ax                  ; AL = sector count (was saved in CX)
    
    mov dl, [boot_drive]    ; Drive number
    mov ah, 0x02            ; BIOS Read Function
    int 0x13

    pop dx
    pop cx
    pop bx
    pop ax
    ret

; ---------------------------------------------------------------------
; Helper: Query BIOS Drive Geometry (INT 13h, AH=08h)
; ---------------------------------------------------------------------
query_geometry:
    push ax
    push bx
    push cx
    push dx
    push di
    push es

    mov dl, [boot_drive]
    mov ah, 0x08            ; Get drive parameters
    xor di, di              ; ES:DI = 0:0 to prevent some BIOS crashes
    mov es, di
    int 0x13
    jc .error
    cmp ah, 0x08            ; If AH is still 0x08, emulator didn't handle it
    je .error

    ; DH = max head (0-based, so heads count = DH + 1)
    inc dh
    mov [num_heads], dh
    
    ; CL bits 0-5 = max sector (sectors per track)
    and cl, 0x3F
    mov [sectors_per_track], cl
    jmp .done

.error:
    ; Fallback to standard floppy geometry
    mov byte [num_heads], 2
    mov byte [sectors_per_track], 18
.done:
    pop es
    pop di
    pop dx
    pop cx
    pop bx
    pop ax
    ret

; ---------------------------------------------------------------------
; String utilities
; ---------------------------------------------------------------------

; Skip leading spaces at SI, increments SI
skip_spaces:
.loop:
    cmp byte [si], ' '
    jne .done
    inc si
    jmp .loop
.done:
    ret

; Copies first word from SI to cmd_name.
; SI is advanced to point to the character after the first word (arguments).
get_first_word:
    push ax
    push di
    mov di, cmd_name
    call skip_spaces
.loop:
    lodsb
    cmp al, 0
    je .word_done
    cmp al, ' '
    je .word_done_space
    stosb
    jmp .loop
.word_done_space:
    ; SI now points to character after space.
    ; Null-terminate destination.
    mov byte [di], 0
    pop di
    pop ax
    ret
.word_done:
    dec si                  ; Keep pointing to null
    mov byte [di], 0
    pop di
    pop ax
    ret

; Compares null-terminated strings at SI and DI.
; Returns ZF=1 if equal, ZF=0 if not.
strcmp:
    push ax
    push si
    push di
.loop:
    lodsb
    mov ah, [di]
    
    ; Convert AL to lowercase if it is uppercase ('A' <= AL <= 'Z')
    cmp al, 'A'
    jl .skip_al
    cmp al, 'Z'
    jg .skip_al
    add al, 32
.skip_al:

    ; Convert AH to lowercase if it is uppercase ('A' <= AH <= 'Z')
    cmp ah, 'A'
    jl .skip_ah
    cmp ah, 'Z'
    jg .skip_ah
    add ah, 32
.skip_ah:

    cmp al, ah
    jne .diff
    or al, al
    jz .equal
    inc di
    jmp .loop
.diff:
    ; Clear ZF
    or al, 1
    jmp .done
.equal:
    ; Set ZF
    xor al, al
.done:
    pop di
    pop si
    pop ax
    ret

; Returns string length at SI in AX.
get_strlen:
    push si
    xor ax, ax
.loop:
    cmp byte [si], 0
    je .done
    inc ax
    inc si
    jmp .loop
.done:
    pop si
    ret

; String to Integer (returns value in AX, SI points to next non-digit)
atoi:
    xor ax, ax              ; Accumulator
    xor cx, cx              ; Sign flag (0 = positive, 1 = negative)
.check_sign:
    cmp byte [si], '-'
    jne .loop
    inc cx
    inc si
.loop:
    mov bl, [si]
    cmp bl, '0'
    jl .done
    cmp bl, '9'
    jg .done
    sub bl, '0'
    mov dx, 10
    mul dx                  ; AX = AX * 10
    xor bh, bh
    add ax, bx              ; AX = AX + digit
    inc si
    jmp .loop
.done:
    cmp cx, 1
    jne .exit
    neg ax                  ; Make negative if sign was '-'
.exit:
    ret

; Integer to String (AX = number, outputs to num_buf, returns SI pointing to string)
itoa:
    push bx
    push cx
    push dx
    push di

    mov di, num_buf + 10    ; Start at end of buffer
    mov byte [di], 0        ; Null terminator
    
    mov cx, 0               ; Check if negative
    cmp ax, 0
    jge .digits
    neg ax
    mov cx, 1               ; Is negative

.digits:
    mov bx, 10
    xor dx, dx
    div bx                  ; DX = AX % 10, AX = AX / 10
    add dl, '0'
    dec di
    mov [di], dl
    or ax, ax
    jnz .digits

    cmp cx, 1
    jne .exit
    dec di
    mov byte [di], '-'

.exit:
    mov si, di              ; Return SI pointing to start of string
    pop di
    pop dx
    pop cx
    pop bx
    ret

; ---------------------------------------------------------------------
; Data Area
; ---------------------------------------------------------------------
boot_drive      db 0
num_heads       db 2
sectors_per_track db 18

; Strings
prompt_msg      db "TERCOMP> ", 0
newline         db 0x0D, 0x0A, 0
dot_space       db ". ", 0
dot_two_spaces  db ".  ", 0
bytes_str       db " bytes", 0x0D, 0x0A, 0

welcome_msg     db "==============================================", 0x0D, 0x0A
                db "*     TERCOMP - Terminal Computer v1.0.0     *", 0x0D, 0x0A
                db "==============================================", 0x0D, 0x0A
                db "Ready. Type 'help' for available commands.", 0x0D, 0x0A, 0x0D, 0x0A, 0

help_text       db "Available commands:", 0x0D, 0x0A
                db "  help       - Display this list of commands", 0x0D, 0x0A
                db "  ver        - Print operating system version", 0x0D, 0x0A
                db "  clear      - Clear the screen", 0x0D, 0x0A
                db "  echo [arg] - Print argument string to terminal", 0x0D, 0x0A
                db "  calc [exp] - Simple calculator (e.g. calc 10 + 5)", 0x0D, 0x0A
                db "  dir        - List files on MicroFS disk", 0x0D, 0x0A
                db "  type [file]- Print contents of text file", 0x0D, 0x0A
                db "  run [prog] - Load and execute program from disk", 0x0D, 0x0A
                db "  reboot     - Restart computer", 0x0D, 0x0A
                db "  shutdown   - Power off system (via APM)", 0x0D, 0x0A, 0

ver_text        db "TERCOMP (Terminal Computer OS) Version 1.0.0 (16-bit BIOS)", 0x0D, 0x0A
                db "Compiled with NASM. (C) 2026 TERCOMP Project.", 0x0D, 0x0A, 0

dir_header      db "Disk Directory:", 0x0D, 0x0A
                db "IDX FILENAME        SIZE", 0x0D, 0x0A
                db "--- --------        ----", 0x0D, 0x0A, 0

shutdown_msg    db "Shutting down system...", 0x0D, 0x0A, 0

; Command names
str_help        db "help", 0
str_ver         db "ver", 0
str_clear       db "clear", 0
str_echo        db "echo", 0
str_calc        db "calc", 0
str_dir         db "dir", 0
str_type        db "type", 0
str_run         db "run", 0
str_reboot      db "reboot", 0
str_shutdown    db "shutdown", 0

; Error messages
err_unknown     db "Error: Unknown command. Type 'help' for command list.", 0x0D, 0x0A, 0
err_calc_op     db "Error: Invalid calculation. Format: calc <num> <+|-|*|/> <num>", 0x0D, 0x0A, 0
err_div_zero    db "Error: Division by zero.", 0x0D, 0x0A, 0
err_disk_read   db "Error: Disk read failure.", 0x0D, 0x0A, 0
err_file_not_found db "Error: File not found.", 0x0D, 0x0A, 0
err_shutdown    db "Error: APM Shutdown failed or not supported.", 0x0D, 0x0A, 0

; Buffers
cmd_buffer      times 64 db 0
cmd_name        times 16 db 0
cmd_args        dw 0
num_buf         times 12 db 0

align 512
dir_buffer      times 512 db 0   ; Directory sector buffer (512 bytes)
file_buffer:                     ; File data buffer starts right after kernel data
