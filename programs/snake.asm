; =====================================================================
; TERCOMP External Program - snake.asm (Classic Snake Game)
; =====================================================================
[bits 16]
[org 0x0000]                ; Loaded at 0x1000:0000 (offset 0)

start:
    ; Set segment registers to match CS (0x1000)
    mov ax, cs
    mov ds, ax
    mov es, ax

    jmp menu_loop

start_game:
    call init_game
    call clear_screen
    call draw_borders
    call draw_score
    call spawn_apple

    ; Draw initial snake segments
    mov cx, [snake_len]
    xor bx, bx
.draw_init_loop:
    mov dh, [snake_y + bx]
    mov dl, [snake_x + bx]
    call set_cursor
    cmp bx, 0
    jne .body_char
    mov al, 'O'
    jmp .print
.body_char:
    mov al, 'o'
.print:
    call print_char
    inc bx
    loop .draw_init_loop

    jmp game_loop

game_loop:
    call check_keyboard

    ; Apply direction update if it's not opposite of current_dir
    mov al, [new_dir]
    mov ah, [current_dir]
    xor al, ah
    cmp al, 1
    je .no_dir_update
    mov al, [new_dir]
    mov [current_dir], al
.no_dir_update:

    ; Calculate next head position
    mov al, [snake_x]
    mov ah, [snake_y]

    cmp byte [current_dir], 0
    je .move_up
    cmp byte [current_dir], 1
    je .move_down
    cmp byte [current_dir], 2
    je .move_left
    cmp byte [current_dir], 3
    je .move_right
    jmp .head_calc_done

.move_up:
    dec ah
    jmp .head_calc_done
.move_down:
    inc ah
    jmp .head_calc_done
.move_left:
    dec al
    jmp .head_calc_done
.move_right:
    inc al
    jmp .head_calc_done

.head_calc_done:
    mov [next_head_x], al
    mov [next_head_y], ah

    ; Check Wall Wrap vs Solid Border Wall
    cmp byte [selected_wrap], 0 ; Wrap = Yes?
    jne .solid_borders

    ; Wrap around logic (Play area is X:[1,78], Y:[2,23])
    cmp byte [next_head_x], 0
    jg .check_wrap_right
    mov byte [next_head_x], 78
    jmp .check_wrap_top
.check_wrap_right:
    cmp byte [next_head_x], 79
    jl .check_wrap_top
    mov byte [next_head_x], 1
    jmp .check_wrap_top

.check_wrap_top:
    cmp byte [next_head_y], 1
    jg .check_wrap_bottom
    mov byte [next_head_y], 23
    jmp .wrap_done
.check_wrap_bottom:
    cmp byte [next_head_y], 24
    jl .wrap_done
    mov byte [next_head_y], 2
    jmp .wrap_done
.wrap_done:
    jmp .bounds_checked

.solid_borders:
    ; Die on border walls
    cmp byte [next_head_x], 0
    jle .trigger_game_over
    cmp byte [next_head_x], 79
    jge .trigger_game_over
    cmp byte [next_head_y], 1
    jle .trigger_game_over
    cmp byte [next_head_y], 24
    jge .trigger_game_over
    jmp .bounds_checked

.trigger_game_over:
    jmp game_over

.bounds_checked:
    ; Check Apple collision before shifting
    mov al, [next_head_x]
    cmp al, [apple_x]
    jne .no_apple_eaten
    mov al, [next_head_y]
    cmp al, [apple_y]
    jne .no_apple_eaten

    ; Apple Eaten!
    inc byte [score]
    call draw_score

    cmp word [snake_len], 128
    jge .skip_len_inc
    inc word [snake_len]
.skip_len_inc:
    call spawn_apple
    jmp .shift_body

.no_apple_eaten:
    ; Erase tail from screen
    mov bx, [snake_len]
    dec bx
    mov dh, [snake_y + bx]
    mov dl, [snake_x + bx]
    call set_cursor
    mov al, ' '
    call print_char

.shift_body:
    ; Shift arrays (from tail to head)
    mov cx, [snake_len]
    dec cx
    jz .insert_head
    mov bx, [snake_len]
    dec bx
.shift_loop:
    mov al, [snake_x + bx - 1]
    mov [snake_x + bx], al
    mov al, [snake_y + bx - 1]
    mov [snake_y + bx], al
    dec bx
    loop .shift_loop

.insert_head:
    ; Insert new head coordinates
    mov al, [next_head_x]
    mov [snake_x], al
    mov al, [next_head_y]
    mov [snake_y], al

    ; Check self collision (compare index 0 with indices 1 to len-1)
    mov cx, [snake_len]
    dec cx
    jz .self_check_done     ; length is 1, no body segments
    mov bx, 1
.self_collision_loop:
    mov al, [snake_x]
    cmp al, [snake_x + bx]
    jne .next_self_seg
    mov al, [snake_y]
    cmp al, [snake_y + bx]
    je .trigger_game_over   ; Self-collision! Game Over.
.next_self_seg:
    inc bx
    loop .self_collision_loop

.self_check_done:
    ; Draw new body segment at index 1 (old head)
    mov cx, [snake_len]
    cmp cx, 1
    jle .draw_head
    mov dh, [snake_y + 1]
    mov dl, [snake_x + 1]
    call set_cursor
    mov al, 'o'
    call print_char

.draw_head:
    ; Draw new head segment
    mov dh, [snake_y]
    mov dl, [snake_x]
    call set_cursor
    mov al, 'O'
    call print_char

    call delay
    jmp game_loop

quit_game:
    call clear_screen
    retf                    ; Far return to kernel shell

; ---------------------------------------------------------------------
; Game Over logic
; ---------------------------------------------------------------------
game_over:
    ; Update High Score
    mov al, [score]
    cmp al, [high_score]
    jle .no_new_high
    mov [high_score], al
.no_new_high:

    call clear_screen

    mov dh, 6
    mov dl, 15
    call set_cursor
    mov si, game_over_title_1
    call print_string

    mov dh, 7
    mov dl, 15
    call set_cursor
    mov si, game_over_title_2
    call print_string

    mov dh, 8
    mov dl, 15
    call set_cursor
    mov si, game_over_title_3
    call print_string

    ; Print Score details
    mov al, [score]
    mov di, score_str_gameover + 13
    call write_dec2

    mov al, [high_score]
    mov di, score_str_gameover + 29
    call write_dec2

    mov dh, 11
    mov dl, 15
    call set_cursor
    mov si, score_str_gameover
    call print_string

    mov dh, 14
    mov dl, 15
    call set_cursor
    mov si, press_key_msg
    call print_string

    ; Wait for keypress
    mov ah, 0x00
    int 0x16

    jmp quit_game

; ---------------------------------------------------------------------
; Helper: Initialize Game Variables
; ---------------------------------------------------------------------
init_game:
    mov word [snake_len], 4
    mov byte [current_dir], 3    ; Right
    mov byte [new_dir], 3
    mov byte [score], 0

    ; Set initial snake body: head at 40, body elements at 39, 38, 37
    mov byte [snake_x], 40
    mov byte [snake_y], 12
    mov byte [snake_x + 1], 39
    mov byte [snake_y + 1], 12
    mov byte [snake_x + 2], 38
    mov byte [snake_y + 2], 12
    mov byte [snake_x + 3], 37
    mov byte [snake_y + 3], 12

    ; Initialize LCG Seed
    mov ah, 0x00
    int 0x1A
    mov [seed], dx
    ret

; ---------------------------------------------------------------------
; Helper: Clear screen
; ---------------------------------------------------------------------
clear_screen:
    push ax
    push bx
    push cx
    push dx
    mov ax, 0x0600
    mov bh, 0x07
    xor cx, cx
    mov dx, 0x194F
    int 0x10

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
; Helper: Draw Game Borders
; ---------------------------------------------------------------------
draw_borders:
    ; Draw Top Border (row 1, col 0..79)
    mov dh, 1
    mov dl, 0
    call set_cursor
    mov cx, 80
.top_loop:
    mov al, '='
    call print_char
    loop .top_loop

    ; Draw Bottom Border (row 24, col 0..78)
    mov dh, 24
    mov dl, 0
    call set_cursor
    mov cx, 79
.bottom_loop:
    mov al, '='
    call print_char
    loop .bottom_loop

    ; Draw Left and Right Borders (rows 2..23)
    mov dh, 2
.vertical_loop:
    cmp dh, 24
    jge .done

    ; Left border (col 0)
    mov dl, 0
    call set_cursor
    mov al, '|'
    call print_char

    ; Right border (col 79)
    mov dl, 79
    call set_cursor
    mov al, '|'
    call print_char

    inc dh
    jmp .vertical_loop
.done:
    ret

; ---------------------------------------------------------------------
; Helper: Draw Score Header
; ---------------------------------------------------------------------
draw_score:
    call update_score_str
    mov dh, 0
    mov dl, 30
    call set_cursor
    mov si, score_str
    call print_string
    ret

; ---------------------------------------------------------------------
; Helper: Update Score text
; ---------------------------------------------------------------------
update_score_str:
    mov al, [score]
    mov di, score_str + 7
    call write_dec2

    mov al, [high_score]
    mov di, score_str + 17
    call write_dec2
    ret

; ---------------------------------------------------------------------
; Helper: Write decimal value (AL) as 2 characters at DI
; ---------------------------------------------------------------------
write_dec2:
    push ax
    push cx
    push dx

    xor ah, ah
    mov cl, 10
    div cl                 ; AL = quotient (tens), AH = remainder (ones) (IDIV in emulator)
    add al, '0'
    mov [di], al
    add ah, '0'
    mov [di + 1], ah

    pop dx
    pop cx
    pop ax
    ret

; ---------------------------------------------------------------------
; Helper: Spawn Apple (LCG based, checks no overlap with snake)
; ---------------------------------------------------------------------
spawn_apple:
.generate:
    ; X in [1, 78] -> CX = 78
    call rand_16
    mov cx, 0x7FFF
    and ax, cx              ; Positive (avoid short opcode 0x25)
    xor dx, dx
    mov cx, 78
    div cx                 ; DX = remainder (0..77) (IDIV in emulator)
    add dl, 1
    mov [temp_apple_x], dl

    ; Y in [2, 23] -> CX = 22
    call rand_16
    mov cx, 0x7FFF
    and ax, cx              ; Positive (avoid short opcode 0x25)
    xor dx, dx
    mov cx, 22
    div cx                 ; DX = remainder (0..21) (IDIV in emulator)
    add dl, 2
    mov [temp_apple_y], dl

    ; Check collision with snake segments
    mov cx, [snake_len]
    xor bx, bx
.check_overlap:
    mov al, [temp_apple_x]
    cmp al, [snake_x + bx]
    jne .next_seg
    mov al, [temp_apple_y]
    cmp al, [snake_y + bx]
    je .generate            ; Collides! Regen.
.next_seg:
    inc bx
    loop .check_overlap

    ; Set apple position
    mov al, [temp_apple_x]
    mov [apple_x], al
    mov al, [temp_apple_y]
    mov [apple_y], al

    ; Render apple
    mov dh, [apple_y]
    mov dl, [apple_x]
    call set_cursor
    mov al, '@'
    call print_char
    ret

; ---------------------------------------------------------------------
; Helper: Pseudo-random LCG step
; ---------------------------------------------------------------------
rand_16:
    push dx
    push cx

    mov ax, [seed]
    mov cx, 25173
    imul cx                 ; AX = AX * 25173
    add ax, 13849
    mov [seed], ax

    pop cx
    pop dx
    ret

; ---------------------------------------------------------------------
; Helper: Delay (throttled using INT 1Ah ticks)
; ---------------------------------------------------------------------
delay:
    push ax
    push bx
    push cx
    push dx

    mov ah, 0x00
    int 0x1A
    mov bx, dx

.wait:
    mov ah, 0x00
    int 0x1A
    mov cx, dx
    sub cx, bx              ; CX = elapsed ticks
    
    ; Determine target ticks based on selected_speed
    xor ax, ax
    cmp byte [selected_speed], 0
    je .slow_delay
    cmp byte [selected_speed], 2
    je .fast_delay
    ; Normal speed (2 ticks)
    mov al, 2
    jmp .compare
.slow_delay:
    mov al, 4
    jmp .compare
.fast_delay:
    mov al, 1
.compare:
    cmp cx, ax
    jl .wait

    pop dx
    pop cx
    pop bx
    pop ax
    ret

; ---------------------------------------------------------------------
; Helper: Print String (SI = points to null-terminated string)
; ---------------------------------------------------------------------
print_string:
    push ax
    push si
.loop:
    lodsb
    or al, al
    jz .done
    call print_char
    jmp .loop
.done:
    pop si
    pop ax
    ret

; ---------------------------------------------------------------------
; Helper: Set Cursor
; ---------------------------------------------------------------------
set_cursor:
    push ax
    push bx
    push dx
    mov ah, 0x02
    mov bh, 0
    int 0x10
    pop dx
    pop bx
    pop ax
    ret

; ---------------------------------------------------------------------
; Helper: Print Character (AL = char)
; ---------------------------------------------------------------------
print_char:
    push ax
    push bx
    mov ah, 0x0E
    mov bh, 0
    int 0x10
    pop bx
    pop ax
    ret

; ---------------------------------------------------------------------
; Helper: Check Keyboard (Non-blocking, drains key buffer)
; ---------------------------------------------------------------------
check_keyboard:
.loop:
    mov ah, 0x01
    int 0x16
    jz .done

    mov ah, 0x00
    int 0x16

    cmp al, 'q'
    je .quit_pressed
    cmp al, 'Q'
    je .quit_pressed

    cmp al, 'w'
    je .set_up
    cmp al, 'W'
    je .set_up
    cmp al, 's'
    je .set_down
    cmp al, 'S'
    je .set_down
    cmp al, 'a'
    je .set_left
    cmp al, 'A'
    je .set_left
    cmp al, 'd'
    je .set_right
    cmp al, 'D'
    je .set_right

    cmp al, 0xE0
    je .extended_key
    cmp al, 0x00            ; Extended key (QEMU / Real BIOS)
    je .extended_key
    jmp .loop

.extended_key:
    push bx
    mov bh, ah              ; Save scan code in BH
    mov ah, 0x01            ; Check if next byte is immediately waiting
    int 0x16
    jz .real_bios
    mov ah, 0x00
    int 0x16                ; Read scan code from queue
    pop bx
    jmp .extended_done
.real_bios:
    mov al, bh              ; Real BIOS: restore scan code from BH to AL
    pop bx
.extended_done:

    cmp al, 0x48            ; Up Arrow
    je .set_up
    cmp al, 0x50            ; Down Arrow
    je .set_down
    cmp al, 0x4B            ; Left Arrow
    je .set_left
    cmp al, 0x4D            ; Right Arrow
    je .set_right
    jmp .loop

.set_up:
    mov byte [new_dir], 0
    jmp .loop
.set_down:
    mov byte [new_dir], 1
    jmp .loop
.set_left:
    mov byte [new_dir], 2
    jmp .loop
.set_right:
    mov byte [new_dir], 3
    jmp .loop

.quit_pressed:
    pop ax                  ; Pop near return address from call check_keyboard
    jmp quit_game

.done:
    ret

; ---------------------------------------------------------------------
; Settings Menu Loop
; ---------------------------------------------------------------------
menu_loop:
    call draw_settings_screen

.wait_key:
    mov ah, 0x00
    int 0x16

    cmp al, 'q'
    je quit_menu
    cmp al, 'Q'
    je quit_menu

    cmp al, 0x0D            ; Enter starts game
    je start_game

    cmp al, ' '             ; Space toggles selection
    je .toggle_selection

    cmp al, 0xE0            ; Extended arrow key?
    je .extended_key
    cmp al, 0x00            ; Extended key (QEMU / Real BIOS)
    je .extended_key
    jmp .wait_key

.extended_key:
    push bx
    mov bh, ah              ; Save scan code in BH
    mov ah, 0x01            ; Check if next byte is immediately waiting
    int 0x16
    jz .real_bios
    mov ah, 0x00
    int 0x16                ; Read scan code from queue
    pop bx
    jmp .extended_done
.real_bios:
    mov al, bh              ; Real BIOS: restore scan code from BH to AL
    pop bx
.extended_done:

    cmp al, 0x48            ; Up Arrow
    je .move_up
    cmp al, 0x50            ; Down Arrow
    je .move_down
    cmp al, 0x4B            ; Left Arrow
    je .move_left
    cmp al, 0x4D            ; Right Arrow
    je .move_right
    jmp .wait_key

.move_up:
    mov byte [focus_row], 0
    cmp byte [focus_col], 2
    jle .update_menu
    mov byte [focus_col], 1
    jmp .update_menu

.move_down:
    mov byte [focus_row], 1
    cmp byte [focus_col], 1
    jle .update_menu
    mov byte [focus_col], 1
    jmp .update_menu

.move_left:
    cmp byte [focus_col], 0
    je .wait_key
    dec byte [focus_col]
    jmp .update_menu

.move_right:
    mov al, [focus_row]
    cmp al, 0
    je .right_row_0
    ; Row 1 (Wrap): max col is 1
    cmp byte [focus_col], 1
    je .wait_key
    inc byte [focus_col]
    jmp .update_menu
.right_row_0:
    ; Row 0 (Speed): max col is 2
    cmp byte [focus_col], 2
    je .wait_key
    inc byte [focus_col]
    jmp .update_menu

.toggle_selection:
    mov al, [focus_row]
    cmp al, 0
    je .toggle_speed
    ; Toggle Wrap
    mov al, [focus_col]
    mov [selected_wrap], al
    jmp .update_menu
.toggle_speed:
    ; Toggle Speed
    mov al, [focus_col]
    mov [selected_speed], al

.update_menu:
    call redraw_checkboxes
    jmp .wait_key

quit_menu:
    call clear_screen
    retf

; ---------------------------------------------------------------------
; Settings Menu UI Renderer
; ---------------------------------------------------------------------
draw_settings_screen:
    call clear_screen

    ; Draw Title Frame
    mov dh, 2
    mov dl, 15
    call set_cursor
    mov si, menu_title_1
    call print_string

    mov dh, 3
    mov dl, 15
    call set_cursor
    mov si, menu_title_2
    call print_string

    mov dh, 4
    mov dl, 15
    call set_cursor
    mov si, menu_title_3
    call print_string

    ; Draw Instructions
    mov dh, 6
    mov dl, 10
    call set_cursor
    mov si, inst_header
    call print_string

    mov dh, 7
    mov dl, 10
    call set_cursor
    mov si, inst_1
    call print_string

    mov dh, 8
    mov dl, 10
    call set_cursor
    mov si, inst_2
    call print_string

    mov dh, 9
    mov dl, 10
    call set_cursor
    mov si, inst_3
    call print_string

    mov dh, 10
    mov dl, 10
    call set_cursor
    mov si, inst_4
    call print_string

    mov dh, 11
    mov dl, 10
    call set_cursor
    mov si, inst_5
    call print_string

    mov dh, 12
    mov dl, 10
    call set_cursor
    mov si, menu_divider
    call print_string

    ; Draw Static Labels
    mov dh, 15
    mov dl, 10
    call set_cursor
    mov si, label_speed
    call print_string

    mov dh, 15
    mov dl, 25
    call set_cursor
    mov si, label_slow
    call print_string

    mov dh, 15
    mov dl, 38
    call set_cursor
    mov si, label_normal
    call print_string

    mov dh, 15
    mov dl, 53
    call set_cursor
    mov si, label_fast
    call print_string

    mov dh, 18
    mov dl, 10
    call set_cursor
    mov si, label_wrap
    call print_string

    mov dh, 18
    mov dl, 25
    call set_cursor
    mov si, label_yes
    call print_string

    mov dh, 18
    mov dl, 38
    call set_cursor
    mov si, label_no
    call print_string

redraw_checkboxes:
    ; Draw Speed Checkboxes
    ; 1. Slow Option
    mov dh, 15
    mov dl, 20
    mov al, ' '
    cmp byte [selected_speed], 0
    jne .slow_not_sel
    mov al, '*'
.slow_not_sel:
    mov bl, 0
    cmp byte [focus_row], 0
    jne .slow_draw
    cmp byte [focus_col], 0
    jne .slow_draw
    mov bl, 1
.slow_draw:
    call draw_checkbox

    ; 2. Normal Option
    mov dh, 15
    mov dl, 33
    mov al, ' '
    cmp byte [selected_speed], 1
    jne .normal_not_sel
    mov al, '*'
.normal_not_sel:
    mov bl, 0
    cmp byte [focus_row], 0
    jne .normal_draw
    cmp byte [focus_col], 1
    jne .normal_draw
    mov bl, 1
.normal_draw:
    call draw_checkbox

    ; 3. Fast Option
    mov dh, 15
    mov dl, 48
    mov al, ' '
    cmp byte [selected_speed], 2
    jne .fast_not_sel
    mov al, '*'
.fast_not_sel:
    mov bl, 0
    cmp byte [focus_row], 0
    jne .fast_draw
    cmp byte [focus_col], 2
    jne .fast_draw
    mov bl, 1
.fast_draw:
    call draw_checkbox

    ; Draw Wrap Checkboxes
    ; 1. Yes Option
    mov dh, 18
    mov dl, 20
    mov al, ' '
    cmp byte [selected_wrap], 0
    jne .yes_not_sel
    mov al, '*'
.yes_not_sel:
    mov bl, 0
    cmp byte [focus_row], 1
    jne .yes_draw
    cmp byte [focus_col], 0
    jne .yes_draw
    mov bl, 1
.yes_draw:
    call draw_checkbox

    ; 2. No Option
    mov dh, 18
    mov dl, 33
    mov al, ' '
    cmp byte [selected_wrap], 1
    jne .no_not_sel
    mov al, '*'
.no_not_sel:
    mov bl, 0
    cmp byte [focus_row], 1
    jne .no_draw
    cmp byte [focus_col], 1
    jne .no_draw
    mov bl, 1
.no_draw:
    call draw_checkbox
    ret

; ---------------------------------------------------------------------
; Helper: Draw Checkbox Delimiters and Selection State
; DH = row, DL = col, AL = selection character (' ' or '*'), BL = focus flag (0 or 1)
; ---------------------------------------------------------------------
draw_checkbox:
    push ax
    push dx
    push bx
    
    push ax                 ; Save selection char
    
    ; Draw left delimiter
    dec dl
    call set_cursor
    mov al, ' '
    cmp bl, 1
    jne .not_focused_left
    mov al, '>'
.not_focused_left:
    call print_char
    
    ; Draw '['
    inc dl
    call set_cursor
    mov al, '['
    call print_char
    
    ; Draw selection char
    inc dl
    call set_cursor
    pop ax                  ; Restore selection char
    push ax
    call print_char
    
    ; Draw ']'
    inc dl
    call set_cursor
    mov al, ']'
    call print_char
    
    ; Draw right delimiter
    inc dl
    call set_cursor
    mov al, ' '
    cmp bl, 1
    jne .not_focused_right
    mov al, '<'
.not_focused_right:
    call print_char
    
    pop ax
    pop bx
    pop dx
    pop ax
    ret

; ---------------------------------------------------------------------
; Game Variables Layout
; ---------------------------------------------------------------------
snake_len       dw 4
current_dir     db 3        ; 0=Up, 1=Down, 2=Left, 3=Right
new_dir         db 3

score           db 0
high_score      db 0

apple_x         db 0
apple_y         db 0
temp_apple_x    db 0
temp_apple_y    db 0

next_head_x     db 0
next_head_y     db 0

seed            dw 0

selected_speed  db 1        ; Default Normal (1)
selected_wrap   db 0        ; Default Yes (0)
focus_row       db 0
focus_col       db 1

menu_title_1    db "==================================================", 0
menu_title_2    db "*                 THE SNAKE GAME                 *", 0
menu_title_3    db "==================================================", 0
inst_header     db "Instructions:", 0
inst_1          db "- Use W/A/S/D or Arrow keys to change direction.", 0
inst_2          db "- Press 'Q' to quit the game at any time.", 0
inst_3          db "- Eat apples '@' to grow and increase your score.", 0
inst_4          db "- Avoid hitting your own body (always fatal).", 0
inst_5          db "- Border collision is fatal if Wrap is off.", 0
menu_divider    db "--------------------------------------------------", 0
label_speed     db "Speed:", 0
label_slow      db "Slow", 0
label_normal    db "Normal", 0
label_fast      db "Fast", 0
label_wrap      db "Wrap:", 0
label_yes       db "Yes", 0
label_no        db "No", 0

score_str       db "Score: 00  High: 00", 0

game_over_title_1 db "==================================================", 0
game_over_title_2 db "*                   GAME OVER!                   *", 0
game_over_title_3 db "==================================================", 0
score_str_gameover db "Final Score: 00  High Score: 00", 0
press_key_msg   db "Press any key to return...", 0

; Snake coordinate arrays. Kept at the end. Up to 128 elements.
snake_x         times 128 db 0
snake_y         times 128 db 0
