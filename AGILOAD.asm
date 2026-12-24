; ===========================================================================
; OLIVETTI PC1 AGI LOADER
; ===========================================================================
;
; Custom DOS .COM loader for Sierra AGI interpreter 2.917 on Olivetti PC1.
;
; Main goals:
;   - Run supported AGI games through a stable launcher.
;   - Replace the external font TSR with an integrated INT 10h hook.
;   - Route AGI video initialization through a custom INT 60h handler.
;   - Apply runtime color-remapping tables for PC1 16-color output.
;
; Technical notes:
;   - Target CPU: 8088 / NEC V20 compatible.
;   - Assembler: TASM syntax.
;   - The modified CGA_GRAF.OVL must call INT 60h instead of executing the
;     original video initialization block directly.
;   - Picture colors and View/Sprite colors are remapped through different
;     AGI runtime tables; both are patched separately.
;
; ===========================================================================

CODE    segment
        assume  cs:CODE, ds:CODE, es:CODE, ss:CODE
        org     100h

; ---------------------------------------------------------------------------
; Program entry point
;
; A .COM program starts at offset 0100h. DS is set to CS so all internal
; strings, tables and variables can be addressed directly. The EXEC parameter
; block segment fields are also initialized here before launching the selected
; AGI interpreter.
; ---------------------------------------------------------------------------
start:
        push    cs
        pop     ds

        mov     ax, ds
        mov     word ptr [exec_param_block+4], ax
        mov     word ptr [exec_param_block+8], ax
        mov     word ptr [exec_param_block+12], ax

        call    verify_cga_graf_modified
        jnc     short start_cga_ok

        call    clear_screen
        mov     dx, offset msg_title
        mov     ah, 09h
        int     21h
        call    colorize_title_line_red
        call    colorize_launcher_yellow
        mov     dx, offset msg_cga_graf_bad
        mov     ah, 09h
        int     21h
        jmp     hard_exit

start_cga_ok:
        call    detect_game
        jnc     short start_game_found

        call    clear_screen
        mov     dx, offset msg_title
        mov     ah, 09h
        int     21h
        call    colorize_title_line_red
        call    colorize_launcher_yellow
        mov     dx, offset msg_cga_graf_ok
        mov     ah, 09h
        int     21h
        mov     dx, offset msg_no_game_found
        mov     ah, 09h
        int     21h
        jmp     hard_exit

start_game_found:
        jmp     main_menu

; ===============================
; MAIN MENU
; ===============================

main_menu:
        call    clear_screen

        mov     dx, offset msg_title
        mov     ah, 09h
        int     21h
        call    colorize_title_line_red
        call    colorize_launcher_yellow

        mov     dx, offset msg_cga_graf_ok
        mov     ah, 09h
        int     21h

        mov     dx, word ptr [selected_game_msg_ptr]
        mov     ah, 09h
        int     21h

        mov     dx, offset menu_video
        mov     ah, 09h
        int     21h

        mov     dx, offset msg_prompt
        mov     ah, 09h
        int     21h

        call    read_key_upper

        cmp     al, 'A'
        jne     short mm_chk2
        jmp     video_cga_original

mm_chk2:
        cmp     al, 'B'
        jne     short mm_chk3
        jmp     video_monitor_16

mm_chk3:
        cmp     al, 'C'
        jne     short mm_chkU
        jmp     video_tv_16

mm_chkU:
        cmp     al, 'H'
        jne     short mm_chk_exit
        jmp     help_history_screen

mm_chk_exit:
        cmp     al, 'E'
        jne     short mm_bad
        jmp     hard_exit

mm_bad:
        jmp     main_menu

video_monitor_16:
        mov     byte ptr [video_mode_selected], 1
ask_font_patch_b:
        mov     dx, offset question_patch
        mov     ah, 09h
        int     21h

        call    read_key_upper

        cmp     al, 'Y'
        jne     short afp_chkN_b
        jmp     do_game_monitor_with_patch

afp_chkN_b:
        cmp     al, 'N'
        jne     short afp_bad_b
        jmp     do_game_monitor

afp_bad_b:
        jmp     ask_font_patch_b

video_tv_16:
        mov     byte ptr [video_mode_selected], 2
ask_font_patch_c:
        mov     dx, offset question_patch
        mov     ah, 09h
        int     21h

        call    read_key_upper

        cmp     al, 'Y'
        jne     short afp_chkN_c
        jmp     do_game_tv_with_patch

afp_chkN_c:
        cmp     al, 'N'
        jne     short afp_bad_c
        jmp     do_game_tv

afp_bad_c:
        jmp     ask_font_patch_c

; ===============================
; DEFAULT AGI / ORIGINAL CGA MODE
; ===============================

video_cga_original:
        mov     byte ptr [video_mode_selected], 0
ask_font_patch:
        mov     dx, offset question_patch
        mov     ah, 09h
        int     21h

        call    read_key_upper

        cmp     al, 'Y'
        jne     short afp_chkN
        jmp     do_game_with_patch

afp_chkN:
        cmp     al, 'N'
        jne     short afp_bad
        jmp     do_game

afp_bad:
        jmp     ask_font_patch

; ===============================
; RUN GAME WITH OPTIONAL FONT PATCH
; ===============================

do_game_with_patch:
        call    install_int60_patch
        jnc     short dgw_i60_ok
        jmp     patch_failed

dgw_i60_ok:
        call    install_int10_patch
        jnc     short dgw_patch_ok
        jmp     patch_failed

dgw_patch_ok:
        call    shrink_for_game
        jnc     short dgw_shrink_ok
        call    restore_int10_patch
        call    restore_int60_patch
        jmp     shrink_failed

dgw_shrink_ok:
        cli
        mov     ax, cs
        mov     ss, ax
        mov     sp, offset stack_top
        sti

        mov     dx, word ptr [selected_game_ptr]
        call    exec_program

        push    cs
        pop     ds

        pushf
        push    ax
        call    restore_int10_patch
        call    restore_int60_patch
        pop     ax
        popf

        jnc     short dgw_game_ok
        jmp     game_failed

dgw_game_ok:
        jmp     hard_exit

; ===============================
; RUN GAME - 16-COLOR MONITOR MODE WITH FONT PATCH
; ===============================

do_game_monitor_with_patch:
        call    install_int60_patch
        jnc     short dgw_mon_i60_ok
        jmp     patch_failed

dgw_mon_i60_ok:
        call    install_int10_patch
        jnc     short dgw_mon_patch_ok
        jmp     patch_failed

dgw_mon_patch_ok:
        call    shrink_for_game
        jnc     short dgw_mon_shrink_ok
        call    restore_int10_patch
        jmp     shrink_failed

dgw_mon_shrink_ok:
        cli
        mov     ax, cs
        mov     ss, ax
        mov     sp, offset stack_top
        sti

        mov     dx, word ptr [selected_game_ptr]
        call    exec_program

        push    cs
        pop     ds

        pushf
        push    ax
        call    restore_int10_patch
        call    restore_int60_patch
        pop     ax
        popf

        jnc     short dgw_mon_ok
        jmp     game_failed

dgw_mon_ok:
        jmp     hard_exit

; ===============================
; RUN GAME - 16-COLOR TV MODE WITH FONT PATCH
; ===============================

do_game_tv_with_patch:
        call    install_int60_patch
        jnc     short dgw_tv_i60_ok
        jmp     patch_failed

dgw_tv_i60_ok:
        call    install_int10_patch
        jnc     short dgw_tv_patch_ok
        jmp     patch_failed

dgw_tv_patch_ok:
        call    shrink_for_game
        jnc     short dgw_tv_shrink_ok
        call    restore_int10_patch
        jmp     shrink_failed

dgw_tv_shrink_ok:
        cli
        mov     ax, cs
        mov     ss, ax
        mov     sp, offset stack_top
        sti

        mov     dx, word ptr [selected_game_ptr]
        call    exec_program

        push    cs
        pop     ds

        pushf
        push    ax
        call    restore_int10_patch
        call    restore_int60_patch
        pop     ax
        popf

        jnc     short dgw_tv_ok
        jmp     game_failed

dgw_tv_ok:
        jmp     hard_exit

; ===============================
; RUN GAME - 16-COLOR TV MODE WITHOUT FONT PATCH
; ===============================

do_game_tv:
        call    install_int60_patch
        jnc     short dg_tv_i60_ok
        jmp     patch_failed

dg_tv_i60_ok:
        call    shrink_for_game
        jnc     short dg_tv_shrink_ok
        jmp     shrink_failed

dg_tv_shrink_ok:
        cli
        mov     ax, cs
        mov     ss, ax
        mov     sp, offset stack_top
        sti

        mov     dx, word ptr [selected_game_ptr]
        call    exec_program

        push    cs
        pop     ds

        call    restore_int60_patch

        jnc     short dg_tv_ok
        jmp     game_failed

dg_tv_ok:
        jmp     hard_exit

; ===============================
; RUN GAME - 16-COLOR MONITOR MODE WITHOUT FONT PATCH
; ===============================

do_game_monitor:
        call    install_int60_patch
        jnc     short dg_mon_i60_ok
        jmp     patch_failed

dg_mon_i60_ok:
        call    shrink_for_game
        jnc     short dg_mon_shrink_ok
        jmp     shrink_failed

dg_mon_shrink_ok:
        cli
        mov     ax, cs
        mov     ss, ax
        mov     sp, offset stack_top
        sti

        mov     dx, word ptr [selected_game_ptr]
        call    exec_program

        push    cs
        pop     ds

        call    restore_int60_patch

        jnc     short dg_mon_ok
        jmp     game_failed

dg_mon_ok:
        jmp     hard_exit

; ===============================
; RUN GAME WITHOUT FONT PATCH
; ===============================

do_game:
        call    install_int60_patch
        jnc     short dg_i60_ok
        jmp     patch_failed

dg_i60_ok:
        call    shrink_for_game
        jnc     short dg_shrink_ok
        jmp     shrink_failed

dg_shrink_ok:
        cli
        mov     ax, cs
        mov     ss, ax
        mov     sp, offset stack_top
        sti

        mov     dx, word ptr [selected_game_ptr]
        call    exec_program

        push    cs
        pop     ds

        call    restore_int60_patch

        jnc     short dg_game_ok
        jmp     game_failed

dg_game_ok:
        jmp     hard_exit

; ===============================
; DOS EXEC ROUTINE
; ===============================

exec_program proc near
        push    bx
        push    es

        push    ds
        pop     es

        mov     bx, offset exec_param_block
        mov     ax, 4B00h
        int     21h

        pop     es
        pop     bx
        ret
exec_program endp

; ===============================
; READ KEY, CONVERT TO UPPERCASE, THEN PRINT CR/LF
; ===============================

read_key_upper proc near
        mov     ah, 01h
        int     21h
        and     al, 0DFh
        push    ax

        mov     dx, offset crlf
        mov     ah, 09h
        int     21h

        pop     ax
        ret
read_key_upper endp

; ===============================
; SHRINK MEMORY BLOCK BEFORE EXEC
; ===============================

mem_shrunk db 0

shrink_for_game proc near
        push    bx
        push    es

        cmp     byte ptr [mem_shrunk], 0
        jne     short shrink_done

        mov     bx, offset keep_end
        add     bx, 15
        shr     bx, 4
        add     bx, 80h

        push    ds
        pop     es

        mov     ah, 4Ah
        int     21h
        jc      short shrink_fail

        mov     byte ptr [mem_shrunk], 1

shrink_done:
        clc
        pop     es
        pop     bx
        ret

shrink_fail:
        pop     es
        pop     bx
        ret
shrink_for_game endp

; ===============================
; AGI GAME EXECUTABLE DETECTION
; ===============================

; ---------------------------------------------------------------------------
; Detect supported AGI executable name
;
; The loader scans for common AGI game executable names in a fixed order.
; The first match is stored in selected_game_ptr and later executed with
; INT 21h / AH=4Bh.
; ---------------------------------------------------------------------------
detect_game proc near
        mov     dx, offset kq1ita_name
        call    file_exists
        jc      short dg_chk_kq1
        mov     word ptr [selected_game_ptr], offset kq1ita_name
        mov     word ptr [selected_game_msg_ptr], offset msg_found_kq1ita
        clc
        ret

dg_chk_kq1:
        mov     dx, offset kq1_name
        call    file_exists
        jc      short dg_chk_kq2
        mov     word ptr [selected_game_ptr], offset kq1_name
        mov     word ptr [selected_game_msg_ptr], offset msg_found_kq1
        clc
        ret

dg_chk_kq2:
        mov     dx, offset kq2_name
        call    file_exists
        jc      short dg_chk_ll
        mov     word ptr [selected_game_ptr], offset kq2_name
        mov     word ptr [selected_game_msg_ptr], offset msg_found_kq2
        clc
        ret

dg_chk_ll:
        mov     dx, offset ll_name
        call    file_exists
        jc      short dg_chk_mg
        mov     word ptr [selected_game_ptr], offset ll_name
        mov     word ptr [selected_game_msg_ptr], offset msg_found_ll
        clc
        ret

dg_chk_mg:
        mov     dx, offset mg_name
        call    file_exists
        jc      short dg_chk_pq
        mov     word ptr [selected_game_ptr], offset mg_name
        mov     word ptr [selected_game_msg_ptr], offset msg_found_mg
        clc
        ret

dg_chk_pq:
        mov     dx, offset pq_name
        call    file_exists
        jc      short dg_chk_sq
        mov     word ptr [selected_game_ptr], offset pq_name
        mov     word ptr [selected_game_msg_ptr], offset msg_found_pq
        clc
        ret

dg_chk_sq:
        mov     dx, offset sq_name
        call    file_exists
        jc      short dg_chk_sp2
        mov     word ptr [selected_game_ptr], offset sq_name
        mov     word ptr [selected_game_msg_ptr], offset msg_found_sq
        clc
        ret

dg_chk_sp2:
        mov     dx, offset sp2_name
        call    file_exists
        jc      short dg_chk_sq2
        mov     word ptr [selected_game_ptr], offset sp2_name
        mov     word ptr [selected_game_msg_ptr], offset msg_found_sp2
        clc
        ret

dg_chk_sq2:
        mov     dx, offset sq2_name
        call    file_exists
        jc      short dg_chk_sierra
        mov     word ptr [selected_game_ptr], offset sq2_name
        mov     word ptr [selected_game_msg_ptr], offset msg_found_sp2
        clc
        ret

dg_chk_sierra:
        mov     dx, offset sierra_name
        call    file_exists
        jc      short dg_chk_agi
        mov     word ptr [selected_game_ptr], offset sierra_name
        mov     word ptr [selected_game_msg_ptr], offset msg_found_sierra
        clc
        ret

dg_chk_agi:
        mov     dx, offset agi_name
        call    file_exists
        jc      short dg_not_found
        mov     word ptr [selected_game_ptr], offset agi_name
        mov     word ptr [selected_game_msg_ptr], offset msg_found_agi
        clc
        ret

dg_not_found:
        stc
        ret
detect_game endp

file_exists proc near
        push    ax
        mov     ax, 3D00h
        int     21h
        jc      short fe_not_found
        mov     bx, ax
        mov     ah, 3Eh
        int     21h
        pop     ax
        clc
        ret
fe_not_found:
        pop     ax
        stc
        ret
file_exists endp

; ===============================
; MODIFIED CGA_GRAF.OVL VERIFICATION
; Checks the expected INT 60h patch signature at file offset 00E1h.
; ===============================

; ---------------------------------------------------------------------------
; Verify modified CGA_GRAF.OVL
;
; The patched CGA_GRAF.OVL must contain the INT 60h redirection signature
; at the expected file offset. This prevents launching the game with an
; unpatched video driver, which would bypass the loader video handler.
; ---------------------------------------------------------------------------
verify_cga_graf_modified proc near
        push    ax
        push    bx
        push    cx
        push    dx
        push    si
        push    di

        mov     dx, offset cga_graf_name
        mov     ax, 3D00h
        int     21h
        jc      short vcgm_fail

        mov     bx, ax
        xor     cx, cx
        mov     dx, 0E1h
        mov     ax, 4200h
        int     21h
        jc      short vcgm_close_fail

        mov     dx, offset cga_check_buffer
        mov     cx, 12
        mov     ah, 3Fh
        int     21h
        jc      short vcgm_close_fail
        cmp     ax, 12
        jne     short vcgm_close_fail

        mov     si, offset cga_check_buffer
        mov     di, offset cga_check_signature
        mov     cx, 12

vcgm_cmp_loop:
        mov     al, [si]
        cmp     al, [di]
        jne     short vcgm_close_fail
        inc     si
        inc     di
        loop    vcgm_cmp_loop

        mov     ah, 3Eh
        int     21h
        clc
        jmp     short vcgm_done

vcgm_close_fail:
        push    ax
        mov     ah, 3Eh
        int     21h
        pop     ax

vcgm_fail:
        stc

vcgm_done:
        pop     di
        pop     si
        pop     dx
        pop     cx
        pop     bx
        pop     ax
        ret
verify_cga_graf_modified endp

; ===============================
; CLEAR SCREEN
; ===============================

clear_screen proc near
        mov     ax, 0003h
        int     10h
        ret
clear_screen endp

; ===============================
; HELP / ABOUT SCREEN
; ===============================

help_history_screen:
        call    clear_screen

        mov     dx, offset msg_help_history
        mov     ah, 09h
        int     21h

help_wait_esc:
        mov     ah, 00h
        int     16h
        cmp     al, 27
        jne     short help_wait_esc

        call    clear_screen
        jmp     main_menu

; ===============================
; INT 10h FONT PATCH HOOK
; ===============================

; ---------------------------------------------------------------------------
; Install INT 10h font patch
;
; Saves the original BIOS INT 10h vector and installs the integrated font
; handler. The hook is intentionally narrow: it only handles the AGI graphics
; text drawing pattern in mode 04h, while all other INT 10h calls are chained
; to the original BIOS/vector owner.
; ---------------------------------------------------------------------------
install_int10_patch proc near
        push    ax
        push    dx
        push    ds

        mov     ax, 3510h
        int     21h
        mov     [old10_ofs], bx
        mov     [old10_seg], es

        push    cs
        pop     ds
        mov     dx, offset int10_handler
        mov     ax, 2510h
        int     21h

        pop     ds
        pop     dx
        pop     ax
        clc
        ret
install_int10_patch endp

; ---------------------------------------------------------------------------
; Restore original INT 10h vector
; ---------------------------------------------------------------------------
restore_int10_patch proc near
        push    ax
        push    dx
        push    ds

        lds     dx, dword ptr cs:[old10_ptr]
        mov     ax, 2510h
        int     21h

        pop     ds
        pop     dx
        pop     ax
        ret
restore_int10_patch endp

; ===============================
; INT 60h VIDEO INITIALIZATION HOOK
; ===============================

; ---------------------------------------------------------------------------
; Install custom INT 60h video hook
;
; The modified CGA_GRAF.OVL calls INT 60h whenever it needs to initialize or
; reinitialize graphics. This gives the loader control over default, monitor
; and TV output paths without rewriting the whole AGI driver.
; ---------------------------------------------------------------------------
install_int60_patch proc near
        push    ax
        push    dx
        push    ds

        mov     ax, 3560h
        int     21h
        mov     [old60_ofs], bx
        mov     [old60_seg], es

        push    cs
        pop     ds
        mov     dx, offset int60_handler
        mov     ax, 2560h
        int     21h

        pop     ds
        pop     dx
        pop     ax
        clc
        ret
install_int60_patch endp

; ---------------------------------------------------------------------------
; Restore previous INT 60h vector
;
; INT 60h is used here as a private runtime hook and must be restored before
; returning to DOS.
; ---------------------------------------------------------------------------
restore_int60_patch proc near
        push    ax
        push    dx
        push    ds

        lds     dx, dword ptr cs:[old60_ptr]
        mov     ax, 2560h
        int     21h

        pop     ds
        pop     dx
        pop     ax
        ret
restore_int60_patch endp

; ===============================
; SCGA REGISTER TABLE PROGRAMMING
; Input:
;   DS:SI = register table
;   CX    = number of bytes
; ===============================

; ---------------------------------------------------------------------------
; Program PC1 SCGA register table
;
; The PC1/Yamaha V6355D extended color mode is configured through ports
; 3DDh and 3DEh. The sequence is table-driven to keep monitor and TV register
; sets separate and easy to tune.
; ---------------------------------------------------------------------------
set_scga_from_table proc near
        push    ax
        push    dx
        push    si
        push    cx

        mov     dx, 3DDh
        mov     al, 40h
        out     dx, al

        mov     dx, 3DEh

scga_tbl_loop:
        lodsb
        out     dx, al
        loop    scga_tbl_loop

        mov     dx, 3DDh
        mov     al, 80h
        out     dx, al

        pop     cx
        pop     si
        pop     dx
        pop     ax
        ret
set_scga_from_table endp


; ===============================
; MONITOR MODE CUSTOM COLOR TABLE PATCH
; Input:
;   DS = AGI data segment
; Writes:
;   DS:1D2C (picture table, 16*3 byte)
;   DS:1D5C (view table, 16 byte)
; ===============================

; ---------------------------------------------------------------------------
; Apply monitor color remapping tables
;
; AGI uses separate runtime tables for background pictures and View objects:
;
;   DS:1D2C  Picture color table, 16 entries * 3 bytes.
;            The first byte is used by the monitor/non-composite path.
;            The next two bytes are used by the composite path.
;
;   DS:1D5C  View/sprite color table, 16 packed bytes used by XLAT in the
;            view rendering path.
;
; Input DS must be the AGI data segment. The routine temporarily switches
; DS to CS to read the loader's embedded custom tables, then copies them into
; the AGI data segment through ES.
; ---------------------------------------------------------------------------
apply_monitor_color_tables proc near
        push    ax
        push    cx
        push    si
        push    di
        push    ds
        push    es

        mov     ax, ds
        mov     es, ax

        push    cs
        pop     ds

        cld

        mov     si, offset monitor_picture_table_custom
        mov     di, AGI_PIC_TABLE
        mov     cx, monitor_picture_table_custom_count
        rep     movsb

        mov     si, offset monitor_view_table_custom
        mov     di, AGI_VIEW_TABLE
        mov     cx, monitor_view_table_custom_count
        rep     movsb

        pop     es
        pop     ds
        pop     di
        pop     si
        pop     cx
        pop     ax
        ret
apply_monitor_color_tables endp

; ===============================
; ERROR HANDLERS
; ===============================

patch_failed:
        jmp     main_menu

shrink_failed:
        jmp     main_menu

game_failed:
        jmp     main_menu

colorize_title_line_red proc near
        push    ax
        push    cx
        push    di
        push    es

        mov     ax, 0B800h
        mov     es, ax
        mov     di, 1125        ; row 7, column 2, attribute byte
        mov     al, 04h         ; red on black
        mov     cx, 76          ; text area only, borders excluded

ctr_red_loop:
        mov     es:[di], al
        add     di, 2
        loop    ctr_red_loop

        pop     es
        pop     di
        pop     cx
        pop     ax
        ret
colorize_title_line_red endp

colorize_launcher_yellow proc near
        push    ax
        push    cx
        push    di
        push    es

        mov     ax, 0B800h
        mov     es, ax
        mov     al, 0Eh         ; bright yellow on black

        mov     di, 165         ; row 1, column 2, attribute byte
        mov     cx, 76
cly_row2:
        mov     es:[di], al
        add     di, 2
        loop    cly_row2

        mov     di, 325         ; row 2, column 2, attribute byte
        mov     cx, 76
cly_row3:
        mov     es:[di], al
        add     di, 2
        loop    cly_row3

        mov     di, 485         ; row 3, column 2, attribute byte
        mov     cx, 76
cly_row4:
        mov     es:[di], al
        add     di, 2
        loop    cly_row4

        mov     di, 645         ; row 4, column 2, attribute byte
        mov     cx, 76
cly_row5:
        mov     es:[di], al
        add     di, 2
        loop    cly_row5

        mov     di, 805         ; row 5, column 2, attribute byte
        mov     cx, 76
cly_row6:
        mov     es:[di], al
        add     di, 2
        loop    cly_row6

        pop     es
        pop     di
        pop     cx
        pop     ax
        ret
colorize_launcher_yellow endp

; ===============================
; EXIT TO DOS
; ===============================

hard_exit:
        mov     ax, 4C00h
        int     21h

; ===============================
; DATA AREA
; ===============================
			 
			   
msg_title db ' +----------------------------------------------------------------------------+',13,10
          db ' |            ___   _________     __    ____  ___    ____  __________         |',13,10
          db ' |           /   | / ____/  _/   / /   / __ \/   |  / __ \/ ____/ __ \        |',13,10
          db ' |          / /| |/ / __ / /    / /   / / / / /| | / / / / __/ / /_/ /        |',13,10
          db ' |         / ___ / /_/ // /    / /___/ /_/ / ___ |/ /_/ / /___/ _, _/         |',13,10
          db ' |        /_/  |_\____/__ /   /_____/\____/_/  |_/_____/_____/_/ |_|          |',13,10
          db ' |                                                                            |',13,10
          db ' | PC1/CGA(Yamaha V6355-D) 16-Color Video/Font Patch by Massimiliano Pascuzzi |',13,10
          db ' |       For A.G.I.(Adventure Game Interpreter) Games by Sierra On-Line       |',13,10
          db ' +----------------------------------------------------------------------------+',13,10
          db 13,10,'$'

menu_video db 13,10
           db '  (A) CGA/EGA Default mode.',13,10
           db '  (B) PC1/CGA MONITOR mode.',13,10
           db '  (C) PC1/CGA TV(RGB) mode.',13,10
           db 13,10
           db '  (H) About the AGI LOADER.',13,10
           db '  (E) EXIT - Return to DOS.',13,10,'$'

msg_help_history db ' +----------------------------------------------------------------------------+',13,10
                 db ' |                                   ABOUT:                                   |',13,10
                 db ' |              AGI LOADER* (ver. 1.00) for PC1 Olivetti Prodest              |',13,10
                 db ' | This loader allows to display A.G.I. games by Sierra On-Line in 16 colors, |',13,10
                 db ' | utilizing the PC1 Olivetti Prodest graphics hardware (CGA/Yamaha V6355-D). |',13,10
                 db ' +----------------------------------------------------------------------------+',13,10
                 db ' |                                  OPTIONS:                                  |',13,10
                 db ' | (A) CGA/EGA Default mode.                                                  |',13,10
                 db ' |     - The A.G.I. interpreter''s original video configuration.               |',13,10
                 db ' | (B) PC1/CGA MONITOR mode.                                                  |',13,10
                 db ' |     - Remapping the 16-color palette table for CGA/EGA monitors.           |',13,10
                 db ' | (C) PC1/CGA TV(RGB) mode.                                                  |',13,10
                 db ' |     - Enables extended custom 16-color palette for Composite/TV output.    |',13,10
                 db ' |                                  ________                                  |',13,10
                 db ' | (A)/(B)/(C) include FONTS PATCH:                                           |',13,10
                 db ' |                     - Improved font rendering for PC1/CGA(Yamaha V6355-D). |',13,10
                 db ' +----------------------------------------------------------------------------+',13,10
                 db ' |                                  CREDITS:                                  |',13,10
                 db ' |                       *(C)2026 Massimiliano Pascuzzi                       |',13,10
                 db ' |            Olivetti & Sierra On-Line are registered trademarks.            |',13,10
                 db ' |  SEE THIS LINK: https://github.com/pmassy/Olivetti-Prodest-PC1-AGI-Loader  |',13,10
                 db ' +----------------------------------------------------------------------------+',13,10
                 db ' |                     PRESS (ESC) TO RETURN TO MAIN MENU                     |',13,10
                 db ' +----------------------------------------------------------------------------+',13,10,'$'

question_patch db 13,10,'Apply font patch? [Y/N] $'
msg_prompt db 13,10,'Enter your choice: $'
crlf db 13,10,'$'

msg_cga_graf_ok db ' Checking modified CGA_GRAF.OVL ... [OK]',13,10,'$'
msg_cga_graf_bad db 'CGA_GRAF not found. The game will not start.',13,10,'$'

cga_graf_name db 'CGA_GRAF.OVL',0
cga_check_buffer db 12 dup (0)
cga_check_signature db 0CDh,060h,0EBh,02Fh,090h,090h,090h,090h,090h,090h,090h,090h

kq1_name    db 'KQ1.COM',0
kq1ita_name db 'KQ1ITA.COM',0
kq2_name    db 'KQ2.COM',0
ll_name     db 'LL.COM',0
mg_name     db 'MG.COM',0
pq_name     db 'PQ.COM',0
sq_name     db 'SQ.COM',0
sp2_name    db 'SP2.COM',0
sq2_name    db 'SQ2.COM',0
sierra_name db 'SIERRA.COM',0
agi_name    db 'AGI.EXE',0

msg_found_kq1    db ' Detecting AGI game executable...   [Found King''s Quest 1]',13,10,'$'
msg_found_kq1ita db ' Detecting AGI game executable...   [Found King''s Quest 1 Italiano]',13,10,'$'
msg_found_kq2    db ' Detecting AGI game executable...   [Found King''s Quest 2]',13,10,'$'
msg_found_ll     db ' Detecting AGI game executable...   [Found Leisure Suit Larry 1]',13,10,'$'
msg_found_mg     db ' Detecting AGI game executable...   [Found Mixed-Up Mother Goose]',13,10,'$'
msg_found_pq     db ' Detecting AGI game executable...   [Found Police Quest 1]',13,10,'$'
msg_found_sq     db ' Detecting AGI game executable...   [Found Space Quest 1]',13,10,'$'
msg_found_sp2    db ' Detecting AGI game executable...   [Found Space Quest 2]',13,10,'$'
msg_found_sierra db ' Detecting AGI game executable...   [Found Sierra.com]',13,10,'$'
msg_found_agi    db ' Detecting AGI game executable...   [Found AGI.EXE]',13,10,'$'
msg_no_game_found db ' Detecting AGI game executable...   [Game not Found]',13,10,'$'

selected_game_ptr     dw offset kq1_name
selected_game_msg_ptr dw offset msg_found_kq1

video_mode_selected db 0

; ===============================
; MONITOR CUSTOM COLOR TABLES
; Temporary/test values. Tune these tables on real hardware.
; ===============================

monitor_picture_table_custom 	       db 00h,00h,00h, 01h,00h,00h, 02h,04h,05h, 03h,01h,00h
									   db 04h,0Ah,0Ah, 05h,03h,0Ch, 06h,0Bh,0Eh, 07h,03h,04h
									   db 08h,04h,03h, 09h,0Dh,00h, 0Ah,01h,04h, 0Bh,05h,05h
									   db 0Ch,0Eh,0Eh, 0Dh,02h,08h, 0Eh,0Dh,07h, 0Fh,0Fh,0Fh


monitor_picture_table_custom_count equ ($ - monitor_picture_table_custom)

monitor_view_table_custom db         00h,11h,22h,33h,44h,55h,66h,77h,88h,99h,0AAh,0BBh,0CCh,0DDh,0EEh,0FFh
monitor_view_table_custom_count equ ($ - monitor_view_table_custom)

; ===============================
; SCGA REGISTER TABLES
; Monitor and TV keep separate tables:
; - CGA-compatible table used before BIOS mode 04h setup
; - Real 16-color table used by the extended PC1 path
; Values are intentionally kept separate so each path can be tuned later.
; ===============================

scga_monitor_cga_table db     0,0,0,40h,0,4,0,44h,4,0,4,44h,3,4,2,27h,        4,20h,0,72h,2,22h,2,77h,7,27h,7,72h,7,22h,7,77h
scga_monitor_cga_table_count equ ($ - scga_monitor_cga_table)

scga_monitor_real_table db    0,0,0,40h,0,4,0,44h,4,0,4,44h,3,4,2,27h,        4,20h,0,72h,2,22h,2,77h,7,27h,7,72h,7,22h,7,77h
scga_monitor_real_table_count equ ($ - scga_monitor_real_table)

scga_tv_cga_table db \
    0,0,0,07h, \
    0,70h,0,44h, \
    7,0,0,40h, \
    7,70h,7,77h, \
    2,2,2,22h, \
    5,5,0,55h, \
    0,5,5,33h, \
    7,70h,7,77h
scga_tv_cga_table_count equ ($ - scga_tv_cga_table)

scga_tv_real_table db         0,0,0,40h,0,4,0,44h,4,0,4,44h,3,4,2,27h,        4,20h,0,72h,2,22h,2,77h,7,27h,7,72h,7,22h,7,77h
scga_tv_real_table_count equ ($ - scga_tv_real_table)

exec_param_block:
        dw 0
        dw 80h
        dw 0
        dw 5Ch
        dw 0
        dw 6Ch
        dw 0

; --------------------------
; INT 10h handler
; Preserves the original AGI flow and chains to the previous BIOS handler.
; --------------------------

; ---------------------------------------------------------------------------
; Integrated AGI font patch
;
; This code replaces the old standalone font TSR.
;
; AGI renders text in graphics mode through a predictable INT 10h pattern.
; The handler watches mode 04h only:
;   - AH=03h stores the current character value in last_char.
;   - AH=09h copies the matching 8x8 glyph into AGI's temporary font buffer
;     at offset 0E9Eh before chaining to the original INT 10h handler.
;
; Character 80h is used as a placeholder/special case by the patch. For the
; inverted text path the glyph bytes are bitwise inverted before being copied.
; ---------------------------------------------------------------------------
int10_handler:
        push    ax
        push    bx
        push    cx
        push    dx
        push    si
        push    di
        push    bp
        push    ds
        push    es

        push    ax

        push    ds
        mov     ax, 40h
        mov     ds, ax
        mov     al, byte ptr ds:[49h]
        pop     ds

        cmp     al, 4
        jne     int10_mode_not_4

        pop     ax

        cmp     ah, 03h
        je      int10_agi_ok
        cmp     ah, 09h
        je      int10_agi_ok
        jmp     int10_restore_and_chain

int10_mode_not_4:
        pop     ax
        jmp     int10_restore_and_chain

int10_agi_ok:
        pop     es
        pop     ds
        pop     bp
        pop     di
        pop     si
        pop     dx
        pop     cx
        pop     bx
        pop     ax

        cmp     ah, 03h
        jne     int10_after_store_char

        push    ds
        push    cs
        pop     ds
        mov     [last_char], al
        pop     ds

int10_after_store_char:
        cmp     ah, 09h
        jne     int10_chain_old_10

        cmp     al, 80h
        je      int10_char_special

        mov     al, 80h

        push    ax
        push    bx
        push    cx
        push    si
        push    di
        push    ds
        push    es

        mov     ax, ds
        mov     es, ax

        mov     ax, cs
        mov     ds, ax

        xor     bx, bx
        mov     bl, [last_char]

        shl     bx, 3
        lea     si, [font_bitmaps + bx]

        mov     di, 0E9Eh
        mov     cx, 4
        rep     movsw

        pop     es
        pop     ds
        pop     di
        pop     si
        pop     cx
        pop     bx
        pop     ax

        jmp     short int10_chain_old_10

int10_char_special:
        push    ax
        push    bx
        push    cx
        push    si
        push    di
        push    ds
        push    es

        mov     ax, ds
        mov     es, ax

        mov     ax, cs
        mov     ds, ax

        xor     bx, bx
        mov     bl, [last_char]

        shl     bx, 3
        lea     si, [font_bitmaps + bx]

        mov     di, 0E9Eh
        mov     cx, 8

int10_copy_inv:
        lodsb
        not     al
        stosb
        loop    int10_copy_inv

        pop     es
        pop     ds
        pop     di
        pop     si
        pop     cx
        pop     bx
        pop     ax

        jmp     short int10_chain_old_10

int10_restore_and_chain:
        pop     es
        pop     ds
        pop     bp
        pop     di
        pop     si
        pop     dx
        pop     cx
        pop     bx
        pop     ax

int10_chain_old_10:
        jmp     dword ptr cs:[old10_ptr]

; --------------------------
; INT 60h handler
; A/B/C video mode dispatcher
; In monitor/TV modes the SCGA sequence is explicit:
; - Load a CGA-compatible table before BIOS mode 04h.
; - Set BIOS mode 04h.
; - If AGI enters the composite/extended path:
;   reload the real 16-color table.
; --------------------------

AGI_DATA_4E      equ 1128h
BDA_EQUIP_BITS   equ 010h
BDA_VIDEO_REG    equ 065h
AGI_PIC_TABLE     equ 1D2Ch
AGI_VIEW_TABLE    equ 1D5Ch

; ---------------------------------------------------------------------------
; Custom AGI video initialization dispatcher
;
; CGA_GRAF.OVL was patched so that its original video initialization code is
; replaced by an INT 60h call. When AGI calls INT 60h, DS still points to the
; AGI data segment, which is required to read AGI flags and patch AGI tables.
;
; video_mode_selected selects the runtime path:
;   0 = Default AGI/CGA behavior
;   1 = 16-color monitor mode with custom color remapping
;   2 = 16-color TV/composite-style mode
; ---------------------------------------------------------------------------
int60_handler:
        push    ds
        push    cs
        pop     ds

        cmp     byte ptr [video_mode_selected], 1
        je      int60_mode_monitor

        cmp     byte ptr [video_mode_selected], 2
        je      int60_mode_tv

int60_mode_cga:
        pop     ds
        jmp     int60_do_loc10_11

int60_mode_monitor:
        pop     ds
        jmp     int60_do_loc10_11a

int60_mode_tv:
        pop     ds
        jmp     int60_do_loc10_11b

; ---------------------------------
; DEFAULT AGI VIDEO MODE
; ---------------------------------

; ---------------------------------------------------------------------------
; Default AGI video path
;
; Reimplements the original CGA_GRAF initialization logic. This path is used
; when the user selects the default AGI mode, so no custom color table remap
; is applied.
; ---------------------------------------------------------------------------
int60_do_loc10_11:
        mov     ax, 4
        int     10h

        push    ds
        cmp     word ptr ds:[AGI_DATA_4E], 0
        jz      short int60_loc11

        mov     bx, 1
        mov     ah, 0Bh
        int     10h

        mov     bx, 100h
        mov     ah, 0Bh
        int     10h
        jmp     short int60_loc12

int60_loc11:
        mov     ax, 40h
        mov     ds, ax

        mov     ax, ds:[BDA_EQUIP_BITS]
        and     al, 0CFh
        or      al, 20h
        mov     ds:[BDA_EQUIP_BITS], ax

        mov     al, 1Ah
        mov     ds:[BDA_VIDEO_REG], al

        mov     dx, 3D8h
        out     dx, al
        inc     dx
        mov     al, 27h
        out     dx, al

int60_loc12:
        pop     ds
        iret

; ---------------------------------
; 16-COLOR MONITOR MODE
; ---------------------------------

; ---------------------------------------------------------------------------
; 16-color monitor path
;
; Applies custom AGI color tables, loads a CGA-compatible SCGA register set,
; then executes the BIOS mode 04h setup. If AGI enters its composite/extended
; branch, the routine reloads the real 16-color SCGA table and programs the
; PC1 video control registers directly.
; ---------------------------------------------------------------------------
int60_do_loc10_11a:
        call    apply_monitor_color_tables

        push    ds
        push    cs
        pop     ds
        mov     si, offset scga_monitor_cga_table
        mov     cx, scga_monitor_cga_table_count
        call    set_scga_from_table

        pop     ds
        mov     ax, 4
        int     10h

        push    ds
        cmp     word ptr ds:[AGI_DATA_4E], 0
        jz      short int60_loc11a

        mov     bx, 1
        mov     ah, 0Bh
        int     10h

        mov     bx, 100h
        mov     ah, 0Bh
        int     10h
        jmp     short int60_loc12a

int60_loc11a:
        push    ds
        push    cs
        pop     ds
        mov     si, offset scga_monitor_real_table
        mov     cx, scga_monitor_real_table_count
        call    set_scga_from_table
        pop     ds
       
	    mov     ax, 40h
        mov     ds, ax

        mov     ax, ds:[BDA_EQUIP_BITS]
        and     al, 0CFh
        or      al, 20h
        mov     ds:[BDA_EQUIP_BITS], ax

        mov     al, 4Ah
        mov     ds:[BDA_VIDEO_REG], al

        mov     dx, 3D8h
        out     dx, al
        inc     dx
        mov     al, 20h
        out     dx, al

int60_loc12a:
        pop     ds
        iret

; ---------------------------------
; 16-COLOR TV MODE
; ---------------------------------

; ---------------------------------------------------------------------------
; 16-color TV path
;
; Kept separate from monitor mode so the TV/composite output can be tuned
; independently from the RGB monitor path.
; ---------------------------------------------------------------------------
int60_do_loc10_11b:
        push    ds
        push    cs
        pop     ds
        mov     si, offset scga_tv_cga_table
        mov     cx, scga_tv_cga_table_count
        call    set_scga_from_table
        pop     ds

        mov     al, 1Ah
        mov     dx, 3D8h
        out     dx, al
        inc     dx
        mov     al, 20h
        out     dx, al
		mov     ax, 4
        int     10h

        push    ds
        cmp     word ptr ds:[AGI_DATA_4E], 0
        jz      short int60_loc11b

        mov     bx, 1
        mov     ah, 0Bh
        int     10h

        mov     bx, 100h
        mov     ah, 0Bh
        int     10h
        jmp     short int60_loc12b

int60_loc11b:
        push    ds
        push    cs
        pop     ds
        mov     si, offset scga_tv_real_table
        mov     cx, scga_tv_real_table_count
        call    set_scga_from_table
        pop     ds

        mov     ax, 40h
        mov     ds, ax

        mov     ax, ds:[BDA_EQUIP_BITS]
        and     al, 0CFh
        or      al, 20h
        mov     ds:[BDA_EQUIP_BITS], ax

        mov     al, 4Ah
        mov     ds:[BDA_VIDEO_REG], al

        mov     dx, 3D8h
        out     dx, al
        inc     dx
        mov     al, 20h
        out     dx, al

int60_loc12b:
        pop     ds
        iret


old60_ptr:
old60_ofs  dw 0
old60_seg  dw 0

old10_ptr:
old10_ofs  dw 0
old10_seg  dw 0
last_char  db 0

; Font data below comes from the original standalone TSR version.
; It is now embedded directly in the loader.



; ==========================
; EMBEDDED 8x8 PSF2 FONT DATA
; ==========================

; ---------------------------------------------------------------------------
; Embedded PSF2 font
;
; The font data is stored directly in the loader so the external FNT.COM TSR
; is no longer required. Each glyph is 8 bytes, one byte per scanline.
; ---------------------------------------------------------------------------
font_header:
    ; PSF2 magic 0x72B54A86
    db 72h,0B5h,4Ah,86h
    ; version = 0
    db 00h,00h,00h,00h
    ; header size = 32 (0x20)
    db 20h,00h,00h,00h
    ; flags = 1 (Unicode table present)
    db 01h,00h,00h,00h
    ; length = 256 glyphs (0x00000100)
    db 00h,01h,00h,00h
    ; charsize = 8 bytes per glyph
    db 08h,00h,00h,00h
    ; height = 8
    db 08h,00h,00h,00h
    ; width = 8
    db 08h,00h,00h,00h

font_bitmaps:
    ; Glyph bitmap data starts here: 8 bytes per character, 8x8 pixels.

db       000h,000h,000h,000h
db       000h,000h,000h,000h
db       000h,0FCh,0FCh,030h
db       0FCh,0CCh,0FCh,0FCh
db       000h,0FCh,000h,0CCh
db       000h,030h,000h,0FCh
db       000h,0CCh,0FCh,0FCh
db       0FCh,030h,030h,000h
db       000h,030h,0FCh,0FCh
db       0FCh,0FCh,030h,000h
db       000h,030h,0FCh,030h
db       0FCh,0FCh,030h,0FCh
db       000h,030h,030h,0FCh
db       0FCh,030h,030h,0FCh
db       000h,03Ch,0FFh,0FFh
db       0FFh,0FFh,03Ch,000h
db       0FFh,0C3h,000h,000h
db       000h,000h,0C3h,0FFh
db       000h,03Ch,0C3h,0C3h
db       0C3h,0C3h,03Ch,000h
db       0FFh,0C3h,03Ch,03Ch
db       03Ch,03Ch,0C3h,0FFh
db       000h,030h,0FCh,030h
db       030h,0CCh,0CCh,030h
db       000h,030h,0CCh,0CCh
db       030h,030h,0FCh,030h
db       03Fh,033h,03Fh,030h
db       030h,0F0h,0F0h,0C0h
db       03Fh,033h,03Fh,033h
db       033h,0FFh,0FFh,0CCh
db       000h,0CCh,030h,0FCh
db       0CCh,0FCh,030h,0CCh
db       000h,000h,0C0h,0F0h
db       0FCh,0F0h,0C0h,000h
db       000h,000h,00Ch,03Ch
db       0FCh,03Ch,00Ch,000h
db       000h,030h,0FCh,0FCh
db       030h,0FCh,0FCh,030h
db       000h,0CCh,0CCh,0CCh
db       0CCh,0CCh,000h,0CCh
db       000h,03Fh,0C3h,0C3h
db       033h,033h,033h,033h
db       00Ch,033h,000h,03Ch
db       03Ch,000h,0CCh,030h
db       000h,000h,000h,000h
db       000h,0FCh,0FCh,0FCh
db       000h,030h,0FCh,030h
db       0FCh,030h,0FCh,000h
db       000h,030h,0FCh,030h
db       030h,030h,030h,000h
db       000h,030h,030h,030h
db       030h,0FCh,030h,000h
db       000h,000h,0C0h,030h
db       0FCh,030h,0C0h,000h
db       000h,000h,00Ch,030h
db       0FCh,030h,00Ch,000h
db       000h,000h,0C0h,0C0h
db       0C0h,0FCh,000h,000h
db       000h,000h,000h,0CCh
db       0FCh,0CCh,000h,000h
db       000h,030h,030h,0FCh
db       0FCh,0FCh,000h,000h
db       000h,0FCh,0FCh,0FCh
db       030h,030h,000h,000h
db       000h,000h,000h,000h
db       000h,000h,000h,000h
db       000h,030h,030h,030h
db       030h,030h,000h,030h
db       000h,0CCh,0CCh,0CCh
db       000h,000h,000h,000h
db       000h,030h,030h,0FCh
db       030h,0FCh,030h,030h
db       000h,030h,0FCh,0C0h
db       0FCh,00Ch,0FCh,030h
db       000h,0CCh,00Ch,030h
db       030h,0C0h,0CCh,000h
db       000h,030h,0CCh,030h
db       0CCh,0CCh,0CCh,030h
db       000h,030h,030h,0C0h
db       000h,000h,000h,000h
db       000h,00Ch,030h,030h
db       030h,030h,030h,00Ch
db       000h,030h,00Ch,00Ch
db       00Ch,00Ch,00Ch,030h
db       000h,000h,0CCh,030h
db       0FCh,030h,0CCh,000h
db       000h,000h,030h,030h
db       0FCh,030h,030h,000h
db       000h,000h,000h,000h
db       000h,030h,030h,0C0h
db       000h,000h,000h,000h
db       0FCh,000h,000h,000h
db       000h,000h,000h,000h
db       000h,030h,030h,000h
db       000h,00Ch,00Ch,030h
db       030h,0C0h,0C0h,000h
db       000h,0FCh,0CCh,0CCh
db       0CCh,0CCh,0CCh,0FCh
db       000h,030h,0F0h,030h
db       030h,030h,030h,0FCh
db       000h,0FCh,0CCh,00Ch
db       0FCh,0C0h,0CCh,0FCh
db       000h,0FCh,0CCh,00Ch
db       03Ch,00Ch,0CCh,0FCh
db       000h,0C0h,0C0h,0CCh
db       0CCh,0FCh,00Ch,00Ch
db       000h,0FCh,0CCh,0C0h
db       0FCh,00Ch,0CCh,0FCh
db       000h,0FCh,0CCh,0C0h
db       0FCh,0CCh,0CCh,0FCh
db       000h,0FCh,0CCh,00Ch
db       030h,030h,030h,030h
db       000h,0FCh,0CCh,0CCh
db       0FCh,0CCh,0CCh,0FCh
db       000h,0FCh,0CCh,0CCh
db       0FCh,00Ch,0CCh,0FCh
db       000h,030h,030h,000h
db       000h,030h,030h,000h
db       000h,030h,030h,000h
db       000h,030h,030h,0C0h
db       000h,000h,00Ch,030h
db       0C0h,030h,00Ch,000h
db       000h,000h,000h,0FCh
db       000h,000h,0FCh,000h
db       000h,000h,0C0h,030h
db       00Ch,030h,0C0h,000h
db       000h,0FCh,0CCh,00Ch
db       03Ch,030h,000h,030h
db       000h,03Ch,0CCh,0CCh
db       0CCh,0C0h,0C0h,03Ch
db       000h,030h,0CCh,0CCh
db       0FCh,0CCh,0CCh,0CCh
db       000h,0F0h,0CCh,0CCh
db       0F0h,0CCh,0CCh,0F0h
db       000h,03Ch,0C0h,0C0h
db       0C0h,0C0h,0C0h,03Ch
db       000h,0F0h,0CCh,0CCh
db       0CCh,0CCh,0CCh,0F0h
db       000h,0FCh,0C0h,0C0h
db       0F0h,0C0h,0C0h,0FCh
db       000h,0FCh,0C0h,0C0h
db       0F0h,0C0h,0C0h,0C0h
db       000h,03Ch,0C0h,0C0h
db       0CCh,0CCh,0CCh,03Ch
db       000h,0CCh,0CCh,0CCh
db       0FCh,0CCh,0CCh,0CCh
db       000h,0FCh,030h,030h
db       030h,030h,030h,0FCh
db       000h,00Ch,00Ch,00Ch
db       00Ch,0CCh,0CCh,030h
db       000h,0CCh,0CCh,0CCh
db       0F0h,0CCh,0CCh,0CCh
db       000h,0C0h,0C0h,0C0h
db       0C0h,0C0h,0C0h,0FCh
db       000h,0CCh,0FCh,0CCh
db       0CCh,0CCh,0CCh,0CCh
db       000h,0F0h,0CCh,0CCh
db       0CCh,0CCh,0CCh,0CCh
db       000h,030h,0CCh,0CCh
db       0CCh,0CCh,0CCh,030h
db       000h,0F0h,0CCh,0CCh
db       0F0h,0C0h,0C0h,0C0h
db       000h,030h,0CCh,0CCh
db       0CCh,0CCh,0CCh,03Ch
db       000h,0F0h,0CCh,0CCh
db       0F0h,0CCh,0CCh,0CCh
db       000h,03Ch,0C0h,0C0h
db       0FCh,00Ch,00Ch,0F0h
db       000h,0FCh,030h,030h
db       030h,030h,030h,030h
db       000h,0CCh,0CCh,0CCh
db       0CCh,0CCh,0CCh,0FCh
db       000h,0CCh,0CCh,0CCh
db       0CCh,0CCh,030h,030h
db       000h,0CCh,0CCh,0CCh
db       0CCh,0CCh,0FCh,0CCh
db       000h,0CCh,0CCh,0CCh
db       030h,0CCh,0CCh,0CCh
db       000h,0CCh,0CCh,0CCh
db       030h,030h,030h,030h
db       000h,0FCh,00Ch,00Ch
db       030h,0C0h,0C0h,0FCh
db       000h,03Ch,030h,030h
db       030h,030h,030h,03Ch
db       000h,0C0h,0C0h,030h
db       030h,00Ch,00Ch,000h
db       000h,03Ch,00Ch,00Ch
db       00Ch,00Ch,00Ch,03Ch
db       000h,030h,030h,0CCh
db       0CCh,000h,000h,000h
db       000h,000h,000h,000h
db       000h,000h,000h,0FCh
db       000h,030h,030h,030h
db       000h,000h,000h,000h
db       000h,000h,000h,0FCh
db       00Ch,0FCh,0CCh,0FCh
db       000h,0C0h,0C0h,0C0h
db       0FCh,0CCh,0CCh,0FCh
db       000h,000h,000h,0FCh
db       0CCh,0C0h,0CCh,0FCh
db       000h,00Ch,00Ch,00Ch
db       0FCh,0CCh,0CCh,0FCh
db       000h,000h,000h,0FCh
db       0CCh,0FCh,0C0h,0FCh
db       000h,03Ch,030h,030h
db       0FCh,030h,030h,030h
db       000h,000h,000h,0FCh
db       0CCh,0FCh,00Ch,0FCh
db       000h,0C0h,0C0h,0C0h
db       0FCh,0CCh,0CCh,0CCh
db       000h,030h,000h,0F0h
db       030h,030h,030h,0FCh
db       000h,00Ch,000h,00Ch
db       00Ch,00Ch,0CCh,0FCh
db       000h,0C0h,0CCh,0CCh
db       0CCh,0F0h,0CCh,0CCh
db       000h,0F0h,030h,030h
db       030h,030h,030h,0FCh
db       000h,000h,000h,0CCh
db       0FCh,0CCh,0CCh,0CCh
db       000h,000h,000h,0F0h
db       0CCh,0CCh,0CCh,0CCh
db       000h,000h,000h,0FCh
db       0CCh,0CCh,0CCh,0FCh
db       000h,000h,000h,0FCh
db       0CCh,0FCh,0C0h,0C0h
db       000h,000h,000h,0FCh
db       0CCh,0FCh,00Ch,00Ch
db       000h,000h,000h,0FCh
db       0CCh,0C0h,0C0h,0C0h
db       000h,000h,000h,0FCh
db       0C0h,0FCh,00Ch,0FCh
db       000h,030h,030h,0FCh
db       030h,030h,030h,03Ch
db       000h,000h,000h,0CCh
db       0CCh,0CCh,0CCh,0FCh
db       000h,000h,000h,0CCh
db       0CCh,0CCh,0CCh,030h
db       000h,000h,000h,0CCh
db       0CCh,0CCh,0FCh,0CCh
db       000h,000h,000h,0CCh
db       0CCh,030h,0CCh,0CCh
db       000h,000h,000h,0CCh
db       0CCh,0FCh,00Ch,0FCh
db       000h,000h,000h,0FCh
db       00Ch,030h,0C0h,0FCh
db       000h,00Ch,030h,030h
db       0C0h,030h,030h,00Ch
db       000h,030h,030h,030h
db       000h,030h,030h,030h
db       000h,0C0h,030h,030h
db       00Ch,030h,030h,0C0h
db       000h,030h,0CCh,000h
db       000h,000h,000h,000h
db       000h,030h,030h,0FCh
db       0CCh,0CCh,0FCh,000h
db       000h,030h,0CCh,0C0h
db       0CCh,030h,00Ch,030h
db       000h,000h,0CCh,000h
db       0CCh,0CCh,0CCh,0FCh
db       000h,03Ch,000h,0FCh
db       0CCh,0FCh,0C0h,0FCh
db       000h,030h,0CCh,000h
db       0FCh,00Ch,0FCh,0FCh
db       000h,0CCh,000h,0FCh
db       00Ch,0FCh,0CCh,0FCh
db       000h,0F0h,000h,0FCh
db       00Ch,0FCh,0CCh,0FCh
db       000h,030h,030h,0FCh
db       00Ch,0FCh,0CCh,0FCh
db       000h,000h,03Ch,0C0h
db       0C0h,030h,00Ch,030h
db       000h,030h,0CCh,000h
db       0FCh,0FCh,0C0h,0FCh
db       000h,0CCh,000h,0FCh
db       0CCh,0FCh,0C0h,0FCh
db       000h,0F0h,000h,0FCh
db       0CCh,0FCh,0C0h,0FCh
db       000h,0CCh,000h,0F0h
db       030h,030h,030h,0FCh
db       000h,030h,0CCh,000h
db       0F0h,030h,030h,0FCh
db       000h,0F0h,000h,0F0h
db       030h,030h,030h,0FCh
db       000h,0CCh,000h,030h
db       0CCh,0FCh,0CCh,0CCh
db       000h,030h,030h,000h
db       030h,0CCh,0FCh,0CCh
db       000h,03Ch,000h,0FCh
db       0C0h,0FCh,0C0h,0FCh
db       000h,000h,000h,0FFh
db       00Ch,0FFh,0CCh,0FFh
db       000h,03Fh,0CCh,0CCh
db       0FFh,0CCh,0CCh,0CFh
db       000h,030h,0CCh,000h
db       0FCh,0CCh,0CCh,0FCh
db       000h,000h,0CCh,000h
db       0FCh,0CCh,0CCh,0FCh
db       000h,000h,0F0h,000h
db       0FCh,0CCh,0CCh,0FCh
db       000h,030h,0CCh,000h
db       0CCh,0CCh,0CCh,0FCh
db       000h,000h,0F0h,000h
db       0CCh,0CCh,0CCh,0FCh
db       000h,000h,0CCh,000h
db       0CCh,0FCh,00Ch,0FCh
db       000h,0CCh,000h,0FCh
db       0CCh,0CCh,0CCh,0FCh
db       000h,066h,000h,066h
db       066h,066h,066h,07Eh
db       000h,030h,030h,0FCh
db       0C0h,0FCh,030h,030h
db       000h,03Ch,0C0h,0C0h
db       0F0h,0C0h,0CCh,0FCh
db       000h,0CCh,0FCh,030h
db       0FCh,030h,0FCh,030h
db       0F0h,0CCh,0CCh,0F0h
db       0CCh,0CFh,0CCh,0CFh
db       000h,00Ch,030h,030h
db       0FCh,030h,030h,0C0h
db       000h,03Ch,000h,0FCh
db       00Ch,0FCh,0CCh,0FCh
db       000h,03Ch,000h,0F0h
db       030h,030h,030h,0FCh
db       000h,000h,03Ch,000h
db       0FCh,0CCh,0CCh,0FCh
db       000h,000h,03Ch,000h
db       0CCh,0CCh,0CCh,0FCh
db       000h,000h,0F0h,000h
db       0F0h,0CCh,0CCh,0CCh
db       000h,0FCh,000h,0F0h
db       0CCh,0CCh,0CCh,0CCh
db       000h,03Ch,0CCh,0CCh
db       03Ch,000h,0FCh,000h
db       000h,030h,0CCh,0CCh
db       030h,000h,0FCh,000h
db       000h,030h,000h,030h
db       0F0h,0C0h,0CCh,0FCh
db       000h,000h,000h,000h
db       0FCh,0C0h,0C0h,000h
db       000h,000h,000h,000h
db       0FCh,00Ch,00Ch,000h
db       0C0h,0CCh,0CCh,030h
db       03Fh,0C3h,0CCh,00Fh
db       0C0h,0CCh,0CCh,030h
db       033h,0CFh,0CFh,003h
db       000h,030h,030h,000h
db       030h,030h,030h,000h
db       000h,000h,033h,033h
db       0CCh,033h,033h,000h
db       000h,000h,0CCh,0CCh
db       033h,0CCh,0CCh,000h
db       00Ch,0C0h,00Ch,0C0h
db       00Ch,0C0h,00Ch,0C0h
db       033h,0CCh,033h,0CCh
db       033h,0CCh,033h,0CCh
db       0F3h,03Ch,0F3h,03Ch
db       0F3h,03Ch,0F3h,03Ch
db       030h,030h,030h,030h
db       030h,030h,030h,030h
db       030h,030h,030h,030h
db       0F0h,030h,030h,030h
db       030h,030h,0F0h,030h
db       0F0h,030h,030h,030h
db       033h,033h,033h,033h
db       0F3h,033h,033h,033h
db       000h,000h,000h,000h
db       0FFh,033h,033h,033h
db       000h,000h,0FCh,00Ch
db       0FCh,00Ch,00Ch,00Ch
db       033h,033h,0F3h,003h
db       0F3h,033h,033h,033h
db       033h,033h,033h,033h
db       033h,033h,033h,033h
db       000h,000h,0FFh,003h
db       0F3h,033h,033h,033h
db       033h,033h,0F3h,003h
db       0FFh,000h,000h,000h
db       033h,033h,033h,033h
db       0FFh,000h,000h,000h
db       00Ch,00Ch,0FCh,00Ch
db       0FCh,000h,000h,000h
db       000h,000h,000h,000h
db       0FCh,00Ch,00Ch,00Ch
db       030h,030h,030h,030h
db       03Fh,000h,000h,000h
db       03Ch,03Ch,03Ch,03Ch
db       0FFh,000h,000h,000h
db       000h,000h,000h,000h
db       0FFh,03Ch,03Ch,03Ch
db       030h,030h,030h,030h
db       03Fh,030h,030h,030h
db       000h,000h,000h,000h
db       0FFh,000h,000h,000h
db       03Ch,03Ch,03Ch,03Ch
db       0FFh,03Ch,03Ch,03Ch
db       030h,030h,03Fh,030h
db       03Fh,030h,030h,030h
db       033h,033h,033h,033h
db       033h,033h,033h,033h
db       0CCh,0CCh,0CFh,0C0h
db       0FFh,000h,000h,000h
db       000h,000h,0FFh,0C0h
db       0CFh,0CCh,0CCh,0CCh
db       0C3h,0C3h,0FFh,000h
db       0FFh,000h,000h,000h
db       000h,000h,0FFh,000h
db       0F3h,033h,033h,033h
db       0CCh,0CCh,0CFh,0C0h
db       0CFh,0CCh,0CCh,0CCh
db       000h,000h,0FFh,000h
db       0FFh,000h,000h,000h
db       033h,033h,0F3h,000h
db       0F3h,033h,033h,033h
db       03Ch,03Ch,0FFh,000h
db       0FFh,000h,000h,000h
db       0C3h,0C3h,0C3h,0C3h
db       0FFh,000h,000h,000h
db       000h,000h,0FFh,000h
db       0FFh,03Ch,03Ch,03Ch
db       000h,000h,000h,000h
db       0FFh,0C3h,0C3h,0C3h
db       033h,033h,033h,033h
db       03Fh,000h,000h,000h
db       030h,030h,03Fh,030h
db       03Fh,000h,000h,000h
db       000h,000h,03Fh,030h
db       03Fh,030h,030h,030h
db       000h,000h,000h,000h
db       0FFh,0CCh,0CCh,0CCh
db       033h,033h,033h,033h
db       0FFh,033h,033h,033h
db       03Ch,03Ch,0FFh,03Ch
db       0FFh,03Ch,03Ch,03Ch
db       00Ch,00Ch,00Ch,00Ch
db       0FCh,000h,000h,000h
db       000h,000h,000h,000h
db       03Fh,030h,030h,030h
db       0FFh,0FFh,0FFh,0FFh
db       0FFh,0FFh,0FFh,0FFh
db       000h,000h,000h,000h
db       0FFh,0FFh,0FFh,0FFh
db       0F0h,0F0h,0F0h,0F0h
db       0F0h,0F0h,0F0h,0F0h
db       00Fh,00Fh,00Fh,00Fh
db       00Fh,00Fh,00Fh,00Fh
db       0FFh,0FFh,0FFh,0FFh
db       000h,000h,000h,000h
db       000h,000h,000h,033h
db       0CCh,0CCh,033h,000h
db       000h,038h,0CCh,0F0h
db       0CCh,0F0h,0C0h,0C0h
db       000h,000h,0FCh,0CCh
db       0C0h,0C0h,0C0h,0C0h
db       000h,000h,0FCh,0CCh
db       0CCh,0CCh,0CCh,0CCh
db       000h,0FCh,0CCh,0C0h
db       030h,0C0h,0CCh,0FCh
db       000h,000h,000h,03Fh
db       0CCh,0CCh,0CCh,030h
db       000h,033h,033h,033h
db       033h,03Ch,030h,0C0h
db       000h,000h,033h,0CCh
db       00Ch,00Ch,00Ch,00Ch
db       000h,0FCh,030h,0CCh
db       0CCh,0CCh,030h,0FCh
db       000h,030h,0CCh,0CCh
db       0FCh,0CCh,0CCh,030h
db       000h,030h,030h,0CCh
db       0CCh,030h,030h,0FCh
db       000h,00Ch,030h,00Ch
db       030h,0CCh,0CCh,030h
db       000h,000h,000h,03Ch
db       0C3h,0C3h,03Ch,000h
db       000h,000h,003h,03Ch
db       0C3h,0C3h,03Ch,0C0h
db       000h,03Ch,0C0h,0C0h
db       0FCh,0C0h,0C0h,03Ch
db       000h,030h,0CCh,0CCh
db       0CCh,0CCh,0CCh,0CCh
db       000h,000h,0FCh,000h
db       0FCh,000h,0FCh,000h
db       000h,030h,030h,0FCh
db       030h,030h,000h,0FCh
db       000h,0C0h,030h,00Ch
db       030h,0C0h,000h,0FCh
db       000h,00Ch,030h,0C0h
db       030h,00Ch,000h,0FCh
db       030h,0CCh,0CCh,0CCh
db       0C0h,0C0h,0C0h,0C0h
db       00Ch,00Ch,00Ch,00Ch
db       0CCh,0CCh,0CCh,030h
db       000h,030h,030h,000h
db       0FCh,000h,030h,030h
db       000h,000h,030h,0CCh
db       000h,030h,0CCh,000h
db       000h,030h,0CCh,0CCh
db       030h,000h,000h,000h
db       000h,000h,000h,000h
db       030h,030h,000h,000h
db       000h,000h,000h,000h
db       000h,030h,000h,000h
db       000h,00Fh,00Ch,00Ch
db       0CCh,0FCh,03Ch,00Ch
db       000h,0F0h,0CCh,0CCh
db       0CCh,000h,000h,000h
db       0F0h,030h,0C0h,0F0h
db       000h,000h,000h,000h
db       000h,000h,03Ch,03Ch
db       03Ch,03Ch,000h,000h
db       000h,000h,000h,000h
db       000h,000h,000h,000h





stack_area db 2048 dup (0)
stack_top label byte

keep_end label byte

CODE ends
end start
