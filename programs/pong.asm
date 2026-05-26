; =====================================================================
; TERCOMP External Program - pong.asm (Classic Ping Pong Game)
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
    call clear_screen
    call draw_borders
    call draw_score

    ; Draw initial paddles
    mov dh, [paddle_l_y]
    mov dl, 2
    mov cx, 4
    mov al, '#'
    call draw_paddle

    mov dh, [paddle_r_y]
    mov dl, 77
    mov cx, 4
    mov al, '#'
    call draw_paddle

    ; Draw initial ball
    mov dh, [ball_y]
    mov dl, [ball_x]
    call set_cursor
    mov al, 'O'
    call print_char
    jmp game_loop

game_loop:
    call check_keyboard
    call update_ai

    ; Should the ball move this frame?
    cmp byte [selected_speed], 0
    je .slow_speed

    ; Fast Speed (2 out of 3 frames)
    inc byte [ball_tick]
    cmp byte [ball_tick], 3
    jge .skip_ball_update
    jmp .move_ball

.slow_speed:
    ; Slow Speed (1 out of 2 frames)
    inc byte [ball_tick]
    cmp byte [ball_tick], 2
    jl .skip_ball_update
    mov byte [ball_tick], 0

.move_ball:
    ; Erase ball at old position
    mov dh, [ball_y]
    mov dl, [ball_x]
    call set_cursor
    mov al, ' '
    call print_char

    ; Update ball Y with wall collision check
    mov al, [ball_y]
    add al, [ball_dy]
    cmp al, 2               ; Hit top border (row 1)?
    jle .bounce_y
    cmp al, 23              ; Hit bottom border (row 24)?
    jge .bounce_y
    jmp .update_y

.bounce_y:
    neg byte [ball_dy]

.update_y:
    mov al, [ball_dy]
    add [ball_y], al

    ; Update ball X
    mov al, [ball_dx]
    add [ball_x], al

    ; Collision check Left paddle (col 2)
    mov al, [ball_x]
    cmp al, 3
    jne .check_right_paddle
    
    mov al, [ball_y]
    cmp al, [paddle_l_y]
    jl .check_right_paddle
    mov ah, [paddle_l_y]
    add ah, 4
    cmp al, ah
    jge .check_right_paddle
    
    ; Left paddle hit! Bounce!
    mov byte [ball_x], 3
    neg byte [ball_dx]
    jmp .draw_all

.check_right_paddle:
    mov al, [ball_x]
    cmp al, 76
    jne .check_bounds
    
    mov al, [ball_y]
    cmp al, [paddle_r_y]
    jl .check_bounds
    mov ah, [paddle_r_y]
    add ah, 4
    cmp al, ah
    jge .check_bounds
    
    ; Right paddle hit! Bounce!
    mov byte [ball_x], 76
    neg byte [ball_dx]
    jmp .draw_all

.check_bounds:
    ; Left bound (opponent scores)
    cmp byte [ball_x], 1
    jle .right_scores
    
    ; Right bound (player scores)
    cmp byte [ball_x], 78
    jge .left_scores
    jmp .draw_all

.right_scores:
    ; Erase old ball at out of bounds
    mov dh, [ball_y]
    mov dl, [ball_x]
    call set_cursor
    mov al, ' '
    call print_char

    inc byte [score_r]
    call draw_score
    cmp byte [score_r], 9
    je game_over_lose
    call reset_ball
    jmp .draw_all

.left_scores:
    ; Erase old ball at out of bounds
    mov dh, [ball_y]
    mov dl, [ball_x]
    call set_cursor
    mov al, ' '
    call print_char

    inc byte [score_l]
    call draw_score
    cmp byte [score_l], 9
    je game_over_win
    call reset_ball

.draw_all:
    ; Draw new ball position
    mov dh, [ball_y]
    mov dl, [ball_x]
    call set_cursor
    mov al, 'O'
    call print_char

.skip_ball_update:
    cmp byte [selected_speed], 1
    jne .paddles_only
    cmp byte [ball_tick], 3
    jl .paddles_only
    mov byte [ball_tick], 0

.paddles_only:
    ; Erase old left paddle, draw new one if moved
    mov al, [paddle_l_y]
    cmp al, [prev_paddle_l_y]
    je .draw_right_paddle
    
    mov dh, [prev_paddle_l_y]
    mov dl, 2
    mov cx, 4
    mov al, ' '
    call draw_paddle
    
    mov dh, [paddle_l_y]
    mov dl, 2
    mov cx, 4
    mov al, '#'
    call draw_paddle
    
    mov al, [paddle_l_y]
    mov [prev_paddle_l_y], al

.draw_right_paddle:
    ; Erase old right paddle, draw new one if moved
    mov al, [paddle_r_y]
    cmp al, [prev_paddle_r_y]
    je .loop_end
    
    mov dh, [prev_paddle_r_y]
    mov dl, 77
    mov cx, 4
    mov al, ' '
    call draw_paddle
    
    mov dh, [paddle_r_y]
    mov dl, 77
    mov cx, 4
    mov al, '#'
    call draw_paddle
    
    mov al, [paddle_r_y]
    mov [prev_paddle_r_y], al

.loop_end:
    call delay
    jmp game_loop

quit_game:
    call clear_screen
    retf                    ; Far return to kernel shell

; ---------------------------------------------------------------------
; Game Over logic
; ---------------------------------------------------------------------
game_over_win:
    call clear_screen
    mov dh, 10
    mov dl, 25
    call set_cursor
    mov si, win_msg
    call print_string
    jmp wait_exit

game_over_lose:
    call clear_screen
    mov dh, 10
    mov dl, 25
    call set_cursor
    mov si, lose_msg
    call print_string

wait_exit:
    mov ah, 0x00
    int 0x16                ; Wait for keypress
    jmp quit_game

; ---------------------------------------------------------------------
; Helper: Reset Ball
; ---------------------------------------------------------------------
reset_ball:
    mov byte [ball_x], 40
    mov byte [ball_y], 12
    mov byte [prev_ball_x], 40
    mov byte [prev_ball_y], 12
    neg byte [ball_dx]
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
; Helper: Draw borders
; ---------------------------------------------------------------------
draw_borders:
    ; Top border
    mov dh, 1
    mov dl, 0
    call set_cursor
    mov cx, 80
.top_loop:
    mov al, '='
    call print_char
    loop .top_loop

    ; Bottom border (draws to 78 to prevent scrolling)
    mov dh, 24
    mov dl, 0
    call set_cursor
    mov cx, 79
.bottom_loop:
    mov al, '='
    call print_char
    loop .bottom_loop
    ret

; ---------------------------------------------------------------------
; Helper: Draw Paddle (DH = row, DL = col, CX = height, AL = char)
; ---------------------------------------------------------------------
draw_paddle:
.loop:
    push cx
    call set_cursor
    call print_char
    inc dh
    pop cx
    loop .loop
    ret

; ---------------------------------------------------------------------
; Helper: Draw Score
; ---------------------------------------------------------------------
draw_score:
    call update_score_str
    mov dh, 0
    mov dl, 33
    call set_cursor
    mov si, score_str
    call print_string
    ret

; ---------------------------------------------------------------------
; Settings Menu Logic & Loop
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
    
    cmp al, 0x0D            ; Enter key starts the game!
    je start_game
    
    cmp al, ' '             ; Space key toggles selection
    je .toggle_selection
    
    cmp al, 0xE0            ; Extended arrow key?
    je .extended_key
    cmp al, 0x00            ; Extended arrow key (QEMU / Real BIOS)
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
    je .move_focus_up
    cmp al, 0x50            ; Down Arrow
    je .move_focus_down
    cmp al, 0x4B            ; Left Arrow
    je .move_focus_left
    cmp al, 0x4D            ; Right Arrow
    je .move_focus_right
    jmp .wait_key

.move_focus_up:
    mov byte [focus_row], 0
    cmp byte [focus_col], 2
    jle .update_menu
    mov byte [focus_col], 1
    jmp .update_menu

.move_focus_down:
    mov byte [focus_row], 1
    cmp byte [focus_col], 1
    jle .update_menu
    mov byte [focus_col], 1
    jmp .update_menu

.move_focus_left:
    cmp byte [focus_col], 0
    je .wait_key
    dec byte [focus_col]
    jmp .update_menu

.move_focus_right:
    mov al, [focus_row]
    cmp al, 0
    je .right_diff
    ; Speed row (max col = 1)
    cmp byte [focus_col], 1
    je .wait_key
    inc byte [focus_col]
    jmp .update_menu
.right_diff:
    ; Difficulty row (max col = 2)
    cmp byte [focus_col], 2
    je .wait_key
    inc byte [focus_col]
    jmp .update_menu

.toggle_selection:
    mov al, [focus_row]
    cmp al, 0
    je .toggle_diff
    ; Speed row
    mov al, [focus_col]
    mov [selected_speed], al
    jmp .update_menu
.toggle_diff:
    mov al, [focus_col]
    mov [selected_diff], al
    jmp .update_menu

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
    mov si, label_diff
    call print_string
    
    mov dh, 15
    mov dl, 31
    call set_cursor
    mov si, label_hard
    call print_string
    
    mov dh, 15
    mov dl, 44
    call set_cursor
    mov si, label_easy
    call print_string
    
    mov dh, 15
    mov dl, 57
    call set_cursor
    mov si, label_2player
    call print_string
    
    mov dh, 18
    mov dl, 10
    call set_cursor
    mov si, label_speed
    call print_string
    
    mov dh, 18
    mov dl, 31
    call set_cursor
    mov si, label_slow
    call print_string
    
    mov dh, 18
    mov dl, 44
    call set_cursor
    mov si, label_fast
    call print_string

redraw_checkboxes:
    ; Draw Difficulty Checkboxes
    ; 1. Hard Option
    mov dh, 15
    mov dl, 26
    mov al, ' '
    cmp byte [selected_diff], 0
    jne .hard_not_sel
    mov al, '*'
.hard_not_sel:
    mov bl, 0
    cmp byte [focus_row], 0
    jne .hard_draw
    cmp byte [focus_col], 0
    jne .hard_draw
    mov bl, 1
.hard_draw:
    call draw_checkbox
    
    ; 2. Easy Option
    mov dh, 15
    mov dl, 39
    mov al, ' '
    cmp byte [selected_diff], 1
    jne .easy_not_sel
    mov al, '*'
.easy_not_sel:
    mov bl, 0
    cmp byte [focus_row], 0
    jne .easy_draw
    cmp byte [focus_col], 1
    jne .easy_draw
    mov bl, 1
.easy_draw:
    call draw_checkbox
    
    ; 3. 2Player Option
    mov dh, 15
    mov dl, 52
    mov al, ' '
    cmp byte [selected_diff], 2
    jne .twop_not_sel
    mov al, '*'
.twop_not_sel:
    mov bl, 0
    cmp byte [focus_row], 0
    jne .twop_draw
    cmp byte [focus_col], 2
    jne .twop_draw
    mov bl, 1
.twop_draw:
    call draw_checkbox

    ; Draw Speed Checkboxes
    ; 1. Slow Option
    mov dh, 18
    mov dl, 26
    mov al, ' '
    cmp byte [selected_speed], 0
    jne .slow_not_sel
    mov al, '*'
.slow_not_sel:
    mov bl, 0
    cmp byte [focus_row], 1
    jne .slow_draw
    cmp byte [focus_col], 0
    jne .slow_draw
    mov bl, 1
.slow_draw:
    call draw_checkbox

    ; 2. Fast Option
    mov dh, 18
    mov dl, 39
    mov al, ' '
    cmp byte [selected_speed], 1
    jne .fast_not_sel
    mov al, '*'
.fast_not_sel:
    mov bl, 0
    cmp byte [focus_row], 1
    jne .fast_draw
    cmp byte [focus_col], 1
    jne .fast_draw
    mov bl, 1
.fast_draw:
    call draw_checkbox
    ret

; ---------------------------------------------------------------------
; Helper: Draw Checkbox
; DH = row, DL = col, AL = selection char, BL = focus flag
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

update_score_str:
    mov al, [score_l]
    add al, '0'
    mov [score_str + 7], al
    mov al, [score_r]
    add al, '0'
    mov [score_str + 11], al  ; Fix off-by-one (was index 12, which corrupted the null terminator!)
    ret

; ---------------------------------------------------------------------
; Helper: Check Keyboard (Non-blocking, drains buffer for responsiveness)
; ---------------------------------------------------------------------
check_keyboard:
.loop:
    mov ah, 0x01            ; Key waiting?
    int 0x16
    jz .done
    
    mov ah, 0x00            ; Get key
    int 0x16
    
    cmp al, 'q'
    je .quit_pressed
    cmp al, 'Q'
    je .quit_pressed
    
    cmp al, 'w'
    je .move_up
    cmp al, 'W'
    je .move_up
    
    cmp al, 's'
    je .move_down
    cmp al, 'S'
    je .move_down
    
    cmp al, 0xE0            ; Extended arrow key?
    je .extended_key
    cmp al, 0x00            ; Extended arrow key (QEMU / Real BIOS)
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
    
    cmp byte [selected_diff], 2  ; 2-Player mode active?
    jne .loop                   ; If not, ignore arrow keys!
    
    cmp al, 0x48            ; Up Arrow
    je .p2_move_up
    cmp al, 0x50            ; Down Arrow
    je .p2_move_down
    jmp .loop

.p2_move_up:
    cmp byte [paddle_r_y], 2
    jle .loop
    dec byte [paddle_r_y]
    jmp .loop

.p2_move_down:
    cmp byte [paddle_r_y], 20
    jge .loop
    inc byte [paddle_r_y]
    jmp .loop

.quit_pressed:
    pop ax                  ; Pop near return address from call check_keyboard
    jmp quit_game

.move_up:
    cmp byte [paddle_l_y], 2
    jle .loop
    dec byte [paddle_l_y]
    jmp .loop

.move_down:
    cmp byte [paddle_l_y], 20
    jge .loop
    inc byte [paddle_l_y]
    jmp .loop

.done:
    ret

; ---------------------------------------------------------------------
; Helper: Update AI (moves based on difficulty: Hard=100%, Easy=33%)
; ---------------------------------------------------------------------
update_ai:
    cmp byte [selected_diff], 2  ; 2Player mode?
    je .ai_done                 ; Disable AI!
    
    cmp byte [selected_diff], 0  ; Hard mode?
    je .ai_move                 ; Move every frame!
    
    ; Easy mode (move every 3rd frame)
    inc byte [ai_tick]
    cmp byte [ai_tick], 3
    jl .ai_done
    mov byte [ai_tick], 0

.ai_move:
    mov al, [ball_y]
    mov ah, [paddle_r_y]
    add ah, 1               ; target center of paddle
    cmp al, ah
    jl .ai_up
    add ah, 1
    cmp al, ah
    jg .ai_down
    ret

.ai_up:
    cmp byte [paddle_r_y], 2
    jle .ai_done
    dec byte [paddle_r_y]
    ret

.ai_down:
    cmp byte [paddle_r_y], 20
    jge .ai_done
    inc byte [paddle_r_y]
.ai_done:
    ret

; ---------------------------------------------------------------------
; Helper: Delay (uses INT 1Ah ticks)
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
    sub dx, bx
    cmp dx, 1               ; Wait 1 tick (~55ms)
    jl .wait
    
    pop dx
    pop cx
    pop bx
    pop ax
    ret

; ---------------------------------------------------------------------
; Helper: Print String (SI = points to string)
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
; Helper: Print Character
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
; Game Data
; ---------------------------------------------------------------------
paddle_l_y      db 10
paddle_r_y      db 10
prev_paddle_l_y db 10
prev_paddle_r_y db 10

ball_x          db 40
ball_y          db 12
prev_ball_x     db 40
prev_ball_y     db 12

ball_dx         db 1
ball_dy         db 1

score_l         db 0
score_r         db 0

ai_tick         db 0
ball_tick       db 0

selected_diff   db 1        ; Default: Easy (1)
selected_speed  db 1        ; Default: Fast (1)
focus_row       db 0        ; Default focus row (0)
focus_col       db 1        ; Default focus col (1)

menu_title_1    db "==================================================", 0
menu_title_2    db "*                 THE PONG GAME                  *", 0
menu_title_3    db "==================================================", 0
inst_header     db "Instructions:", 0
inst_1          db "- Left Player: Press 'W' and 'S' to move paddle.", 0
inst_2          db "- Right Player (2-Player): Use Arrow Up and Down.", 0
inst_3          db "- Navigation: Arrow keys to navigate menu options.", 0
inst_4          db "              Space to select, Enter to start.", 0
inst_5          db "- Exit: Press 'Q' to quit anytime.", 0
menu_divider    db "--------------------------------------------------", 0
label_diff      db "Difficulty:", 0
label_hard      db "Hard", 0
label_easy      db "Easy", 0
label_2player   db "2Player", 0
label_speed     db "Speed:", 0
label_slow      db "Slow", 0
label_fast      db "Fast", 0

score_str       db "Score: 0 - 0", 0
win_msg         db "YOU WIN! Press any key to return...", 0
lose_msg        db "GAME OVER! Press any key to return...", 0
