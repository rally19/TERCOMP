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
    
    ; Initialize partition parameters from MBR
    call init_partitions

    ; Setup kernel stack (0x9000:0xFFFF)
    mov ax, 0x9000          ; Put stack segment safely above kernel
    mov ss, ax
    mov sp, 0xFFFE          ; Set stack pointer to top of segment

    ; Clear screen
    call clear_screen

    ; Print welcome banner
    mov si, welcome_msg
    call print_string

shell_loop:
    ; Print dynamic prompt: C:\PATH> or D:\PATH>
    mov ah, 0x0E
    mov al, [current_drive]
    int 0x10
    mov al, ':'
    int 0x10
    mov al, '\'
    int 0x10
    
    mov si, current_path
    call print_string
    
    mov ah, 0x0E
    mov al, '>'
    int 0x10
    mov al, ' '
    int 0x10

    ; Read command line input
    call read_line

    ; If command buffer is empty, loop back
    mov si, cmd_buffer
    call skip_spaces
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
    mov [di], al
    inc di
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
    
    ; Check if command is a drive change (e.g. "C:" or "D:")
    mov si, cmd_name
    cmp byte [si], 0
    je .not_drive_change
    cmp byte [si+1], ':'
    jne .not_drive_change
    cmp byte [si+2], 0
    jne .not_drive_change
    
    ; Execute drive change
    mov al, [si]
    call change_drive
    jmp .exit

.not_drive_change:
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

    ; Check "cd"
    mov si, str_cd
    call strcmp
    jz .do_cd

    ; Check "mkdir"
    mov si, str_mkdir
    call strcmp
    jz .do_mkdir

    ; Check "rmdir"
    mov si, str_rmdir
    call strcmp
    jz .do_rmdir

    ; Check "create"
    mov si, str_create
    call strcmp
    jz .do_create

    ; Check "edit"
    mov si, str_edit
    call strcmp
    jz .do_edit

    ; Check "del"
    mov si, str_del
    call strcmp
    jz .do_del

    ; Check "ren"
    mov si, str_ren
    call strcmp
    jz .do_ren

    ; Check "mv"
    mov si, str_mv
    call strcmp
    jz .do_mv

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
    call cmd_echo
    jmp .exit
.do_calc:
    call cmd_calc
    jmp .exit
.do_dir:
    call cmd_dir
    jmp .exit
.do_cd:
    call cmd_cd
    jmp .exit
.do_mkdir:
    call cmd_mkdir
    jmp .exit
.do_rmdir:
    call cmd_rmdir
    jmp .exit
.do_create:
    call cmd_create
    jmp .exit
.do_edit:
    call cmd_edit
    jmp .exit
.do_del:
    call cmd_del
    jmp .exit
.do_ren:
    call cmd_ren
    jmp .exit
.do_mv:
    call cmd_mv
    jmp .exit
.do_type:
    call cmd_type
    jmp .exit
.do_run:
    call cmd_run
    jmp .exit
.do_reboot:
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
; ---------------------------------------------------------------------
cmd_echo:
    mov si, [cmd_args]      ; Load argument pointer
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

    mov ax, 0x5300
    xor bx, bx
    int 0x15
    jc .apm_error

    mov ax, 0x5301
    xor bx, bx
    int 0x15
    jc .apm_error

    mov ax, 0x5308
    mov bx, 0x0001
    mov cx, 0x0001
    int 0x15
    jc .apm_error

    mov ax, 0x5307
    mov bx, 0x0001
    mov cx, 0x0003          ; Power off
    int 0x15

.apm_error:
    mov si, err_shutdown
    call print_string
    ret

; ---------------------------------------------------------------------
; Command implementation: calc <num1> <op> <num2>
; ---------------------------------------------------------------------
cmd_calc:
    mov si, [cmd_args]
    call skip_spaces
    
    call atoi                ; AX = num1, SI = char after num1
    push ax
    
    call skip_spaces
    lodsb                   ; AL = operator
    push ax
    
    call skip_spaces
    call atoi                ; AX = num2
    mov bx, ax
    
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
    call itoa
    call print_string
    mov si, newline
    call print_string
    ret

; ---------------------------------------------------------------------
; TerFS Filesystem Helper Routines
; ---------------------------------------------------------------------

; Parse MBR partition table and store LBA structures (16-bit safe)
init_partitions:
    push ax
    push bx
    push cx
    push dx
    push si
    push di

    ; Read absolute LBA 0 (MBR Sector)
    mov ax, cs
    mov es, ax
    mov dx, dir_buffer
    xor ax, ax              ; LBA 0
    mov cx, 1
    call read_sectors_abs
    jc .done

    ; Verify partition boot signature
    cmp word [dir_buffer + 510], 0xAA55
    jne .done

    ; Load Partition 1 start LBA and sectors count (16-bit words)
    mov ax, [dir_buffer + 446 + 8]
    cmp ax, 0
    je .check_part2
    mov [part1_lba], ax
    mov ax, [dir_buffer + 446 + 12]
    mov [part1_sectors], ax

.check_part2:
    ; Load Partition 2
    mov ax, [dir_buffer + 462 + 8]
    cmp ax, 0
    je .set_defaults
    mov [part2_lba], ax
    mov ax, [dir_buffer + 462 + 12]
    mov [part2_sectors], ax

.set_defaults:
    ; Default to Partition 1 (Drive C:)
    mov ax, [part1_lba]
    mov [part_start_lba], ax
    mov ax, [part1_sectors]
    mov [part_sectors], ax

.done:
    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    ret

; AX = relative LBA sector, CX = sectors count, ES:DX = destination
read_sectors:
    push ax
    add ax, [part_start_lba]
    call read_sectors_abs
    pop ax
    ret

; AX = relative LBA sector, CX = sectors count, ES:DX = source
write_sectors:
    push ax
    add ax, [part_start_lba]
    call write_sectors_abs
    pop ax
    ret

; Absolute BIOS sector reading routine
read_sectors_abs:
    push ax
    push bx
    push cx
    push dx

    push cx                 ; Save sectors count
    push dx                 ; Save buffer offset

    xor dx, dx
    xor bh, bh
    mov bl, [sectors_per_track]
    div bx                  ; AX = LBA / SPT, DX = LBA % SPT
    inc dx                  ; Sector (1-based)
    mov cx, dx              ; Save sector in CL (low 6 bits)

    xor dx, dx
    mov bl, [num_heads]
    div bx                  ; AX = Cylinder, DX = Head
    mov dh, dl              ; Head in DH
    mov ch, al              ; Cylinder in CH (assumes < 256)
    
    pop bx                  ; BX = buffer offset (ES:BX)
    pop ax                  ; AL = sectors count
    mov dl, [boot_drive]
    mov ah, 0x02            ; BIOS Read Sectors
    int 0x13

    pop dx
    pop cx
    pop bx
    pop ax
    ret

; Absolute BIOS sector writing routine
write_sectors_abs:
    push ax
    push bx
    push cx
    push dx

    push cx                 ; Save sectors count
    push dx                 ; Save buffer offset

    xor dx, dx
    xor bh, bh
    mov bl, [sectors_per_track]
    div bx                  ; AX = LBA / SPT, DX = LBA % SPT
    inc dx                  ; Sector (1-based)
    mov cx, dx

    xor dx, dx
    mov bl, [num_heads]
    div bx                  ; AX = Cylinder, DX = Head
    mov dh, dl              ; Head in DH
    mov ch, al              ; Cylinder in CH
    
    pop bx                  ; BX = buffer offset
    pop ax                  ; AL = sectors count
    mov dl, [boot_drive]
    mov ah, 0x03            ; BIOS Write Sectors
    int 0x13

    pop dx
    pop cx
    pop bx
    pop ax
    ret

; Query BIOS drive parameters (AH=08h)
query_geometry:
    push ax
    push bx
    push cx
    push dx
    push di
    push es

    mov dl, [boot_drive]
    mov ah, 0x08
    xor di, di
    mov es, di
    int 0x13
    jc .fallback
    cmp ah, 0x08
    je .fallback

    inc dh
    mov [num_heads], dh
    and cl, 0x3F
    mov [sectors_per_track], cl
    jmp .done

.fallback:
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

; Search SAT for CX free sectors and mark them allocated.
; Returns start sector in AX, clears CF. Sets CF if full.
allocate_sectors:
    push bx
    push cx
    push dx
    push si
    push di
    
    push cx                 ; Save requested count

    ; Read SAT (Sector 1)
    mov ax, cs
    mov es, ax
    mov dx, dir_buffer
    mov ax, 1
    mov cx, 1
    call read_sectors
    jc .error_pop

    pop cx
    push cx
    xor si, si              ; si = candidate bit index
    xor di, di              ; di = contiguous match count

.search_loop:
    mov ax, [part_sectors]
    cmp si, ax
    jae .no_space

    ; 1. Compute the bit mask for (si & 7) first, in dl
    mov ax, si
    and ax, 7               ; ax = bit index
    mov dx, 1               ; mask = 1
    push cx
    mov cx, ax
    cmp cl, 0
    je .mask_done
.mask_loop:
    add dx, dx              ; shift left
    dec cl
    jnz .mask_loop
.mask_done:
    pop cx
    ; Now dl has the bit mask!

    ; 2. Compute the byte offset (si / 8) in ax
    mov ax, si
    push bx
    push dx
    mov bx, 8
    xor dx, dx
    div bx
    ; Now ax = quotient (si / 8)
    pop dx
    pop bx

    ; 3. Load the byte from SAT
    mov bx, dir_buffer
    add bx, ax              ; bx points to the SAT byte
    mov al, [bx]            ; al = SAT byte

    ; 4. Test if the bit is set
    and al, dl              ; al = al & mask (dl)
    jnz .allocated_bit

    inc di
    cmp di, cx
    je .found_space
    jmp .next_bit

.allocated_bit:
    xor di, di

.next_bit:
    inc si
    jmp .search_loop

.found_space:
    mov ax, si
    sub ax, cx
    inc ax                  ; AX = starting relative sector
    push ax

    ; Mark sectors as 1 (allocated) in SAT
    mov di, cx
    mov si, ax

.mark_loop:
    cmp di, 0
    je .save_sat
    
    ; ax = si / 8
    mov ax, si
    push bx
    push dx
    mov bx, 8
    xor dx, dx
    div bx
    pop dx
    pop bx
    
    mov bx, dir_buffer
    add bx, ax
    
    mov ax, si
    and ax, 7
    mov dx, 1
    push cx
    mov cx, ax
    cmp cl, 0
    je .shl2_done
.shl2_loop:
    add dx, dx
    dec cl
    jnz .shl2_loop
.shl2_done:
    pop cx
    
    or [bx], dl
    
    inc si
    dec di
    jmp .mark_loop

.save_sat:
    mov ax, cs
    mov es, ax
    mov dx, dir_buffer
    mov ax, 1
    mov cx, 1
    call write_sectors
    jc .error_pop_ax

    pop ax                  ; Restore starting sector to AX
    pop cx
    clc
    jmp .exit

.no_space:
    pop cx
    stc
    jmp .exit

.error_pop_ax:
    pop ax
.error_pop:
    pop cx
    stc
.exit:
    pop di
    pop si
    pop dx
    pop cx
    pop bx
    ret

; Free CX sectors starting at AX
free_sectors:
    push ax
    push bx
    push cx
    push dx
    push si
    push di

    mov si, ax
    mov di, cx

    ; Read SAT
    mov ax, cs
    mov es, ax
    mov dx, dir_buffer
    mov ax, 1
    mov cx, 1
    call read_sectors
    jc .exit_free

.clear_loop:
    cmp di, 0
    je .save_free
    
    ; ax = si / 8
    mov ax, si
    push bx
    push dx
    mov bx, 8
    xor dx, dx
    div bx
    pop dx
    pop bx
    
    mov bx, dir_buffer
    add bx, ax
    
    mov ax, si
    and ax, 7
    mov dx, 1
    push cx
    mov cx, ax
    cmp cl, 0
    je .shl_free_done
.shl_free_loop:
    add dx, dx
    dec cl
    jnz .shl_free_loop
.shl_free_done:
    pop cx
    not dx
    
    and [bx], dl
    
    inc si
    dec di
    jmp .clear_loop

.save_free:
    mov ax, cs
    mov es, ax
    mov dx, dir_buffer
    mov ax, 1
    mov cx, 1
    call write_sectors

.exit_free:
    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    ret

; Normalize string at SI into 11-byte upper-padded name at norm_name
normalize_name:
    push ax
    push cx
    push dx
    push si
    push di

    ; First check special directory entries "." and ".."
    cmp byte [si], '.'
    jne .not_special
    cmp byte [si+1], 0
    je .dot_special
    cmp byte [si+1], '.'
    jne .not_special
    cmp byte [si+2], 0
    je .dotdot_special
    jmp .not_special

.dot_special:
    mov di, norm_name
    mov byte [di], '.'
    mov cx, 10
.dot_loop:
    mov byte [di+1], ' '
    inc di
    dec cx
    jnz .dot_loop
    jmp .done

.dotdot_special:
    mov di, norm_name
    mov byte [di], '.'
    mov byte [di+1], '.'
    mov cx, 9
.dotdot_loop:
    mov byte [di+2], ' '
    inc di
    dec cx
    jnz .dotdot_loop
    jmp .done

.not_special:
    ; Fill norm_name with spaces
    mov di, norm_name
    mov cx, 11
.clear_spaces:
    mov byte [di], ' '
    inc di
    dec cx
    jnz .clear_spaces

    mov di, norm_name
    xor cx, cx              ; name characters count

.name_loop:
    lodsb
    cmp al, 0
    je .done
    cmp al, '.'
    je .ext_part

    cmp cx, 8
    jae .name_loop          ; Limit name part to 8

    cmp al, 'a'
    jl .store_name
    cmp al, 'z'
    jg .store_name
    sub al, 32
.store_name:
    mov [di], al
    inc di
    inc cx
    jmp .name_loop

.ext_part:
    mov di, norm_name + 8
    xor cx, cx              ; extension characters count
.ext_loop:
    lodsb
    cmp al, 0
    je .done
    cmp cx, 3
    jae .ext_loop

    cmp al, 'a'
    jl .store_ext
    cmp al, 'z'
    jg .store_ext
    sub al, 32
.store_ext:
    mov [di], al
    inc di
    inc cx
    jmp .ext_loop

.done:
    pop di
    pop si
    pop dx
    pop cx
    pop ax
    ret

; Compare 11 bytes of SI and DI
strcmp_11:
    push cx
    push si
    push di
    mov cx, 11
.loop:
    mov al, [si]
    mov ah, [di]
    cmp al, ah
    jne .diff
    inc si
    inc di
    dec cx
    jnz .loop
    xor al, al              ; ZF=1
    jmp .done
.diff:
    or al, 1                ; ZF=0
.done:
    pop di
    pop si
    pop cx
    ret

; Add 32-byte entry at DI to the folder at current_dir_sector
add_directory_entry:
    push ax
    push bx
    push cx
    push dx
    push si
    push di

    push di

    ; Read current directory sector
    mov ax, cs
    mov es, ax
    mov dx, dir_buffer
    mov ax, [current_dir_sector]
    mov cx, 1
    call read_sectors
    jc .err_pop

    mov bx, dir_buffer
    xor cx, cx

.loop:
    cmp byte [bx], 0x00
    je .found
    cmp byte [bx], 0xE5
    je .found
    add bx, 32
    inc cx
    cmp cx, 16
    jl .loop

    ; Directory full
    stc
    jmp .err_pop

.found:
    pop si                  ; Source pointer
    push si
    mov di, bx
    mov cx, 32              ; Copy 32 bytes
.copy_loop:
    mov al, [si]
    mov [di], al
    inc si
    inc di
    dec cx
    jnz .copy_loop

    ; Save back to disk
    mov ax, cs
    mov es, ax
    mov dx, dir_buffer
    mov ax, [current_dir_sector]
    mov cx, 1
    call write_sectors
    jc .err_pop

    pop si
    clc
    jmp .exit

.err_pop:
    pop si
    stc
.exit:
    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    ret

; Resolve path string at SI
; Returns:
;   AX = entry start sector
;   CL = entry attribute
;   DX = parent sector
;   DI = pointer to normalized name of last component (norm_name)
;   BX = entry pointer in dir_buffer
;   Sets CF on error
resolve_path:
    push si
    push bp

    mov bp, si
    mov ax, [current_dir_sector]
    mov [temp_dir_sector], ax

    lodsb
    cmp al, '\'
    je .absolute
    cmp al, '/'
    je .absolute
    mov si, bp
    jmp .loop

.absolute:
    mov word [temp_dir_sector], 2 ; Root
.skip_sep:
    cmp byte [si], '\'
    je .next_sep
    cmp byte [si], '/'
    je .next_sep
    jmp .check_empty
.next_sep:
    inc si
    jmp .skip_sep
.check_empty:
    cmp byte [si], 0
    jne .loop
    mov ax, 2
    mov cl, 0x10
    mov dx, 2
    mov di, norm_name
    clc
    jmp .exit

.loop:
    lodsb
    cmp al, '\'
    je .loop
    cmp al, '/'
    je .loop
    dec si

    cmp byte [si], 0
    je .error_exit

    ; Extract component
    mov di, component_buf
    xor cx, cx

.extract:
    lodsb
    cmp al, 0
    je .comp_done
    cmp al, '\'
    je .comp_done
    cmp al, '/'
    je .comp_done
    mov [di], al
    inc di
    inc cx
    cmp cx, 63
    jb .extract

.comp_done:
    mov byte [di], 0
    push ax                 ; Save separator

    ; Check if component is "."
    cmp byte [component_buf], '.'
    jne .normal_resolve
    cmp byte [component_buf + 1], 0
    je .dot_resolve

.normal_resolve:
    push si
    mov si, component_buf
    call normalize_name
    pop si

    ; Read current directory level
    mov ax, cs
    mov es, ax
    mov dx, dir_buffer
    mov ax, [temp_dir_sector]
    mov cx, 1
    call read_sectors
    jc .error_pop

    mov di, norm_name
    call find_file_entry
    jc .not_found

    pop ax
    cmp al, 0
    je .resolved_last

    ; More path parts, must be folder
    cmp byte [bx + 11], 0x10
    jne .error_exit

    mov dx, [bx + 12]
    mov [temp_dir_sector], dx
    jmp .loop

.dot_resolve:
    push si
    mov si, component_buf
    call normalize_name
    pop si
    pop ax                  ; Restore separator
    cmp al, 0
    je .dot_resolved_last
    jmp .loop

.dot_resolved_last:
    mov ax, [temp_dir_sector]
    mov cl, 0x10            ; It's a directory
    mov dx, [temp_dir_sector]
    mov di, norm_name
    clc
    jmp .exit

.resolved_last:
    mov ax, [bx + 12]
    mov cl, [bx + 11]
    mov dx, [temp_dir_sector]
    mov di, norm_name
    clc
    jmp .exit

.not_found:
    pop ax
    cmp al, 0
    jne .error_exit         ; intermediate folder doesn't exist
    mov dx, [temp_dir_sector]
    mov di, norm_name
    stc
    jmp .exit

.error_pop:
    pop ax
.error_exit:
    stc
.exit:
    pop bp
    pop si
    ret

; Scan normalized query at DI inside dir_buffer.
; Returns BX = entry address, clears CF. Sets CF if not found.
find_file_entry:
    mov bx, dir_buffer
    xor cx, cx

.loop:
    cmp byte [bx], 0
    je .next
    cmp byte [bx], 0xE5
    je .next

    push si
    push di
    mov si, bx              ; entry name
    call strcmp_11
    pop di
    pop si
    jz .found

.next:
    add bx, 32
    inc cx
    cmp cx, 16
    jl .loop

    stc
    ret
.found:
    clc
    ret

; Update current path buffer relative to input path at SI
update_current_path:
    push ax
    push bx
    push cx
    push dx
    push si
    push di

    lodsb
    cmp al, '\'
    je .clear
    cmp al, '/'
    je .clear
    dec si
    jmp .loop

.clear:
    mov byte [current_path], 0

.loop:
    cmp byte [si], 0
    je .done

    lodsb
    cmp al, '\'
    je .loop
    cmp al, '/'
    je .loop
    dec si

    mov di, component_buf
    xor cx, cx
.extract:
    lodsb
    cmp al, 0
    je .comp_done
    cmp al, '\'
    je .comp_done
    cmp al, '/'
    je .comp_done
    mov [di], al
    inc di
    inc cx
    cmp cx, 63
    jb .extract

.comp_done:
    mov byte [di], 0
    push ax                 ; save separator

    mov si, component_buf
    cmp byte [si], '.'
    jne .check_dotdot
    cmp byte [si+1], 0
    je .next_comp

.check_dotdot:
    cmp byte [si], '.'
    jne .append
    cmp byte [si+1], '.'
    jne .append
    cmp byte [si+2], 0
    je .dotdot

.append:
    mov si, current_path
    call get_strlen
    mov di, current_path
    add di, ax
    
    cmp ax, 0
    je .no_slash
    mov byte [di], '\'
    inc di
.no_slash:
    mov si, component_buf
.copy:
    lodsb
    mov [di], al
    inc di
    cmp al, 0
    jne .copy
    jmp .next_comp

.dotdot:
    mov si, current_path
    call get_strlen
    cmp ax, 0
    je .next_comp

    mov di, current_path
    add di, ax
.back:
    dec di
    cmp di, current_path
    jb .set_root
    cmp byte [di], '\'
    je .trunc
    jmp .back
.trunc:
    mov byte [di], 0
    jmp .next_comp
.set_root:
    mov byte [current_path], 0

.next_comp:
    pop ax
    jmp .loop

.done:
    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    ret

; Change drive letter in AL (C or D)
change_drive:
    push ax
    push bx
    push cx
    push dx
    
    cmp al, 'a'
    jl .upper
    cmp al, 'z'
    jg .upper
    sub al, 32
.upper:
    cmp al, 'C'
    je .select_c
    cmp al, 'D'
    je .select_d
    
    mov si, err_invalid_drive
    call print_string
    jmp .exit

.select_c:
    mov ax, [part1_lba]
    mov [part_start_lba], ax
    mov ax, [part1_sectors]
    mov [part_sectors], ax
    mov byte [current_drive], 'C'
    jmp .reset_path

.select_d:
    mov ax, [part2_lba]
    mov [part_start_lba], ax
    mov ax, [part2_sectors]
    mov [part_sectors], ax
    mov byte [current_drive], 'D'

.reset_path:
    mov word [current_dir_sector], 2
    mov byte [current_path], 0

.exit:
    pop dx
    pop cx
    pop bx
    pop ax
    ret

; ---------------------------------------------------------------------
; Commands Implementation
; ---------------------------------------------------------------------

; Command: CD [path]
cmd_cd:
    mov si, [cmd_args]
    call skip_spaces
    
    cmp byte [si], 0
    je .print_current
    
    push si
    call resolve_path
    jc .err_not_found
    
    cmp cl, 0x10
    jne .err_not_dir
    
    mov [current_dir_sector], ax
    pop si
    call update_current_path
    ret

.print_current:
    mov ah, 0x0E
    mov al, [current_drive]
    int 0x10
    mov al, ':'
    int 0x10
    mov al, '\'
    int 0x10
    mov si, current_path
    call print_string
    mov si, newline
    call print_string
    ret

.err_not_found:
    pop si
    mov si, err_dir_not_found
    call print_string
    ret

.err_not_dir:
    pop si
    mov si, err_not_dir
    call print_string
    ret

; Command: DIR [path]
cmd_dir:
    mov si, [cmd_args]
    call skip_spaces
    
    cmp byte [si], 0
    je .current
    
    call resolve_path
    jc .err_not_found
    cmp cl, 0x10
    jne .err_not_dir
    mov bx, ax              ; dir start sector
    jmp .list

.current:
    mov bx, [current_dir_sector]

.list:
    push bx
    mov si, dir_header
    call print_string
    pop bx

    mov ax, bx
    mov cx, 1
    mov dx, dir_buffer
    call read_sectors
    jc .read_err

    mov cx, 0
    mov bx, dir_buffer

.loop:
    cmp byte [bx], 0
    je .next
    cmp byte [bx], 0xE5
    je .next

    push cx
    push bx

    ; index
    mov ax, cx
    inc ax
    call itoa
    call print_string
    
    cmp ax, 10
    jl .one_digit
    mov si, dot_space
    call print_string
    jmp .index_done
.one_digit:
    mov si, dot_two_spaces
    call print_string
.index_done:

    pop bx
    push bx

    mov si, bx
    call print_entry_name

    pop bx
    push bx

    cmp byte [bx + 11], 0x10
    je .print_dir
    
    mov ax, [bx + 16]
    call itoa
    call print_string
    mov si, bytes_str
    call print_string
    jmp .done

.print_dir:
    mov si, dir_str
    call print_string

.done:
    pop bx
    pop cx
.next:
    add bx, 32
    inc cx
    cmp cx, 16
    jl .loop
    ret

.err_not_found:
    mov si, err_dir_not_found
    call print_string
    ret
.err_not_dir:
    mov si, err_not_dir
    call print_string
    ret
.read_err:
    mov si, err_disk_read
    call print_string
    ret

; Helper to print entry name at SI (11 bytes space padded)
print_entry_name:
    push ax
    push bx
    push cx
    push dx
    push si
    push di

    mov di, si
    xor cx, cx              ; printed chars count

    ; print name
    mov bx, 0
.name:
    mov al, [di + bx]
    cmp al, ' '
    je .name_skip
    mov ah, 0x0E
    int 0x10
    inc cx
.name_skip:
    inc bx
    cmp bx, 8
    jl .name

    ; print extension dot
    cmp byte [di + 8], ' '
    jne .dot
    cmp byte [di + 9], ' '
    jne .dot
    cmp byte [di + 10], ' '
    je .spaces_pad

.dot:
    mov ah, 0x0E
    mov al, '.'
    int 0x10
    inc cx
    
    mov bx, 8
.ext:
    mov al, [di + bx]
    cmp al, ' '
    je .ext_skip
    mov ah, 0x0E
    int 0x10
    inc cx
.ext_skip:
    inc bx
    cmp bx, 11
    jl .ext

.spaces_pad:
    mov dx, 20
    sub dx, cx
    mov cx, dx
.loop:
    cmp cx, 0
    jle .exit
    push cx
    mov ah, 0x0E
    mov al, ' '
    int 0x10
    pop cx
    dec cx
    jmp .loop

.exit:
    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    ret

; Command: MKDIR [name]
cmd_mkdir:
    mov si, [cmd_args]
    call skip_spaces
    cmp byte [si], 0
    je .missing

    push si
    call resolve_path
    jnc .exists
    pop si                 ; Stack is clean here

    ; At this point, dx = parent sector, norm_name = directory name.
    push dx

    ; Allocate 1 sector for the directory content itself
    mov cx, 1
    call allocate_sectors
    jc .disk_full_pop_dx   ; If disk is full, we must pop dx first!

    pop dx
    push ax                 ; [sp] = self sector
    push dx                 ; [sp+2] = parent sector

    ; Zero files buffer
    mov di, file_buffer
    mov cx, 512
.zero_loop:
    mov byte [di], 0
    inc di
    dec cx
    jnz .zero_loop

    mov bp, sp
    mov dx, [bp]            ; dx = parent sector
    mov ax, [bp+2]          ; ax = self sector

    ; Write "." entry
    mov di, file_buffer
    mov byte [di], '.'
    mov cx, 10
.spaces_dot:
    mov byte [di+1], ' '
    inc di
    dec cx
    jnz .spaces_dot
    
    mov byte [file_buffer + 11], 0x10
    mov [file_buffer + 12], ax
    mov word [file_buffer + 14], 1
    mov word [file_buffer + 16], 512
    mov [file_buffer + 18], dx

    ; Write ".." entry
    mov di, file_buffer + 32
    mov byte [di], '.'
    mov byte [di+1], '.'
    mov cx, 9
.spaces_dotdot:
    mov byte [di+2], ' '
    inc di
    dec cx
    jnz .spaces_dotdot
    
    mov byte [file_buffer + 32 + 11], 0x10
    mov [file_buffer + 32 + 12], dx
    mov word [file_buffer + 32 + 14], 1
    mov word [file_buffer + 32 + 16], 512

    ; Fetch parent's parent
    mov ax, dx
    mov cx, 1
    mov dx, dir_buffer
    call read_sectors
    jc .read_err

    mov bx, [dir_buffer + 32 + 12]
    mov [file_buffer + 32 + 18], bx

    ; Write directory sector
    mov bp, sp
    mov ax, [bp+2]          ; ax = self sector
    mov cx, 1
    mov dx, file_buffer
    call write_sectors
    jc .write_err

    ; Build directory entry in file_buffer
    mov di, file_buffer
    mov si, norm_name
    mov cx, 11
.copy_norm_name:
    mov al, [si]
    mov [di], al
    inc si
    inc di
    dec cx
    jnz .copy_norm_name
    
    mov di, file_buffer
    mov byte [di + 11], 0x10
    mov bp, sp
    mov ax, [bp+2]
    mov dx, [bp]
    mov [di + 12], ax
    mov word [di + 14], 1
    mov word [di + 16], 512
    mov [di + 18], dx

    ; Write to parent
    mov bx, [current_dir_sector]
    push bx
    mov [current_dir_sector], dx
    mov di, file_buffer
    call add_directory_entry
    pop bx
    mov [current_dir_sector], bx
    jc .dir_full

    pop dx
    pop ax
    ret

.missing:
    mov si, err_missing_arg
    call print_string
    ret

.exists:
    pop si
    mov si, err_exists
    call print_string
    ret

.disk_full_pop_dx:
    pop dx
.disk_full:
    mov si, err_disk_full
    call print_string
    ret

.read_err:
    pop dx
    pop ax
    mov si, err_disk_read
    call print_string
    ret

.write_err:
    pop dx
    pop ax
    mov si, err_disk_write_str
    call print_string
    ret

.dir_full:
    pop dx
    pop ax
    mov si, err_dir_full_str
    call print_string
    ret

; Command: RMDIR [name]
cmd_rmdir:
    mov si, [cmd_args]
    call skip_spaces
    cmp byte [si], 0
    je .missing

    call resolve_path
    jc .not_found
    cmp cl, 0x10
    jne .not_dir
    cmp ax, 2
    je .err_root

    push ax
    push dx

    ; Read target directory sector to verify it's empty
    mov cx, 1
    mov dx, file_buffer
    call read_sectors
    jc .read_err_pop

    mov bx, file_buffer + 64    ; skip "." and ".."
    mov cx, 2
.empty_loop:
    cmp byte [bx], 0
    je .next
    cmp byte [bx], 0xE5
    je .next

    ; Directory is not empty!
    pop dx
    pop ax
    mov si, err_not_empty
    call print_string
    ret

.next:
    add bx, 32
    inc cx
    cmp cx, 16
    jl .empty_loop

    ; Directory is empty. Free target directory sector.
    pop dx                  ; parent sector
    pop ax                  ; target sector
    
    push ax
    push dx
    mov cx, 1
    call free_sectors       ; free the target sector
    pop dx
    pop ax

    ; Now find and delete the directory entry in the parent directory (dx)
    push ax                 ; save target sector
    push dx                 ; save parent sector
    mov ax, dx              ; read parent directory sector
    mov cx, 1
    mov dx, dir_buffer
    call read_sectors
    pop dx                  ; restore parent sector in dx
    pop ax                  ; restore target sector in ax
    jc .read_err

    ; Search parent directory for entry pointing to target sector ax
    mov bx, dir_buffer
    mov cx, 0
.search:
    cmp byte [bx], 0
    je .search_next
    cmp byte [bx], 0xE5
    je .search_next
    cmp [bx + 12], ax
    je .found
.search_next:
    add bx, 32
    inc cx
    cmp cx, 16
    jl .search
    ret

.found:
    ; Mark as deleted
    mov byte [bx], 0xE5
    push ax
    push dx
    mov ax, dx              ; write back parent directory sector
    mov cx, 1
    mov dx, dir_buffer
    call write_sectors
    pop dx
    pop ax
    ret

.missing:
    mov si, err_missing_arg
    call print_string
    ret
.not_found:
    mov si, err_dir_not_found
    call print_string
    ret
.not_dir:
    mov si, err_not_dir
    call print_string
    ret
.err_root:
    mov si, err_root
    call print_string
    ret

.read_err_pop:
    pop dx
    pop ax
.read_err:
    mov si, err_disk_read
    call print_string
    ret

; ; Command: CREATE [file] [text]
cmd_create:
    mov si, [cmd_args]
    call skip_spaces
    cmp byte [si], 0
    je .missing_no_pop

    mov di, component_buf
.scan:
    cmp byte [si], 0
    je .scan_done
    cmp byte [si], ' '
    je .scan_done
    lodsb
    mov [di], al
    inc di
    jmp .scan
.scan_done:
    mov byte [di], 0

    push si                 ; Save remaining args (the text content)
    mov si, component_buf
    call resolve_path
    jnc .exists             ; If file exists, jump to .exists (which will pop si)
    pop si                  ; Restore remaining args in si, stack is clean now
    call skip_spaces

    ; Now dx = parent sector, norm_name = filename, si = text contents.
    push si
    call get_strlen
    mov cx, ax              ; cx = len
    pop si

    ; Save parent sector dx, text pointer si, and len cx
    push si
    push cx
    push dx

    ; Allocate 1 sector for the file contents
    mov cx, 1
    call allocate_sectors
    jc .disk_full           ; If full, jump to .disk_full (which pops dx, cx, si)

    pop dx                  ; dx = parent sector
    pop cx                  ; cx = len
    pop si                  ; si = text content

    ; Save them again for safe-keeping
    push ax                 ; allocated sector
    push dx                 ; parent sector
    push cx                 ; len

    ; Zero file_buffer (512 bytes)
    mov di, file_buffer
    mov bx, 512
.zero_loop:
    mov byte [di], 0
    inc di
    dec bx
    jnz .zero_loop

    ; Copy text to file_buffer
    mov di, file_buffer
.copy_text:
    cmp cx, 0
    je .text_done
    mov al, [si]
    mov [di], al
    inc si
    inc di
    dec cx
    jmp .copy_text
.text_done:

    ; Retrieve sectors for writing
    mov bp, sp
    mov ax, [bp+4]          ; ax = allocated sector
    mov cx, 1
    mov dx, file_buffer
    call write_sectors
    jc .write_err

    ; Now build the directory entry in file_buffer
    mov di, file_buffer
    mov si, norm_name
    mov cx, 11
.copy_norm_name2:
    mov al, [si]
    mov [di], al
    inc si
    inc di
    dec cx
    jnz .copy_norm_name2
    
    mov bp, sp
    mov ax, [bp+4]          ; allocated sector
    mov cx, [bp]            ; file size in bytes (text len)
    mov dx, [bp+2]          ; parent sector

    mov di, file_buffer
    mov byte [di + 11], 0   ; File attribute
    mov [di + 12], ax
    mov word [di + 14], 1   ; size in sectors
    mov [di + 16], cx       ; size in bytes
    mov [di + 18], dx       ; parent sector

    ; Write entry to parent directory
    mov bx, [current_dir_sector]
    push bx
    mov [current_dir_sector], dx
    mov di, file_buffer
    call add_directory_entry
    pop bx
    mov [current_dir_sector], bx
    jc .dir_full

    ; Clean up stack and return
    pop cx
    pop dx
    pop ax
    ret

.missing_no_pop:
    mov si, err_missing_arg
    call print_string
    ret

.missing:
    pop si
    mov si, err_missing_arg
    call print_string
    ret

.exists:
    pop si
    mov si, err_exists
    call print_string
    ret

.disk_full:
    pop dx
    pop cx
    pop si
    mov si, err_disk_full
    call print_string
    ret

.write_err:
    pop cx
    pop dx
    pop ax
    mov si, err_disk_write_str
    call print_string
    ret

.dir_full:
    pop cx
    pop dx
    pop ax
    mov si, err_dir_full_str
    call print_string
    ret

; Command: EDIT [file]
cmd_edit:
    mov si, [cmd_args]
    call skip_spaces
    cmp byte [si], 0
    je .missing

    mov di, component_buf
.scan:
    cmp byte [si], 0
    je .scan_done
    cmp byte [si], ' '
    je .scan_done
    lodsb
    mov [di], al
    inc di
    jmp .scan
.scan_done:
    mov byte [di], 0

    mov si, component_buf
    call resolve_path
    jc .new_file

    ; File exists
    cmp cl, 0x10
    je .err_is_dir

    mov byte [new_file_flag], 0
    mov [edit_start_sec], ax
    mov [edit_parent_sec], dx

    mov cx, 1
    mov dx, file_buffer
    call read_sectors
    jc .read_err

    mov ax, [bx + 16]
    mov [edit_char_count], ax
    jmp .start

.new_file:
    mov byte [new_file_flag], 1
    mov [edit_parent_sec], dx
    mov word [edit_char_count], 0

    mov si, norm_name
    mov di, edit_norm_name
    mov cx, 11
.copy_edit_name:
    mov al, [si]
    mov [di], al
    inc si
    inc di
    dec cx
    jnz .copy_edit_name

    mov di, file_buffer
    mov cx, 512
.zero_edit_buffer:
    mov byte [di], 0
    inc di
    dec cx
    jnz .zero_edit_buffer

.start:
    call clear_screen
    
    mov si, edit_header
    call print_string
    mov si, component_buf
    call print_string
    mov si, edit_header_end
    call print_string

    mov cx, [edit_char_count]
    mov si, file_buffer
.print_loop:
    jcxz .read
    lodsb
    cmp al, 0x0A
    jne .print_c
    push ax
    mov ah, 0x0E
    mov al, 0x0D
    int 0x10
    pop ax
.print_c:
    mov ah, 0x0E
    int 0x10
    dec cx
    jmp .print_loop

.read:
    mov ah, 0x00
    int 0x16

    cmp al, 0x1B            ; ESC
    je .save
    cmp al, 0x08            ; Backspace
    je .backspace
    cmp al, 0x0D            ; Enter
    je .enter

    cmp al, 32
    jl .read
    cmp al, 126
    jg .read

    mov bx, [edit_char_count]
    cmp bx, 500
    jae .read

    mov [file_buffer + bx], al
    inc bx
    mov [edit_char_count], bx

    mov ah, 0x0E
    int 0x10
    jmp .read

.backspace:
    mov bx, [edit_char_count]
    cmp bx, 0
    je .read
    
    dec bx
    mov [edit_char_count], bx
    mov byte [file_buffer + bx], 0

    mov ah, 0x0E
    mov al, 0x08
    int 0x10
    mov al, ' '
    int 0x10
    mov al, 0x08
    int 0x10
    jmp .read

.enter:
    mov bx, [edit_char_count]
    cmp bx, 500
    jae .read

    mov byte [file_buffer + bx], 0x0A
    inc bx
    mov [edit_char_count], bx

    mov ah, 0x0E
    mov al, 0x0D
    int 0x10
    mov al, 0x0A
    int 0x10
    jmp .read

.save:
    cmp byte [new_file_flag], 1
    je .save_new

    ; Existing
    mov ax, [edit_start_sec]
    mov cx, 1
    mov dx, file_buffer
    call write_sectors
    jc .write_err_edit

    mov ax, [edit_parent_sec]
    mov cx, 1
    mov dx, dir_buffer
    call read_sectors
    jc .write_err_edit

    mov bx, dir_buffer
    mov cx, 0
.find:
    cmp byte [bx], 0
    je .find_next
    cmp byte [bx], 0xE5
    je .find_next
    mov ax, [edit_start_sec]
    cmp [bx + 12], ax
    je .update
.find_next:
    add bx, 32
    inc cx
    cmp cx, 16
    jl .find
    jmp .exit_edit

.update:
    mov ax, [edit_char_count]
    mov [bx + 16], ax
    mov ax, [edit_parent_sec]
    mov cx, 1
    mov dx, dir_buffer
    call write_sectors
    jc .write_err_edit
    jmp .exit_edit

.save_new:
    mov cx, 1
    call allocate_sectors
    jc .disk_full

    mov [edit_start_sec], ax
    mov cx, 1
    mov dx, file_buffer
    call write_sectors
    jc .write_err_edit

    mov di, file_buffer
    mov si, edit_norm_name
    mov cx, 11
.copy_save_name:
    mov al, [si]
    mov [di], al
    inc si
    inc di
    dec cx
    jnz .copy_save_name
    
    mov di, file_buffer
    mov byte [di + 11], 0
    mov ax, [edit_start_sec]
    mov [di + 12], ax
    mov word [di + 14], 1
    mov ax, [edit_char_count]
    mov [di + 16], ax
    mov ax, [edit_parent_sec]
    mov [di + 18], ax

    mov bx, [current_dir_sector]
    push bx
    mov ax, [edit_parent_sec]
    mov [current_dir_sector], ax
    mov di, file_buffer
    call add_directory_entry
    pop bx
    mov [current_dir_sector], bx
    jc .dir_full

.exit_edit:
    call clear_screen
    mov si, save_success_msg
    call print_string
    ret

.missing:
    mov si, err_missing_arg
    call print_string
    ret
.err_is_dir:
    mov si, err_is_dir
    call print_string
    ret
.read_err:
    mov si, err_disk_read
    call print_string
    ret
.write_err_edit:
    call clear_screen
    mov si, err_disk_write_str
    call print_string
    ret
.disk_full:
    call clear_screen
    mov si, err_disk_full
    call print_string
    ret
.dir_full:
    call clear_screen
    mov si, err_dir_full_str
    call print_string
    ret

; Command: DEL [file]
cmd_del:
    mov si, [cmd_args]
    call skip_spaces
    cmp byte [si], 0
    je .missing

    call resolve_path
    jc .not_found
    cmp cl, 0x10
    je .is_dir

    mov ax, [bx + 12]
    mov cx, [bx + 14]
    push ax
    push cx
    push dx                 ; parent

    call free_sectors

    pop dx
    pop cx
    pop ax

    ; Mark deleted
    push dx                 ; Save parent sector
    push ax
    mov ax, dx
    mov cx, 1
    mov dx, dir_buffer
    call read_sectors
    pop ax
    pop dx                  ; Restore parent sector
    jc .read_err

    mov bx, dir_buffer
    mov cx, 0
.search:
    cmp byte [bx], 0
    je .next
    cmp byte [bx], 0xE5
    je .next
    cmp [bx + 12], ax
    je .found
.next:
    add bx, 32
    inc cx
    cmp cx, 16
    jl .search
    ret

.found:
    mov byte [bx], 0xE5
    mov ax, dx
    mov cx, 1
    mov dx, dir_buffer
    call write_sectors
    ret

.missing:
    mov si, err_missing_arg
    call print_string
    ret
.not_found:
    mov si, err_file_not_found
    call print_string
    ret
.is_dir:
    mov si, err_is_dir_del
    call print_string
    ret
.read_err:
    mov si, err_disk_read
    call print_string
    ret

; Command: REN [old] [new]
cmd_ren:
    mov si, [cmd_args]
    call skip_spaces
    cmp byte [si], 0
    je .missing
    
    mov di, si
.scan:
    cmp byte [di], 0
    je .missing
    cmp byte [di], ' '
    je .found_space
    inc di
    jmp .scan

.found_space:
    mov byte [di], 0
    inc di
    push di                 ; new name pointer

    call resolve_path
    pop di
    jc .old_not_found

    push ax                 ; old sector
    push dx                 ; parent
    push di

    mov si, di
    call skip_spaces
    cmp byte [si], 0
    je .missing_pop
    call normalize_name

    pop di
    pop dx
    pop ax

    push ax
    push dx

    ; check if new name exists
    push ax
    mov ax, dx
    mov cx, 1
    mov dx, file_buffer
    call read_sectors
    pop ax
    jc .read_err_pop

    mov bx, file_buffer
    mov cx, 0
.check_new:
    cmp byte [bx], 0
    je .next_new
    cmp byte [bx], 0xE5
    je .next_new
    
    push si
    push di
    mov si, bx
    mov di, norm_name
    call strcmp_11
    pop di
    pop si
    jz .new_exists

.next_new:
    add bx, 32
    inc cx
    cmp cx, 16
    jl .check_new

    pop dx
    pop ax

    ; update name
    push dx                 ; Save parent sector
    push ax
    mov ax, dx
    mov cx, 1
    mov dx, dir_buffer
    call read_sectors
    pop ax
    pop dx                  ; Restore parent sector
    jc .read_err

    mov bx, dir_buffer
    mov cx, 0
.find_old:
    cmp byte [bx], 0
    je .next_old
    cmp byte [bx], 0xE5
    je .next_old
    cmp [bx + 12], ax
    je .found_old
.next_old:
    add bx, 32
    inc cx
    cmp cx, 16
    jl .find_old
    ret

.found_old:
    mov di, bx
    mov si, norm_name
    mov cx, 11
.copy_ren_name:
    mov al, [si]
    mov [di], al
    inc si
    inc di
    dec cx
    jnz .copy_ren_name

    mov ax, dx
    mov cx, 1
    mov dx, dir_buffer
    call write_sectors
    ret

.missing_pop:
    pop di
    pop dx
    pop ax
.missing:
    mov si, err_missing_arg
    call print_string
    ret
.old_not_found:
    mov si, err_file_not_found
    call print_string
    ret
.new_exists:
    pop dx
    pop ax
    mov si, err_exists
    call print_string
    ret
.read_err_pop:
    pop dx
    pop ax
.read_err:
    mov si, err_disk_read
    call print_string
    ret

; Command: MV [src] [dest]
cmd_mv:
    mov si, [cmd_args]
    call skip_spaces
    cmp byte [si], 0
    je .missing
    
    mov di, si
.scan:
    cmp byte [di], 0
    je .missing
    cmp byte [di], ' '
    je .found_space
    inc di
    jmp .scan

.found_space:
    mov byte [di], 0
    inc di
    push di                 ; PUSH: dest path string pointer

    ; Now SI points to src path. Let's resolve it.
    call resolve_path
    jc .src_not_found_pop_dest

    push ax                 ; Save src sector
    push dx                 ; Save src parent sector

    push si
    mov di, file_buffer + 256
    mov si, bx
    mov cx, 32
.copy_mv:
    mov al, [si]
    mov [di], al
    inc si
    inc di
    dec cx
    jnz .copy_mv
    pop si

    pop dx                  ; Restore src parent sector
    pop ax                  ; Restore src sector
    pop si                  ; si = dest path string pointer
    
    push ax                 ; PUSH: src sector
    push dx                 ; PUSH: src parent sector

    call skip_spaces
    call resolve_path       ; Resolve dest path
    jc .dest_err            ; If dest path fails to resolve, jump to .dest_err

    cmp cl, 0x10            ; dest MUST be a directory
    jne .dest_not_dir

    pop dx                  ; dx = src parent sector
    pop si                  ; si = src sector
    
    mov di, file_buffer + 256
    mov [di + 18], ax       ; set new parent sector to dest sector (ax)

    push ax                 ; PUSH: dest sector (new parent)
    push si                 ; PUSH: src sector

    mov ax, dx              ; ax = src parent sector
    mov cx, 1
    mov dx, dir_buffer
    call read_sectors
    pop si                  ; pop src sector
    jc .read_err_pop_dest

    ; Find and delete entry matching src sector
    mov bx, dir_buffer
    mov cx, 0
.search_src:
    cmp byte [bx], 0
    je .next_src
    cmp byte [bx], 0xE5
    je .next_src
    cmp [bx + 12], si
    je .found_src
.next_src:
    add bx, 32
    inc cx
    cmp cx, 16
    jl .search_src

    pop ax                  ; pop dest sector
    ret

.found_src:
    mov byte [bx], 0xE5
    mov ax, [bx + 18]       ; ax = src parent sector
    mov cx, 1
    mov dx, dir_buffer
    call write_sectors
    jc .write_err_pop_dest

    pop ax                  ; ax = dest sector (new parent)

    mov bx, [current_dir_sector]
    push bx
    mov [current_dir_sector], ax
    mov di, file_buffer + 256
    call add_directory_entry
    pop bx
    mov [current_dir_sector], bx
    jc .dir_full
    ret

.missing:
    mov si, err_missing_arg
    call print_string
    ret

.src_not_found_pop_dest:
    pop di
.src_not_found:
    mov si, err_file_not_found
    call print_string
    ret

.dest_err:
    pop dx
    pop ax
    mov si, err_dest_invalid
    call print_string
    ret

.dest_not_dir:
    pop dx
    pop ax
    mov si, err_dest_not_dir
    call print_string
    ret

.read_err_pop_dest:
    pop ax
.read_err:
    mov si, err_disk_read
    call print_string
    ret

.write_err_pop_dest:
    pop ax
    mov si, err_disk_write_str
    call print_string
    ret

.dir_full:
    mov si, err_dir_full_str
    call print_string
    ret

; Command: TYPE [file]
cmd_type:
    mov si, [cmd_args]
    call skip_spaces
    cmp byte [si], 0
    je .missing

    call resolve_path
    jc .not_found
    cmp cl, 0x10
    je .is_dir

    mov ax, [bx + 12]       ; sector
    mov cx, [bx + 14]       ; sectors count
    push bx

    mov dx, file_buffer
    call read_sectors
    pop bx
    jc .read_err

    mov si, file_buffer
    mov cx, [bx + 16]       ; size in bytes
.print:
    jcxz .done
    lodsb
    cmp al, 0x0A
    jne .print_c
    push ax
    mov ah, 0x0E
    mov al, 0x0D
    int 0x10
    pop ax
.print_c:
    mov ah, 0x0E
    int 0x10
    dec cx
    jmp .print

.done:
    mov si, newline
    call print_string
    ret

.missing:
    mov si, err_missing_arg
    call print_string
    ret
.not_found:
    mov si, err_file_not_found
    call print_string
    ret
.is_dir:
    mov si, err_is_dir
    call print_string
    ret
.read_err:
    mov si, err_disk_read
    call print_string
    ret

; Command: RUN [prog]
cmd_run:
    mov si, [cmd_args]
    call skip_spaces
    cmp byte [si], 0
    je .missing

    call resolve_path
    jc .not_found
    cmp cl, 0x10
    je .is_dir

    mov ax, [bx + 12]
    mov cx, [bx + 14]

    push ax
    push cx
    mov ax, 0x1000
    mov es, ax
    xor dx, dx
    pop cx
    pop ax

    call read_sectors
    jc .read_err

    push ds
    push es

    mov ax, 0x1000
    mov es, ax
    db 0x9A, 0x00, 0x00, 0x00, 0x10

    pop es
    pop ds

    mov ax, cs
    mov ds, ax
    mov es, ax
    ret

.missing:
    mov si, err_missing_arg
    call print_string
    ret
.not_found:
    mov si, err_file_not_found
    call print_string
    ret
.is_dir:
    mov si, err_is_dir
    call print_string
    ret
.read_err:
    mov si, err_disk_read
    call print_string
    ret

; ---------------------------------------------------------------------
; String / Utility functions
; ---------------------------------------------------------------------

skip_spaces:
.loop:
    cmp byte [si], ' '
    jne .done
    inc si
    jmp .loop
.done:
    ret

get_first_word:
    push ax
    push di
    mov di, cmd_name
    call skip_spaces
.loop:
    lodsb
    cmp al, 0
    je .done_null
    cmp al, ' '
    je .done_space
    mov [di], al
    inc di
    jmp .loop
.done_space:
    mov byte [di], 0
    pop di
    pop ax
    ret
.done_null:
    dec si
    mov byte [di], 0
    pop di
    pop ax
    ret

strcmp:
    push ax
    push si
    push di
.loop:
    lodsb
    mov ah, [di]
    
    cmp al, 'A'
    jl .skip_al
    cmp al, 'Z'
    jg .skip_al
    add al, 32
.skip_al:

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
    or al, 1
    jmp .done
.equal:
    xor al, al
.done:
    pop di
    pop si
    pop ax
    ret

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

atoi:
    xor ax, ax
    xor cx, cx
.check:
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
    mul dx
    xor bh, bh
    add ax, bx
    inc si
    jmp .loop
.done:
    cmp cx, 1
    jne .exit
    neg ax
.exit:
    ret

itoa:
    push bx
    push cx
    push dx
    push di

    mov di, num_buf + 10
    mov byte [di], 0
    mov cx, 0
    cmp ax, 0
    jge .digits
    neg ax
    mov cx, 1

.digits:
    mov bx, 10
    xor dx, dx
    div bx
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
    mov si, di
    pop di
    pop dx
    pop cx
    pop bx
    ret

; ---------------------------------------------------------------------
; Data Area
; ---------------------------------------------------------------------
boot_drive          db 0
num_heads           db 2
sectors_per_track   db 18

current_drive       db 'C'
part_start_lba      dw 17
part_sectors        dw 1399
current_dir_sector  dw 2
current_path        times 64 db 0

part1_lba           dw 17
part1_sectors       dw 1399
part2_lba           dw 1416
part2_sectors       dw 1440

temp_dir_sector     dw 0
norm_name           times 12 db 0
component_buf       times 64 db 0

new_file_flag       db 0
edit_start_sec      dw 0
edit_parent_sec     dw 0
edit_char_count     dw 0
edit_norm_name      times 12 db 0

newline             db 0x0D, 0x0A, 0
dot_space           db ". ", 0
dot_two_spaces      db ".  ", 0
bytes_str           db " bytes", 0x0D, 0x0A, 0
dir_str             db "<DIR>", 0x0D, 0x0A, 0

welcome_msg         db "==============================================", 0x0D, 0x0A
                    db "*     TERCOMP - Terminal Computer v2.0.0     *", 0x0D, 0x0A
                    db "==============================================", 0x0D, 0x0A
                    db "Ready. Type 'help' for available commands.", 0x0D, 0x0A, 0x0D, 0x0A, 0

help_text           db "Available commands:", 0x0D, 0x0A
                    db "  help         - Display this list of commands", 0x0D, 0x0A
                    db "  ver          - Print operating system version", 0x0D, 0x0A
                    db "  clear        - Clear the screen", 0x0D, 0x0A
                    db "  echo [arg]   - Print argument string to terminal", 0x0D, 0x0A
                    db "  calc [exp]   - Simple calculator (e.g. calc 10 + 5)", 0x0D, 0x0A
                    db "  dir [path]   - List files and folders", 0x0D, 0x0A
                    db "  cd [path]    - Change directory", 0x0D, 0x0A
                    db "  mkdir [name] - Create directory", 0x0D, 0x0A
                    db "  rmdir [name] - Remove directory", 0x0D, 0x0A
                    db "  create [file]- Create new text file", 0x0D, 0x0A
                    db "  edit [file]  - Open fullscreen interactive text editor", 0x0D, 0x0A
                    db "  del [file]   - Delete file", 0x0D, 0x0A
                    db "  ren [o] [n]  - Rename file/directory", 0x0D, 0x0A
                    db "  mv [s] [d]   - Move file/directory", 0x0D, 0x0A
                    db "  type [file]  - Print contents of text file", 0x0D, 0x0A
                    db "  run [prog]   - Load and execute program from disk", 0x0D, 0x0A
                    db "  [drive]:     - Switch drive (C: or D:)", 0x0D, 0x0A
                    db "  reboot       - Restart computer", 0x0D, 0x0A
                    db "  shutdown     - Power off system (via APM)", 0x0D, 0x0A, 0 

ver_text            db "TERCOMP (Terminal Computer OS) Version 2.0.0 (TerFS Partitions)", 0x0D, 0x0A
                    db "Compiled with NASM. (C) 2026 TERCOMP Project.", 0x0D, 0x0A, 0

dir_header          db "Disk Directory:", 0x0D, 0x0A
                    db "IDX FILENAME        SIZE", 0x0D, 0x0A
                    db "--- --------        ----", 0x0D, 0x0A, 0

shutdown_msg        db "Shutting down system...", 0x0D, 0x0A, 0

; Command names
str_help            db "help", 0
str_ver             db "ver", 0
str_clear           db "clear", 0
str_echo            db "echo", 0
str_calc            db "calc", 0
str_dir             db "dir", 0
str_cd              db "cd", 0
str_mkdir           db "mkdir", 0
str_rmdir           db "rmdir", 0
str_create          db "create", 0
str_edit            db "edit", 0
str_del             db "del", 0
str_ren             db "ren", 0
str_mv              db "mv", 0
str_type            db "type", 0
str_run             db "run", 0
str_reboot          db "reboot", 0
str_shutdown        db "shutdown", 0

; Error messages
err_unknown         db "Error: Unknown command. Type 'help' for command list.", 0x0D, 0x0A, 0
err_calc_op         db "Error: Invalid calculation. Format: calc <num> <+|-|*|/> <num>", 0x0D, 0x0A, 0
err_div_zero        db "Error: Division by zero.", 0x0D, 0x0A, 0
err_disk_read       db "Error: Disk read failure.", 0x0D, 0x0A, 0
err_file_not_found  db "Error: File not found.", 0x0D, 0x0A, 0
err_shutdown        db "Error: APM Shutdown failed or not supported.", 0x0D, 0x0A, 0
err_dir_not_found   db "Error: Directory not found.", 0x0D, 0x0A, 0
err_not_dir         db "Error: Path is not a directory.", 0x0D, 0x0A, 0
err_is_dir          db "Error: Cannot edit or type a directory.", 0x0D, 0x0A, 0
err_is_dir_del      db "Error: Cannot delete a directory (use rmdir).", 0x0D, 0x0A, 0
err_missing_arg     db "Error: Missing argument.", 0x0D, 0x0A, 0
err_exists          db "Error: File or directory already exists.", 0x0D, 0x0A, 0
err_disk_full       db "Error: Disk full.", 0x0D, 0x0A, 0
err_disk_write_str   db "Error: Disk write failure.", 0x0D, 0x0A, 0
err_dir_full_str    db "Error: Directory is full (max 16 entries).", 0x0D, 0x0A, 0
err_root            db "Error: Cannot delete root directory.", 0x0D, 0x0A, 0
err_not_empty       db "Error: Directory is not empty.", 0x0D, 0x0A, 0
err_dest_invalid    db "Error: Destination does not exist.", 0x0D, 0x0A, 0
err_dest_not_dir    db "Error: Destination is not a directory.", 0x0D, 0x0A, 0
err_invalid_drive   db "Error: Invalid drive. Available drives: C:, D:", 0x0D, 0x0A, 0

edit_header         db "================================================================================", 0x0D, 0x0A
                    db "*                     TERCOMP TEXT EDITOR - FILE: ", 0
edit_header_end     db "                     *", 0x0D, 0x0A
                    db "================================================================================", 0x0D, 0x0A, 0
save_success_msg    db "File saved successfully.", 0x0D, 0x0A, 0

; Buffers
cmd_buffer          times 64 db 0
cmd_name            times 16 db 0
cmd_args            dw 0
num_buf             times 12 db 0

align 512
dir_buffer          times 512 db 0   ; Directory sector buffer (512 bytes)
file_buffer:                         ; File data buffer starts right after kernel data
