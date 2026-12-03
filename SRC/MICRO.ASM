; NowBasic Micro 0.0.122 - native 8086 host, no workers.
; Shared Intel/MASM instruction source. @CALL / @PUSH / @PTR expanded by BUILD.PY.
; DGROUP constants are generated from the native data layout. No custom controls.
start:
    @CALL KERNEL 91
    or ax,ax
    jnz init_ok
    jmp fail_exit
init_ok:
    mov word ptr [HINST],di
    cld
    call host_unpack
    push di
    mov di,CMDBUF
    call copy_command
    pop di
    xor ax,ax
    push ax
    @CALL KERNEL 30
    push ss
    pop ds
    push word ptr [HINST]
    @CALL USER 5
    or ax,ax
    jnz app_ok
    jmp fail_exit
app_ok:
    push ss
    pop ds
    mov byte ptr [PROJECTPATH],0
    cld
    call parse_startup
    jc startup_error
    cmp byte ptr [BATCHMODE],0
    je startup_editor
    call batch_run
    jc startup_error
    jmp normal_exit
startup_error:
    jmp fail_exit
startup_editor:
    ; WNDCLASS: early Windows 26-byte layout from NOWN16 0.3.312.
    mov ax,offset wndproc
    mov word ptr [WCLASS+2],ax
    mov ax,cs
    mov word ptr [WCLASS+4],ax
    mov ax,word ptr [HINST]
    mov word ptr [WCLASS+10],ax
    ; Native class icon: load RT_ICON #1 from this executable, not a file.
    push ax
    @PUSH 0
    @PUSH 1
    @CALL USER 174
    push ss
    pop ds
    mov word ptr [WCLASS+12],ax
    mov ax,ds
    mov word ptr [WCLASS+24],ax
    @PTR WCLASS
    @CALL USER 57
    push ss
    pop ds
    or ax,ax
    jnz registered
    jmp fail_exit
registered:
    call detect_host
    ; Native Win1/2-compatible menus, adapted from NOWN16 CreateMenu/ChangeMenu.
    @CALL USER CreateMenu
    push ss
    pop ds
    or ax,ax
    jz menu_failed
    mov word ptr [HMENUROOT],ax
    mov dx,FILELBL
    mov si,FILEITEMS
    call make_popup
    jc menu_failed
    mov dx,EDITLBL
    mov si,EDITITEMS
    call make_popup
    jc menu_failed
    mov dx,BUILDLBL
    mov si,BUILDITEMS
    call make_popup
    jc menu_failed
    ; Build checkmarks continue to address the Build popup, not Help.
    push word ptr [HMENUPOP]
    mov dx,VIEWLBL
    mov si,VIEWITEMS
    call make_popup
    jc view_menu_failed
    mov ax,word ptr [HMENUPOP]
    mov dx,CONFIGLBL
    mov si,CONFIGITEMS
    call make_popup
    jc view_menu_failed
    mov ax,word ptr [HMENUPOP]
    mov word ptr [HVIEWMENU],ax
    call font_menu
    jc view_menu_failed
    mov dx,HELPLBL
    mov si,HELPITEMS
    call make_popup
view_menu_failed:
    pop ax
    mov word ptr [HMENUPOP],ax
    jnc menu_ready
menu_failed:
    jmp fail_exit
menu_ready:
    push word ptr [HMENUROOT]
    @PUSH 3
    @PUSH 1025
    @CALL USER 155
    push ss
    pop ds
    @PTR CLASSNAME
    @PTR TITLE
    @PUSH 207
    @PUSH 0
    @PUSH 8
    @PUSH 0
    @PUSH 540
    @PUSH 180
    @PUSH 0
    push word ptr [HMENUROOT]
    push word ptr [HINST]
    xor ax,ax
    push ax
    push ax
    @CALL USER 41
    push ss
    pop ds
    or ax,ax
    jnz main_created
    jmp fail_exit
main_created:
    mov word ptr [HWNDMAIN],ax
    ; Standard EDIT, child/visible/border, both scrollbars, multiline auto-scroll.
    @PTR EDITCLASS
    @PTR SAMPLE
    @PUSH 20657
    @PUSH 196
    xor ax,ax
    push ax
    push ax
    @PUSH 1
    @PUSH 1
    push word ptr [HWNDMAIN]
    @PUSH 100
    call edit_heap_instance
    push ax
    xor ax,ax
    push ax
    push ax
    @CALL USER 41
    push ss
    pop ds
    or ax,ax
    jnz edit_created
    jmp destroy_fail
edit_created:
    mov word ptr [HWNDEDIT],ax
    call font_defaults
    call clean_caption
    call startup_open
    mov byte ptr [SYNCNEED],1
    call sync_refresh
    call qh_init
show_main:
    call resize_editor
    push word ptr [HWNDMAIN]
    @PUSH 1
    @CALL USER 42
    push ss
    pop ds
    push word ptr [HWNDMAIN]
    @CALL USER 124
    push ss
    pop ds
    push word ptr [HWNDEDIT]
    @CALL USER 22
    push ss
    pop ds
message_loop:
    call hl_arm
    @PTR MSGREC
    xor ax,ax
    push ax
    push ax
    push ax
    @CALL USER 108
    push ss
    pop ds
    or ax,ax
    jnz dispatch
    jmp normal_exit
dispatch:
    cmp word ptr [MSGREC+2],275 ; WM_TIMER
    jne dispatch_not_hl
    cmp word ptr [MSGREC+4],911
    jne dispatch_not_hl
    mov ax,word ptr [MSGREC]
    cmp ax,word ptr [HWNDMAIN]
    jne dispatch_not_hl
    call hl_idle
    jmp message_loop
dispatch_not_hl:
    cmp byte ptr [SYNCNEED],0
    je dispatch_drag
    cmp word ptr [MSGREC+2],161
    je dispatch_menu_check
    cmp word ptr [MSGREC+2],260
    jne dispatch_drag
dispatch_menu_check:
    call sync_refresh
dispatch_drag:
    call drag_mouse
    jc size_done
    call prop_click
    jnc dispatch_keys
    jmp size_done
dispatch_keys:
    call shortcut_key
    jnc dispatch_tab
    jmp size_done
dispatch_tab:
    ; Editor-only Tab: native EDIT replacement, adapted from NOWN16 G23.
    ; Consume keydown before TranslateMessage can generate a second Tab.
    cmp word ptr [MSGREC+2],256
    jne dispatch_normal
    cmp word ptr [MSGREC+4],9
    jne dispatch_normal
    mov ax,word ptr [MSGREC]
    cmp ax,word ptr [HWNDEDIT]
    jne dispatch_normal
    push ax
    @PUSH 1042
    @PUSH 1
    @PTR TABSPACES
    @CALL USER SendMessage
    push ss
    pop ds
    mov word ptr [MSGREC+2],258 ; treat expanded Tab as ordinary typed space
    mov word ptr [MSGREC+4],32
    call hl_event
    jmp size_done
dispatch_normal:
    ; WM_CHAR Enter: one native replacement for CRLF + inherited indent.
    call editor_indent
    jc dispatch_after_native
    @PTR MSGREC
    @CALL USER 113
    push ss
    pop ds
    @PTR MSGREC
    @CALL USER 114
    push ss
    pop ds
dispatch_after_native:
    call hl_event
    cmp word ptr [SIZEPENDING],0
    je size_done
    mov word ptr [SIZEPENDING],0
    call resize_editor
size_done:
    call pending_caption
    ; DOS I/O and compile never run reentrantly inside the window procedure.
    mov ax,word ptr [PENDING]
    mov word ptr [PENDING],0
    cmp ax,138
    jne try_prop_command
    call hl_toggle
    jmp message_loop
try_prop_command:
    cmp ax,123
    jb try_font_command
    call prop_command
    jmp message_loop
try_font_command:
    or ax,ax
    jnz try_font_nonzero
    jmp message_loop
try_font_nonzero:
    cmp ax,115
    jb try_view_code
    call font_choose
    jmp message_loop
try_view_code:
    cmp ax,113
    jne try_view_form
    call view_code
    jmp message_loop
try_view_form:
    cmp ax,114
    jne try_open
    call stage_reload
    jmp message_loop
try_open:
    cmp ax,102
    je try_save_guard
    cmp ax,111
    je try_save_guard
    cmp ax,101
    jb try_open_guarded
    cmp ax,105
    jae try_open_guarded
    jmp try_guard_stage
try_save_guard:
    ; Saving never needs to destroy a clean layout snapshot.
    cmp byte ptr [STAGEDIRTY],0
    je try_open_guarded
    call stage_pending
    jmp message_loop
try_guard_stage:
    push ax
    call stage_guard
    pop ax
    jc message_loop
try_open_guarded:
    cmp ax,101
    jne try_save
    call open_source
    jmp message_loop
try_save:
    cmp ax,112
    jne try_save_actual
    call quick_help
    jmp message_loop
try_save_actual:
    cmp ax,102
    jne try_compile
    call save_source
    jmp message_loop
try_compile:
    cmp ax,103
    jne try_profile
    call build_selected
    jmp message_loop
try_profile:
    cmp ax,111
    jne try_edit
    call save_as
    jmp message_loop
try_edit:
    cmp ax,108
    jb try_ne_profile
    call edit_action
    jmp message_loop
try_ne_profile:
    cmp ax,106
    jb try_new
    call toggle_profile
    jmp message_loop
try_new:
    cmp ax,105
    jne not_exit
    call close_document
    jmp message_loop
not_exit:
    cmp ax,104
    jne message_loop
    call new_document
    jmp message_loop
normal_exit:
    mov ax,19456
    int 33
fail_exit:
    mov ax,19457
    int 33
destroy_fail:
    push word ptr [HWNDMAIN]
    @CALL USER 53
    jmp fail_exit

@INCLUDE CMDTAIL

; Parse one DOS filename, optionally quoted. /B1,/B2,/B3 are batch only.
; BATCHMODE=0 editor, 1..3 batch. Invalid switches never show a dialog.
parse_startup:
    mov byte ptr [BATCHMODE],0
    mov byte ptr [PATHINPUT],0
    mov si,CMDBUF
    call skip_horizontal
    cmp byte ptr [si],0
    je startup_parsed
    cmp byte ptr [si],47
    jne startup_filename
    inc si
    lodsb
    and al,223
    cmp al,66
    jne startup_bad
    lodsb
    sub al,48
    cmp al,1
    jb startup_bad
    cmp al,3
    ja startup_bad
    mov byte ptr [BATCHMODE],al
    cmp byte ptr [si],32
    je startup_space
    cmp byte ptr [si],9
    jne startup_bad
startup_space:
    call skip_horizontal
startup_filename:
    mov di,PATHINPUT
    xor ah,ah
    cmp byte ptr [si],34
    jne startup_token
    inc si
    inc ah
startup_token:
    lodsb
    or al,al
    jz startup_token_end
    cmp al,34
    je startup_quote_end
    or ah,ah
    jnz startup_token_byte
    cmp al,32
    je startup_token_end
    cmp al,9
    je startup_token_end
startup_token_byte:
    cmp di,PATHINPUT+127
    jae startup_bad
    mov byte ptr [di],al
    inc di
    jmp startup_token
startup_quote_end:
    or ah,ah
    jz startup_bad
    xor ah,ah
    jmp startup_filename_done
startup_token_end:
    or ah,ah
    jnz startup_bad
    dec si
startup_filename_done:
    cmp di,PATHINPUT
    je startup_bad
    mov byte ptr [di],0
    call skip_horizontal
    cmp byte ptr [si],0
    jne startup_bad
startup_parsed:
    clc
    ret
startup_bad:
compact_tail_micro_382:
    stc
    ret

startup_open:
    cmp byte ptr [PATHINPUT],0
    je startup_open_done
    call resolve_path
    jc startup_path_error
    jmp read_source_file
startup_path_error:
    mov dx,PATHERR
    call message_box
startup_open_done:
    ret

; No HWND creation or UI in batch. Use the normal parser and export writer.
; One source-stem .LOG, truncated on each invocation, before any compilation.
batch_run:
    call resolve_path
    jc compact_tail_micro_382 ; compact branch to batch_failed
    ; Require .NBS so the log can never overwrite the input file.
    mov si,FILEPATH
batch_find_ext:
    lodsb
    or al,al
    jz compact_tail_micro_382 ; compact branch to batch_failed
    cmp al,46
    jne batch_find_ext
    push si
    mov di,NBS_EXT
    call match_word
    jc batch_ext_next
    cmp byte ptr [si],0
    je batch_ext_ok
batch_ext_next:
    pop si
    jmp batch_find_ext
batch_ext_ok:
    pop si
    call commit_path
    mov dx,EXENAME
    call output_path
    mov si,bx
batch_log_ext:
    lodsb
    cmp al,46
    jne batch_log_ext
    mov word ptr [si],20300 ; LO
    mov word ptr [si+2],71
    xor cx,cx
    mov ah,60
    int 33
    jc batch_failed
    mov word ptr [LOGHANDLE],ax
    mov byte ptr [LOGFAILED],0
    mov word ptr [WIN3PROFILE],0
    test byte ptr [BATCHMODE],1
    jz batch_second
    call compile_source
    jc batch_close_fail
    cmp byte ptr [LOGFAILED],0
    jne batch_close_fail
batch_second:
    test byte ptr [BATCHMODE],2
    jz batch_close_ok
    inc word ptr [WIN3PROFILE]
    call compile_source
    jc batch_close_fail
batch_close_ok:
    xor ax,ax
    jmp batch_close
batch_close_fail:
    mov ax,1
batch_close:
    push ax
    mov bx,word ptr [LOGHANDLE]
    mov ah,62
    int 33
    pop ax
    jc batch_failed
    or al,byte ptr [LOGFAILED]
    jnz batch_failed
    clc
    ret
batch_failed:
    stc
    ret

; DX ASCIIZ diagnostic. No message box in batch, including DOS errors.
batch_log:
    push ax
    push bx
    push cx
    push dx
    push si
    mov si,dx
    xor cx,cx
batch_log_len:
    lodsb
    or al,al
    jz batch_log_write
    inc cx
    jmp batch_log_len
batch_log_write:
    mov bx,word ptr [LOGHANDLE]
    mov ah,64
    int 33
    jc batch_log_error
    cmp ax,cx
    jne batch_log_error
    mov dx,LOGCRLF
    mov cx,2
    mov ah,64
    int 33
    jc batch_log_error
    cmp ax,2
    je batch_log_done
batch_log_error:
    mov byte ptr [LOGFAILED],1
batch_log_done:
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    ret

 ; DX = popup caption, SI = (command ID, caption offset) pairs, zero terminator.
; Attach popup before adding items (NOWN16 early USER ABI). Carry on failure.
make_popup:
    push dx
    push si
    @CALL USER CreateMenu
    push ss
    pop ds
    pop si
    pop dx
    or ax,ax
    jz popup_fail
    mov word ptr [HMENUPOP],ax
    call menu_caption
    push si
    push word ptr [HMENUROOT]
    @PUSH 0
    push ds
    push dx
    push word ptr [HMENUPOP]
    @PUSH 272
    @CALL USER ChangeMenu
    push ss
    pop ds
    pop si
    or ax,ax
    jz popup_fail
popup_item:
    mov dx,word ptr [si]
    or dx,dx
    jz popup_done
    push si
    push word ptr [HMENUPOP]
    @PUSH 0
    cmp dx,65535
    jne popup_caption
    ; Native separator requires a full NULL far pointer.
    xor ax,ax
    push ax
    push ax
    push ax
    @PUSH 2304
    jmp popup_append
popup_caption:
    push dx
    mov dx,word ptr [si+2]
    call menu_caption
    mov ax,dx
    pop dx
    push ds
    push ax
    push dx
    mov ax,256
    cmp dx,133
    je popup_checked
    cmp dx,106
    jne popup_flags
popup_checked:
    add ax,8                 ; Win1/2 checked by default
popup_flags:
    push ax
popup_append:
    @CALL USER ChangeMenu
    push ss
    pop ds
    pop si
    or ax,ax
    jz popup_fail
    add si,4
    jmp popup_item
popup_done:
compact_tail_micro_580:
    clc
    ret
popup_fail:
    stc
    ret

; Detect actual host, not selected NE export profile (NOWN16 GetVersion).
detect_host:
    push es
    @CALL KERNEL 3
    pop es
    push ss
    pop ds
    mov byte ptr [HOSTMAJOR],al
    ret

; Win1 native menus get plain captions: remove & and truncate shortcut hints.
; Win2+ receives original native mnemonic markers and tab-separated hints.
; DX points to a private mutable caption; preserve SI and DX.
menu_caption:
    cmp byte ptr [HOSTMAJOR],2
    jae caption_ready
    push si
    cld
    mov si,dx
    mov bx,dx
caption_char:
    lodsb
    cmp al,38
    jne caption_tab
    cmp byte ptr [si],38
    jne caption_char
    inc si
    jmp caption_store
caption_tab:
    cmp al,9
    jne caption_store
    xor al,al
caption_store:
    mov byte ptr [bx],al
    inc bx
    or al,al
    jnz caption_char
    pop si
caption_ready:
    ret

; Win2+ keydown before TranslateMessage: one dispatch path for keys and menus.
; Only main/editor messages qualify. Exact Ctrl/Shift combinations, not Alt.
; Return carry set if consumed; PENDING is then handled by the main loop.
shortcut_key:
    cmp word ptr [MSGREC+2],256
    jne compact_tail_micro_580 ; compact branch to shortcut_no
    mov ax,word ptr [MSGREC]
    cmp ax,word ptr [HWNDEDIT]
    je shortcut_focus
    cmp ax,word ptr [HWNDMAIN]
    jne compact_tail_micro_580 ; compact branch to shortcut_no
shortcut_focus:
    cmp byte ptr [HOSTMAJOR],2
    jae shortcut_table
    ; Windows 1 retains mouse-only ordinary commands. Plain F1 is new.
    cmp word ptr [MSGREC+4],112
    jne shortcut_no
shortcut_table:
    ; Do not query three modifiers on ordinary typing: scan the tiny key
    ; table first. All unmatched keys go straight to native EDIT dispatch.
    mov ax,word ptr [MSGREC+4]
    mov si,SHORTCUTS
shortcut_candidate:
    cmp byte ptr [si],0
    je shortcut_no
    cmp al,byte ptr [si]
    je shortcut_modifiers
    add si,3
    jmp shortcut_candidate
shortcut_modifiers:
    @PUSH 18
    @CALL USER GetKeyState
    push ss
    pop ds
    cmp ax,32768
    jae shortcut_no
    @PUSH 17
    @CALL USER GetKeyState
    push ss
    pop ds
    cmp ax,32768
    jb shortcut_noctrl
    mov bx,1
    jmp shortcut_shift
shortcut_noctrl:
    xor bx,bx
shortcut_shift:
    push bx
    @PUSH 16
    @CALL USER GetKeyState
    push ss
    pop ds
    pop bx
    cmp ax,32768
    jb shortcut_scan
    add bx,2
shortcut_scan:
    mov ax,word ptr [MSGREC+4]
    mov si,SHORTCUTS
shortcut_next:
    cmp byte ptr [si],0
    je shortcut_no
    cmp al,byte ptr [si]
    jne shortcut_skip
    cmp bl,byte ptr [si+1]
    jne shortcut_skip
    xor ax,ax
    mov al,byte ptr [si+2]
    mov word ptr [PENDING],ax
    stc
    ret
shortcut_skip:
    add si,3
    jmp shortcut_next
shortcut_no:
    clc
    ret

; Native EDIT clipboard: 108..110 map to WM_CUT/COPY/PASTE (0300..0302).
; NOWN16 NOWNFIL.INC uses the same SendMessage ABI. No private clipboard.
edit_action:
    add ax,660
    push word ptr [HWNDEDIT]
    push ax
    @PUSH 0
    push ax
    push ax
    @CALL USER SendMessage
    push ss
    pop ds
    ret

 ; Output profiles are native menu checkmarks, independent selections.
; AX = command 106 or 107. MF_BYCOMMAND | MF_CHECKED = 8.
toggle_profile:
    mov bx,SELECT12
    cmp ax,106
    je toggle_now
    mov bx,SELECT3
toggle_now:
    xor word ptr [bx],8
    push word ptr [HMENUPOP]
    push ax
    push word ptr [bx]
    @CALL USER CheckMenuItem
    push ss
    pop ds
    ret

; Run selected profiles sequentially. Stop on first failure; a completed
; earlier output is retained. A single completion dialog follows cleanup.
build_selected:
    mov ax,word ptr [SELECT12]
    or ax,word ptr [SELECT3]
    jnz build_begin
    mov dx,NOTARGETS
    jmp message_box
build_begin:
    mov word ptr [BUSY],1
    @PUSH 0
    push ax
    @PUSH 32514              ; IDC_WAIT
    @CALL USER LoadCursor
    push ss
    pop ds
    or ax,ax
    jz build_first
    push ax
    @CALL USER SetCursor
    push ss
    pop ds
    mov word ptr [OLDCURSOR],ax
    inc word ptr [BUSY]       ; 2 = hourglass actually installed
build_first:
    mov word ptr [WIN3PROFILE],0
    cmp word ptr [SELECT12],0
    je build_second
    mov dx,EXENAME
    call export_progress
    call compile_source
    jc build_done
build_second:
    cmp word ptr [SELECT3],0
    je build_success
    inc word ptr [WIN3PROFILE]
    mov dx,EXE3NAME
    call export_progress
    call compile_source
    jc build_done
build_success:
    call end_busy
    xor ax,ax
    cmp word ptr [SELECT12],0
    je build_report3
    inc ax
build_report3:
    cmp word ptr [SELECT3],0
    je build_report
    add ax,2
build_report:
    call report_exports
build_done:
    ret

; Restore before a modal result/error dialog. The normal previous cursor
; is returned by SetCursor. If it was NULL, use the system arrow instead.
end_busy:
    mov ax,word ptr [BUSY]
    or ax,ax
    jz busy_done
    push ax
    mov word ptr [BUSY],0
    call update_caption
    pop ax
    cmp ax,2
    jne busy_done            ; leave cursor alone if LoadCursor failed
    mov ax,word ptr [OLDCURSOR]
    or ax,ax
    jnz restore_cursor
    @PUSH 0
    push ax
    @PUSH 32512
    @CALL USER LoadCursor
    push ss
    pop ds
    or ax,ax
    jz busy_done
restore_cursor:
    push ax
    @CALL USER SetCursor
    push ss
    pop ds
    mov word ptr [OLDCURSOR],0
busy_done:
    ret
; DIRTY: 0 clean, 1 change pending, 2 change displayed. WM_COMMAND only
; marks state; no re-entrant SetWindowText inside the window procedure.
pending_caption:
    cmp byte ptr [DIRTY],1
    jne caption_idle
    mov byte ptr [DIRTY],2
    jmp update_caption
caption_idle:
    ret
clean_caption:
    mov byte ptr [DIRTY],0
update_caption:
    cld
    mov si,TITLE
    call copy_to_capbuf
    dec di
    mov word ptr [di],23328 ; space + '['
    add di,2
    mov si,PROJECTPATH
    mov bx,UNTITLED
    cmp byte ptr [si],0
    je caption_name
    mov bx,si
caption_scan:
    lodsb
    or al,al
    jz caption_name
    cmp al,92
    jne caption_scan
    mov bx,si
    jmp caption_scan
caption_name:
    mov si,bx
    call crush_copyz_end ; b122 shared exact sequence
    mov byte ptr [di],93
    inc di
    cmp byte ptr [DIRTY],0
    je caption_end
    mov byte ptr [di],42
    inc di
caption_end:
    cmp byte ptr [STAGEDIRTY],0
    je caption_terminate
    mov byte ptr [di],43 ; + means unsynchronised layout
    inc di
caption_terminate:
    mov byte ptr [di],0
    mov dx,CAPBUF
set_caption:
    push word ptr [HWNDMAIN]
    push ds
    push dx
    @CALL USER SetWindowText
    push ss
    pop ds
    ret

; Resize after dispatch, not while inside a USER callback. Client RECT is
; in DGROUP, and native EDIT owns its own scrollbar and clipping behavior.
resize_editor:
    cmp word ptr [MINIMIZED],0
    jne resize_done
    cmp word ptr [HWNDEDIT],0
    je resize_done
    push word ptr [HWNDMAIN]
    @PTR CLIENTRECT
    @CALL USER GetClientRect
    push ss
    pop ds
    push word ptr [HWNDEDIT]
    xor ax,ax
    push ax
    push ax
    push word ptr [CLIENTRECT+4]
    push word ptr [CLIENTRECT+6]
    @PUSH 1
    @CALL USER MoveWindow
    push ss
    pop ds
resize_done:
    ret

; Win16 far Pascal window callback. See original NOWNUI parameter layout.
wndproc:
    push bp
    mov bp,sp
    push ds
    push ss
    pop ds
    cmp word ptr [bp+12],278 ; WM_INITMENU
    jne wnd_size_check
    call sync_refresh
    jmp wnd_handled
wnd_size_check:
    cmp word ptr [bp+12],5
    jne wnd_command
    mov ax,word ptr [bp+14]
    cmp ax,word ptr [HWNDMAIN]
    jne wnd_default
    mov word ptr [MINIMIZED],0
    cmp word ptr [bp+10],1
    jne wnd_size
    mov word ptr [MINIMIZED],1
    jmp wnd_handled
wnd_size:
    mov word ptr [SIZEPENDING],1
    jmp wnd_handled
wnd_command:
wnd_main_command:
    cmp word ptr [bp+12],273
    jne wnd_destroy
    mov ax,word ptr [bp+10]
    cmp ax,100
    jne wnd_menu_command
    cmp byte ptr [STAGESWAPPED],0
    jne wnd_handled
    mov ax,word ptr [bp+6] ; LOWORD(lParam): child handle
    cmp ax,word ptr [HWNDEDIT]
    jne wnd_handled
    mov ax,word ptr [bp+8] ; HIWORD(lParam): native EDIT notification
wnd_edit_change:
    call hl_notify
    cmp ax,768
    jne wnd_handled
    mov byte ptr [SYNCNEED],1
    cmp word ptr [STAGEWND],0
    je wnd_code_changed
    mov byte ptr [CODECHANGED],1
wnd_code_changed:
    cmp byte ptr [DIRTY],0
    jne wnd_handled
    mov byte ptr [DIRTY],1
    jmp wnd_handled
wnd_menu_command:
    cmp ax,101
    jb wnd_default
    cmp ax,138
    ja wnd_default
    cmp ax,123
    jae wnd_queue_menu
    cmp ax,115
    jb wnd_queue_menu
    call fonts_available
    jc wnd_default
wnd_queue_menu:
    mov word ptr [PENDING],ax
    jmp wnd_handled
wnd_destroy:
    ; Title-bar/system-menu Close follows the same deferred File Exit path.
    cmp word ptr [bp+12],16 ; WM_CLOSE
    jne wnd_destroy_actual
    mov ax,word ptr [bp+14]
    cmp ax,word ptr [HWNDMAIN]
    jne wnd_default
    mov word ptr [PENDING],105
    jmp wnd_handled
wnd_destroy_actual:
    cmp word ptr [bp+12],2
    jne wnd_default
    mov ax,word ptr [bp+14]
    cmp ax,word ptr [HWNDMAIN]
    jne wnd_default
    @PUSH 0
    @CALL USER 6
wnd_handled:
    xor ax,ax
    xor dx,dx
    jmp wnd_return
wnd_default:
    push word ptr [bp+14]
    push word ptr [bp+12]
    push word ptr [bp+10]
    push word ptr [bp+8]
    push word ptr [bp+6]
    @CALL USER 107
wnd_return:
    pop ds
    mov sp,bp
    pop bp
    retf 10

; DX = null-terminated text offset. Native MessageBox, no augmented control.
message_box:
    cmp byte ptr [BATCHMODE],0
    je interactive_message
    jmp batch_log
interactive_message:
    push dx
    call end_busy
    pop dx
message_box_raw:
    push word ptr [HWNDMAIN]
    push ds
    push dx
    @PTR TITLE
    @PUSH 0
    @CALL USER 1
    push ss
    pop ds
    ret
confirm_box:
    mov bx,4 ; MB_YESNO
confirm_flags:
    push word ptr [HWNDMAIN]
    push ds
    push dx
    @PTR TITLE
    push bx
    @CALL USER 1
    push ss
    pop ds
    ret
; Win3 candidate: native multiline EDIT gets a separate growable local heap.
; GlobalAlloc(GMEM_MOVEABLE | GMEM_ZEROINIT, 256L); USER owns it
; after successful CreateWindow. In real mode require handle < 2000h.
; This candidate imports KERNEL.132 (Win3 only); do not build Win1/2 from
; this branch without a profile-specific guard or alternate implementation.
edit_heap_instance:
    @PUSH 66
    xor ax,ax
    push ax
    @PUSH 256
    @CALL KERNEL 15
    push ss
    pop ds
    or ax,ax
    jz edit_heap_fallback
    cmp ax,8192
    jb edit_heap_done
    push ax
    @CALL KERNEL 132
    push ss
    pop ds
    test ax,1
    pop ax
    jnz edit_heap_done
    push ax
    @CALL KERNEL 17
    push ss
    pop ds
edit_heap_fallback:
    mov ax,word ptr [HINST]
edit_heap_done:
    ret

set_editor:
    mov byte ptr [SYNCNEED],1
    push word ptr [HWNDEDIT]
    push ds
    push dx
    @CALL USER SetWindowText
    push ss
    pop ds
    ret

; Read EDIT with the bounded GetWindowText call already used in NOWN16.
; A 16385-byte reserved buffer includes one extra character for truncation
; detection. Do not query GetWindowTextLength in this early-Windows path.
read_editor:
    cmp byte ptr [BATCHMODE],0
    jne read_editor_batch
    cmp byte ptr [STAGESWAPPED],0
    je read_editor_ui
    jmp stage_read
read_editor_batch:
    jmp load_source_buffer
read_editor_ui:
    @TRACE TR_READ
    mov byte ptr [SOURCEBUF],0
    mov word ptr [GUARD],42330
    push word ptr [HWNDEDIT]
    @PTR SOURCEBUF
    @PUSH 16385
    @CALL USER GetWindowText
    push ss
    pop ds
    @TRACE TR_READOK
    cmp word ptr [GUARD],42330
    jne editor_overflow
    cmp ax,16383
    ja editor_overflow
    mov bx,ax
    mov byte ptr [SOURCEBUF+bx],0
    clc
    ret
editor_overflow:
    mov dx,TOOLONG
    cmp byte ptr [PROPSILENT],0
    jne editor_overflow_done
    call message_box
editor_overflow_done:
    stc
    ret

@INCLUDE QUICKHELP
@INCLUDE DESIGN
@INCLUDE FONTS
; Shared EDIT helpers, including native-edit-only builds.
; AX=message, DX=wParam, zero lParam; AX:DX response.
hl_send:
    push word ptr [HWNDEDIT]
    push ax
    push dx
    xor ax,ax
    push ax
    push ax
    @CALL USER SendMessage
    push ss
    pop ds
    ret
; Fetch at most 256 characters of one line into shared scratch. DX=line.
editor_getline:
    mov word ptr [HLLINEBUF],256
    push word ptr [HWNDEDIT]
    @PUSH 1044
    push dx
    @PTR HLLINEBUF
    @CALL USER SendMessage
    push ss
    pop ds
    ret
; Only Enter targeted at code EDIT, with collapsed selection. Leave native
; Enter alone for no indentation, ambiguous position or oversized line.
; CRLF and leading whitespace are inserted together (native EDIT owns undo).
editor_indent:
    cmp word ptr [MSGREC+2],258
    jne editor_indent_no
    cmp word ptr [MSGREC+4],13
    jne editor_indent_no
    mov ax,word ptr [MSGREC]
    cmp ax,word ptr [HWNDEDIT]
    jne editor_indent_no
    mov ax,1024
    xor dx,dx
    call hl_send
    cmp ax,dx
    jne editor_indent_no
    push ax
    mov dx,ax
    mov ax,1049
    call hl_send
    cmp ax,65535
    je editor_indent_pop
    push ax
    mov dx,ax
    mov ax,1035
    call hl_send
    pop dx
    pop cx
    sub cx,ax
    jc editor_indent_no
    jcxz editor_indent_no
    push cx
    call editor_getline
    pop cx
    cmp ax,256
    jae editor_indent_no
    cmp cx,ax
    ja editor_indent_no
    mov bx,HLLINEBUF
editor_indent_scan:
    cmp byte ptr [bx],32
    je editor_indent_next
    cmp byte ptr [bx],9
    jne editor_indent_end
editor_indent_next:
    inc bx
    loop editor_indent_scan
editor_indent_end:
    cmp bx,HLLINEBUF
    je editor_indent_no
    mov byte ptr [bx],0
    mov word ptr [INDENTCRLF],2573 ; CR LF
    push word ptr [HWNDEDIT]
    @PUSH 1042
    @PUSH 1
    @PTR INDENTCRLF
    @CALL USER SendMessage
    push ss
    pop ds
    stc
    ret
editor_indent_pop:
    pop ax
editor_indent_no:
    clc
    ret

@INCLUDE SYNTAX

 ; One native modal resource, shared by Open and Save As. Windows owns
; controls, focus, keyboard navigation, owner disabling and message pump.
; DX = title. CF set on cancel/error. Callback uses the existing DGROUP ABI.
choose_path:
    mov word ptr [PICKTITLE],dx
    call picker_origin
    jc choose_failed
    push cs
    mov ax,offset pick_proc
    push ax
    push word ptr [HINST]
    @CALL KERNEL 51 ; MakeProcInstance
    push ss
    pop ds
    mov bx,ax
    mov cx,ax
    or bx,dx
    jz choose_restore_fail
    push dx
    push cx
    push word ptr [HINST]
    @PUSH 0
    @PUSH 1
    push word ptr [HWNDMAIN]
    push dx
    push cx
    @CALL USER 87 ; DialogBox(instance, MAKEINTRESOURCE(1), owner, proc)
    push ss
    pop ds
    mov word ptr [PICKTITLE],ax ; reuse title word after dialog closes
    @CALL KERNEL 52 ; FreeProcInstance, saved far pointer on stack
    push ss
    pop ds
    call picker_restore
    mov ax,word ptr [PICKTITLE]
    cmp ax,1
    jne choose_failed
    clc
    ret
choose_restore_fail:
    call picker_restore
choose_failed:
    stc
    ret

pick_proc:
    push bp
    mov bp,sp
    push ds
    push bx
    push si
    push di
    push ss
    pop ds
    cld
    mov ax,word ptr [bp+14]
    mov word ptr [PICKWND],ax
    cmp word ptr [bp+12],272 ; WM_INITDIALOG
    je pick_init
    cmp word ptr [bp+12],273 ; WM_COMMAND
    jne pick_unhandled
    mov ax,word ptr [bp+10]
    cmp ax,1
    je pick_read
    cmp ax,2
    je pick_cancel
    cmp ax,208
    je pick_filter
    cmp ax,203
    je pick_file_event
    cmp ax,204
    je pick_dir_event
    cmp ax,206
    jne pick_unhandled
    cmp word ptr [bp+8],1
    je pick_nav
pick_dir_event:
    cmp word ptr [bp+8],2
    jne pick_unhandled
pick_nav:
    call picker_select
    jmp pick_handled
pick_file_event:
    cmp word ptr [bp+8],2
    je pick_double
    cmp word ptr [bp+8],1
    jne pick_unhandled
    call picker_select
    jmp pick_handled
pick_double:
    call picker_select
    jc pick_handled
    jmp pick_read
pick_filter:
    push word ptr [PICKWND]
    @PUSH 207
    @PTR PICKBUF
    @PUSH 14
    @CALL USER 93
    push ss
    pop ds
    or ax,ax
    jz compact_island_micro_1196 ; compact branch to pick_invalid
    cmp ax,12
    ja compact_island_micro_1196 ; compact branch to pick_invalid
    mov si,PICKBUF
pick_filter_check:
    lodsb
    or al,al
    jz pick_filter_ok
    cmp al,32
    jbe compact_island_micro_1196 ; compact branch to pick_invalid
    cmp al,92
    je compact_island_micro_1196 ; compact branch to pick_invalid
    cmp al,47
    je compact_island_micro_1196 ; compact branch to pick_invalid
    cmp al,58
    je compact_island_micro_1196 ; compact branch to pick_invalid
    jmp pick_filter_check
pick_filter_ok:
    mov si,PICKBUF
    mov di,PICKFILTER
    call path_copyz
    call picker_files
    jmp pick_handled
compact_island_micro_1196:
    jmp pick_invalid ; shared distant error exit
pick_init:
    mov ax,word ptr [PICKWND]
    call font_dialog
    push word ptr [PICKWND]
    push ds
    push word ptr [PICKTITLE]
    @CALL USER SetWindowText
    push ss
    pop ds
    mov si,PICKPAT
    mov di,PICKFILTER
    call path_copyz
    push word ptr [PICKWND]
    @PUSH 207
    @PTR PICKFILTER
    @CALL USER 92
    push ss
    pop ds
    ; Seed listing at project directory, if available; seed edit basename.
    mov si,PROJECTPATH
    mov di,PICKBUF
    mov bx,di
    mov dx,SRCNAME
    cmp byte ptr [si],0
    je pick_init_pattern
pick_seed_copy:
    lodsb
    or al,al
    jz pick_seed_done
    mov byte ptr [di],al
    inc di
    cmp al,92
    jne pick_seed_copy
    mov bx,di
    mov dx,si
    jmp pick_seed_copy
pick_seed_done:
    mov byte ptr [bx],0
    push dx
    mov di,bx
    jmp pick_seed_pattern
pick_init_pattern:
    push dx
pick_seed_pattern:
    mov si,PICKPAT
    call path_copyz
    call picker_list
    pop dx
    call picker_setname
    jmp pick_handled
pick_read:
    mov byte ptr [PATHINPUT],0
    push word ptr [PICKWND]
    @PUSH 200
    @PTR PATHINPUT
    @PUSH 129
    @CALL USER 93 ; GetDlgItemText
    push ss
    pop ds
    cmp ax,127
    ja pick_invalid
    mov bx,ax
    mov byte ptr [PATHINPUT+bx],0
    call resolve_path
    jc pick_invalid
    mov ax,1
    jmp pick_end
pick_invalid:
    mov dx,PATHERR
    call message_box
    jmp pick_handled
pick_cancel:
    xor ax,ax
pick_end:
    push word ptr [PICKWND]
    push ax
    @CALL USER 88 ; EndDialog
    push ss
    pop ds
pick_handled:
    mov ax,1
    jmp pick_return
pick_unhandled:
    xor ax,ax
pick_return:
    pop di
    pop si
    pop bx
    pop ds
    pop bp
    retf 10

; Native directory enumeration (combined file, directory and drive list).
; Save the active DOS drive and directory; restore on every modal exit.
picker_origin:
    mov ah,25
    int 33
    add al,65
    mov byte ptr [PICKORIGIN],al
    mov word ptr [PICKORIGIN+1],23610
    mov si,PICKORIGIN+3
    xor dl,dl
    mov ah,71
    int 33
    ret
picker_restore:
    mov dl,byte ptr [PICKORIGIN]
    sub dl,65
    mov ah,14
    int 33
    mov dx,PICKORIGIN
    mov ah,59
    int 33
    ret
picker_files:
    mov dx,PICKFILTER
    jmp picker_file_list
picker_list:
    mov dx,PICKBUF
    call picker_file_list
    ; DlgDirList changes directory on a path-qualified spec. Re-seed other
    ; native lists with a fresh pattern in that directory, not rewritten text.
    mov ax,32784 ; DDL_EXCLUSIVE | DDL_DIRECTORY
    mov cx,204
    call picker_special_list
    mov ax,49152 ; DDL_EXCLUSIVE | DDL_DRIVES
    mov cx,206
picker_special_list:
    mov dx,ALLPAT
    xor si,si
    mov bx,word ptr [PICKWND]
    jmp fs_enum
picker_file_list:
    xor ax,ax
    mov cx,203
    mov si,205
    mov bx,word ptr [PICKWND]
    jmp fs_enum
picker_select:
    mov byte ptr [PICKBUF],0
    push word ptr [PICKWND]
    @PTR PICKBUF
    push word ptr [bp+10]
    @CALL USER 99
    push ss
    pop ds
    or ax,ax
    jnz picker_directory
    cmp word ptr [bp+10],203
    jne picker_no_file
    cmp byte ptr [PICKBUF],0
    je picker_no_file
    mov dx,PICKBUF
    call picker_setname
    clc
    ret
picker_directory:
    cmp byte ptr [PICKBUF],0
    je picker_no_file
    mov di,PICKBUF
picker_append_scan:
    cmp byte ptr [di],0
    je picker_append_found
    inc di
    cmp di,PICKBUF+115
    jb picker_append_scan
    jmp picker_no_file
picker_append_found:
    mov si,PICKFILTER
    call path_copyz
    call picker_list
picker_no_file:
compact_tail_micro_1369:
    stc
    ret
@INCLUDE FSENUM
picker_setname:
    push word ptr [PICKWND]
    @PUSH 200
    push ds
    push dx
    @CALL USER 92 ; SetDlgItemText
    push ss
    pop ds
    ret

; Resolve a DOS path to an absolute drive-qualified path using DOS 2.x
; Get Current Drive (19h) and Get Current Directory (47h). No CHDIR, no
; change drive, no DOS 3+ TRUENAME. DOS resolves . and .. when opening.
; FILEPATH is only committed after successful I/O. Carry on invalid input.
resolve_path:
    cld
    mov si,PATHINPUT
    mov di,FILEPATH
    cmp byte ptr [si],0
    je compact_tail_micro_1369 ; compact branch to path_bad
    cmp byte ptr [si+1],58
    jne path_current_drive
    lodsb
    and al,223
    sub al,65
    cmp al,25
    ja path_bad
    inc si
    jmp path_drive
path_current_drive:
    mov ah,25
    int 33
path_drive:
    mov dl,al
    inc dl
    add al,65
    mov byte ptr [di],al
    mov word ptr [di+1],23610 ; ':' then '\'
    add di,3
    cmp byte ptr [si],92
    je path_rooted
    ; DOS returns the directory without a leading backslash (or empty).
    push si
    mov si,di
    mov ah,71
    int 33
    pop si
    jc path_bad
path_dir_end:
    cmp byte ptr [di],0
    je path_append_slash
    inc di
    cmp di,FILEPATH+67
    jb path_dir_end
    jmp path_bad
path_append_slash:
    cmp di,FILEPATH+3
    je path_copy
    mov byte ptr [di],92
    inc di
    jmp path_copy
path_rooted:
    inc si
path_copy:
    ; Reserve space for an 8.3 export basename plus terminator.
    mov bx,di
path_byte:
    lodsb
    or al,al
    jz path_finish
    cmp di,FILEPATH+127
    jae path_bad
    cmp al,32
    jb path_bad
    cmp al,42
    je path_bad
    cmp al,63
    je path_bad
    cmp al,58
    je path_bad
    cmp al,47
    je path_bad
    mov byte ptr [di],al
    inc di
    cmp al,92
    jne path_byte
    mov bx,di
    jmp path_byte
path_finish:
    cmp bx,di
    je path_bad
    cmp bx,FILEPATH+115
    ja path_bad
    mov byte ptr [di],0
    clc
    ret
path_bad:
    stc
    ret

; Commit the selected absolute source path only after successful file I/O.
commit_path:
    cld
    mov si,FILEPATH
    mov di,PROJECTPATH
    jmp path_copyz
path_copyz:
    lodsb
    mov byte ptr [di],al
    inc di
    or al,al
    jnz path_copyz
    ret

; DX selects the legacy basename/profile. Return DX = full output path,
; BX = basename. Keep AX/CX/SI/DI (including the emitted byte count).
; DOS 8.3: Win1/2 uses up to 8 stem characters, Win3 appends 3 to
; up to 7. If the eight-character early stem already ends in 3,
; use six characters plus 3, so the two exports cannot alias.
output_path:
    cld
    mov bx,dx
    cmp byte ptr [PROJECTPATH],0
    je output_path_done
    push ax
    push cx
    push si
    push di
    mov si,PROJECTPATH
    mov di,OUTPUTPATH
    mov bx,di
output_dir:
    lodsb
    mov byte ptr [di],al
    or al,al
    jz output_name
    inc di
    cmp al,92
    jne output_dir
    mov bx,di
    jmp output_dir
output_name:
    mov si,bx
    mov di,bx
    mov cx,8
output_stem:
    lodsb
    or al,al
    jz output_suffix
    cmp al,46
    je output_suffix
    cmp al,97
    jb output_store
    cmp al,122
    ja output_store
    sub al,32
output_store:
    mov byte ptr [di],al
    inc di
    loop output_stem
output_suffix:
    cmp di,bx
    je output_fallback
    cmp dx,EXE3NAME
    jne output_ext
    cmp cx,0
    jne output_append3
    dec di
    cmp byte ptr [di],51
    jne output_append3
    dec di
output_append3:
    mov byte ptr [di],51
    inc di
output_ext:
    mov si,EXEEXT
    jmp output_finish
output_fallback:
    mov si,dx
output_finish:
    call path_copyz
    mov dx,OUTPUTPATH
    pop di
    pop si
    pop cx
    pop ax
output_path_done:
    ret

; Reuse CAPBUF for transient build text; display actual output basenames.
export_progress:
    push dx
    mov si,PROGRESS
    call copy_to_capbuf
    dec di
    pop dx
    call append_export_name
    mov dx,CAPBUF
    jmp set_caption
append_export_name:
    call output_path
    mov si,bx
    call crush_copyz_end ; b122 shared exact sequence
    ret
; AX bit 0 = Win1/2, bit 1 = Win3. At least one is set.
report_exports:
    push ax
    mov si,COMPILED
    call copy_to_capbuf
    dec di
    pop ax
    test al,1
    jz report_win3
    push ax
    mov dx,EXENAME
    call append_export_name
    pop ax
    test al,2
    jz report_finish
    mov si,ANDTEXT
    call crush_copyz_end ; b122 shared exact sequence
report_win3:
    mov dx,EXE3NAME
    call append_export_name
report_finish:
    mov word ptr [di],46
    mov dx,CAPBUF
    jmp message_box

; Dirty=1 or 2: Save / Discard / Cancel. A canceled or failed save
; cannot authorize destruction. Clean documents never prompt.
guard_document:
    cmp byte ptr [DIRTY],0
    je guard_allow
    mov dx,CONFIRMDIRTY
    mov bx,3 ; MB_YESNOCANCEL, default Yes (never default discard)
    call confirm_flags
    cmp ax,7 ; IDNO: discard only if following action succeeds
    je guard_allow
    cmp ax,6 ; IDYES
    jne guard_deny
    call save_source
    cmp byte ptr [DIRTY],0
    jne guard_deny
guard_allow:
    clc
    ret
guard_deny:
    stc
    ret
new_document:
    call guard_document
    jc new_done
    call preview_close
    mov dx,SAMPLE
    call set_editor
    mov byte ptr [PROJECTPATH],0
    call clean_caption
    call sync_refresh
new_done:
    ret
close_document:
    cmp byte ptr [STAGEBAD],0
    je close_check_draft
    mov dx,STAGEEXITMSG
    mov bx,260
    call confirm_flags
    cmp ax,6
    jne close_done
    jmp close_discard_all
close_check_draft:
    cmp byte ptr [STAGEDIRTY],0
    je close_guard_code
    mov dx,STAGEDISCARDMSG
    mov bx,260
    call confirm_flags
    cmp ax,6
    jne close_done
close_guard_code:
    call guard_document
    jc close_done
close_discard_all:
    call stage_end
    call preview_close
    push word ptr [HWNDMAIN]
    @CALL USER 53
    push ss
    pop ds
close_done:
    ret
open_source:
    call guard_document
    jc open_done
    mov dx,OPENPATH
    call choose_path
    jc open_done
    call read_source_file
    ret
read_source_file:
    call load_source_buffer
    jc open_done
    call preview_close
    mov dx,SOURCEBUF
    call set_editor
    push word ptr [HWNDEDIT]
    @PTR TEMPLATE
    @PUSH 16385
    @CALL USER GetWindowText
    push ss
    pop ds
    cmp ax,16383
    ja open_editor_limit
    mov cx,ax
    inc cx ; compare the NUL as well; detects truncated text
    mov si,SOURCEBUF
    mov di,TEMPLATE
    call prop_compare
    jc open_editor_limit
    call commit_path
    call clean_caption
    call sync_refresh
    ret
open_editor_limit:
    ; A native EDIT may have a smaller limit on early Windows.
    ; Never associate an incomplete editor copy with its original path.
    mov byte ptr [PROJECTPATH],0
    mov byte ptr [DIRTY],1
    call pending_caption
    mov dx,EDITLOADFAIL
    jmp message_box
load_source_buffer:
    mov dx,FILEPATH
    mov ax,15616
    int 33
    jc open_error
    mov bx,ax
    mov dx,SOURCEBUF
    mov cx,16384
    mov ah,63
    int 33
    pushf
    push ax
    mov ah,62
    int 33
    jnc open_closed
    pop ax
    popf
    jmp open_error
open_closed:
    pop ax
    popf
    jc open_error
    cmp ax,16383
    ja open_big
    mov bx,ax
    mov byte ptr [SOURCEBUF+bx],0
    ; Reject embedded NULs (not a text file).
    mov cx,ax
    mov si,SOURCEBUF
    jcxz open_text
open_check:
    cmp byte ptr [si],0
    je open_error
    inc si
    loop open_check
open_text:
    clc
open_done:
    ret
open_big:
    mov dx,TOOLONG
    jmp load_source_error
open_error:
    mov dx,READFAIL
load_source_error:
    call message_box
compact_tail_micro_1709:
    stc
    ret
save_source:
    cmp byte ptr [PROJECTPATH],0
    je save_as
    mov si,PROJECTPATH
    mov di,FILEPATH
    call path_copyz
    jmp save_write
save_as:
    @TRACE TR_SAVE
    mov dx,SAVEPATH
    call choose_path
    jc save_done
save_write:
    mov dx,FILEPATH
    call write_source_safe
    jc save_done
    call commit_path
    call clean_caption
    @TRACE TR_RESULT
    mov dx,SAVED
    call message_box
save_done:
    ret

; Existing source replacement only. EXE exports still use write_new.
; Same-directory DOS 8.3 staging names are reserved only while saving.
; Never remove a pre-existing temporary or backup file.
write_source_safe:
    mov ax,17152 ; DOS 4300h get attributes
    int 33
    jnc source_exists
    cmp ax,2
    jne write_error
    call read_editor
    jc compact_tail_micro_1709 ; compact branch to source_save_fail
    mov cx,ax
    mov si,SOURCEBUF
    mov dx,FILEPATH
    jmp write_new
source_exists:
    test cl,31 ; reject read-only, hidden, system, volume, directory
    jnz write_error
    mov dx,CONFIRMSAVE
    call confirm_box
    cmp ax,6
    jne compact_tail_micro_1709 ; compact branch to source_save_fail
    cld
    mov si,FILEPATH
    mov di,OUTPUTPATH
    call source_stage_path
    mov si,TEMPBASE
    call path_copyz
    mov si,FILEPATH
    mov di,PATHINPUT
    call source_stage_path
    mov si,BACKBASE
    call path_copyz
    ; Require backup to be absent; write_new independently checks temp.
    mov dx,PATHINPUT
    mov ax,17152
    int 33
    jnc source_collision
    cmp ax,2
    jne compact_jump_micro_1801 ; compact branch to write_error
    call read_editor
    jc source_save_fail
    mov cx,ax
    mov si,SOURCEBUF
    mov dx,OUTPUTPATH
    call write_new
    jc source_save_fail
    ; Original -> backup, then completed temp -> original. DOS rename
    ; never overwrites an existing destination. Explicit ES:DI for DOS.
    mov dx,FILEPATH
    mov di,PATHINPUT
    call source_rename
    jc source_remove_temp
    mov dx,OUTPUTPATH
    mov di,FILEPATH
    call source_rename
    jnc source_installed
    mov dx,PATHINPUT
    mov di,FILEPATH
    call source_rename
    jc source_recovery
source_remove_temp:
    mov dx,OUTPUTPATH
    mov ah,65
    int 33
    jc source_recovery
compact_jump_micro_1801:
    jmp write_error
source_installed:
    mov dx,PATHINPUT
    mov ah,65
    int 33
    jnc source_save_ok
    mov dx,BACKWARN
    call message_box
source_save_ok:
    clc
    ret
source_collision:
    mov dx,STAGEBUSY
    jmp source_report
source_recovery:
    mov dx,RECOVERMSG
source_report:
    call message_box
source_save_fail:
    stc
    ret
source_rename:
    push es
    push ds
    pop es
    mov ah,86
    int 33
    pop es
    ret
; Copy directory prefix; return DI at basename. Resolved paths <=115
; bytes ensure the twelve-byte staging basename plus NUL fits.
source_stage_path:
    mov bx,di
source_stage_scan:
    lodsb
    or al,al
    jz source_stage_end
    mov byte ptr [di],al
    inc di
    cmp al,92
    jne source_stage_scan
    mov bx,di
    jmp source_stage_scan
source_stage_end:
    mov di,bx
    ret

; DX filename, SI bytes, CX count. Create only if nonexistent. No yield
; between DOS existence test and create. Remove incomplete files on failure.
write_new:
    mov word ptr [WRITEPATH],dx
    mov word ptr [WRITESRC],si
    mov word ptr [WRITELEN],cx
    @TRACE TR_PROBE
    mov ax,15616
    int 33
    @TRACE TR_PROBEOK
    jc write_missing
    mov bx,ax
    mov ah,62
    int 33
    mov dx,EXISTSMSG
    call message_box
    stc
    ret
write_missing:
    cmp ax,2
    jne write_error
    mov dx,word ptr [WRITEPATH]
    xor cx,cx
    @TRACE TR_CREATE
    mov ah,60
    int 33
    @TRACE TR_CREATEOK
    jc write_error
    mov bx,ax
    mov dx,word ptr [WRITESRC]
    mov cx,word ptr [WRITELEN]
    @TRACE TR_WRITE
    mov ah,64
    int 33
    @TRACE TR_WRITEOK
    jc write_bad_data
    cmp ax,word ptr [WRITELEN]
    jne write_short
    @TRACE TR_CLOSE
    mov ah,62
    int 33
    @TRACE TR_CLOSEOK
    jc write_remove
    clc
    ret
write_short:
    mov dx,DISKFULL
    jmp write_close_bad
write_bad_data:
    mov dx,WRITEFAIL
write_close_bad:
    push dx
    mov ah,62
    int 33
    pop dx
    jmp write_cleanup
write_remove:
    mov dx,WRITEFAIL
write_cleanup:
    push dx
    mov dx,word ptr [WRITEPATH]
    mov ah,65
    int 33
    pop dx
    jnc write_report
    mov dx,CLEANFAIL
    jmp write_report
write_error:
    mov dx,WRITEFAIL
write_report:
    call message_box
compact_tail_micro_1919:
    stc
    ret

 ; Direct native code emission. Startup and header follow NOWN16's NE
; writer; the MessageBox body uses its USER call ABI. Every parsed statement
; emits one machine-code fragment and one import relocation. No interpreter.
compile_source:
    @TRACE TR_COMPILE
    call read_editor
    jc compact_tail_micro_1919 ; compact branch to compile_failed
compile_buffer:
    cld
    mov word ptr [ERRREASON],SYNTAXERR
    mov si,SOURCEBUF
    call next_line
    mov di,TARGETKW
    call match_line
    jc bad_target
    push si
    call init_output
    pop si
    mov word ptr [CODEEND],TEMPLATE+CODEOFF+PREFIXLEN
    mov word ptr [TEXTEND],TEXTPOOL
    mov word ptr [LARGEND],DATAPREFIXLEN+POOLCAP
    push ax
    mov ax,0
    mov word ptr [MSGCOUNT],ax
    mov word ptr [FIXLIST],ax
    mov word ptr [VARCOUNT],ax
    pop ax
    mov word ptr [BLOCKPTR],BLOCKS
    mov word ptr [DEPTH],0
    mov word ptr [FLOWCOUNT],0
    mov word ptr [FLOWEND],FLOWTABLE
    mov word ptr [PROCID],1
    mov word ptr [PROCKIND],1
    push ax
    call crush_frame_clear ; b122 shared exact sequence
    mov word ptr [STROPBASE],ax
    mov word ptr [CMPSTRBASE],ax
    mov word ptr [FPBASE],ax
    mov word ptr [DYNBASE],ax
    mov word ptr [DYNFIOBASE],ax
    mov word ptr [DYNGUIBASE],ax
    mov word ptr [TEMPRTBASE],ax
    pop ax
    call reset_proc_temps
    push ax
    mov ax,0
    mov word ptr [PROCRET],ax
    mov word ptr [DYNEMPTY],ax
    mov word ptr [DYNSTRUSED],ax
    mov word ptr [LONGMULBASE],ax
    mov word ptr [LONGDIVBASE],ax
    mov word ptr [LONGSTRBASE],ax
    mov word ptr [LONGCMPBASE],ax
    mov word ptr [MAINJUMP],ax
    mov word ptr [PICBASE],ax
    mov word ptr [GFXBASE],ax
    mov word ptr [GFXACTIVE],ax
    mov word ptr [FSBASE],ax
    mov word ptr [FSMBASE],ax
    mov word ptr [FSCLASS],ax
    mov word ptr [FSLOADPATCH],ax
    mov word ptr [FIOBASE],ax
    mov word ptr [FIOXBASE],ax
    mov word ptr [BINBASE],ax
    mov word ptr [SYSBASE],ax
    mov word ptr [FUTILBASE],ax
    mov word ptr [DIRSTATE],ax
    mov word ptr [FIOHEAD],ax
    mov word ptr [FIOSELECT],ax
    mov word ptr [FIOERRPTR],ax
    mov word ptr [ERRSTATE],ax
    mov word ptr [ERRBASE],ax
    mov word ptr [ERRUSED],ax
    mov word ptr [ERRNEXT],ax
    mov word ptr [ERREXIT],ax
    mov word ptr [RNDBASE],ax
    mov word ptr [RNDSTATE],ax
    mov word ptr [CLOCKBASE],ax
    mov word ptr [CMDSTATE],ax
    mov word ptr [SHELLBASE],ax
    mov word ptr [FOCUSBASE],ax
    mov word ptr [INPUTBASE],ax
    mov word ptr [INPUTDEPTH],ax
    pop ax
    call error_scan_source
    call scan_form
    jc compact_island_micro_2016 ; compact branch to bad_grammar
global_next:
    call next_line
    mov di,GLOBKW
    call try_keyword
    jnc global_dim
    mov di,DIMKW
    call try_keyword
    jc global_const
global_dim:
    call declare_integer
    jc compact_island_micro_2016 ; compact branch to bad_grammar
    jmp global_next
global_const:
    mov di,CONSTKW
    call try_keyword
    jc global_device
    call declare_const
    jc compact_island_micro_2016 ; compact branch to bad_grammar
    jmp global_next
global_device:
startup_line:
    mov ax,word ptr [VARCOUNT]
    mov word ptr [GLOBALCOUNT],ax
    cmp word ptr [FORMMODE],0
    jne start_form_mode
    cmp byte ptr [PREVIEWMODE],0
    je compile_sub_mode
    mov dx,NOFORMMSG
    cmp byte ptr [PROPSILENT],0
    jne compact_jump_micro_2016 ; compact branch to compile_failed
    call message_box
compact_jump_micro_2016:
    jmp compile_failed
compact_island_micro_2016:
    jmp bad_grammar ; shared distant error exit
compile_sub_mode:
    mov di,STARTKW
    call match_line
    jc compact_island_micro_2016 ; compact branch to bad_grammar
    call next_line
    mov di,SUBKW
    call match_line
    jc compact_island_micro_2016 ; compact branch to bad_grammar
    mov di,word ptr [CODEEND]
    call parse_locals
    jc compact_island_micro_2016 ; compact branch to bad_grammar
    jmp statement_next
start_form_mode:
    call compile_form
    jc compact_island_micro_2016 ; compact branch to bad_grammar
    cmp byte ptr [PREVIEWMODE],0
    je form_next_event
    clc
    ret
form_next_event:
    call next_line
    cmp byte ptr [si],0
    je finalize_flow
    ; Events and ordinary helpers may be interleaved after declarations.
    push si
    mov di,SUBHEAD
    call try_keyword
    jc form_helper_start
    call read_name
    jc form_helper_start
    cmp byte ptr [si],46
    jne form_helper_start
    pop si
    call form_event
    jc compact_island_micro_2016 ; compact branch to bad_grammar
    mov word ptr [PROCKIND],3
    call reset_proc_temps
    push ax
    call crush_frame_clear ; b122 shared exact sequence
    mov word ptr [PROCRET],ax
    pop ax
    cmp word ptr [GFXACTIVE],3
    jne form_event_emit_jump
    call picture_event_params
    jc compact_island_micro_2088
form_event_emit_jump:
    mov di,word ptr [CODEEND]
    call emit_jump
    mov word ptr [TEMPEVENTJUMP],bx
    cmp word ptr [PARAMCOUNT],0
    je form_event_frame_done
    call enter_sub_frame
form_event_frame_done:
    mov word ptr [CODEEND],di
    call parse_locals
    jc compact_island_micro_2088 ; compact branch to bad_grammar
    jmp statement_next
picture_event_params:
    mov word ptr [GFXACTIVE],0
    mov word ptr [PARAMCOUNT],0
picture_param_next:
    call declare_name
    jc picture_param_bad
    push bx
    call parameter_type
    pop bx
    jc picture_param_bad
    cmp ax,2
    jne picture_param_bad
    mov ax,10
    sub ax,word ptr [PARAMCOUNT]
    mov word ptr [bx+4],ax
    mov word ptr [bx+6],65533
    inc word ptr [VARCOUNT]
    add word ptr [PARAMCOUNT],2
    cmp word ptr [PARAMCOUNT],8
    je picture_param_done
    call instr_comma
    jc picture_param_bad
    jmp picture_param_next
picture_param_done:
    call function_close
    jc picture_param_bad
    call end_line
    jc picture_param_bad
    mov di,word ptr [CODEEND]
    mov ax,FMOUSEEVENT
    mov cx,4
picture_push_arg:
    mov bx,14079
    push ax
    call emit_opcode_offset
    pop ax
    add ax,2
    loop picture_push_arg
    call emit_op_232
    mov ax,1
    call emit_word
    call emit_op_195
    call crush_save_end ; b122 shared exact sequence
    ret
picture_param_bad:
    stc
    ret
form_helper_start:
    pop si
    mov word ptr [GFXACTIVE],0
    call begin_proc
    jc compact_island_micro_2088 ; compact branch to bad_grammar
statement_next:
    call error_boundary
    cmp word ptr [CODEEND],TEMPLATE+CODEOFF+CODECAP
    jae bad_code_limit
    call next_line
    cmp byte ptr [si],0
    je bad_eof
    push si
    call proc_end_keyword
    call match_line
    pop si
    jnc finish_program
    call error_checkpoint
    jmp local_const
compact_island_micro_2088:
    jmp bad_grammar ; shared distant error exit
local_const:
    mov di,CONSTKW
    call try_keyword
    jc check_if
    call static_main_scope
    jne compact_island_micro_2122 ; compact branch to bad_grammar
    call declare_const
    jc compact_island_micro_2122 ; compact branch to bad_grammar
    jmp statement_next
check_if:
    mov di,IFKW
    call try_keyword
    jc check_elseif
    call compile_if
    jc compact_island_micro_2122 ; compact branch to bad_grammar
    jmp statement_next
check_elseif:
    mov di,ELSEIFKW
    call try_keyword
    jc check_else
    call compile_elseif
    jc compact_island_micro_2122 ; compact branch to bad_grammar
    jmp statement_next
check_else:
    push si
    mov di,ELSEKW
    call match_line
    pop si
    jc check_endif
    call compile_else
    jc compact_island_micro_2122 ; compact branch to bad_grammar
    mov di,ELSEKW
    call match_line
    jmp statement_next
compact_island_micro_2122:
    jmp bad_grammar ; shared distant error exit
check_endif:
    push si
    mov di,ENDIFKW
    call match_line
    pop si
    jc check_do
    call top_block
    jc compact_island_micro_2122 ; compact branch to bad_grammar
    cmp word ptr [bx+2],65535
    je close_if
    cmp word ptr [bx+2],0
    jne compact_island_micro_2122 ; compact branch to bad_grammar
close_if:
    mov di,word ptr [CODEEND]
    call close_block
    mov di,ENDIFKW
    call match_line
    jmp statement_next
check_do:
    mov bx,DOKW
    call bool_keyword
    jc check_loop
    call compile_do
    jc compact_island_micro_2122 ; compact branch to bad_grammar
    jmp statement_next
check_loop:
    mov bx,LOOPKW
    call bool_keyword
    jc check_for
    call compile_loop
    jc compact_island_micro_2122 ; compact branch to bad_grammar
    jmp statement_next
check_for:
    mov di,FORKW
    call try_keyword
    jc check_next
    call compile_for
    jc compact_island_micro_2198 ; compact branch to bad_grammar
    jmp statement_next
check_next:
    mov bx,NEXTKW
    call bool_keyword
    jc check_exit
    call compile_next
    jc compact_island_micro_2198 ; compact branch to bad_grammar
    jmp statement_next
check_exit:
    push si
    mov di,EXITFORKW
    call match_line
    pop si
    jc check_exit_do
    mov di,EXITFORKW
    call match_line
    mov dx,65534
    jmp exit_statement
check_exit_do:
    push si
    mov di,EXITDOKW
    call match_line
    pop si
    jc check_select
    mov di,EXITDOKW
    call match_line
    xor dx,dx
exit_statement:
    call compile_exit
    jc compact_island_micro_2198 ; compact branch to bad_grammar
    jmp statement_next
check_select:
    mov di,SELECTCASEKW
    call try_keyword
    jc check_case
    call compile_select
    jc compact_island_micro_2198 ; compact branch to bad_grammar
    jmp statement_next
compact_island_micro_2198:
    jmp bad_grammar ; shared distant error exit
check_case:
    mov di,CASEKW
    call try_keyword
    jc check_end_select
    call compile_case
    jc compact_island_micro_2198 ; compact branch to bad_grammar
    jmp statement_next
check_end_select:
    push si
    mov di,ENDSELECTKW
    call match_line
    pop si
    jc check_msg
    mov di,ENDSELECTKW
    call match_line
    call top_block
    jc compact_island_micro_2198 ; compact branch to bad_grammar
    cmp word ptr [bx+2],65533
    je select_close
    cmp word ptr [bx+2],65532
    jne compact_island_micro_2198 ; compact branch to bad_grammar
select_close:
    mov di,word ptr [CODEEND]
    call close_block
    jmp statement_next
check_msg:
    mov di,MSGKW
    call try_keyword
    jnc msg_statement
    mov di,GOTOKW
    call try_keyword
    jc check_error_stmt
    call compile_goto
    jmp named_done
@INCLUDE ERRORCOMP
check_file_io:
    mov bx,RANDOMIZEKW
    call bool_keyword
    jc check_redim
    call compile_randomize
    jmp named_done
check_redim:
    mov di,REDIMKW
    call try_keyword
    jnc dyn_redim_stmt
    mov di,ERASEKW
    call try_keyword
    jc check_open_file
    mov dx,2
    jmp dyn_statement
dyn_redim_stmt:
    call skip_horizontal
    xor dx,dx
    mov di,PRESERVEKW
    call try_keyword
    jc dyn_statement
    inc dx
dyn_statement:
    call compile_dyn_statement
    jmp named_done
check_open_file:
    mov di,OPENKW
    call try_keyword
    jnc fio_open_stmt
    mov di,CLOSEKW
    call try_keyword
    jnc fio_close_stmt
    mov di,PRINTKW
    call try_keyword
    jnc fio_print_stmt
    mov di,LINEINPUTKW
    call try_keyword
    jnc fio_line_stmt
    jmp check_file_manage
fio_line_stmt:
    mov ax,3
    call fio_read_text
    jmp named_done
fio_open_stmt:
    call fio_open
    jmp named_done
fio_close_stmt:
    call fio_close
    jmp named_done
fio_print_stmt:
    mov ax,2
    call fio_write_text
    jmp named_done
check_file_manage:
    mov di,GETKW
    call try_keyword
    jnc bin_get_stmt
    mov di,PUTKW
    call try_keyword
    jnc bin_put_stmt
    mov di,SEEKKW
    call try_keyword
    jnc bin_seek_stmt
check_shell:
    mov di,SHELLWAITKW
    call try_keyword
    jnc shell_wait_stmt
    mov di,SHELLKW
    call try_keyword
    jc named_statement
    xor ax,ax
    jmp shell_stmt
shell_wait_stmt:
    mov ax,1
shell_stmt:
    push ax
    call emit_string_at_end
    jc shell_stmt_bad
    push ax
    call end_line
    pop dx
    jc shell_stmt_bad
    push dx
    call shell_install
    pop dx
    jc shell_stmt_bad
    call emit_op_187
    mov ax,word ptr [SHELLSTATE]
    call emit_word
    mov ax,dx
    call emit_str_dx
    call emit_op_184
    pop ax
    call emit_common_02
    mov ax,word ptr [SHELLBASE]
    call emit_relative_word
    mov word ptr [CODEEND],di
    jmp statement_next
shell_stmt_bad:
    pop ax
compact_jump_micro_2385:
    jmp bad_grammar
named_statement:
    call compile_named
named_done:
    jc compact_jump_micro_2385 ; compact branch to bad_grammar
    jmp statement_next
msg_statement:
    mov al,byte ptr [si]
    cmp al,32
    je msg_arg
    cmp al,9
    jne compact_jump_micro_2385 ; compact branch to bad_grammar
msg_arg:
    call emit_string_at_end
    jc compact_jump_micro_2385 ; compact branch to bad_grammar
    call crush_check_line ; b122 shared exact sequence
    jc compact_jump_micro_2385 ; compact branch to bad_grammar
    cmp di,TEMPLATE+CODEOFF+CODECAP-STMTLEN
    ja compact_jump_micro_2385 ; compact branch to bad_grammar
    cmp ax,65024
    jb msg_normal_ref
    call emit_str_ax
    push ax
    mov ax,50057 ; MOV BX,AX
    call emit_word
    pop ax
msg_normal_ref:
    mov word ptr [CODEEND],di
    push si
    mov bx,ax
    mov si,STMTBYTES
    mov di,word ptr [CODEEND]
    mov cx,STMTLEN
    call copy_bytes
    mov word ptr [CODEEND],di
    cmp bx,65024
    jb msg_static_ref
    mov word ptr [di-STMTLEN+MSGPTR-1],55433 ; MOV AX,BX (89 D8)
    mov byte ptr [di-STMTLEN+MSGPTR+1],144
    jmp msg_fixup_ready
msg_static_ref:
    cmp bx,62976
    jb msg_pointer_ready
    sub bx,62976-DATAPREFIXLEN
    mov byte ptr [di-STMTLEN+MSGPTR-1],161 ; MOV AX,[disp16]
msg_pointer_ready:
    mov word ptr [di-STMTLEN+MSGPTR],bx
msg_fixup_ready:
    ; Record the actual call-site offset (integer code may precede it).
    mov ax,di
    sub ax,TEMPLATE+CODEOFF+STMTLEN-MSGFIX
    ; Thread fixup sites through their as-yet-unrelocated offset words.
    ; No per-statement table or count quota. Finish restores FFFFh.
    mov bx,ax
    add bx,TEMPLATE+CODEOFF
    call crush_patch_fix ; b122 shared exact sequence
    pop si
    jmp statement_next
 ; Sequential DOS text I/O. Shared fragment, one state per channel.
; Seed only one application-local PRNG, allocated if actually referenced.
compile_randomize:
    mov di,word ptr [CODEEND]
    call end_line
    jc randomize_expr
    push si
    mov si,UTIL7
    mov cx,UTIL7LEN
    call emit_fragment
    pop si
    jmp randomize_store
randomize_expr:
    call expression
    jc randomize_bad
    call end_line
    jc randomize_bad
randomize_store:
    call rnd_state
    jc randomize_bad
    mov al,163 ; MOV [seed],AX
    call emit_byte
    mov ax,word ptr [RNDSTATE]
    call emit_word
    jmp assignment_done
randomize_bad:
    stc
    ret
rnd_state:
    cmp word ptr [RNDSTATE],0
    jne rnd_ready
    mov cx,2
    call reserve_text
    jc randomize_bad
    mov word ptr [RNDSTATE],ax
    mov bx,ax
    add bx,TEXTPOOL-DATAPREFIXLEN
    mov word ptr [bx],1
rnd_ready:
    clc
    ret
bin_get_stmt:
    call bin_get
    jmp named_done
bin_put_stmt:
    call bin_put
    jmp named_done
bin_seek_stmt:
    call bin_seek
    jmp named_done
bin_prefix:
    mov di,word ptr [CODEEND]
    call fio_channel
    jc bin_bad
    jmp instr_comma
bin_get:
    call bin_prefix
    jc bin_bad
    call read_name
    jc bin_bad
    call lookup_name
    jc bin_bad
    mov dx,word ptr [bx+6]
    cmp dx,1
    jb bin_get_numeric
    cmp dx,28672
    jbe bin_get_string
bin_get_numeric:
    ; scalar only: integer global/local/ref, LONG/SINGLE global/local/ref
    mov cx,1
    or dx,dx
    jz bin_get_ready
    cmp dx,65533
    je bin_get_ready
    cmp dx,32765
    je bin_get_ready
    cmp dx,32760
    jb bin_bad
    cmp dx,32767
    ja bin_bad
    cmp dx,32763
    je bin_bad
    inc cx
bin_get_ready:
    push ax
    push dx
    push cx
    call end_line
    pop cx
    jc bin_get_bad
    call bin_call
    jc bin_get_bad
    ; Only commit a complete read: JNC over near JMP, then scalar store.
    mov ax,883
    call emit_word
    call emit_jump
    pop dx
    pop ax
    push bx
    call emit_numeric_store
    pop bx
    call patch_relative
    jmp assignment_done
bin_get_bad:
    pop dx
    pop ax
bin_bad:
    stc
    ret
bin_get_string:
    ; Fixed scalar STRING. Read into per-activation scratch before commit.
    push ax
    push dx
    call end_line
    jc bin_get_bad
    pop cx
    push cx
    inc cx
    call reserve_temp_scratch
    jc bin_get_bad
    call emit_imm_184 ; scratch address
    pop ax
    call emit_imm_186 ; destination capacity
    pop ax
    call emit_str_si ; destination address
    mov cx,12
    jmp bin_stmt_call
bin_put:
    call bin_prefix
    jc bin_bad
    call string_starts
    jnc bin_put_string
    call fio_typed_expr
    jc bin_bad
    call end_line
    jc bin_bad
    mov cx,3
    cmp word ptr [NUMWIDE],0
    je bin_stmt_call
    inc cx
    jmp bin_stmt_call
bin_put_string:
    push word ptr [FIOSELECT]
    call string_term
    pop bx
    mov word ptr [FIOSELECT],bx
    jc bin_bad
    call crush_check_line ; b122 shared exact sequence
    jc bin_bad
    call emit_str_ax
    mov cx,13
    jmp bin_stmt_call
bin_seek:
    call bin_prefix
    jc bin_bad
    call fio_typed_expr
    jc bin_bad
    cmp word ptr [NUMWIDE],2
    je bin_bad
    call widen_ax
    call end_line
    jc bin_bad
    mov cx,5
    jmp bin_stmt_call
fio_typed_expr:
    push word ptr [FIOSELECT]
    call typed_expression
    pop bx
    mov word ptr [FIOSELECT],bx
    ret
bin_stmt_call:
    call bin_call
    jc bin_bad
    jmp assignment_done
; Optional dispatcher. CX mode; guest AX/DX already contain argument.
; Reuse the existing channel/error state, link a single helper.
bin_call:
    push cx
    call fio_state
    jc bin_call_bad
    cmp word ptr [BINBASE],0
    jne bin_ready
    cmp di,TEMPLATE+CODEOFF+CODECAP-BINLEN-20
    ja bin_call_bad
    call emit_jump
    push bx
    mov word ptr [BINBASE],di
    push si
    mov si,BINBYTES
    mov cx,BINLEN
    call emit_raw_fragment
    pop si
    pop bx
    call patch_relative
bin_ready:
    call fio_emit_state
    call emit_op_185
    pop ax
    push ax
    call emit_common_02
    mov ax,word ptr [BINBASE]
    call emit_relative_word
    pop ax
    cmp ax,8
    jb bin_call_check_error
    cmp ax,12
    jb bin_call_status_only
bin_call_check_error:
    call error_file_check
bin_call_status_only:
    clc
    ret
bin_call_bad:
    pop cx
    stc
    ret
; Separate optional family, so existing binary I/O apps do not carry
; directory enumeration or file-copy code. Guest AX/DX/SI preserved.
fileutil_call:
    push cx
    mov word ptr [FIOSELECT],0
    call fio_state
    jc bin_call_bad
    call fio_emit_state
    pop ax
    call emit_imm_185
    push si
    mov si,FUTILBYTES
    mov cx,FUTILLEN
    mov bx,FUTILBASE
    call emit_shared_string
    pop si
    clc
    ret
fio_open:
    call emit_string_at_end
    jc fio_bad
    push ax
    push di
    call skip_horizontal
    push si
    mov di,FIOINPUTKW
    call match_word
    jnc fio_input_mode
    pop si
    push si
    mov di,FIOOUTPUTKW
    call match_word
    jnc fio_output_mode
    pop si
    push si
    mov di,FIOAPPENDKW
    call match_word
    jnc fio_append_mode
    pop si
    push si
    mov di,FIOBINKW
    call match_word
    jnc fio_bin_mode
    jmp fio_open_bad
fio_bin_mode:
    pop ax
    pop di
    pop ax
    push ax
    call fio_channel
    jc fio_open_path_bad
    call end_line
    pop ax
    jc fio_bad
    call emit_str_ax
    xor cx,cx
    call bin_call
    jc fio_bad
    jmp assignment_done
fio_append_mode:
    pop ax
    mov bx,6
    jmp fio_open_mode
fio_output_mode:
    pop ax
    mov bx,1
    jmp fio_open_mode
fio_input_mode:
    pop ax
    xor bx,bx
fio_open_mode:
    pop di
    pop dx
    push bx
    push dx
    call fio_channel
    pop dx
    pop bx
    jc fio_bad
    call end_line
    jc fio_bad
    xor cx,cx
    mov ax,bx
    jmp fio_statement
fio_open_bad:
    pop ax
    pop di
fio_open_path_bad:
    pop ax
fio_bad:
    stc
    ret
fio_channel:
    call skip_horizontal
    cmp byte ptr [si],35
    jne fio_bad
    inc si
fio_channel_number:
    call skip_horizontal
    cmp byte ptr [si],48
    jb fio_bad
    cmp byte ptr [si],57
    ja fio_bad
    call read_number
    jc fio_bad
    or cx,cx
    jnz fio_bad
    or bx,bx
    jle fio_bad
    mov word ptr [FIOSELECT],bx
    clc
    ret
fio_close:
    call fio_channel
    jc fio_bad
    call end_line
    jc fio_bad
    mov di,word ptr [CODEEND]
    mov ax,4
    xor cx,cx
    xor dx,dx
    jmp fio_statement
fio_text_bad:
    pop ax
    stc
    ret
fio_write_text:
    push ax
    call fio_channel
    jc fio_text_bad
    call instr_comma
    jnc fio_write_value
    ; PRINT #channel with no value writes only CRLF.
    call end_line
    jc fio_text_bad
    mov cx,1
    call reserve_text
    jc fio_text_bad
    mov di,word ptr [CODEEND]
    mov dx,ax
    jmp fio_write_finish
fio_write_value:
    mov di,word ptr [CODEEND]
    push word ptr [FIOSELECT]
    call string_term
    pop bx
    mov word ptr [FIOSELECT],bx
    jc fio_text_bad
    mov dx,ax
    call skip_horizontal
    cmp byte ptr [si],59 ; trailing semicolon: exact text, no CRLF
    jne fio_write_finish
    inc si
    pop ax
    mov ax,8
    push ax
fio_write_finish:
    call end_line
    jc fio_text_bad
    pop ax
    xor cx,cx
    jmp fio_statement
fio_read_text:
    push ax
    call fio_channel
    jc fio_text_bad
    call instr_comma
    jc fio_text_bad
    call read_name
    jc fio_text_bad
    call lookup_name
    jc fio_text_bad
    mov cx,word ptr [bx+6]
    cmp cx,32759
    je fio_read_frame_string
    cmp cx,32758
    je fio_read_frame_string
    cmp cx,32763
    je fio_read_dynamic
    cmp cx,1
    jb fio_text_bad
    cmp cx,28672
    ja fio_text_bad
    mov dx,ax
    call end_line
    jc fio_text_bad
    mov di,word ptr [CODEEND]
    pop ax
    jmp fio_statement
fio_read_frame_string:
    call tag_frame_string
fio_read_dynamic:
    push ax ; destination descriptor
    call end_line
    jc fio_dynamic_bad
    mov di,word ptr [CODEEND]
    call fio_state
    jc fio_dynamic_bad
    call fio_emit_mark
    call emit_common_05
    pop ax
    cmp ax,65024
    jb fio_dynamic_static_dest
    call frame_string_symbol
    call frame_string_bx
    jmp fio_dynamic_dest_ready
fio_dynamic_static_dest:
    call emit_imm_187
fio_dynamic_dest_ready:
    call emit_op_185
    mov ax,word ptr [FIOSTATE]
    call emit_word
    pop ax
    cmp ax,3
    jne fio_dynamic_mode
    mov ax,6
fio_dynamic_mode:
    call emit_imm_186
    call dyn_file_call
    jmp assignment_done
fio_dynamic_bad:
    pop ax
    jmp fio_text_bad
fio_statement:
    call fio_emit
    jc compact_tail_micro_2657 ; compact branch to fio_bad
    call crush_save_end ; b122 shared exact sequence
    ret
; AX operation, DX guest buffer, CX capacity; SI source and DI output cursor.
fio_emit:
    push ax
    push dx
    push cx
    call fio_state
    jc fio_emit_bad
    ; reload operation after state allocation.
    mov bx,sp
    mov ax,word ptr [bx+4]
    cmp ax,9
    jb fio_emit_normal
    call fiox_install
    jmp fio_emit_checked
fio_emit_normal:
    call fio_install
fio_emit_checked:
    jc fio_emit_bad
    call fio_emit_state
    pop ax
    call emit_str_cx
    pop ax
    call emit_str_dx
    call emit_op_184
    pop ax
    call emit_word
    mov dx,word ptr [FIOBASE]
    cmp ax,9
    jb fio_emit_call
    mov dx,word ptr [FIOXBASE]
fio_emit_call:
    call emit_op_232
    mov ax,dx
    call emit_relative_word
    call error_file_check
    clc
    ret
fio_emit_bad:
    pop cx
    pop dx
    pop ax
compact_tail_micro_2657:
    stc
    ret
; Sparse channel records, allocated only for literals actually used.
; Record: existing 8-byte FIO state, channel number, previous record.
; FIOERRPTR points to the last operation's error word (initially zero).
fio_state:
    cmp word ptr [FIOERRPTR],0
    jne fio_find
    mov cx,2
    call reserve_text
    jc fio_state_bad
    mov word ptr [FIOERRPTR],ax
fio_find:
    mov ax,word ptr [FIOHEAD]
fio_scan:
    or ax,ax
    jz fio_new_state
    mov bx,ax
    add bx,TEXTPOOL-DATAPREFIXLEN
    mov dx,word ptr [FIOSELECT]
    cmp word ptr [bx+8],dx
    je fio_state_ready
    mov ax,word ptr [bx+10]
    jmp fio_scan
fio_new_state:
    mov cx,12
    call reserve_text
    jc fio_state_bad
    mov bx,ax
    add bx,TEXTPOOL-DATAPREFIXLEN
    mov word ptr [bx+4],2573
    mov dx,word ptr [FIOSELECT]
    mov word ptr [bx+8],dx
    mov dx,word ptr [FIOHEAD]
    mov word ptr [bx+10],dx
    mov word ptr [FIOHEAD],ax
    ; Initialize error pointer on the first record only.
    mov bx,word ptr [FIOERRPTR]
    add bx,TEXTPOOL-DATAPREFIXLEN
    cmp word ptr [bx],0
    jne fio_state_ready
    mov dx,ax
    add dx,2
    mov word ptr [bx],dx
fio_state_ready:
    mov word ptr [FIOSTATE],ax
    clc
    ret
fio_state_bad:
    stc
    ret
fio_emit_state:
    call fio_emit_mark
    mov ax,word ptr [FIOSTATE]
    jmp emit_imm_187
fio_emit_mark:
    ; MOV word ptr [last-error-pointer],state+2; no guest registers clobbered.
    mov ax,1735
    call emit_word
    mov ax,word ptr [FIOERRPTR]
    call emit_word
    mov ax,word ptr [FIOSTATE]
    add ax,2
    jmp emit_word
fio_install:
    cmp word ptr [FIOBASE],0
    jne fio_installed
    cmp di,TEMPLATE+CODEOFF+CODECAP-FIOLEN-20
    ja compact_tail_micro_2657 ; compact branch to fio_bad
    call emit_jump
    push bx
    mov word ptr [FIOBASE],di
    push si
    mov si,FIOBYTES
    mov cx,FIOLEN
    call emit_raw_fragment
    pop si
    pop bx
    call patch_relative
fio_installed:
    clc
    ret

; Optional file management fragment; share the existing channel/error state.
fiox_install:
    call fio_install
    jc fio_x_fail
    cmp word ptr [FIOXBASE],0
    jne fio_x_ready
    cmp di,TEMPLATE+CODEOFF+CODECAP-FIOXLEN-20
    ja fio_x_fail
    call emit_jump
    push bx
    mov word ptr [FIOXBASE],di
    push si
    mov si,FIOXBYTES
    mov cx,FIOXLEN
    call emit_fragment
    pop si
    pop bx
    call patch_relative
fio_x_ready:
    clc
    ret
fio_x_fail:
compact_tail_micro_2707:
    stc
    ret

; Install one launcher per application, only if Shell or ShellError is used.
shell_install:
    cmp word ptr [SHELLBASE],0
    jne shell_installed
    cmp di,TEMPLATE+CODEOFF+CODECAP-SHELLLEN-16
    ja compact_tail_micro_2707 ; compact branch to fio_bad
    mov cx,2
    call reserve_text
    jc compact_tail_micro_2707 ; compact branch to fio_bad
    mov word ptr [SHELLSTATE],ax
    call emit_jump
    push bx
    mov word ptr [SHELLBASE],di
    push si
    mov si,SHELLBYTES
    mov cx,SHELLLEN
    call emit_raw_fragment
    pop si
    pop bx
    call patch_relative
shell_installed:
    clc
    ret



finish_program:
    call proc_end_keyword
    call match_line
    jc compact_island_micro_2764 ; compact branch to bad_grammar
    cmp word ptr [BLOCKPTR],BLOCKS
    jne bad_block
    cmp word ptr [CODEEND],TEMPLATE+CODEOFF+CODECAP
    jae bad_code_limit
    call next_line
    mov di,word ptr [CODEEND]
    call error_epilogue
    call temp_leave_emit
    jc compact_island_micro_2764 ; compact branch to bad_grammar
    call cleanup_local_strings
    call error_leave_emit
    cmp word ptr [PROCKIND],3
    je finish_form_event
    cmp word ptr [PROCID],1
    jne finish_helper
    cmp di,TEMPLATE+CODEOFF+PREFIXLEN
    je compact_island_micro_2764 ; compact branch to bad_grammar
    call leave_sub_frame
    mov word ptr [CODEEND],di
    cmp byte ptr [si],0
    je finalize_flow
    ; Preserve the original byte stream for a Main-only source. Otherwise
    ; jump over procedure bodies to the existing DOS termination tail.
    call emit_jump
    mov word ptr [MAINJUMP],bx
    jmp next_proc
finish_form_event:
    call leave_sub_frame
    jmp helper_ret
compact_island_micro_2764:
    jmp bad_grammar ; shared distant error exit
finish_helper:
    cmp word ptr [PROCKIND],2
    jne helper_sub_ret
    cmp word ptr [PROCRET],0
    jne helper_long_result
    cmp word ptr [PROCLOCALS],2
    jne helper_fun_frame
    mov ax,23896 ; POP AX / POP BP (58 5D)
    call emit_word
    jmp helper_ret
helper_fun_frame:
    mov ax,18059 ; MOV AX,[BP-2]
    call emit_common_16
    jmp helper_sub_ret
helper_long_result:
    mov ax,22155 ; MOV DX,[BP-2] (8B 56)
    call emit_common_16
    mov ax,18059 ; MOV AX,[BP-4]
    call emit_word
    mov al,252
    call emit_byte
helper_sub_ret:
    call leave_sub_frame
helper_ret:
    mov ax,word ptr [PARAMCOUNT]
    or ax,ax
    jz helper_ret_plain
    push ax
    mov al,194 ; RET n: callee removes BYVAL arguments
    call emit_byte
    pop ax
    call emit_word
    jmp next_proc
helper_ret_plain:
    call emit_op_195
next_proc:
    call temp_finish_wrapper
    jc compact_island_micro_2764 ; compact branch to bad_grammar
    mov word ptr [CODEEND],di
    mov ax,word ptr [GLOBALCOUNT]
    mov word ptr [VARCOUNT],ax
    cmp word ptr [FORMMODE],0
    jne form_next_event
    cmp byte ptr [si],0
    je finalize_flow
    call begin_proc
    jc bad_grammar
    jmp statement_next
finalize_flow:
    cmp word ptr [CODEEND],TEMPLATE+CODEOFF+CODECAP
    jae bad_code_limit
    mov bx,word ptr [MAINJUMP]
    or bx,bx
    jz no_main_jump
    mov ax,word ptr [CODEEND]
    call crush_patch_ax
no_main_jump:
    call resolve_flow
    jc bad_grammar
    call finish_ne
    jc bad_grammar
    cmp byte ptr [DESIGNCHECK],0
    jne compile_ok
    mov dx,EXENAME
    cmp word ptr [WIN3PROFILE],0
    je export_path_ready
    mov dx,EXE3NAME
export_path_ready:
    call output_path
    mov si,TEMPLATE
    call write_new
    jc compile_failed
    cmp word ptr [BUSY],0
    jne compile_ok
    @TRACE TR_RESULT
    mov ax,1
    cmp word ptr [WIN3PROFILE],0
    je export_msg_ready
    inc ax
export_msg_ready:
    call report_exports
compile_ok:
    clc
    ret
compile_failed:
    stc
    ret
bad_code_limit:
    mov word ptr [ERRREASON],CODEERR
    jmp bad_grammar
bad_eof:
    mov word ptr [ERRREASON],EOFERR
    jmp bad_grammar
bad_block:
    mov word ptr [ERRREASON],BLOCKERR
    jmp bad_grammar
bad_target:
    mov word ptr [ERRREASON],TARGETERR
bad_grammar:
    ; Count physical lines only on failure, including CRLF, CR and LF.
    ; LINESTART survives parser lookahead and points into the private source.
    mov si,SOURCEBUF
    mov bx,word ptr [LINESTART]
    mov cx,1
error_count:
    cmp si,bx
    jae error_number
    lodsb
    or al,al
    jz error_number
    cmp al,13
    je error_cr
    cmp al,10
    jne error_count
    jmp error_newline
error_cr:
    cmp byte ptr [si],10
    jne error_newline
    inc si
error_newline:
    inc cx
    jmp error_count
error_number:
    ; Fixed four-digit line field avoids a numeric formatting runtime.
    mov ax,cx
    mov bx,10
    mov di,ERRBUF+8
    mov cx,4
error_digit:
    xor dx,dx
    div bx
    add dl,48
    mov byte ptr [di],dl
    dec di
    loop error_digit
    mov si,ERRPREFIX
    mov di,ERRBUF
    mov cx,5
    call copy_bytes
    mov word ptr [ERRBUF+9],8250 ; colon + space
    mov di,ERRBUF+11
    mov si,word ptr [ERRREASON]
error_copy:
    lodsb
    mov byte ptr [di],al
    inc di
    or al,al
    jnz error_copy
    mov dx,ERRBUF
    cmp byte ptr [PROPSILENT],0
    jne compact_jump_micro_2921 ; compact branch to compile_failed
    call message_box
compact_jump_micro_2921:
    jmp compile_failed

 ; Compact shared-arena flow records: name pointer/length, scope, kind,
; definition address, and linked list of unresolved native operand offsets.
; Scope zero = procedures; nonzero = labels local to current procedure.
; All forward references are resolved before writing a file. No runtime table.
proc_end_keyword:
    mov di,ENDKW
    cmp word ptr [PROCKIND],2
    jne proc_end_return
    mov di,ENDFUNKW
proc_end_return:
    ret
static_main_scope:
    cmp word ptr [PROCID],1
    je static_main_done
    cmp word ptr [PROCKIND],1
    jne static_main_done
    push bx
    mov bx,word ptr [PROCID]
    cmp word ptr [bx+2],4
    jne static_main_pop
    mov bx,word ptr [bx]
    cmp word ptr [bx],16717 ; MA
    jne static_main_pop
    cmp word ptr [bx+2],20041 ; IN
static_main_pop:
    pop bx
static_main_done:
    ret
flow_record:
    ; DX/CX normalized identifier; AX kind (1 SUB, 2 FUNCTION, 3 label).
    ; Preserve output DI and source SI across lookup.
    mov word ptr [FLOWKIND],ax
    push si
    push di
    mov bx,FLOWTABLE
    mov ax,word ptr [FLOWCOUNT]
    xor di,di
    cmp word ptr [FLOWKIND],3
    je flow_label_scope
    cmp word ptr [FLOWKIND],4
    je flow_scan
    ; Main is reserved only for SUB startup. FORM startup permits a
    ; normal callable SUB Main, including programs converted by Insert.
    cmp word ptr [FORMMODE],0
    jne flow_scan
    cmp cx,4
    jne flow_scan
    mov si,dx
    cmp word ptr [si],16717
    jne flow_scan
    cmp word ptr [si+2],20041
    je compact_jump_micro_3014 ; compact branch to flow_bad
    jmp flow_scan
flow_label_scope:
    mov di,word ptr [PROCID]
flow_scan:
    or ax,ax
    jz flow_new
    cmp word ptr [bx+6],3
    je flow_scope_compare
    or di,di
    jnz flow_advance
    jmp flow_scope_match
flow_scope_compare:
    cmp di,word ptr [bx+4]
    jne flow_advance
flow_scope_match:
    cmp cx,word ptr [bx+2]
    jne flow_advance
    push ax
    push cx
    push di
    mov si,dx
    mov di,word ptr [bx]
flow_chars:
    mov al,byte ptr [si]
    cmp al,byte ptr [di]
    jne flow_diff
    inc si
    inc di
    loop flow_chars
    pop di
    pop cx
    pop ax
    mov ax,word ptr [FLOWKIND]
    cmp ax,word ptr [bx+6]
    jne flow_bad
    jmp flow_ok
flow_diff:
    pop di
    pop cx
    pop ax
flow_advance:
    add bx,12
    dec ax
    jmp flow_scan
flow_new:
    ; Flow records grow upward, variable records downward.
    ; A new record must fit in the shared byte arena.
    mov ax,word ptr [VARCOUNT]
    shl ax,1
    shl ax,1
    shl ax,1
    neg ax
    add ax,SYMARENAEND-12
    cmp bx,ax
    jbe flow_room
    mov word ptr [ERRREASON],FLOWERR
compact_jump_micro_3014:
    jmp flow_bad
flow_room:
    mov word ptr [bx],dx
    mov word ptr [bx+2],cx
    mov word ptr [bx+4],di
    mov ax,word ptr [FLOWKIND]
    mov word ptr [bx+6],ax
    cmp ax,2
    ja flow_new_scope
    mov word ptr [bx+4],65535 ; unknown source signature until first call or definition
flow_new_scope:
    mov word ptr [bx+8],0
    mov word ptr [bx+10],0
    inc word ptr [FLOWCOUNT]
    lea ax,[bx+12]
    mov word ptr [FLOWEND],ax
flow_ok:
    pop di
    pop si
    clc
    ret
flow_bad:
    pop di
    pop si
flow_fail:
    stc
    ret
flow_define:
    cmp word ptr [bx+8],0
    je flow_define_ok
    mov word ptr [ERRREASON],DUPFLOWERR
    jmp flow_fail
flow_define_ok:
    mov word ptr [bx+8],di
    clc
    ret
flow_reference:
    ; AL = E8/E9, BX record, DI output. Operand contains prior head.
    cmp al,232
    jne flow_ref_not_call
    mov word ptr [PROCCALLS],1
flow_ref_not_call:
    cmp di,TEMPLATE+CODEOFF+CODECAP-3
    ja flow_fail
    call emit_byte
    mov ax,word ptr [bx+10]
    mov word ptr [bx+10],di
    call emit_word
    cmp byte ptr [di-3],232
    jne flow_ref_done
    call error_call_check
flow_ref_done:
    clc
    ret
resolve_flow:
    mov cx,word ptr [FLOWCOUNT]
    jcxz flow_resolved
    mov bx,FLOWTABLE
resolve_record:
    mov dx,word ptr [bx+8]
    or dx,dx
    jnz resolve_defined
    mov ax,word ptr [bx]
    mov word ptr [LINESTART],ax
    mov word ptr [ERRREASON],UNRESERR
compact_jump_micro_3075:
    jmp flow_fail
resolve_defined:
    push bx
    mov bx,word ptr [bx+10]
resolve_link:
    or bx,bx
    jz resolve_next
    mov ax,dx
    sub ax,bx
    sub ax,2
    mov di,word ptr [bx]
    mov word ptr [bx],ax
    mov bx,di
    jmp resolve_link
resolve_next:
    pop bx
    add bx,12
    loop resolve_record
flow_resolved:
    clc
    ret
compile_goto:
    call read_name
    jc flow_fail
    call end_line
    jc flow_fail
    mov ax,3
    call flow_record
    jc compact_jump_micro_3075 ; compact branch to flow_fail
    mov di,word ptr [CODEEND]
    mov al,233
    call flow_reference
    jmp named_output
compile_named:
    push si
    call read_name
    jc named_bad
    push dx
    push cx
    call skip_horizontal
    cmp byte ptr [si],46
    je named_property
    cmp byte ptr [si],61
    je named_assign
    cmp byte ptr [si],58
    je named_label
    cmp byte ptr [si],40
    jne named_call_end
    call lookup_name
    jc named_call_paren
    cmp word ptr [bx+6],32768
    jb named_call_paren
    cmp word ptr [bx+6],65533
    jb named_assign
named_call_paren:
    inc si
    mov di,word ptr [CODEEND]
    pop cx
    pop dx
    pop ax
    mov ax,1
    call flow_record
    jc flow_fail
    push bx
    call call_arguments
    pop bx
    jc compact_island_micro_3181 ; compact branch to flow_fail
    jmp named_call_emit
named_call_end:
    pop cx
    pop dx
    pop ax
    mov di,word ptr [CODEEND]
    mov ax,1
    call flow_record
    jc compact_island_micro_3181 ; compact branch to flow_fail
    push bx
    call signature_start
    mov bx,ax
    jc named_noargs_bad
    cmp byte ptr [bx],41
    jne named_noargs_bad
    pop bx
named_call_emit:
    call end_line
    jc compact_island_micro_3181 ; compact branch to flow_fail
    mov al,232
    call flow_reference
    jmp named_output
named_noargs_bad:
    pop bx
    jmp proc_arity_bad
named_label:
    inc si
    call end_line
    jc named_unwind
    pop cx
    pop dx
    pop ax
    mov ax,3
    call flow_record
    jc compact_island_micro_3181 ; compact branch to flow_fail
    mov di,word ptr [CODEEND]
    call flow_define
named_output:
    mov word ptr [CODEEND],di
    ret
compact_island_micro_3181:
    jmp flow_fail ; shared distant error exit
named_property:
    pop cx
    pop dx
    pop ax ; discard original SI, keep current source cursor
named_gui_property:
    cmp word ptr [FORMMODE],0
    je compact_island_micro_3181 ; compact branch to flow_fail
    mov ax,4
    call flow_record
    jc compact_island_micro_3181 ; compact branch to flow_fail
    mov bx,word ptr [bx+8]
    or bx,bx
    jz compact_island_micro_3181 ; compact branch to flow_fail
    cmp bx,TEXTPOOL+FMENUCOUNT-DATAPREFIXLEN
    jb named_aux_ok
    cmp bx,TEXTPOOL+FORMDATALEN
    jb compact_island_micro_3181 ; compact branch to flow_fail
named_aux_ok:
    inc si
    cmp word ptr [bx],FTIMER
    jne named_window_property
    call timer_keyword
    jc timer_property_bad
    push dx
    call form_equals
    jc edit_clip_bad
    push bx
    call emit_expr_at_end
    jc selection_write_bad
    call end_line
    jc selection_write_bad
    pop bx
    pop dx
    push bx
    call emit_imm_186_dx
    mov dx,FORMTIMER
    jmp property_emit_handle
timer_property_bad:
    jmp flow_fail
emit_imm_186_dx:
    mov ax,dx
    jmp emit_imm_186
named_window_property:
    mov di,FOCUSKW
    call form_try_property
    jc named_not_focus
    cmp word ptr [bx],FCLASS
    je compact_island_micro_3181 ; compact branch to flow_fail
    push bx
    call function_open
    jc compact_island_micro_3228 ; compact branch to property_bad
    call function_close
    jc compact_island_micro_3228 ; compact branch to property_bad
    call end_line
    jc compact_island_micro_3228 ; compact branch to property_bad
    mov di,word ptr [CODEEND]
    cmp word ptr [FOCUSBASE],0
    jne focus_ready
    call emit_jump
    push bx
    mov word ptr [FOCUSBASE],di
    push si
    mov si,FOCUSBYTES
    mov cx,FOCUSLEN
    call emit_fragment
    pop si
    pop bx
    call patch_relative
focus_ready:
    mov dx,word ptr [FOCUSBASE]
    sub dx,TEMPLATE+CODEOFF
    jmp property_emit_handle
compact_island_micro_3228:
    jmp property_bad ; shared distant error exit
named_not_focus:
    ; Native Move; startup Resize is deferred by the message loop.
    mov di,MOVEKW
    call form_try_property
    jc named_not_move
    push bx
    call function_open
    jc compact_island_micro_3228 ; compact branch to property_bad
    mov di,word ptr [CODEEND]
    mov cx,4
    call emit_coordinate_args
    jc compact_island_micro_3228 ; compact branch to property_bad
move_args_done:
    call function_close
    jc compact_island_micro_3228 ; compact branch to property_bad
    call end_line
    jc compact_island_micro_3228 ; compact branch to property_bad
    mov dx,FORMMOVE
    jmp property_emit_handle
named_not_move:
    cmp word ptr [bx],FCLASS
    jne named_not_graphics
    cmp bx,TEXTPOOL+FROOT-DATAPREFIXLEN
    jne named_not_graphics
    mov di,REFRESHKW
    call form_try_property
    jnc graphics_refresh
    mov di,FORECOLORKW
    call form_try_property
    jnc graphics_color
    mov di,PSETKW
    call form_try_property
    jnc graphics_pixel
    mov di,LINEKW
    call form_try_property
    jnc graphics_line
    mov di,RECTKW
    call form_try_property
    jnc graphics_rect
    mov di,ELLIPSEKW
    call form_try_property
    jnc graphics_ellipse
    mov di,CIRCLEKW
    call form_try_property
    jc named_not_graphics
    mov ax,4
    mov cx,3
    jmp graphics_emit
 graphics_refresh:
    cmp word ptr [GFXBASE],0
    je compact_island_micro_3293 ; compact branch to flow_fail
    cmp word ptr [GFXACTIVE],1 ; don't cause a paint loop
    je compact_island_micro_3293 ; compact branch to flow_fail
    call function_open
    jc compact_island_micro_3293 ; compact branch to flow_fail
    call function_close
    jc compact_island_micro_3293 ; compact branch to flow_fail
    call end_line
    jc compact_island_micro_3293 ; compact branch to flow_fail
    mov di,word ptr [CODEEND]
    mov dx,GFXREFRESH
    jmp graphics_call
compact_island_micro_3293:
    jmp flow_fail ; shared distant error exit
 graphics_color:
    cmp word ptr [GFXACTIVE],0
    je compact_island_micro_3293 ; compact branch to flow_fail
    call form_equals
    jc compact_island_micro_3293 ; compact branch to flow_fail
    mov di,ERRBUF ; scratch; diagnostics overwrite it only on error
    call parse_literal_rgb
    jc compact_island_micro_3293 ; compact branch to flow_fail
    call end_line
    jc compact_island_micro_3293 ; compact branch to flow_fail
    mov di,word ptr [CODEEND]
    mov al,184 ; MOV AX, RGB low word
    call emit_byte
    mov ax,word ptr [ERRBUF]
    call emit_word
    call emit_op_186
    xor ax,ax
    mov al,byte ptr [ERRBUF+2]
    call emit_word
    mov dx,GFXCOLOR
 graphics_call:
    call emit_op_232
    mov ax,word ptr [GFXBASE]
    add ax,dx
    call emit_relative_word
    clc
    jmp named_output
 graphics_pixel:
    xor ax,ax
    mov cx,2
    jmp graphics_emit
 graphics_line:
    mov ax,1
    jmp graphics_quad
 graphics_rect:
    mov ax,2
    jmp graphics_quad
 graphics_ellipse:
    mov ax,3
 graphics_quad:
    mov cx,4
 graphics_emit:
    cmp word ptr [GFXACTIVE],0
    je flow_fail
    push ax ; operation
    push cx ; initial coordinate count
    call function_open
    jc graphics_bad_count
    mov di,word ptr [CODEEND]
    call emit_coordinate_args
    jc graphics_bad_count
 graphics_pad:
    pop dx
    mov cx,4
    sub cx,dx
    jcxz graphics_fill
    call emit_common_01
 graphics_pad_loop:
    call emit_op_80
    loop graphics_pad_loop
 graphics_fill:
    pop dx ; operation
    push dx
    cmp dx,2
    jb graphics_default_fill
    call instr_comma
    jc graphics_default_fill
    call expression
    jc graphics_bad
    jmp graphics_push_fill
 graphics_default_fill:
    call emit_common_01
 graphics_push_fill:
    call emit_op_80
    call function_close
    jc graphics_bad
    call end_line
    jc graphics_bad
    call emit_op_184
    pop ax
    call emit_common_02
    mov ax,word ptr [GFXBASE]
    add ax,GFXDRAW
    call emit_relative_word
    clc
    jmp named_output
 ; Shared by native Move and graphics: compile CX integer arguments,
 ; pushing each native result in source order, consuming commas.
 emit_coordinate_args:
    push cx
    call expression
    pop cx
    jc coordinate_return
    call emit_op_80
    dec cx
    jnz coordinate_comma
    clc
    ret
 coordinate_comma:
    call instr_comma
    jnc emit_coordinate_args
 coordinate_return:
    ret
 graphics_bad_count:
    pop ax
 graphics_bad:
    pop ax
compact_tail_micro_3408:
    stc
    ret
 named_not_graphics:
    cmp word ptr [bx],FSCROLL
    jne named_list_test
    call scroll_keyword
    jc named_not_fs
    push dx
    call form_equals
    jc edit_clip_bad
    push bx
    call emit_expr_at_end
    jc selection_write_bad
    call end_line
    jc selection_write_bad
    pop bx
    pop dx
    push bx
    call emit_imm_186_dx
    mov dx,FORMSCROLL
    jmp property_emit_handle
named_list_test:
    cmp word ptr [bx],FLIST
    jne named_filesystem_test
    call try_value_property
    jnc named_list_value
    mov di,SELECTEDKW
    call form_try_property
    jnc named_list_selected
    mov di,ADDITEMKW
    call form_try_property
    jnc named_list_add
    mov di,INSERTITEMKW
    call form_try_property
    jnc named_list_insert
    mov di,REMOVEITEMKW
    call form_try_property
    jnc named_list_remove
    mov di,CLEARKW
    mov dx,1029 ; LB_RESETCONTENT
    call form_try_property
    jnc edit_clip_method
    jmp named_not_fs
named_list_selected:
    test byte ptr [bx+4],8
    jz timer_property_bad
    push bx
    call function_open
    jc property_bad
    call emit_expr_at_end
    jc property_bad
    call emit_op_80
    call function_close
    jc property_bad
    call form_equals
    jc property_bad
    call expression
    jc property_bad
    call end_line
    jc property_bad
    mov al,89 ; POP CX
    call emit_byte
    mov ax,1030 ; LB_SETSEL
    call emit_imm_186
    mov dx,FORMLISTSEL
    jmp property_emit_handle
named_list_value:
    call form_equals
    jc timer_property_bad
    push bx
    call emit_expr_at_end
    jc property_bad
    call end_line
    jc property_bad
    mov ax,1031
    jmp named_list_send
named_list_remove:
    push bx
    call function_open
    jc property_bad
    call emit_expr_at_end
    jc property_bad
    call function_close
    jc property_bad
    call end_line
    jc property_bad
    mov ax,1027 ; LB_DELETESTRING
named_list_send:
    call emit_imm_186
    mov dx,FORMSETCHECK
    jmp property_emit_handle
named_list_insert:
    push bx
    mov ax,1026 ; LB_INSERTSTRING
    jmp named_list_string
named_list_add:
    push bx
    mov ax,1025 ; LB_ADDSTRING
named_list_string:
    push ax
    call function_open
    jc named_list_mode_bad
    mov di,word ptr [CODEEND]
    mov bx,sp
    cmp word ptr [bx],1026
    jne named_list_text
    call expression
    jc named_list_mode_bad
    call emit_op_80
    call instr_comma
    jc named_list_mode_bad
named_list_text:
    call string_term
    jc named_list_mode_bad
    push ax
    call function_close
    jc named_list_string_bad
    call end_line
    jc named_list_string_bad
    pop ax
    call emit_str_ax
    pop dx
    cmp dx,1026
    jne named_list_zero_index
    mov al,89 ; POP CX (index)
    call emit_byte
    jmp named_list_string_send
named_list_zero_index:
    mov ax,51505 ; XOR CX,CX (31 C9)
    call emit_word
named_list_string_send:
    call emit_imm_186_dx
    mov dx,FORMLISTADD
    jmp property_emit_handle
named_list_string_bad:
    pop ax
named_list_mode_bad:
    pop ax
    jmp property_bad
named_filesystem_test:
    call crush_check_fs ; b122 shared exact sequence
    jne named_not_fs
    mov di,REFRESHKW
    call form_try_property
    jc named_fs_value
    push bx
    call function_open
    jc compact_island_micro_3448 ; compact branch to property_bad
    call function_close
    jc compact_island_micro_3448 ; compact branch to property_bad
    call end_line
    jc compact_island_micro_3448 ; compact branch to property_bad
    pop bx
    mov ax,bx
    sub ax,TEXTPOOL+FCHILD-DATAPREFIXLEN
    xor dx,dx
    mov cx,18
    div cx
    mov cx,ax
    mov di,word ptr [CODEEND]
    call emit_fs_refresh
    jmp named_output
named_fs_value:
    call try_value_property
    jc named_fs_strings
    call form_equals
    jc compact_tail_micro_3408 ; compact branch to flow_fail
    push bx
    call emit_expr_at_end
    jc compact_island_micro_3448 ; compact branch to property_bad
    call end_line
    jc compact_island_micro_3448 ; compact branch to property_bad
    call emit_op_186
    mov ax,1031 ; Win16 LB_SETCURSEL (WM_USER+7)
    jmp property_check_msg
compact_island_micro_3448:
    jmp property_bad ; shared distant error exit
named_fs_strings:
    ; Select only members belonging to this specific list type.
    call fs_member_type
    cmp ax,49152
    jne named_fs_pattern
    mov di,DRIVEKW
    call form_try_property
    jc named_not_fs
    mov dx,FSMDRIVE
    jmp named_fs_string_write
named_fs_pattern:
    push ax
    mov di,FSPATHKW
    call form_try_property
    pop ax
    jc named_fs_pattern_only
    mov dx,65535
    jmp named_fs_string_write
named_fs_pattern_only:
    or ax,ax
    jnz named_not_fs
    mov di,PATTERNKW
    call form_try_property
    jc named_not_fs
    mov dx,FSMPATTERN
named_fs_string_write:
    push dx
    push bx
    call form_equals
    jc fs_write_bad
    call emit_string_at_end
    jc fs_write_bad
    call crush_check_line ; b122 shared exact sequence
    jc fs_write_bad
    pop bx
    pop dx
    push bx
    push dx
    push ax
    cmp dx,65535
    je fs_write_no_member
    call install_fsm
fs_write_no_member:
    pop ax
    call emit_str_ax
    pop dx
    cmp dx,65535
    jne fs_write_member_offset
    mov dx,FSPATHWRITE
    mov ax,word ptr [FSBASE]
    jmp fs_write_offset
fs_write_member_offset:
    mov ax,word ptr [FSMBASE]
fs_write_offset:
    add dx,ax
    sub dx,TEMPLATE+CODEOFF
    jmp property_emit_handle
fs_write_bad:
    pop bx
    pop dx
compact_tail_micro_3512:
    stc
    ret
; BX=host descriptor. Return corresponding DDL flags in AX.
fs_member_type:
    push bx
    mov ax,bx
    sub ax,TEXTPOOL+FCHILD-DATAPREFIXLEN
    xor dx,dx
    mov bx,18
    div bx
    shl ax,1
    mov bx,ax
    mov ax,word ptr [FSFLAGS+bx]
    pop bx
    ret
; Optional fragment shared by all member access, jump around it once.
install_fsm:
    cmp word ptr [FSMBASE],0
    jne fsm_ready
    push bx
    push dx
    call emit_jump
    push bx
    mov word ptr [FSMBASE],di
    push si
    mov si,FSMBYTES
    mov cx,FSMLEN
    call emit_fragment
    pop si
    mov bx,word ptr [FSMBASE]
    add bx,FSMPATCH
    mov ax,word ptr [FSBASE]
    call crush_patch_ax
    pop bx
    call patch_relative
    pop dx
    pop bx
fsm_ready:
    ret
named_not_fs:
    ; Native HWND visibility/enabling. Accept TRUE/FALSE or INTEGER expressions.
    mov di,VISIBLEKW
    mov dx,FORMVISIBLE
    call form_try_property
    jnc property_state
    mov di,ENABLEDKW
    mov dx,FORMENABLE
    call form_try_property
    jc named_not_state
property_state:
    call form_equals
    jc compact_tail_micro_3512 ; compact branch to flow_fail
    push dx
    push bx
    call form_bool_value
    jc property_state_expr
    mov di,word ptr [CODEEND]
    call emit_imm_184
    jmp property_state_end
property_state_expr:
    call emit_expr_at_end
    jc selection_write_bad
property_state_end:
    call end_line
    jc selection_write_bad
    pop bx
    pop dx
    push bx
    jmp property_emit_handle
named_not_state:
    call geometry_keyword
    jc named_not_geometry
    push dx
    call form_equals
    jc edit_clip_bad
    push bx
    call emit_expr_at_end
    jc selection_write_bad
    call end_line
    jc selection_write_bad
    pop bx
    pop dx
    push bx
    call emit_common_06
    mov dx,FORMGEOMETRY
    jmp property_emit_handle
named_not_geometry:
    ; Value is explicit native BM_SETCHECK, not a simulated state variable.
    cmp word ptr [bx],FBUTTON
    jne property_text
    cmp word ptr [bx+4],0
    je property_text
    push si
    mov di,VALUEKW
    call match_word
    jc property_rewind
    pop ax
    call form_equals
    jc flow_fail
    push bx
    call emit_expr_at_end
    jc property_bad
    call end_line
    jc property_bad
    call emit_op_186
    mov ax,1025
    cmp word ptr [WIN3PROFILE],0
    je property_check_msg
    mov ax,241
property_check_msg:
    call emit_word
    mov dx,FORMSETCHECK
    jmp property_emit_handle
property_rewind:
    pop si
property_text:
    cmp word ptr [bx],FPICT
    jne property_other_text
    mov di,LOADPICTUREKW
    call form_try_property
    jc property_picture_clear
    push bx
    call function_open
    jc property_bad
    call emit_string_at_end
    jc property_bad
    push ax
    call function_close
    jc property_picture_arg_bad
    call end_line
    pop ax
    jc property_bad
    call emit_str_ax
    mov dx,PICLOAD
    jmp property_picture_emit
property_picture_arg_bad:
    pop ax
    jmp property_bad
property_picture_clear:
    mov di,CLEARKW
    call form_try_property
    jc flow_fail
    push bx
    call function_open
    jc property_bad
    call function_close
    jc property_bad
    call end_line
    jc property_bad
    mov di,word ptr [CODEEND]
    mov dx,PICCLEAR
property_picture_emit:
    add dx,word ptr [PICBASE]
    sub dx,TEMPLATE+CODEOFF
    jmp property_emit_handle
property_other_text:
    cmp word ptr [bx],FSCROLL
    je flow_fail
    cmp word ptr [bx],FLIST
    je flow_fail
    call crush_check_fs ; b122 shared exact sequence
    je flow_fail
    ; Native EDIT exposes Text, other native windows expose Caption.
    mov di,CAPTIONKW
    cmp word ptr [bx],FEDIT
    jne property_keyword
    ; Parameterized native EDIT operations reuse SendMessage, no new imports.
    mov di,SCROLLCARETKW
    call form_try_property
    jnc edit_reveal
    ; EDIT clipboard methods share the existing SendMessage helper.
    mov di,CUTKW
    mov dx,768 ; WM_CUT
    call form_try_property
    jnc edit_clip_method
    mov di,COPYKW
    inc dx
    call form_try_property
    jnc edit_clip_method
    mov di,PASTEKW
    inc dx
    call form_try_property
    jc edit_text_keyword
    jmp edit_clip_method
edit_reveal:
    push bx
    call function_open
    jc edit_scroll_bad
    call function_close
    jc edit_scroll_bad
    call end_line
    jc edit_scroll_bad
    mov di,word ptr [CODEEND]
    xor ax,ax
    call emit_imm_186
    pop ax
    push ax
    sub ax,TEXTPOOL-DATAPREFIXLEN
    call emit_imm_187
    call emit_op_232
    mov ax,FORMGETSEL+TEMPLATE+CODEOFF
    call emit_relative_word
    pop bx
    push bx
    test byte ptr [bx+4],4
    jnz edit_scroll_multiline
    xor ax,ax
    call emit_imm_186
    mov dx,FORMSETSEL
    jmp property_emit_handle
edit_scroll_bad:
    jmp property_bad
edit_scroll_multiline:
    pop ax
    push ax
    call emit_op_187
    pop ax
    sub ax,TEXTPOOL-DATAPREFIXLEN
    call emit_word
    push si
    mov si,REVEAL0
    mov cx,REVEALLEN0
    call emit_fragment
    call reveal_send
    mov si,REVEAL1
    mov cx,REVEALLEN1
    call emit_fragment
    call reveal_send
    mov si,REVEAL2
    mov cx,REVEALLEN2
    call emit_fragment
    call reveal_send
    mov si,REVEAL3
    mov cx,REVEALLEN3
    call emit_fragment
    pop si
    clc
    jmp named_output
reveal_send:
    ; Inline CALL + short skip places a continuation below Pascal args.
    ; Jump into the shared far call/DS restore/RET instead of CALLing it.
    mov al,233
    call emit_byte
    mov ax,TEMPLATE+CODEOFF+FORMSEND
    jmp emit_relative_word
edit_clip_method:
    push dx
    call function_open
    jc edit_clip_bad
    call function_close
    jc edit_clip_bad
    call end_line
    jc edit_clip_bad
    pop dx
    push bx
    mov di,word ptr [CODEEND]
    call emit_common_01
    call emit_common_06
    mov dx,FORMSETCHECK
    jmp property_emit_handle
edit_clip_bad:
    pop dx
    jmp flow_fail
edit_text_keyword:
    call selection_keyword
    jc edit_plain_text
    push dx
    call form_equals
    jc edit_clip_bad
    push bx
    call emit_expr_at_end
    jc selection_write_bad
    call end_line
    jc selection_write_bad
    pop bx
    pop dx
    push bx
    call emit_common_06
    mov dx,FORMSETSEL
    jmp property_emit_handle
selection_write_bad:
    pop bx
    pop dx
compact_tail_micro_3751:
    stc
    ret
edit_plain_text:
    mov di,TEXTKW
property_keyword:
    call match_word
    jc compact_tail_micro_3751 ; compact branch to flow_fail
    call form_equals
    jc compact_tail_micro_3751 ; compact branch to flow_fail
    push bx
    call emit_string_at_end
    jc property_bad
    call crush_check_line ; b122 shared exact sequence
    jc property_bad
    ; MOV AX,text / MOV BX,descriptor / CALL shared native helper.
    call emit_str_ax
    mov dx,FORMSETTEXT
property_emit_handle:
    call emit_op_187
    pop ax
    sub ax,TEXTPOOL-DATAPREFIXLEN
    call emit_common_02
    mov ax,dx
    add ax,TEMPLATE+CODEOFF
    call emit_relative_word
    clc
    jmp named_output
property_bad:
    pop bx
    stc
    ret
named_assign:
    pop cx
    pop dx
    pop si
    jmp compile_assignment
named_unwind:
    pop cx
    pop dx
named_bad:
    pop si
    stc
    ret
; Cache source signature in the flow record. Forward calls look up the
; declaration once; no additional symbol arena or emitted signature table.
; BX = procedure record; AX = first parameter (or close parenthesis).
signature_start:
    mov ax,word ptr [bx+4]
    cmp ax,65535
    je signature_search
    clc
    ret
signature_search:
    push bx
    push cx
    push dx
    push si
    push di
    push word ptr [LINESTART]
    mov si,SOURCEBUF
signature_line:
    call next_line
    cmp byte ptr [si],0
    je signature_missing
    mov di,SUBHEAD
    cmp word ptr [bx+6],1
    je signature_keyword
    mov di,FUNHEAD
signature_keyword:
    call try_keyword
    jc signature_skip
    call read_name
    jc signature_skip
    cmp cx,word ptr [bx+2]
    jne signature_skip
    push si
    mov si,dx
    mov di,word ptr [bx]
signature_chars:
    lodsb
    cmp al,byte ptr [di]
    jne signature_diff
    inc di
    loop signature_chars
    pop si
    call function_open
    jc signature_missing
    call skip_horizontal
    mov word ptr [bx+4],si
    mov ax,si
    clc
    jmp signature_return
signature_diff:
    pop si
signature_skip:
    mov al,byte ptr [si]
    or al,al
    jz signature_missing
    cmp al,13
    je signature_line
    cmp al,10
    je signature_line
    inc si
    jmp signature_skip
signature_missing:
    mov word ptr [ERRREASON],UNRESERR
    stc
signature_return:
    pop di
    mov word ptr [LINESTART],di
    pop di
    pop si
    pop dx
    pop cx
    pop bx
    ret

; Shared qualifier parser: AX=0 for value, 8000h for reference.
parameter_mode:
    push di
    mov di,BYREFKW
    call try_keyword
    mov ax,32768
    jnc parameter_mode_done
    mov di,BYVALKW
    call try_keyword
    xor ax,ax
parameter_mode_done:
    pop di
    ret

; Read numeric type, preserving output DI. AX=2 (INTEGER), 4 (LONG).
parameter_type:
    mov bx,ASKW
    call skip_horizontal
    call bool_keyword
    mov ax,2
    jnc parameter_type_ok
    mov bx,LONGKW
    call bool_keyword
    mov ax,4
    jnc parameter_type_ok
    mov bx,SINGLEKW
    call bool_keyword
    mov ax,5
    jnc parameter_type_ok
    mov bx,STRKW
    call bool_keyword
    mov ax,6
    jc parameter_type_bad
parameter_type_ok:
    clc
parameter_type_bad:
    ret

; SI points into the call, BX is its record. Each iteration switches to
; its signature, consumes a parameter, then emits an appropriately sized
; value. Nested calls retain their independent signature cursor on stack.
call_arguments:
    call signature_start
    jc flow_fail
    push word ptr [bx+6]
    push ax
call_args_next:
    pop ax
    push si
    mov si,ax
    call skip_horizontal
    cmp byte ptr [si],41
    je call_args_finish
    call parameter_mode
    push ax
    call read_name
    jc call_args_mode_bad
    call parameter_type
    jc call_args_mode_bad
    pop cx
    or ax,cx
    push ax
    call skip_horizontal
    mov ax,si
    pop cx
    pop si
    push ax
    push cx
    test cx,32768
    jnz call_args_ref
    cmp cx,6
    je call_args_string
    cmp cx,4
    jae call_args_long
    call expression
    jmp call_args_value
call_args_long:
    call typed_expression
    jc call_args_value
    mov bx,sp
    cmp word ptr [bx],5
    jne call_args_convert_long
    call to_single
    jmp call_args_converted
call_args_convert_long:
    call widen_ax
call_args_converted:
    clc
    jmp call_args_value
call_args_string:
    call string_term
    jc call_args_value
    call emit_str_ax
    push ax
    call ensure_dyn_empty
    jc call_args_string_bad
    call emit_op_187
    mov ax,word ptr [DYNEMPTY]
    call emit_word
    mov cx,10 ; clone, AX=owned pointer, DX=allocation length
    call dyn_mode_call
    pop ax
    clc
    jmp call_args_value
call_args_string_bad:
    pop ax
    stc
    jmp call_args_value
call_args_ref:
    call reference_argument
call_args_value:
    pop cx
    jc call_args_error
    cmp cx,4
    jb call_args_word
    cmp cx,6
    ja call_args_word
    mov al,82 ; PUSH DX before low word
    call emit_byte
call_args_word:
    call emit_op_80
    pop bx
    call skip_horizontal
    cmp byte ptr [bx],44
    jne call_args_final
    cmp byte ptr [si],44
    jne call_args_bad
    inc si
    inc bx
    push bx
    jmp call_args_next
call_args_final:
    cmp byte ptr [bx],41
    jne call_args_bad
    push bx
    jmp call_args_next
call_args_finish:
    inc si
    pop dx ; call cursor
    pop bx ; procedure kind
    call clear_numwide
    cmp bx,2
    jne call_args_end
    call parameter_type
    jc call_args_result_bad
    cmp ax,4
    jb call_args_end
    sub ax,3
    mov word ptr [NUMWIDE],ax
call_args_end:
    mov si,dx
    jmp function_close
call_args_result_bad:
    mov si,dx
    jmp proc_arity_bad
call_args_mode_bad:
    pop ax
call_args_sig_bad:
    pop si
    jmp call_args_bad
call_args_error:
    pop ax
call_args_bad:
    pop ax
proc_arity_bad:
    mov word ptr [ERRREASON],ARITYERR
compact_tail_micro_4040:
    stc
    ret

; BYREF actual: writable scalar of exactly the declared type. Generated
; application DS=SS, so both globals and stack locals use a near offset.
reference_argument:
    push cx
    call read_name
    jc ref_argument_bad
    call lookup_name
    jc ref_argument_bad
    pop cx
    mov dx,word ptr [bx+6]
    cmp cx,32774
    je ref_argument_string
    cmp cx,32773
    je ref_argument_single
    cmp cx,32772
    je ref_argument_long
    cmp dx,0
    je ref_argument_static
    cmp dx,65533
    je ref_argument_local
    cmp dx,32765
    je ref_argument_forward
    jmp flow_fail
ref_argument_string:
    cmp dx,32763
    je ref_argument_static
    cmp dx,32759
    je ref_argument_local
    cmp dx,32758
    je ref_argument_forward
    jmp flow_fail
ref_argument_single:
    cmp dx,32762
    je ref_argument_static
    cmp dx,32761
    je ref_argument_local
    cmp dx,32760
    jne compact_tail_micro_4040 ; compact branch to flow_fail
    jmp ref_argument_forward
ref_argument_long:
    cmp dx,32767
    je ref_argument_static
    cmp dx,32766
    je ref_argument_local
    cmp dx,32764
    jne compact_jump_micro_4110 ; compact branch to flow_fail
ref_argument_forward:
    mov bx,34443 ; MOV AX,[BP+disp16]
    jmp ref_argument_frame
ref_argument_local:
    mov bx,34445 ; LEA AX,[BP+disp16]
ref_argument_frame:
    push ax
    mov ax,bx
    call emit_word
    pop ax
    jmp ref_argument_emit
ref_argument_static:
    push ax
    call emit_op_184
    pop ax
ref_argument_emit:
    call emit_word
    clc
    ret
ref_argument_bad:
    pop cx
compact_jump_micro_4110:
    jmp flow_fail

; AX = frame offset, emit MOV BX,[BP+disp16] once for both read/write.
ref_pointer:
    mov bx,40587 ; 8B 9E
    jmp emit_opcode_offset
begin_proc:
    mov di,SUBHEAD
    call try_keyword
    jnc begin_sub
    mov di,FUNHEAD
    call try_keyword
    jc compact_jump_micro_4110 ; compact branch to flow_fail
    mov ax,2
    jmp begin_name
begin_sub:
    mov ax,1
begin_name:
    mov word ptr [PROCKIND],ax
    call read_name
    jc compact_jump_micro_4110 ; compact branch to flow_fail
    mov ax,word ptr [PROCKIND]
    call flow_record
    jc compact_jump_micro_4110 ; compact branch to flow_fail
    mov word ptr [PROCID],bx
    call reset_proc_temps
    push ax
    call crush_frame_clear ; b122 shared exact sequence
    mov word ptr [PROCRET],ax
    pop ax
    call function_open
    jc compact_jump_micro_4110 ; compact branch to flow_fail
    call skip_horizontal
    mov word ptr [bx+4],si
    cmp byte ptr [si],41
    je begin_params_done
begin_param_next:
    call parameter_mode
    push ax
    call declare_name
    jc begin_param_bad
    push bx
    call parameter_type
    pop bx
    jc begin_param_bad
    pop dx
    mov word ptr [bx+6],65533
    cmp ax,6
    jne begin_param_numeric
    mov word ptr [DYNSTRUSED],1
    mov word ptr [bx+6],32759
    mov ax,4
    or dx,dx
    jz begin_param_word
    mov word ptr [bx+6],32758
    jmp begin_ref_width
begin_param_numeric:
    cmp ax,5
    jne begin_param_not_single
    mov word ptr [bx+6],32761
    jmp begin_param_mode
begin_param_not_single:
    cmp ax,4
    jne begin_param_mode
    mov word ptr [bx+6],32766
begin_param_mode:
    or dx,dx
    jz begin_param_word
    mov word ptr [bx+6],32765
    cmp ax,5
    jne begin_ref_not_single
    mov word ptr [bx+6],32760
    jmp begin_ref_width
begin_ref_not_single:
    cmp ax,4
    jne begin_ref_width
    dec word ptr [bx+6]
begin_ref_width:
    mov ax,2 ; DS=SS in native guest, reference is one DGROUP offset
begin_param_word:
    and ax,65534
    mov word ptr [bx+4],ax
    add word ptr [PARAMCOUNT],ax
    inc word ptr [VARCOUNT]
    call skip_horizontal
    cmp byte ptr [si],44
    jne begin_params_done
    inc si
    jmp begin_param_next
begin_param_bad:
    pop ax
compact_jump_micro_4201:
    jmp flow_fail
begin_params_done:
    call function_close
    jc compact_jump_micro_4201 ; compact branch to flow_fail
    ; Last low word is BP+4; each preceding parameter uses its width.
    mov cx,word ptr [VARCOUNT]
    sub cx,word ptr [GLOBALCOUNT]
    jcxz begin_result_type
    call crush_global_slot ; b122 shared exact sequence
    mov ax,word ptr [PARAMCOUNT]
    add ax,4
begin_param_offset:
    sub ax,word ptr [bx+4]
    mov word ptr [bx+4],ax
    sub bx,8
    loop begin_param_offset
begin_result_type:
    cmp word ptr [PROCKIND],2
    jne begin_line
    call parameter_type
    jc compact_jump_micro_4201 ; compact branch to flow_fail
    cmp ax,4
    jb begin_line
    sub ax,3
    mov word ptr [PROCRET],ax
begin_line:
    call end_line
    jc compact_jump_micro_4201 ; compact branch to flow_fail
    mov bx,word ptr [PROCID]
    mov di,word ptr [CODEEND]
    call flow_define
    jc compact_jump_micro_4201 ; compact branch to flow_fail
    cmp word ptr [PROCKIND],2
    je begin_function_frame
    cmp word ptr [PARAMCOUNT],0
    je begin_done
    call enter_sub_frame
    jmp begin_done
begin_function_frame:
    ; Function return is a true stack-local word, not a static global.
    ; Add a temporary symbol visible only in this function body.
    mov dx,word ptr [bx]
    mov cx,word ptr [bx+2]
    call lookup_name
    jnc compact_island_micro_4273 ; compact branch to flow_fail
    cmp bx,word ptr [FLOWEND]
    jb compact_island_micro_4273 ; compact branch to flow_fail
    mov word ptr [bx],dx
    mov word ptr [bx+2],cx
    mov word ptr [bx+4],0
    mov word ptr [bx+6],65534
    inc word ptr [VARCOUNT]
    call enter_sub_frame
    cmp word ptr [PROCRET],3
    je begin_string_return
    call zero_local_word
    mov word ptr [PROCLOCALS],2
    cmp word ptr [PROCRET],0
    je begin_done
    mov word ptr [bx+4],65532
    mov word ptr [bx+6],32766
    cmp word ptr [PROCRET],2
    jne begin_wide_return
    mov word ptr [bx+6],32761
begin_wide_return:
    call zero_local_word
    mov word ptr [PROCLOCALS],4
    jmp begin_done
compact_island_micro_4273:
    jmp flow_fail ; shared distant error exit
begin_string_return:
    mov word ptr [bx+4],65532
    mov word ptr [bx+6],32759
    mov word ptr [PROCLOCALS],4
    call init_local_string
    jc compact_island_micro_4273 ; compact branch to flow_fail
begin_done:
    jmp parse_locals

enter_sub_frame:
    mov al,85 ; PUSH BP
    call emit_byte
    mov ax,58761 ; MOV BP,SP (89 E5)
    call emit_word
    mov word ptr [PROCFRAME],1
    ret
; All owned scalar string locals and BYVAL parameters are released on return.
; A STRING result transfers its allocation to the caller, not to this cleanup.
cleanup_local_strings:
    mov cx,word ptr [VARCOUNT]
    sub cx,word ptr [GLOBALCOUNT]
    jcxz cleanup_strings_done
    call crush_global_slot ; b122 shared exact sequence
cleanup_string_next:
    cmp word ptr [bx+6],32759
    jne cleanup_string_skip
    cmp word ptr [TEMPCLEANPARAMS],0
    je cleanup_string_result_check
    cmp word ptr [bx+4],32768
    jae cleanup_string_skip
cleanup_string_result_check:
    cmp word ptr [PROCKIND],2
    jne cleanup_string_emit
    cmp word ptr [PROCRET],3
    jne cleanup_string_emit
    cmp word ptr [bx+4],65532
    je cleanup_string_skip
cleanup_string_emit:
    push bx
    push cx
    mov ax,word ptr [bx+4]
    mov bx,40589 ; LEA BX,[BP+disp16]
    call emit_opcode_offset
    mov cx,11
    call dyn_mode_call
    pop cx
    pop bx
cleanup_string_skip:
    sub bx,8
    loop cleanup_string_next
cleanup_strings_done:
    ret
leave_sub_frame:
    cmp word ptr [PROCFRAME],0
    je leave_frame_done
    mov ax,60553 ; MOV SP,BP (89 EC)
    call emit_word
    mov al,93 ; POP BP
    call emit_byte
leave_frame_done:
    ret
zero_local_word:
    call emit_common_01
    jmp emit_op_80

; LOCAL scalar words are allocated only at procedure entry, not on a loop
; or branch path. A real native stack frame makes recursive calls independent.
parse_locals:
    call next_line
    push si
    push di
    mov di,LOCALKW
    call try_keyword
    jc locals_done
    call declare_name
    jc locals_bad
    push bx
    call crush_match_integer ; b122 shared exact sequence
    mov cx,65533
    jnc locals_kind
    call crush_match_long ; b122 shared exact sequence
    mov cx,32766
    jnc locals_kind
    call crush_match_single ; b122 shared exact sequence
    mov cx,32761
    jnc locals_kind
    call crush_str_match ; b122 shared exact sequence
    mov cx,32759
    jc locals_kind_bad
locals_kind:
    pop bx
    pop di
    pop ax
    cmp word ptr [PROCFRAME],0
    jne locals_frame_ready
    call enter_sub_frame
locals_frame_ready:
    cmp cx,32759
    je locals_string
    cmp cx,32761
    je locals_wide
    cmp cx,32766
    jne locals_one_word
locals_wide:
    add word ptr [PROCLOCALS],2
    call zero_local_word
locals_one_word:
    add word ptr [PROCLOCALS],2
    call crush_local_slot ; b122 shared exact sequence
    call zero_local_word
    jmp parse_locals
locals_string:
    add word ptr [PROCLOCALS],4
    call crush_local_slot ; b122 shared exact sequence
    call init_local_string
    jc compact_tail_micro_4444 ; compact branch to flow_fail
    jmp parse_locals
; Local string descriptor: pointer at BP-offset, size in next word.
init_local_string:
    push bx
    call ensure_dyn_empty
    pop bx
    jc init_local_done
    call zero_local_word
    call emit_common_05
    call emit_op_80
    clc
init_local_done:
    ret
locals_done:
    pop di
    pop si
    call error_enter_emit
    jc locals_error_enter_bad
    call crush_save_end ; b122 shared exact sequence
    ret
locals_error_enter_bad:
    stc
    ret
locals_kind_bad:
    pop bx
locals_bad:
    pop di
    pop si
compact_tail_micro_4444:
    stc
    ret

; Form mode: reserve the fixed native metadata before global declarations.
; Look ahead only to identify STARTUP FORM; the normal parser still validates
; every declaration and does not accept skipped/unsupported source lines.
scan_form:
    push si
    mov word ptr [FORMMODE],0
scan_form_line:
    call next_line
    cmp byte ptr [si],0
    je scan_form_done
    mov di,STARTFORMKW
    call try_keyword
    jnc scan_form_found
    push si
    mov di,STARTKW
    call match_line
    pop si
    jnc scan_form_done
scan_form_skip:
    lodsb
    cmp al,0
    je scan_form_done
    cmp al,13
    je scan_form_line
    cmp al,10
    je scan_form_line
    jmp scan_form_skip
scan_form_found:
    mov word ptr [FORMMODE],1
    mov cx,FORMDATALEN
    call reserve_text
    jc scan_form_error
    mov si,FORMDATA
    mov di,TEXTPOOL
    mov cx,FORMSTOREDLEN
    ; Keep the source cursor while copying the immutable header.
    ; The original cursor is already saved by scan_form; restart the
    ; lightweight declaration census at the current STARTUP FORM line.
    call copy_bytes
    mov si,word ptr [LINESTART]
    xor dx,dx
scan_child_line:
    call next_line
    cmp byte ptr [si],0
    je scan_child_done
    mov di,SUBHEAD
    call try_keyword
    jnc scan_child_done
    mov di,FUNHEAD
    call try_keyword
    jnc scan_child_done
    mov bx,INSERTTYPES
scan_child_kind:
    mov di,word ptr [bx]
    call try_keyword
    jnc scan_child_found
    add bx,4
    cmp bx,INSERTTYPES+48
    jb scan_child_kind
    jmp scan_child_skip
scan_child_found:
    inc dx
scan_child_skip:
    lodsb
    cmp al,0
    je scan_child_done
    cmp al,13
    je scan_child_line
    cmp al,10
    je scan_child_line
    jmp scan_child_skip
scan_child_done:
    mov word ptr [TEXTPOOL+FCHILDCOUNT-DATAPREFIXLEN],dx
    mov ax,dx
    mov cx,20
    mul cx
    mov cx,ax
    add cx,2 ; zero sentinel even for an empty form
    call reserve_text
    jc scan_form_error
    mov ax,word ptr [TEXTPOOL+FCHILDCOUNT-DATAPREFIXLEN]
    mov cx,18
    mul cx
    add ax,FCHILD+2
    mov word ptr [TEXTPOOL+FOWNERS-DATAPREFIXLEN],ax
scan_form_done:
    pop si
    clc
    ret
scan_form_error:
    pop si
    stc
    ret

; Reuse flow records for normalized names. Kind 4: form/control declaration;
; definition points to its descriptor, no relative patch list is generated.
form_name:
    call read_name
    jc form_bad
    mov ax,4
    call flow_record
    ret
form_bad:
    stc
    ret
compile_form:
    mov di,STARTFORMKW
    call try_keyword
    jc form_bad
    call form_name
    jc form_bad
    mov word ptr [FORMROOTREC],bx
    mov word ptr [bx+8],TEXTPOOL+FROOT-DATAPREFIXLEN
    call end_line
    jc form_bad
    call next_line
    mov di,FORMKW
    call try_keyword
    jc form_bad
    call form_name
    jc form_bad
    cmp bx,word ptr [FORMROOTREC]
    jne form_bad
    mov word ptr [FORMCOUNT],0
    mov word ptr [CURRENTROOT],TEXTPOOL+FROOT-DATAPREFIXLEN
    mov word ptr [PREVIEWROOT],0
    call prop_root_begin
    call prop_name
    call end_line
    jc form_bad
form_begin_root:
    mov ax,word ptr [CURRENTROOT]
    mov word ptr [FORMREC],ax
    mov word ptr [FORMTYPE],0
    mov word ptr [FORMENDKW],END_FORM
    call prop_start
form_properties:
    call next_line
    push si
    mov di,word ptr [FORMENDKW]
    call match_line
    pop si
    jnc form_end_block
    cmp word ptr [FORMENDKW],END_FORM
    jne form_property
    mov di,BUTTONKW
    call try_keyword
    jc form_try_label
    mov dx,FBUTTON
    mov cx,20481 ; WS_CHILD | WS_VISIBLE | WS_TABSTOP
    xor ax,ax
    mov di,END_BUTTON
    jmp form_child
form_try_label:
    mov di,LABELKW
    call try_keyword
    jc form_try_edit
    mov dx,FLABEL
    mov cx,20480
    xor ax,ax
    mov di,END_LABEL
    jmp form_child
form_try_edit:
    mov di,TEXTBOXKW
    call try_keyword
    jc form_try_check
    mov dx,FEDIT
    mov cx,20609 ; child, visible, border, tabstop
    mov ax,128 ; ES_AUTOHSCROLL
    mov di,END_TEXTBOX
    jmp form_child
form_try_check:
    mov di,CHECKBOXKW
    call try_keyword
    jc form_try_radio
    mov di,END_CHECKBOX
    mov ax,2 ; native BS_CHECKBOX, no synthetic auto-toggle
    jmp form_choice
form_try_radio:
    mov di,RADIOKW
    call try_keyword
    jc form_try_drivelist
    mov di,END_RADIO
    mov ax,4 ; native BS_RADIOBUTTON, no synthetic group handling
    jmp form_choice
form_try_drivelist:
    mov di,DRIVELISTKW
    call try_keyword
    jc form_try_dirlist
    mov di,END_DRIVELIST
    mov ax,49152
    jmp form_fs_child
form_try_dirlist:
    mov di,DIRLISTKW
    call try_keyword
    jc form_try_filelist
    mov di,END_DIRLIST
    mov ax,32784
    jmp form_fs_child
form_try_filelist:
    mov di,FILELISTKW
    call try_keyword
    jc form_try_timer
    mov di,END_FILELIST
    xor ax,ax
form_fs_child:
    cmp word ptr [CURRENTROOT],TEXTPOOL+FROOT-DATAPREFIXLEN
    jne compact_jump_micro_4681 ; compact branch to form_bad
    push ax
    push di
    cmp word ptr [FSCLASS],0
    jne form_fs_ready
    mov cx,8 ; LISTBOX + NUL
    call reserve_text
    jc form_fs_bad
    mov word ptr [FSCLASS],ax
    push si
    mov di,ax
    add di,TEXTPOOL-DATAPREFIXLEN
    mov si,LISTCLASS
    mov cx,8
    call copy_bytes
    pop si
form_fs_ready:
    pop di
    pop ax
    mov word ptr [FSCONTROL],ax
    mov dx,word ptr [FSCLASS]
    mov cx,20641 ; child/visible/border/vscroll/tabstop
    mov ax,3 ; LBS_NOTIFY | LBS_SORT
    jmp form_child
form_fs_bad:
    pop di
    pop ax
compact_jump_micro_4681:
    jmp form_bad
form_try_timer:
    mov di,TIMERKW
    call try_keyword
    jc form_try_list
    mov dx,FTIMER
    xor cx,cx
    xor ax,ax
    mov di,END_TIMER
    jmp form_child
form_try_list:
    mov di,LISTBOXKW
    call try_keyword
    jc form_try_scroll
    mov dx,FLIST
    mov cx,20641
    mov ax,1 ; LBS_NOTIFY, unsorted
    mov di,END_LISTBOX
    jmp form_child
form_try_scroll:
    mov di,SCROLLBARKW
    call try_keyword
    jc form_try_picture
    mov dx,FSCROLL
    mov cx,20481
    mov ax,32768 ; compiler/runtime scrollbar marker, native low style 0
    mov di,END_SCROLLBAR
    jmp form_child
form_try_picture:
    mov di,PICTUREBOXKW
    call try_keyword
    jc form_try_menu
    mov dx,FPICT
    mov cx,20608 ; child, visible, border
    xor ax,ax
    mov di,END_PICTUREBOX
    jmp form_child
form_try_menu:
    mov di,MENUKEY
    call try_keyword
    jc form_property
    cmp word ptr [CURRENTROOT],TEXTPOOL+FROOT-DATAPREFIXLEN
    jne compact_jump_micro_4681 ; compact branch to form_bad
    call prop_end
    call compile_menu
    jc compact_jump_micro_4703 ; compact branch to form_bad
    jmp form_properties
form_choice:
    mov dx,FBUTTON
    mov cx,20481
form_child:
    call prop_end
    push ax
    mov ax,word ptr [FORMCOUNT]
    cmp ax,word ptr [TEXTPOOL+FCHILDCOUNT-DATAPREFIXLEN]
    pop ax
    jb form_room
    mov word ptr [ERRREASON],CONTROLERR
compact_jump_micro_4703:
    jmp form_bad
form_room:
    mov word ptr [FORMENDKW],di
    push dx
    push cx
    push ax
    call form_name
    jc form_child_bad
    cmp word ptr [bx+8],0
    jne form_child_bad
    push bx
    call prop_child_range
    pop bx
    call prop_name
    mov ax,word ptr [FORMCOUNT]
    mov dx,18
    mul dx
    add ax,TEXTPOOL+FCHILD-DATAPREFIXLEN
    mov word ptr [bx+8],ax
    mov word ptr [FORMREC],ax
    mov word ptr [EDITFLAGS],0
    mov bx,ax
    pop ax
    pop cx
    pop dx
    mov word ptr [bx],dx
    mov word ptr [bx+2],cx
    mov word ptr [bx+4],ax
    mov word ptr [bx+6],FEMPTY
    mov word ptr [bx+8],8
    mov word ptr [bx+10],8
    mov word ptr [bx+12],80
    mov word ptr [bx+14],20
    mov ax,word ptr [FORMCOUNT]
    shl ax,1
    push bx
    mov bx,ax
    mov word ptr [FSDECL+bx],0 ; optional startup literal
    mov word ptr [FSFLAGS+bx],65535 ; not a filesystem list
    push dx
    mov dx,word ptr [CURRENTROOT]
    sub dx,TEXTPOOL-DATAPREFIXLEN
    add bx,word ptr [TEXTPOOL+FOWNERS-DATAPREFIXLEN]
    mov word ptr [TEXTPOOL-DATAPREFIXLEN+bx],dx
    pop dx
    pop bx
    cmp dx,FTIMER
    jne form_child_not_timer
    mov word ptr [bx+8],1000
    mov word ptr [bx+10],1
    jmp form_child_done
form_child_not_timer:
    cmp dx,FLIST
    jne form_child_not_list
    push bx
    mov cx,4
    call reserve_text
    pop bx
    jc form_bad
    mov word ptr [bx+6],ax
    add ax,TEXTPOOL-DATAPREFIXLEN
    mov bx,ax
    mov word ptr [bx],65535 ; initial selection
    mov word ptr [bx+2],FEMPTY ; seed
    jmp form_child_done
form_child_not_list:
    cmp dx,FSCROLL
    jne form_child_not_scroll
    push bx
    mov cx,8
    call reserve_text
    pop bx
    jc form_bad
    mov word ptr [bx+6],ax
    add ax,TEXTPOOL-DATAPREFIXLEN
    mov bx,ax
    mov word ptr [bx],100 ; maximum
    mov word ptr [bx+4],1 ; small change
    mov word ptr [bx+6],10 ; large change
    jmp form_child_done
form_child_not_scroll:
    cmp dx,FPICT
    jne form_child_not_picture
    mov word ptr [PICBASE],1 ; declaration requests optional runtime
    mov word ptr [bx+14],60
    push bx
    mov cx,8
    call reserve_text
    pop bx
    jc form_bad
    mov word ptr [bx+6],ax
    mov bx,ax
    mov word ptr [bx+TEXTPOOL-DATAPREFIXLEN+6],FEMPTY
    jmp form_child_done
form_child_not_picture:
    cmp dx,word ptr [FSCLASS]
    jne form_child_done
    push bx
    mov bx,ax
    mov ax,word ptr [FSCONTROL]
    mov word ptr [FSFLAGS+bx],ax
    pop bx
    push bx
    mov cx,4
    cmp word ptr [FORMENDKW],END_DRIVELIST
    je fs_spec_reserve
    mov cx,83
fs_spec_reserve:
    call reserve_text
    pop bx
    jc compact_jump_micro_4788 ; compact branch to form_bad
    mov word ptr [bx+6],ax ; native list caption ignored, retains spec
    push si
    mov di,ax
    add di,TEXTPOOL-DATAPREFIXLEN
    mov si,ALLPAT
    mov cx,4
    call copy_bytes
    cmp word ptr [FORMENDKW],END_DRIVELIST
    je fs_spec_done
    mov ax,word ptr [FSCONTROL]
    mov word ptr [di+9],ax
fs_spec_done:
    pop si
form_child_done:
    inc word ptr [FORMCOUNT]
    call end_line
    jc compact_jump_micro_4788 ; compact branch to form_bad
    call prop_start
    jmp form_properties
form_child_bad:
    pop ax
    pop cx
    pop dx
compact_jump_micro_4788:
    jmp form_bad
form_end_block:
    call prop_end
    mov di,word ptr [FORMENDKW]
    call match_line
    jc compact_jump_micro_4788 ; compact branch to form_bad
    cmp word ptr [FORMENDKW],END_FORM
    je form_end_root
    ; Normalize native EDIT styles after all declarations, independent of order.
    call crush_check_formedit ; b122 shared exact sequence
    jne form_end_child
    mov ax,word ptr [EDITFLAGS]
    test al,16
    jz edit_hide_ok
    or word ptr [bx+4],256 ; ES_NOHIDESEL
edit_hide_ok:
    and ax,15
    test al,1
    jnz edit_multi
    or ax,ax
    jnz compact_jump_micro_4788 ; compact branch to form_bad
    jmp form_end_child
edit_multi:
    and word ptr [bx+4],256 ; retain only ES_NOHIDESEL
    or word ptr [bx+4],68 ; ES_MULTILINE | ES_AUTOVSCROLL
    test al,12 ; HScroll or explicit non-wrapping
    jz edit_wrap
    or word ptr [bx+4],128
edit_wrap:
    test al,2
    jz edit_no_v
    or word ptr [bx+2],32 ; WS_VSCROLL
edit_no_v:
    test al,4
    jz form_end_child
    or word ptr [bx+2],16 ; WS_HSCROLL
form_end_child:
    ; Explicit EDIT limit uses a private two-word caption/limit record.
    call crush_check_formedit ; b122 shared exact sequence
    jne edit_max_done
    mov dx,word ptr [bx+16]
    or dx,dx
    jz edit_max_done
    push bx
    push dx
    mov cx,4
    call reserve_text
    pop dx
    pop bx
    jc edit_max_bad
    mov word ptr [bx+16],0
    mov cx,word ptr [bx+6]
    mov word ptr [bx+6],ax
    or word ptr [bx+4],32768
    mov bx,ax
    add bx,TEXTPOOL-DATAPREFIXLEN
    mov word ptr [bx],cx
    mov word ptr [bx+2],dx
edit_max_done:
    call prop_root_range
    mov ax,word ptr [CURRENTROOT]
    mov word ptr [FORMREC],ax
    mov word ptr [FORMENDKW],END_FORM
    jmp form_properties
form_end_root:
    call prop_form_end
    ; If SystemMenu is absent, native min/max boxes are not applicable.
    mov bx,word ptr [CURRENTROOT]
    mov ax,word ptr [bx+2]
    ; Style and Owner are validated together, independently of declaration order.
    cmp bx,TEXTPOOL+FROOT-DATAPREFIXLEN
    je form_main_chrome
    mov dx,word ptr [FORMTYPE]
    or dx,dx
    jz form_unowned
    cmp word ptr [bx+18],FROOT
    jne compact_island_micro_4847 ; compact branch to form_bad
    and ax,16383
    or ax,dx
    mov word ptr [bx+2],ax
    jmp form_main_chrome
compact_island_micro_4847:
    jmp form_bad ; shared distant error exit
form_unowned:
    cmp word ptr [bx+18],0
    jne compact_island_micro_4847 ; compact branch to form_bad
form_main_chrome:
    test al,8
    jnz form_chrome_ok
    and word ptr [bx+2],65532
form_chrome_ok:
    ; Additional roots are parsed before emitting the shared runtime.
    call next_line
    mov di,FORMKW
    call try_keyword
    jc form_emit_runtime
    call form_name
    jc compact_island_micro_4847 ; compact branch to form_bad
    cmp word ptr [bx+8],0
    jne compact_island_micro_4847 ; compact branch to form_bad
    push bx
    mov cx,34
    call reserve_text
    jc form_aux_bad
    pop bx
    mov word ptr [AUXSYMBOL],bx
    mov di,ax
    add di,TEXTPOOL-DATAPREFIXLEN
    mov word ptr [bx+8],di
    mov bx,word ptr [CURRENTROOT]
    cmp bx,TEXTPOOL+FROOT-DATAPREFIXLEN
    jne form_aux_link
    mov word ptr [TEXTPOOL+FEXTRA-DATAPREFIXLEN],ax
    jmp form_aux_init
form_aux_link:
    mov word ptr [bx+20],ax
form_aux_init:
    mov word ptr [CURRENTROOT],di
    push si
    mov si,FORMDATA+FROOT-DATAPREFIXLEN
    mov cx,15
    call copy_bytes
    pop si
    mov bx,word ptr [CURRENTROOT]
    and word ptr [bx+2],61439 ; auxiliary forms hidden by default
    inc word ptr [TEXTPOOL+FEXCOUNT-DATAPREFIXLEN]
    mov word ptr [bx+26],16974 ; NB
    mov word ptr [bx+28],28486 ; Fo
    mov word ptr [bx+30],28018 ; rm
    mov ax,word ptr [TEXTPOOL+FEXCOUNT-DATAPREFIXLEN]
    add al,48
    cmp al,58
    jb form_aux_class
    add al,7
form_aux_class:
    mov word ptr [bx+32],ax
    ; Find the original symbol record for this auxiliary root.
    mov bx,word ptr [AUXSYMBOL]
    call prop_root_begin
    call prop_name
    call end_line
    jc compact_jump_micro_4910 ; compact branch to form_bad
    jmp form_begin_root
form_aux_bad:
    pop bx
compact_jump_micro_4910:
    jmp form_bad
form_emit_runtime:
    cmp byte ptr [PREVIEWMODE],0
    jne prop_finish_parse
    mov ax,word ptr [FORMCOUNT]
    mov word ptr [TEXTPOOL+FCHILDCOUNT-DATAPREFIXLEN],ax
    mov di,word ptr [CODEEND]
    push si
    mov si,FORMBYTES
    mov cx,FORMRTLEN
    call emit_raw_fragment
    pop si
    mov word ptr [CODEEND],di
    cmp word ptr [PICBASE],0
    je form_no_picture
    call install_picture
    jc compact_jump_micro_4910
form_no_picture:
    cmp word ptr [FSCLASS],0
    je form_root_done
    call install_fs
    jc compact_jump_micro_4910 ; compact branch to form_bad
form_root_done:
    clc
    ret
; Install the optional PICTUREBOX fragment immediately after FORMRT.
install_picture:
    cmp di,TEMPLATE+CODEOFF+CODECAP-PICLEN-1
    ja picture_install_full
    mov word ptr [PICBASE],di
    push si
    mov si,offset picrt_blob
    mov cx,PICLEN
    call emit_packed_code
    pop si
    mov word ptr [CODEEND],di
    mov bx,TEMPLATE+CODEOFF+FORMPICHOOK
    mov ax,word ptr [PICBASE]
    call crush_patch_ax
    mov bx,word ptr [PICBASE]
    add bx,PICBACK
    mov ax,TEMPLATE+CODEOFF+FORMPICNATIVE
    call crush_patch_ax
    mov bx,word ptr [PICBASE]
    mov ax,bx
    sub ax,TEMPLATE+CODEOFF-PICWND
    mov word ptr [bx+PICPROCPATCH],ax
    clc
    ret
picture_install_full:
    mov word ptr [ERRREASON],CODEERR
    stc
    ret
; Optional native file-list helper and Load trampoline. No runtime bytes
; or relocations are emitted for programs without filesystem controls.
install_fs:
    mov word ptr [FSBASE],di
    ; Replace only the six-byte notification gate on filesystem forms.
    mov bx,TEMPLATE+CODEOFF+FORMNOTIFY
    mov byte ptr [bx],233
    mov ax,di
    add ax,FSNOTIFY
    sub ax,bx
    sub ax,3
    mov word ptr [bx+1],ax
    mov word ptr [bx+3],37008 ; NOP NOP
    mov byte ptr [bx+5],144
    push si
    mov si,FSBYTES
    mov cx,FSLEN
    call emit_fragment
    pop si
    mov bx,word ptr [FSBASE]
    add bx,FSNOTIFYBACK
    mov ax,TEMPLATE+CODEOFF+FORMNOTIFY+6
    call crush_patch_ax
    mov bx,word ptr [FSBASE]
    add bx,FSNOTIFYDEFAULT
    mov ax,TEMPLATE+CODEOFF+FORMDEFAULT
    call crush_patch_ax
    mov ax,di
    sub ax,TEMPLATE+CODEOFF
    mov word ptr [TEXTPOOL+FROOT-DATAPREFIXLEN+16],ax
    mov bx,TEXTPOOL+FCHILD-DATAPREFIXLEN
    xor cx,cx
fs_init_loop:
    cmp cx,word ptr [FORMCOUNT]
    jae fs_init_done
    call crush_check_fs ; b122 shared exact sequence
    jne fs_init_next
    push cx
    push bx
    call emit_fs_refresh
    pop bx
    pop cx
    ; Apply declared defaults after initial population. Invalid/unavailable
    ; defaults retain the initial list and its current directory.
    push cx
    push bx
    mov bx,cx
    shl bx,1
    mov ax,word ptr [FSDECL+bx]
    or ax,ax
    jz fs_init_decl_done
    cmp word ptr [FSFLAGS+bx],49152
    jne fs_init_path
    push ax
    call install_fsm
    pop ax
    mov dx,word ptr [FSMBASE]
    add dx,FSMDRIVE
    jmp fs_init_emit
fs_init_path:
    mov dx,word ptr [FSBASE]
    add dx,FSPATHWRITE
fs_init_emit:
    push dx
    call emit_imm_184
    call emit_op_187
    pop dx
    pop bx
    push bx
    push dx
    mov ax,bx
    sub ax,TEXTPOOL-DATAPREFIXLEN
    call emit_common_02
    pop ax
    call emit_relative_word
fs_init_decl_done:
    pop bx
    pop cx
fs_init_next:
    add bx,18
    inc cx
    jmp fs_init_loop
fs_init_done:
    mov al,233 ; optional user Load runs after lists are populated
    call emit_byte
    mov word ptr [FSLOADPATCH],di
    call emit_common_09
    call emit_op_195
    call crush_save_end ; b122 shared exact sequence
    ret
; BX=host descriptor, CX=zero-based child index, DI=output cursor.
; Emit calls to the same native enumeration helper used by the IDE.
emit_fs_refresh:
    push cx
    push bx
    mov al,187 ; MOV BX, FHWND indirect via 8B 1E
    mov ax,7819
    call emit_word
    mov ax,FHWND
    call emit_word
    call emit_op_186
    pop bx
    mov ax,word ptr [bx+6]
    call emit_word
    pop cx
    push cx
    call emit_op_185
    mov ax,cx
    inc ax
    call emit_word
    call emit_op_190
    call emit_common_09
    pop bx
    shl bx,1
    call emit_op_184
    mov ax,word ptr [FSFLAGS+bx]
    call emit_common_02
    mov ax,word ptr [FSBASE]
    call emit_relative_word
    clc
    ret
form_property:
    cmp word ptr [FORMENDKW],END_TIMER
    jne form_window_property
    mov di,INTERVALKW
    call form_try_property
    jc form_timer_enabled
    call form_equals
    jc form_timer_bad
    call read_decimal
    jc form_timer_bad
    cmp bx,55
    jb form_timer_bad
    cmp bx,32767
    ja form_timer_bad
    mov ax,bx
    mov dx,8
    jmp form_store_num
form_timer_enabled:
    mov di,ENABLEDKW
    call form_try_property
    jc form_timer_bad
    call form_equals
    jc form_timer_bad
    call form_bool_value
    jc form_timer_bad
    mov dx,10
    jmp form_store_num
form_timer_bad:
    jmp form_bad
form_window_property:
    cmp word ptr [FORMENDKW],END_PICTUREBOX
    jne form_other_window_property
    mov di,PICTUREKW
    call form_try_property
    jc form_standard_property
    call form_equals
    jc form_timer_bad
    cmp byte ptr [si],34
    jne form_timer_bad
    call string_literal
    jc form_timer_bad
    call crush_get_form_rec ; b122 shared exact sequence
    mov word ptr [bx+TEXTPOOL-DATAPREFIXLEN+6],ax
    jmp form_prop_end
form_other_window_property:
    cmp word ptr [FORMENDKW],END_SCROLLBAR
    je form_scroll_declaration
    cmp word ptr [FORMENDKW],END_LISTBOX
    jne form_standard_property
    mov di,ITEMSKW
    call form_try_property
    jc form_list_value
    call form_equals
    jc form_timer_bad
    cmp byte ptr [si],34
    jne form_timer_bad
    call string_literal
    jc form_timer_bad
    call crush_get_form_rec ; b122 shared exact sequence
    mov word ptr [bx+TEXTPOOL-DATAPREFIXLEN+2],ax
    jmp form_prop_end
form_list_value:
    call try_value_property
    jc form_list_sorted
    call form_equals
    jc form_timer_bad
    cmp byte ptr [si],45
    jne form_list_value_positive
    inc si
    cmp byte ptr [si],49
    jne form_timer_bad
    inc si
    mov bx,65535
    jmp form_list_value_store
form_list_value_positive:
    call read_decimal
    jc form_timer_bad
    cmp bx,32767
    ja form_timer_bad
form_list_value_store:
    mov ax,bx
    call crush_get_form_rec ; b122 shared exact sequence
    mov word ptr [bx+TEXTPOOL-DATAPREFIXLEN],ax
    jmp form_prop_end
form_list_sorted:
    mov di,SORTEDKW
    mov dx,2
    call form_try_property
    jnc form_list_style
    mov di,MULTISELECTKW
    mov dx,8
    call form_try_property
    jc form_standard_property
form_list_style:
    push dx
    call form_equals
    jc form_number_bad
    call form_bool_value
    jc form_number_bad
    pop dx
    mov bx,word ptr [FORMREC]
    or ax,ax
    jz form_list_style_clear
    or word ptr [bx+4],dx
    jmp form_prop_end
form_list_style_clear:
    not dx
    and word ptr [bx+4],dx
    jmp form_prop_end
form_scroll_declaration:
    mov di,ORIENTKW
    call form_try_property
    jc form_scroll_number
    call form_equals
    jc form_timer_bad
    mov di,HORIZONTALKW
    call form_try_property
    jnc form_scroll_horizontal
    mov di,VERTICALKW
    call form_try_property
    jc form_timer_bad
    mov ax,1
    jmp form_scroll_orientation
form_scroll_horizontal:
    xor ax,ax
form_scroll_orientation:
    mov bx,word ptr [FORMREC]
    and word ptr [bx+4],65534
    or word ptr [bx+4],ax
    jmp form_prop_end
form_scroll_number:
    call scroll_keyword
    jnc form_scroll_literal
    mov dx,4
    mov di,SMALLCHANGEKW
    call form_try_property
    jnc form_scroll_literal
    mov dx,6
    mov di,LARGECHANGEKW
    call form_try_property
    jc form_standard_property
form_scroll_literal:
    push dx
    call form_equals
    jc form_number_bad
    call read_decimal
    jc form_number_bad
    pop dx
    cmp bx,32767
    ja form_timer_bad
    cmp dx,4
    jb form_scroll_store
    cmp bx,1
    jb form_timer_bad
    cmp bx,255
    ja form_timer_bad
form_scroll_store:
    mov ax,bx
    call crush_get_form_rec ; b122 shared exact sequence
    add bx,dx
    mov word ptr [bx+TEXTPOOL-DATAPREFIXLEN],ax
    jmp form_prop_end
form_standard_property:
    call prop_root_check
    push si
    mov di,CAPTIONKW
    call match_word
    pop bx
    jc form_prop_text
    mov bx,word ptr [FORMREC]
    cmp word ptr [bx],FPICT
    je compact_island_micro_5100
    cmp word ptr [bx],FSCROLL
    je compact_island_micro_5100
    cmp word ptr [bx],FLIST
    je compact_island_micro_5100
    cmp word ptr [bx],FEDIT
    je compact_island_micro_5100 ; compact branch to form_bad
    call crush_check_fs ; b122 shared exact sequence
    je compact_island_micro_5100 ; compact branch to form_bad
    jmp form_prop_string
form_prop_text:
    mov si,bx
    mov di,TEXTKW
    call match_word
    jc form_prop_number
    call crush_check_formedit ; b122 shared exact sequence
    jne compact_island_micro_5100 ; compact branch to form_bad
form_prop_string:
    call form_equals
    jc compact_island_micro_5100 ; compact branch to form_bad
    cmp byte ptr [si],34
    jne compact_island_micro_5100 ; compact branch to form_bad
form_prop_string_literal:
    call string_literal
    jc compact_island_micro_5100 ; compact branch to form_bad
    mov bx,word ptr [FORMREC]
    mov word ptr [bx+6],ax
    jmp form_prop_end
compact_island_micro_5100:
    jmp form_bad ; shared distant error exit
form_prop_number:
    ; Rewind to start of this property (TEXT mismatch may consume chars).
    mov si,bx
    mov di,STYLEKW
    call form_try_property
    jnc form_decl_style
    mov di,OWNERKW
    call form_try_property
    jnc form_decl_owner
    mov di,PATTERNKW
    call form_try_property
    jc form_decl_fs
    cmp word ptr [FORMENDKW],END_FILELIST
    jne compact_jump_micro_5139 ; compact branch to form_bad
    call form_equals
    jc compact_jump_micro_5139 ; compact branch to form_bad
    cmp byte ptr [si],34
    jne compact_jump_micro_5139 ; compact branch to form_bad
    push si
    inc si
    xor cx,cx
form_pattern_scan:
    lodsb
    cmp al,34
    je form_pattern_end
    cmp al,32
    jbe form_pattern_bad
    cmp al,92
    je form_pattern_bad
    cmp al,47
    je form_pattern_bad
    cmp al,58
    je form_pattern_bad
    inc cx
    cmp cx,12
    jbe form_pattern_scan
form_pattern_bad:
    pop si
compact_jump_micro_5139:
    jmp form_bad
form_pattern_end:
    pop si
    or cx,cx
    jz compact_jump_micro_5139 ; compact branch to form_bad
    ; Copy the validated literal into the persistent file-list pattern.
    mov bx,word ptr [FORMREC]
    mov di,word ptr [bx+6]
    add di,TEXTPOOL-DATAPREFIXLEN
    inc si
    push cx
    call copy_bytes
    mov byte ptr [di],0
    pop cx
    inc si ; closing quote
    jmp form_prop_end
form_decl_fs:
    mov di,DRIVEKW
    call form_try_property
    jc form_decl_path
    cmp word ptr [FORMENDKW],END_DRIVELIST
    jne compact_jump_micro_5139 ; compact branch to form_bad
    jmp form_decl_literal
form_decl_path:
    mov di,FSPATHKW
    call form_try_property
    jc form_common_number
    cmp word ptr [FORMENDKW],END_DIRLIST
    je form_decl_literal
    cmp word ptr [FORMENDKW],END_FILELIST
    jne compact_jump_micro_5139 ; compact branch to form_bad
form_decl_literal:
    call form_equals
    jc compact_jump_micro_5139 ; compact branch to form_bad
    cmp byte ptr [si],34
    jne compact_jump_micro_5216 ; compact branch to form_bad
    call string_literal
    jc compact_jump_micro_5216 ; compact branch to form_bad
    mov di,ax
    add di,TEXTPOOL-DATAPREFIXLEN
    push ax
    mov al,byte ptr [di]
    and al,223
    cmp al,65
    jb form_decl_bad
    cmp al,90
    ja form_decl_bad
    cmp byte ptr [di+1],58
    jne form_decl_bad
    cmp word ptr [FORMENDKW],END_DRIVELIST
    jne form_decl_abs
    cmp byte ptr [di+2],0
    jne form_decl_bad
    jmp form_decl_store
form_decl_abs:
    cmp byte ptr [di+2],92
    jne form_decl_bad
    add di,3
    mov cx,64
form_decl_scan:
    mov al,byte ptr [di]
    inc di
    or al,al
    jz form_decl_store
    cmp al,32
    jbe form_decl_bad
    cmp al,42
    je form_decl_bad
    cmp al,63
    je form_decl_bad
    cmp al,47
    je form_decl_bad
    cmp al,58
    je form_decl_bad
    loop form_decl_scan
form_decl_bad:
    pop ax
compact_jump_micro_5216:
    jmp form_bad
form_decl_store:
    pop ax
    mov bx,word ptr [FORMCOUNT]
    dec bx
    shl bx,1
    mov word ptr [FSDECL+bx],ax
    jmp form_prop_end
form_common_number:
    call try_value_property
    jc form_geometry_declaration
    mov bx,word ptr [FORMREC]
    cmp word ptr [bx],FBUTTON
    jne form_bad
    test byte ptr [bx+4],6 ; CHECKBOX or RADIO only
    jz form_bad
    call form_equals
    jc form_bad
    call form_bool_value
    jnc form_initial_check
    call read_decimal
    jc form_bad
    cmp bx,1
    ja form_bad
    mov ax,bx
form_initial_check:
    mov bx,word ptr [FORMREC]
    and word ptr [bx+4],16383
    or ax,ax
    jz form_prop_end
    or word ptr [bx+4],32768 ; compiler-only initial checked flag
    cmp word ptr [WIN3PROFILE],0
    je form_prop_end
    or word ptr [bx+4],16384 ; target-specific BM_SETCHECK
    jmp form_prop_end
form_geometry_declaration:
    call geometry_keyword
    jnc form_number
    ; Common native window styles; BOOL parser shared with EDIT styles.
    mov di,VISIBLEKW
    mov dx,4096
    call form_try_property
    jnc form_style_bool
    mov di,ENABLEDKW
    mov dx,2048
    call form_try_property
    jnc form_style_bool
    mov di,TABSTOPKW
    mov dx,1
    call form_try_property
    jnc form_tabstop
    mov di,BACKCOLORKW
    call form_try_property
    jnc form_backcolor
    mov di,RESIZABLEKW
    mov dx,4
    call form_try_property
    jnc form_root_style
    mov di,SYSTEMMENUKW
    mov dx,8
    call form_try_property
    jnc form_root_style
    mov di,MINBUTTONKW
    mov dx,2
    call form_try_property
    jnc form_root_style
    mov di,MAXBUTTONKW
    mov dx,1
    call form_try_property
    jnc form_root_style
    call crush_check_formedit ; b122 shared exact sequence
    jne form_bad
    mov di,MAXLENGTHKW
    call form_try_property
    jc edit_decl_styles
    call form_equals
    jc edit_max_bad
    call read_decimal
    jc edit_max_bad
    cmp bx,1
    jb edit_max_bad
    cmp bx,32767
    ja edit_max_bad
    mov ax,bx
    mov bx,word ptr [FORMREC]
    mov word ptr [bx+16],ax
    jmp form_prop_end
edit_max_bad:
    jmp form_bad
edit_decl_styles:
    mov di,MULTILINEKW
    mov dx,1
    call form_try_property
    jnc edit_boolean
    mov di,VSCROLLKW
    mov dx,2
    call form_try_property
    jnc edit_boolean
    mov di,HSCROLLKW
    mov dx,4
    call form_try_property
    jnc edit_boolean
    mov di,WORDWRAPKW
    mov dx,8
    call form_try_property
    jnc edit_boolean
    mov di,NOHIDESELKW
    mov dx,16
    call form_try_property
    jc compact_island_micro_5325 ; compact branch to form_bad
    jmp edit_boolean
form_decl_style:
    mov bx,word ptr [FORMREC]
    cmp word ptr [bx],FCLASS
    jne compact_island_micro_5325 ; compact branch to form_bad
    call form_equals
    jc compact_island_micro_5325 ; compact branch to form_bad
    xor dx,dx
    mov di,WINDOWKW
    call form_try_property
    jnc form_style_store
    mov dx,32768
    mov di,DIALOGSTYLEKW
    call form_try_property
    jnc form_style_store
    mov di,POPUPKW
    call form_try_property
    jnc form_style_store
    mov dx,16384
    mov di,CHILDSTYLEKW
    call form_try_property
    jc compact_island_micro_5325 ; compact branch to form_bad
form_style_store:
    or dx,dx
    jz form_style_type_ok
    cmp word ptr [CURRENTROOT],TEXTPOOL+FROOT-DATAPREFIXLEN
    je compact_island_micro_5325 ; compact branch to form_bad
form_style_type_ok:
    mov word ptr [FORMTYPE],dx
    jmp form_prop_end
compact_island_micro_5325:
    jmp form_bad ; shared distant error exit
form_decl_owner:
    mov bx,word ptr [FORMREC]
    cmp word ptr [bx],FCLASS
    jne compact_island_micro_5325 ; compact branch to form_bad
    cmp bx,TEXTPOOL+FROOT-DATAPREFIXLEN
    je compact_island_micro_5325 ; compact branch to form_bad
    call form_equals
    jc compact_island_micro_5325 ; compact branch to form_bad
    call form_name
    jc compact_island_micro_5325 ; compact branch to form_bad
    cmp bx,word ptr [FORMROOTREC]
    jne compact_island_micro_5325 ; compact branch to form_bad
    mov bx,word ptr [FORMREC]
    mov word ptr [bx+18],FROOT
    jmp form_prop_end
form_root_style:
    mov bx,word ptr [FORMREC]
    cmp word ptr [bx],FCLASS
    jne compact_island_micro_5325 ; compact branch to form_bad
    jmp form_style_bool
form_tabstop:
    mov bx,word ptr [FORMREC]
    cmp word ptr [bx],FCLASS
    je compact_island_micro_5325 ; compact branch to form_bad
    cmp word ptr [bx],FLABEL
    je compact_island_micro_5325 ; compact branch to form_bad
form_style_bool:
    push dx
    call form_equals
    jc form_number_bad
    call form_bool_value
    jc form_number_bad
    pop dx
    cmp dx,2048 ; WS_DISABLED is inverse of Enabled
    jne form_style_normal
    xor ax,1
form_style_normal:
    mov bx,word ptr [FORMREC]
    or ax,ax
    jz form_style_clear
    or word ptr [bx+2],dx
    jmp form_prop_end
form_style_clear:
    not dx
    and word ptr [bx+2],dx
    jmp form_prop_end
; Declaration-only native FORM background brush; DEFAULT or literal RGB.
; No owner-drawn control or shared-system-brush mutation.
form_backcolor:
    mov bx,word ptr [FORMREC]
    cmp word ptr [bx],FCLASS
    jne compact_island_micro_5398 ; compact branch to form_bad
    call form_equals
    jc compact_island_micro_5398 ; compact branch to form_bad
    mov bx,word ptr [FORMREC]
    mov dx,TEXTPOOL+FBACK-DATAPREFIXLEN
    cmp bx,TEXTPOOL+FROOT-DATAPREFIXLEN
    je form_color_address
    mov dx,bx
    add dx,22
form_color_address:
    mov di,DEFAULTKW
    call form_try_property
    mov di,dx
    jc form_rgb
    mov word ptr [di],0
    mov word ptr [di+2],0
    jmp form_prop_end
form_rgb:
    call parse_literal_rgb
    jc compact_island_micro_5398 ; compact branch to form_bad
    mov byte ptr [di],1 ; explicit RGB marker, not part of COLORREF
    jmp form_prop_end
compact_island_micro_5398:
    jmp form_bad ; shared distant error exit
; DI=three-byte destination. Shared literal RGB parser for background/pen.
parse_literal_rgb:
    push di
    mov di,RGBKW
    call form_try_property
    pop di
    jc compact_island_micro_5398 ; compact branch to form_bad
    call function_open
    jc compact_island_micro_5398 ; compact branch to form_bad
    mov cx,3
form_rgb_part:
    call skip_horizontal
    call read_decimal
    jc compact_island_micro_5398 ; compact branch to form_bad
    cmp bx,255
    ja compact_island_micro_5398 ; compact branch to form_bad
    mov byte ptr [di],bl
    inc di
    dec cx
    jz form_rgb_end
    call instr_comma
    jc compact_island_micro_5398 ; compact branch to form_bad
    jmp form_rgb_part
form_rgb_end:
    call function_close
    ret
form_bool_value:
    mov di,TRUEKW
    call form_try_property
    jc form_bool_false
    mov ax,1
    clc
    ret
form_bool_false:
    mov di,FALSEKW
    call form_try_property
    jc form_bool_done
    xor ax,ax
form_bool_done:
    ret
edit_boolean:
    push dx
    call form_equals
    jc form_number_bad
    call form_bool_value
    jc form_number_bad
    pop dx
    cmp dx,8
    jne edit_bool_normal
    xor ax,1 ; WordWrap=FALSE sets no-wrap bit
edit_bool_normal:
    or ax,ax
    jz edit_clear
    or word ptr [EDITFLAGS],dx
    jmp form_prop_end
edit_clear:
    not dx
    and word ptr [EDITFLAGS],dx
    jmp form_prop_end
form_number:
    push dx
    call form_equals
    jc form_number_bad
    push cx
    push si
    call read_decimal
    pop cx
    jnc form_number_read
    pop cx
    jmp form_number_bad
form_number_read:
    cmp bx,32767
    jbe form_number_valid
    pop cx
    jmp form_number_bad
form_number_valid:
    mov ax,bx
    ; CX holds the literal start; recover property selector and saved CX.
    pop bx
    pop dx
    push bx
    call drag_record_number
    pop cx
    cmp dx,12
    jb form_store_num
    or ax,ax
    jz compact_tail_micro_5517 ; compact branch to form_bad
form_store_num:
    mov bx,word ptr [FORMREC]
    add bx,dx
    mov word ptr [bx],ax
form_prop_end:
    call end_line
    jc compact_tail_micro_5517 ; compact branch to form_bad
    jmp form_properties
form_number_bad:
    pop dx
    jmp form_bad
; Recognize both selection member names, leaving DX as selector.
scroll_keyword:
    mov di,MAXIMUMKW
    xor dx,dx
    call form_try_property
    jnc geometry_keyword_done
    mov di,VALUEKW
    mov dx,2
    jmp form_try_property
timer_keyword:
    mov di,INTERVALKW
    mov dx,8
    call form_try_property
    jnc geometry_keyword_done
    mov di,ENABLEDKW
    mov dx,10
    jmp form_try_property
geometry_keyword:
    mov di,LEFTKW
    mov dx,8
    call form_try_property
    jnc geometry_keyword_done
    mov di,TOPKW
    add dx,2
    call form_try_property
    jnc geometry_keyword_done
    mov di,WIDTHKW
    add dx,2
    call form_try_property
    jnc geometry_keyword_done
    mov di,HEIGHTKW
    add dx,2
    call form_try_property
geometry_keyword_done:
    ret
selection_keyword:
    xor dx,dx
    mov di,SELSTARTKW
    call form_try_property
    jnc selection_keyword_done
    inc dx
    mov di,SELLENGTHKW
    call form_try_property
selection_keyword_done:
    ret
form_try_property:
    push si
    call match_word
    jc form_try_fail
    pop ax
    clc
    ret
form_try_fail:
    pop si
compact_tail_micro_5517:
    stc
    ret
form_equals:
    call skip_horizontal
    cmp byte ptr [si],61
    jne compact_tail_micro_5517 ; compact branch to form_bad
    inc si
    call skip_horizontal
    clc
    ret

; Compact native menu table: type/text/event words. One MENU, flat SUBMENU
; headings, MENUITEM and SEPARATOR entries. All symbols share flow records.
compile_menu:
    cmp word ptr [TEXTPOOL+FMENUCOUNT-DATAPREFIXLEN],0
    jne menu_parse_bad
    call form_name
    jc menu_parse_bad
    cmp word ptr [bx+8],0
    jne menu_parse_bad
    mov word ptr [bx+8],TEXTPOOL+FMENUCOUNT-DATAPREFIXLEN
    call end_line
    jc menu_parse_bad
menu_parse_heading:
    call next_line
    mov di,ENDMENUKEY
    call form_try_property
    jnc menu_parse_end
    mov di,SUBMENUKEY
    call try_keyword
    jc menu_parse_bad
    mov ax,1
    call menu_named_entry
    jc menu_parse_bad
menu_parse_item:
    call next_line
    mov di,ENDSUBMENUKEY
    call form_try_property
    jnc menu_heading_end
    mov di,ITEMKEY
    call try_keyword
    jc menu_try_separator
    mov ax,2
    call menu_named_entry
    jc menu_parse_bad
    jmp menu_parse_item
menu_try_separator:
    mov di,SEPARATORKEY
    call form_try_property
    jc menu_parse_bad
    mov ax,3
    call menu_slot
    jc menu_parse_bad
    call end_line
    jc menu_parse_bad
    jmp menu_parse_item
menu_heading_end:
    call end_line
    jc menu_parse_bad
    jmp menu_parse_heading
menu_parse_end:
    cmp word ptr [TEXTPOOL+FMENUCOUNT-DATAPREFIXLEN],0
    je menu_parse_bad
    call end_line
    ret
menu_parse_bad:
    stc
    ret
menu_named_entry:
    push ax
    call form_name
    jc menu_named_bad
    cmp word ptr [bx+8],0
    jne menu_named_bad
    pop ax
    push bx
    call menu_slot
    jc menu_named_bad
    pop bx
    mov word ptr [bx+8],di
    push di
    call instr_comma
    jc menu_named_bad
    call skip_horizontal
    cmp byte ptr [si],34
    jne menu_named_bad
    call string_literal
    jc menu_named_bad
    pop di
    mov word ptr [di+2],ax
    call end_line
    ret
menu_named_bad:
    pop ax
compact_tail_micro_5611:
    stc
    ret
menu_slot:
    mov bx,word ptr [TEXTPOOL+FMENUCOUNT-DATAPREFIXLEN]
    cmp bx,12
    jae menu_parse_bad
    inc word ptr [TEXTPOOL+FMENUCOUNT-DATAPREFIXLEN]
    push ax
    mov ax,bx
    mov bx,6
    mul bx
    add ax,TEXTPOOL+FMENU-DATAPREFIXLEN
    mov di,ax
    pop ax
    mov word ptr [di],ax
    clc
    ret

; Event bodies are the existing native statement compiler, not an interpreter.
; The descriptor stores a near code offset. EDIT.Change uses native
; EN_CHANGE, deferred through the existing pending event slot.
form_event:
    mov word ptr [GFXACTIVE],0
    mov di,SUBHEAD
    call try_keyword
    jc compact_tail_micro_5611 ; compact branch to form_bad
    call form_name
    jc compact_tail_micro_5611 ; compact branch to form_bad
    mov ax,word ptr [bx+8]
    or ax,ax
    jz compact_tail_micro_5611 ; compact branch to form_bad
    mov word ptr [PROCID],bx
    mov bx,ax
    mov word ptr [FORMREC],bx
    cmp byte ptr [si],46
    jne compact_tail_micro_5611 ; compact branch to form_bad
    inc si
    mov di,CLICKKW
    cmp bx,TEXTPOOL+FMENUCOUNT-DATAPREFIXLEN
    jb form_event_window
    cmp bx,TEXTPOOL+FORMDATALEN
    jae form_event_window
    cmp bx,TEXTPOOL+FMENU-DATAPREFIXLEN
    jb compact_island_micro_5678 ; compact branch to form_bad
    cmp word ptr [bx],2
    jne compact_island_micro_5678 ; compact branch to form_bad
    sub bx,12 ; event word at record+4, reuse descriptor+16 writer
    mov word ptr [FORMREC],bx
    jmp form_event_match
form_event_window:
    cmp word ptr [bx],FTIMER
    jne form_event_native
    mov di,TICKKW
    jmp form_event_match
form_event_native:
    cmp word ptr [bx],FSCROLL
    je form_event_change
    cmp word ptr [bx],FLIST
    je form_event_change
    call crush_check_fs ; b122 shared exact sequence
    je form_event_change
    cmp word ptr [bx],FEDIT
    jne form_event_button
form_event_change:
    mov di,CHANGEKW
    jmp form_event_match
form_event_button:
    cmp word ptr [bx],FPICT
    jne form_event_button_native
    mov di,MOUSEDOWNKW
    call match_word
    jc compact_island_micro_5678
    call function_open
    jc compact_island_micro_5678
    mov word ptr [GFXACTIVE],3
    mov bx,word ptr [FORMREC]
    jmp form_event_normal
form_event_button_native:
    cmp word ptr [bx],FBUTTON
    je form_event_match
    cmp word ptr [bx],FCLASS
    jne compact_island_micro_5678 ; compact branch to form_bad
    cmp bx,TEXTPOOL+FROOT-DATAPREFIXLEN
    jne compact_island_micro_5678 ; compact branch to form_bad
    mov di,RESIZEKW
    call form_try_property
    jc form_load_event
    mov bx,TEXTPOOL+FRESIZE-DATAPREFIXLEN-16
    mov word ptr [FORMREC],bx
    jmp form_event_args
compact_island_micro_5678:
    jmp form_bad ; shared distant error exit
form_load_event:
    mov di,PAINTKW
    call form_try_property
    jc form_load_normal
    cmp word ptr [GFXBASE],0
    jne compact_island_micro_5678 ; compact branch to form_bad
    mov word ptr [GFXACTIVE],1
    jmp form_event_args
 form_load_normal:
    mov di,LOADKW
form_event_match:
    call match_word
    jc compact_island_micro_5678 ; compact branch to form_bad
form_event_args:
    call function_open
    jc compact_island_micro_5678 ; compact branch to form_bad
    call function_close
    jc compact_island_micro_5678 ; compact branch to form_bad
    call end_line
    jc compact_island_micro_5678 ; compact branch to form_bad
    cmp word ptr [GFXACTIVE],1
    je install_graphics
    mov bx,word ptr [FORMREC]
    cmp bx,TEXTPOOL+FROOT-DATAPREFIXLEN
    jne form_event_normal
    mov ax,word ptr [FSLOADPATCH]
    or ax,ax
    jz form_event_normal
    mov bx,ax
    mov ax,word ptr [CODEEND]
    call crush_patch_ax
    mov word ptr [FSLOADPATCH],0
    clc
    ret
form_event_normal:
    cmp word ptr [bx+16],0
    jne compact_island_micro_5745 ; compact branch to form_bad
    mov ax,word ptr [CODEEND]
    sub ax,TEMPLATE+CODEOFF
    mov word ptr [bx+16],ax
    clc
    ret

compact_island_micro_5745:
    jmp form_bad ; shared distant error exit

; Insert optional native fragment and patch original default-window path.
install_graphics:
    cmp word ptr [TEXTPOOL+FEXCOUNT-DATAPREFIXLEN],0
    jne compact_island_micro_5745 ; compact branch to form_bad
    mov di,word ptr [CODEEND]
    cmp di,TEMPLATE+CODEOFF+CODECAP-GFXLEN-1
    ja compact_island_micro_5745 ; compact branch to form_bad
    mov word ptr [GFXBASE],di
    push si
    mov si,GFXBYTES
    mov cx,GFXLEN
    call emit_raw_fragment
    pop si
    mov word ptr [CODEEND],di
    mov bx,TEMPLATE+CODEOFF+FORMDEFAULT
    mov byte ptr [bx],233
    mov ax,word ptr [GFXBASE]
    sub ax,bx
    sub ax,3
    mov word ptr [bx+1],ax
    mov bx,word ptr [GFXBASE]
    add bx,GFXBACK
    mov ax,TEMPLATE+CODEOFF+FORMDEFAULT+3
    call crush_patch_ax
    clc
    ret

 ; Rebuild the invariant NE header/startup from compact nonzero runs.
; Do not depend on Windows clearing the uninitialized workspace. ES is
; saved; each run is a word offset, byte count, then literal bytes.
init_output:
    push es
    push ds
    pop es
    mov di,TEMPLATE
    mov cx,SEEDLEN
    xor ax,ax
    rep stosb
    mov si,HEADERPACK
seed_run:
    lodsw
    mov di,ax
    add di,TEMPLATE
    xor cx,cx
    lodsb
    mov cl,al
    jcxz seed_done
    rep movsb
    jmp seed_run
seed_done:
    pop es
    ret

; NOWN16 NBNEGEN.INC build_exe_header field layout, reduced to two
; segments and a bounded direct-import table. All offsets are file relative.
; Returns CX = exact file length. Fixup space follows the emitted code.
finish_ne:
    mov di,word ptr [CODEEND]
    mov si,TAILBYTES
    mov cx,TAILLEN
    call copy_bytes
    mov ax,di
    sub ax,TEMPLATE+CODEOFF
    mov word ptr [TEMPLATE+1090],ax
    mov word ptr [TEMPLATE+1094],ax
    mov ax,word ptr [MSGCOUNT]
    add ax,3
    cmp word ptr [SHELLBASE],0
    je fix_count_forms
    add ax,SHELLCOUNT
fix_count_forms:
    cmp word ptr [FORMMODE],0
    je fix_count_ready
    add ax,FORMFIXCOUNT
    cmp word ptr [PICBASE],0
    je fix_count_no_pic
    add ax,PICCOUNT
fix_count_no_pic:
    cmp word ptr [FSBASE],0
    je fix_count_graph
    add ax,FSCOUNT
    cmp word ptr [FSMBASE],0
    je fix_count_graph
    add ax,FSMCOUNT
fix_count_graph:
    cmp word ptr [GFXBASE],0
    je fix_count_ready
    add ax,GFXCOUNT
fix_count_ready:
    cmp word ptr [FOCUSBASE],0
    je fix_count_input
    inc ax
fix_count_input:
    cmp word ptr [INPUTBASE],0
    je fix_count_final
    add ax,INPUTCOUNT
fix_count_final:
    cmp word ptr [DYNBASE],0
    je fix_count_dynamic_done
    add ax,DYNCOUNT
fix_count_dynamic_done:
    cmp word ptr [DYNGUIBASE],0
    je fix_count_gui_done
    add ax,DYNGUICOUNT
fix_count_gui_done:
    cmp word ptr [SYSBASE],0
    je fix_count_system_done
    add ax,SYSCOUNT
fix_count_system_done:
    ; Calculate final extent before any relocation or DATA writes.
    ; Stage DATA at its final address with overlap-safe copying.
    push ax
    push di
    mov bx,ax
    cmp bx,MAXOUT/8
    ja output_full
    shl bx,1
    shl bx,1
    shl bx,1
    mov ax,di
    sub ax,TEMPLATE
    add bx,ax
    add bx,17 ; count word plus paragraph alignment
    and bx,65520
    add bx,DATAPREFIXLEN
    cmp bx,MAXOUT
    ja output_full
    mov cx,word ptr [TEXTEND]
    sub cx,TEXTPOOL
    mov ax,bx
    add ax,cx
    add bx,TEMPLATE
    add ax,15
    and ax,65520
    add ax,ICONLEN
    cmp word ptr [WIN3PROFILE],0
    je output_icon_ready
    sub ax,256
output_icon_ready:
    cmp word ptr [INPUTBASE],0
    je output_size_ready
    add ax,INPUTDLGLEN
output_size_ready:
    cmp ax,MAXOUT
    ja output_full
    mov si,TEXTPOOL
    mov di,bx
    jcxz output_data_ready
    cmp di,si
    jbe output_data_forward
    add si,cx
    add di,cx
output_data_back:
    dec si
    dec di
    mov al,byte ptr [si]
    mov byte ptr [di],al
    loop output_data_back
    jmp output_data_ready
output_data_forward:
    call copy_bytes
output_data_ready:
    pop di
    pop ax
    mov word ptr [di],ax
    add di,2
    mov si,STARTFIX
    mov cx,24
    call copy_bytes
    cmp word ptr [FORMMODE],0
    je fix_shell
    ; Every form import is the same FAR ordinal relocation type/flags.
    ; Store only offset word + module byte + ordinal byte inside NBMICRO.
    mov si,FORMFIX
    mov cx,FORMFIXCOUNT
    xor bx,bx
    call append_form_fixes
    mov bx,word ptr [PICBASE]
    or bx,bx
    jz fix_no_pic
    sub bx,TEMPLATE+CODEOFF
    mov si,PICFIX
    mov cx,PICCOUNT
    call append_form_fixes
fix_no_pic:
    mov bx,word ptr [FSBASE]
    or bx,bx
    jz fix_graph
    sub bx,TEMPLATE+CODEOFF
    mov si,FSFIX
    mov cx,FSCOUNT
    call append_form_fixes
    mov bx,word ptr [FSMBASE]
    or bx,bx
    jz fix_graph
    sub bx,TEMPLATE+CODEOFF
    mov si,FSMFIX
    mov cx,FSMCOUNT
    call append_form_fixes
fix_graph:
    mov bx,word ptr [GFXBASE]
    or bx,bx
    jz fix_shell
    sub bx,TEMPLATE+CODEOFF
    mov si,GFXFIX
    mov cx,GFXCOUNT
    call append_form_fixes
    jmp fix_shell
append_form_fixes:
form_fix_loop:
    mov word ptr [di],259
    lodsw
    add ax,bx
    mov word ptr [di+2],ax
    xor ax,ax
    lodsb
    mov word ptr [di+4],ax
    lodsb
    mov word ptr [di+6],ax
    add di,8
    loop form_fix_loop
    ret
fix_shell:
    mov bx,word ptr [SHELLBASE]
    or bx,bx
    jz fix_focus
    sub bx,TEMPLATE+CODEOFF
    mov si,SHELLFIX
    mov cx,SHELLCOUNT
    call append_form_fixes
fix_focus:
    mov bx,word ptr [FOCUSBASE]
    or bx,bx
    jz fix_input
    sub bx,TEMPLATE+CODEOFF
    mov si,FOCUSFIX
    mov cx,1
    call append_form_fixes
fix_input:
    mov bx,word ptr [INPUTBASE]
    or bx,bx
    jz fix_dynamic
    sub bx,TEMPLATE+CODEOFF
    mov si,INPUTFIX
    mov cx,INPUTCOUNT
    call append_form_fixes
fix_dynamic:
    mov bx,word ptr [DYNBASE]
    or bx,bx
    jz fix_dyn_gui
    sub bx,TEMPLATE+CODEOFF
    mov si,DYNFIX
    mov cx,DYNCOUNT
    call append_form_fixes
fix_dyn_gui:
    mov bx,word ptr [DYNGUIBASE]
    or bx,bx
    jz fix_system
    sub bx,TEMPLATE+CODEOFF
    mov si,DYNGUIFIX
    mov cx,DYNGUICOUNT
    call append_form_fixes
fix_system:
    mov bx,word ptr [SYSBASE]
    or bx,bx
    jz fix_network
    sub bx,TEMPLATE+CODEOFF
    mov si,SYSFIX
    mov cx,SYSCOUNT
    call append_form_fixes
fix_network:
fix_messages:
    mov cx,word ptr [MSGCOUNT]
    jcxz fix_done
    ; Reverse-fill records from the newest site, preserving emitted order.
    mov ax,cx
    shl ax,1
    shl ax,1
    shl ax,1
    add di,ax
    push di
    mov bx,word ptr [FIXLIST]
fix_loop:
    sub di,8
    mov word ptr [di],259
    mov word ptr [di+2],bx
    mov word ptr [di+4],3
    mov word ptr [di+6],1
    add bx,TEMPLATE+CODEOFF
    mov si,word ptr [bx]
    mov word ptr [bx],65535
    mov bx,si
    loop fix_loop
    pop di
fix_done:
    ; Pad to next 16-byte file boundary, clearing stale output bytes.
    mov ax,di
    sub ax,TEMPLATE
    add ax,15
    and ax,65520
    mov bx,ax
    add bx,TEMPLATE
pad_loop:
    cmp di,bx
    je pad_done
    mov byte ptr [di],0
    inc di
    jmp pad_loop
pad_done:
    mov cl,4
    shr ax,cl
    mov word ptr [TEMPLATE+1096],ax
    mov si,DATAPREFIX
    mov cx,DATAPREFIXLEN
    call copy_bytes
    mov si,TEXTPOOL
    mov cx,word ptr [TEXTEND]
    sub cx,TEXTPOOL
    mov ax,cx
    add ax,DATAPREFIXLEN
    mov word ptr [TEMPLATE+1098],ax
    mov word ptr [TEMPLATE+1102],ax
    mov bx,word ptr [LARGEND]
    cmp bx,DATAPREFIXLEN+POOLCAP
    je data_alloc_ready
    mov word ptr [TEMPLATE+1102],bx
data_alloc_ready:
    add di,cx ; DATA was moved before relocations
    ; Append the legacy icon outside DGROUP, at a paragraph boundary.
    ; Patch RT_ICON #1 absolute paragraph offset in the NE header.
    mov ax,di
    sub ax,TEMPLATE
    add ax,15
    and ax,65520
    mov bx,ax
    add bx,TEMPLATE
icon_pad:
    cmp di,bx
    je icon_aligned
    mov byte ptr [di],0
    inc di
    jmp icon_pad
icon_aligned:
    mov cl,4
    shr ax,cl
    mov word ptr [TEMPLATE+1114],ax
    cmp word ptr [WIN3PROFILE],0
    jne icon_win3
    mov si,ICONPACK
    mov cx,14
    call copy_bytes
    ; Repeat identical 8-byte scanlines, with one zero-count terminator.
icon_run:
    xor cx,cx
    lodsb
    mov cl,al
    jcxz icon_done
icon_row:
    push cx
    push si
    mov cx,8
    call copy_bytes
    pop si
    pop cx
    loop icon_row
    add si,8
    jmp icon_run
icon_done:
    mov word ptr [di],0
    add di,2
    jmp icon_finish
icon_win3:
    ; NOWN16 P30 NE profile, same segments/imports/code as early export.
    ; Native LoadIcon(instance,1) resolves group #1 -> 32x32 DIB #2.
    mov word ptr [TEMPLATE+1078],2
    mov word ptr [TEMPLATE+1086],768
    mov word ptr [TEMPLATE+1116],47
    mov word ptr [TEMPLATE+1118],48
    mov word ptr [TEMPLATE+1120],32770
    mov word ptr [TEMPLATE+1126],32782
    mov word ptr [TEMPLATE+1128],1
    add ax,47
    mov word ptr [TEMPLATE+1134],ax
    mov word ptr [TEMPLATE+1136],2
    mov word ptr [TEMPLATE+1138],48
    mov word ptr [TEMPLATE+1140],32769
    ; Bytes following the old resource terminator were zero in the seed.
    mov si,COLORPACK
    push es
    push ds
    pop es
color_next:
    xor cx,cx
    lodsb
    mov cl,al
    jcxz color_done
    cmp al,128
    jb color_literal
    sub cl,128
    lodsb
    rep stosb
    jmp color_next
color_literal:
    rep movsb
    jmp color_next
color_done:
    pop es
    mov si,GROUP3
    mov cx,32
    call copy_bytes
icon_finish:
    cmp word ptr [INPUTBASE],0
    je icon_size
    mov ax,di
    sub ax,TEMPLATE
    mov cl,4
    shr ax,cl
    mov bx,TEMPLATE+1126
    cmp word ptr [WIN3PROFILE],0
    je input_resource
    add bx,20
input_resource:
    mov word ptr [bx],32773 ; RT_DIALOG
    mov word ptr [bx+2],1
    mov word ptr [bx+8],ax
    mov word ptr [bx+10],INPUTDLGLEN/16
    mov word ptr [bx+12],48
    mov word ptr [bx+14],32770 ; #2
    mov si,INPUTDLG
    mov cx,INPUTDLGLEN
    call copy_bytes
icon_size:
    mov cx,di
    sub cx,TEMPLATE
    mov ax,cx
    and ax,511
    mov word ptr [TEMPLATE+2],ax
    mov ax,cx
    add ax,511
    mov cl,9
    shr ax,cl
    mov word ptr [TEMPLATE+4],ax
    mov cx,di
    sub cx,TEMPLATE
    clc
    ret
output_full:
    pop di
    pop ax
    mov word ptr [ERRREASON],OUTPUTERR
    stc
    ret
copy_bytes:
    push es
    push ds
    pop es
    rep movsb
    pop es
    ret

 ; Match keyword with a mandatory horizontal delimiter; restore SI on failure.
try_keyword:
    push si
    call match_word
    jc try_restore
    cmp byte ptr [si],32
    je try_success
    cmp byte ptr [si],9
    je try_success
try_restore:
    pop si
    stc
    ret
try_success:
    pop ax
    clc
    ret

; Names are normalized in the private source scratch, not in EDIT.
; Table entry: source offset, length, output DGROUP offset.
read_name:
    call skip_horizontal
    mov dx,si
    xor cx,cx
name_loop:
    mov al,byte ptr [si]
    cmp al,97
    jb name_upper
    cmp al,122
    ja name_upper
    sub al,32
name_upper:
    cmp al,65
    jb name_digit
    cmp al,90
    jbe name_char
    cmp al,95
    je name_char
    jmp name_end
name_digit:
    cmp cx,0
    je name_end
    cmp al,48
    jb name_end
    cmp al,57
    ja name_end
name_char:
    mov byte ptr [si],al
    inc si
    inc cx
    cmp cx,31
    jbe name_loop
    stc
    ret
name_end:
    or cx,cx
    jz name_bad
    clc
    ret
name_bad:
compact_tail_micro_6242:
    stc
    ret

; Find normalized name (DX,CX). BX points to match or next free slot.
lookup_name:
    push si
    push di
    mov bx,VARTABLE
    mov ax,word ptr [VARCOUNT]
lookup_next:
    or ax,ax
    jz lookup_missing
    cmp cl,byte ptr [bx+2]
    jne lookup_advance
    push ax
    push cx
    mov si,dx
    mov di,word ptr [bx]
lookup_chars:
    mov al,byte ptr [si]
    cmp al,byte ptr [di]
    jne lookup_diff
    inc si
    inc di
    loop lookup_chars
    pop cx
    pop ax
    mov ax,word ptr [bx+4]
    clc
    jmp lookup_return
lookup_diff:
    pop cx
    pop ax
lookup_advance:
    sub bx,8
    dec ax
    jmp lookup_next
lookup_missing:
    stc
lookup_return:
    pop di
    pop si
    ret

 ; Symbol record: name offset/length, value or data offset, kind/capacity.
; Kind 0 = INTEGER, 1..28672 = fixed string, FFFF = integer CONST.
; 32767 = LONG, 32766 = stack LONG. Array length word high byte
; carries the LONG element flag, low byte is the normalized name length.
declare_name:
    call read_name
    jc compact_tail_micro_6242 ; compact branch to declare_bad
    call lookup_name
    jnc duplicate_symbol
    cmp bx,word ptr [FLOWEND]
    jb symbol_limit
    mov word ptr [bx],dx
    mov word ptr [bx+2],cx
    clc
    ret
duplicate_symbol:
    mov word ptr [ERRREASON],DUPERR
    jmp declare_bad
symbol_limit:
    mov word ptr [ERRREASON],SYMLIMITERR
    jmp declare_bad
declare_integer:
    call declare_name
    jc compact_tail_micro_6242 ; compact branch to declare_bad
    push bx
    call skip_horizontal
    cmp byte ptr [si],40
    je declare_array
    push si
    mov di,ASKW
    call match_line
    pop dx
    jnc declare_int
    call crush_match_long ; b122 shared exact sequence
    jnc declare_long
    call crush_match_single ; b122 shared exact sequence
    jnc declare_single
    mov si,dx
    mov di,STRKW
    call match_word
    jc compact_island_micro_6361 ; compact branch to declare_pop_bad
    call skip_horizontal
    cmp byte ptr [si],42
    jne declare_dyn_string
    inc si
    call skip_horizontal
    call read_decimal
    jc compact_island_micro_6361 ; compact branch to declare_pop_bad
    cmp bx,1
    jb compact_island_micro_6361 ; compact branch to declare_pop_bad
    cmp bx,28672
    ja compact_island_micro_6361 ; compact branch to declare_pop_bad
    mov cx,bx
    push cx
    call end_line
    pop cx
    jc compact_island_micro_6361 ; compact branch to declare_pop_bad
    mov dx,cx
    inc cx
    jmp declare_alloc
declare_dyn_string:
    call end_line
    jc compact_island_micro_6361 ; compact branch to declare_pop_bad
    mov word ptr [DYNSTRUSED],1
    mov dx,32763
    push dx
    call reserve_dyn_string
    jmp declare_alloc_done
compact_island_micro_6361:
    jmp declare_pop_bad ; shared distant error exit
declare_array:
    inc si
    call skip_horizontal
    cmp byte ptr [si],41
    je declare_dynamic_array
    call read_decimal
    jc compact_island_micro_6361 ; compact branch to declare_pop_bad
    cmp bx,31486
    ja compact_island_micro_6361 ; compact branch to declare_pop_bad
    push bx
    call function_close
    jc array_declare_bad
    call crush_match_integer ; b122 shared exact sequence
    jnc declare_array_word
    call crush_match_long ; b122 shared exact sequence
    mov ax,1
    jnc declare_array_wide
    call crush_match_single ; b122 shared exact sequence
    mov ax,2
    jnc declare_array_wide
    call crush_str_match ; b122 shared exact sequence
    jc array_declare_bad
    pop dx
    cmp dx,16382
    ja compact_jump_micro_6426 ; compact branch to declare_pop_bad
    pop bx
    mov byte ptr [bx+3],3
    push bx
    push dx ; bound
    mov cx,dx
    inc cx
    shl cx,1
    shl cx,1
    call reserve_large
    jc fixed_string_array_bad
    push ax ; array data offset
    call reserve_dyn_string ; also establishes empty string pointer
    pop cx
    pop dx
    jc compact_jump_micro_6426 ; compact branch to declare_pop_bad
    mov word ptr [bx],cx ; BX returned by reserve_dyn_string
    mov cx,dx
    inc cx
    mov word ptr [bx+2],cx
    or dx,32768
    push dx
    mov word ptr [DYNSTRUSED],1
    jmp declare_alloc_done
fixed_string_array_bad:
    pop dx
compact_jump_micro_6426:
    jmp declare_pop_bad
declare_array_wide:
    pop dx
    cmp dx,16382 ; four bytes per element; no 16-bit size wrap
    ja compact_jump_micro_6426 ; compact branch to declare_pop_bad
    pop bx
    mov byte ptr [bx+3],al
    push bx
    mov cx,dx
    inc cx
    shl cx,1
    jmp declare_array_size
declare_array_word:
    pop dx
    mov cx,dx
    inc cx
declare_array_size:
    shl cx,1
    or dx,32768
    jmp declare_alloc
declare_dynamic_array:
    inc si
    call crush_match_integer ; b122 shared exact sequence
    jnc dynamic_array_kind
    call crush_match_long ; b122 shared exact sequence
    mov ax,1
    jnc dynamic_array_wide
    call crush_match_single ; b122 shared exact sequence
    mov ax,2
    jnc dynamic_array_wide
    call crush_str_match ; b122 shared exact sequence
    jc declare_pop_bad
    mov ax,3
    mov word ptr [DYNSTRUSED],1
dynamic_array_wide:
    pop bx
    mov byte ptr [bx+3],al
    push bx
dynamic_array_kind:
    mov dx,65532 ; marker outside supported fixed-array bound range
    mov cx,4
    push dx
    call reserve_text
    jmp declare_alloc_done
array_declare_bad:
    pop dx
    jmp declare_pop_bad
declare_single:
    mov dx,32762
    jmp declare_wide_scalar
declare_long:
    mov dx,32767
declare_wide_scalar:
    mov cx,4
    ; LONG scalar lives in the initialized pool, like INTEGER.
    push dx
    call reserve_text
    jmp declare_alloc_done
declare_int:
    xor dx,dx
    mov cx,2
declare_alloc:
    push dx
    cmp dx,255
    jbe declare_small
    ; Large fixed strings live beyond the bounded initialized pool.
    ; The NE loader reserves and zero-fills the extra DGROUP allocation.
    call reserve_large
    jmp declare_alloc_done
declare_small:
    call reserve_text
declare_alloc_done:
    pop dx
    pop bx
    jc declare_bad
    mov word ptr [bx+4],ax
    mov word ptr [bx+6],dx
    inc word ptr [VARCOUNT]
    clc
    ret
declare_pop_bad:
    pop bx
declare_bad:
    stc
    ret

; Literal integer constants are substituted directly, with no output storage.
; Full constant-expression folding remains a separate language milestone.
declare_const:
    call declare_name
    jc declare_bad
    push bx
    call skip_horizontal
    cmp byte ptr [si],61
    jne declare_pop_bad
    inc si
    call skip_horizontal
    xor dx,dx
    cmp byte ptr [si],45
    jne const_plus
    inc dx
    inc si
    jmp const_number
const_plus:
    cmp byte ptr [si],43
    jne const_number
    inc si
const_number:
    push dx
    call skip_horizontal
    call read_decimal
    pop dx
    jc declare_pop_bad
    or dx,dx
    jz const_positive
    neg bx
const_positive:
    call end_line
    jc declare_pop_bad
    mov ax,bx
    pop bx
    mov word ptr [bx+4],ax
    mov word ptr [bx+6],65535
    inc word ptr [VARCOUNT]
    clc
    ret

; Shared bounded literal/variable pool. Reserve and explicitly clear bytes;
; the host workspace is uninitialized NE memory. Return guest offset in AX.
reserve_scratch:
    cmp cx,256
    jbe reserve_text
reserve_large:
    mov ax,word ptr [LARGEND]
    mov bx,ax
    add bx,cx
    jc reserve_large_fail
    cmp bx,62975
    ja reserve_large_fail
    mov word ptr [LARGEND],bx
    clc
    ret
reserve_large_fail:
    mov word ptr [ERRREASON],LARGEERR
    stc
    ret
reserve_text:
    push di
    push cx
    mov di,word ptr [TEXTEND]
    mov bx,di
    add bx,cx
    jc reserve_fail
    cmp bx,TEXTPOOL+POOLCAP
    ja reserve_fail
    mov word ptr [TEXTEND],bx
    xor ax,ax
    push es
    push ds
    pop es
    rep stosb
    pop es
    mov ax,di
    pop cx
    sub ax,cx
    sub ax,TEXTPOOL-DATAPREFIXLEN
    pop di
    clc
    ret
reserve_fail:
    mov word ptr [ERRREASON],POOLERR
    pop cx
    pop di
    stc
    ret

; Per-activation scratch metadata occupies anonymous records in the same
; bounded compiler arena as names, released at the end of each procedure.
; Global storage and runtime singleton state never pass through these wrappers.
reset_proc_temps:
    mov word ptr [TEMPCOUNT],0
    mov word ptr [TEMPTOTAL],2
    push ax
    mov ax,0
    mov word ptr [TEMPDYN],ax
    mov word ptr [PROCCALLS],ax
    mov word ptr [TEMPLEAVEPATCH],ax
    mov word ptr [TEMPEVENTJUMP],ax
    mov word ptr [TEMPCLEANPARAMS],ax
    pop ax
    ret
reserve_temp_text:
    call reserve_text
    jmp record_fixed_temp
reserve_temp_scratch:
    call reserve_scratch
record_fixed_temp:
    jc record_temp_return
    push dx
    xor dx,dx
    call record_proc_temp
    pop dx
    ret
reserve_temp_dyn_string:
    call reserve_dyn_string
    jc record_temp_return
    push dx
    push cx
    mov cx,4
    mov dx,1
    call record_proc_temp
    pop cx
    pop dx
record_temp_return:
    ret
; AX guest offset, CX size, DX=0 fixed or 1 dynamic descriptor. Preserve
; all registers; metadata name length zero keeps it out of user lookup.
record_proc_temp:
    cmp word ptr [PROCKIND],3
    je record_temp_needed
    cmp word ptr [PROCID],1
    je record_temp_ok
record_temp_needed:
    push ax
    push bx
    push cx
    push dx
    mov bx,word ptr [VARCOUNT]
    shl bx,1
    shl bx,1
    shl bx,1
    neg bx
    add bx,VARTABLE
    cmp bx,word ptr [FLOWEND]
    jb record_temp_full
    add word ptr [TEMPTOTAL],cx
    jc record_temp_full
    mov word ptr [bx],ax
    mov word ptr [bx+2],0
    or dx,dx
    jz record_temp_fixed
    inc word ptr [TEMPDYN]
    xor cx,cx ; zero length denotes 4-byte owned string descriptor
record_temp_fixed:
    mov word ptr [bx+4],cx
    mov word ptr [bx+6],32756
    inc word ptr [VARCOUNT]
    inc word ptr [TEMPCOUNT]
    clc
    jmp record_temp_pop
record_temp_full:
    mov word ptr [ERRREASON],SYMLIMITERR
    stc
record_temp_pop:
    pop dx
    pop cx
    pop bx
    pop ax
    ret
record_temp_ok:
    clc
    ret
; AX = static guest pointer to a NUL-terminated string. DI = code cursor.
; String literals are scanned before allocating exact bytes; no write past
; the shared pool, including when integer and fixed-string storage coexist.
; AX = guest pointer, CX = maximum character length. For concatenation,
; capture each operand before evaluating the next one. The destination
; address is patched after sizing the complete chain. No fixed concat quota.
string_term:
    call string_atom
    jc string_fail
    call skip_horizontal
    cmp byte ptr [si],43
    jne concat_done_plain
    cmp word ptr [DYNSTRUSED],0
    jne dynamic_concat
    push cx
    push ax
    call emit_op_191
    mov bx,di
    call emit_common_09
    pop ax
    pop cx
    push bx
    push cx
    call emit_copy_term
concat_next:
    inc si
    mov al,87 ; PUSH DI across evaluation of next operand
    call emit_byte
    call string_atom
    jc concat_bad
    push ax
    mov al,95 ; POP DI
    call emit_byte
    pop ax
    pop bx
    add bx,cx
    jc concat_bad_total
    cmp bx,62974
    ja concat_bad_total
    push bx
    call emit_copy_term
    call skip_horizontal
    cmp byte ptr [si],43
    je concat_next
    pop cx
    pop bx
    push bx
    inc cx
    call reserve_temp_scratch
    pop bx
    jc compact_tail_micro_6786 ; compact branch to string_fail
    mov word ptr [bx],ax
    dec cx
concat_done_plain:
    clc
    ret
dynamic_concat:
    push ax
    call reserve_temp_dyn_string
    pop bx
    jc compact_tail_micro_6786 ; compact branch to string_fail
    push ax ; result descriptor
    mov dx,ax
    mov ax,bx
    mov cx,3
    call dyn_string_emit
dynamic_concat_next:
    inc si
    call string_atom
    jc dynamic_concat_bad
    pop dx
    push dx
    mov cx,4
    call dyn_string_emit
    call skip_horizontal
    cmp byte ptr [si],43
    je dynamic_concat_next
    pop ax
    jmp tag_dyn_string
dynamic_concat_bad:
    pop ax
    jmp string_fail
concat_bad:
    pop bx
concat_bad_total:
    pop bx
compact_tail_micro_6786:
    stc
    ret
; Write terminated AX string into live guest DI, leave DI at terminator.
emit_copy_term:
    push cx
    push ax
    call emit_op_190
    pop ax
    call emit_common_07
    pop ax
    call emit_word
    call crush_copy_string ; b122 shared exact sequence
    ret
string_atom:
    call skip_horizontal
    cmp byte ptr [si],34
    je string_literal
    push si
    push di
    mov di,STRFUN
    call match_word
    pop di
    jc string_name_restore
    pop ax
    call function_open
    jc compact_tail_micro_6786 ; compact branch to string_fail
    call typed_expression
    jc compact_tail_micro_6786 ; compact branch to string_fail
    call function_close
    jc compact_tail_micro_6786 ; compact branch to string_fail
    cmp word ptr [NUMWIDE],0
    jne long_string
    mov cx,8
    call reserve_temp_text
    jc compact_tail_micro_6786 ; compact branch to string_fail
    push ax
    call emit_imm_191
    push si
    mov si,STRBYTES
    mov cx,STRLEN
    call emit_fragment
    pop si
    pop ax
    mov cx,6
    clc
    ret
long_string:
    cmp word ptr [NUMWIDE],2
    je single_string
    mov cx,12
    call reserve_temp_text
    jc string_fail
    push ax
    call emit_imm_191
    push si
    mov si,LONGSTRBYTES
    mov cx,LONGSTRLEN
    mov bx,LONGSTRBASE
    call emit_shared_string
    pop si
    pop ax
    mov cx,11
    clc
    ret
single_string:
    mov cx,20
    call reserve_temp_text
    jc string_fail
    push ax
    call emit_imm_191
    mov ax,offset fp_format
    call fp_call
    pop ax
    mov cx,19
    clc
    ret
string_name_restore:
    pop si
    push si
    push di
    mov di,COMMANDKW
    call match_word
    pop di
    jc string_var_restore
    pop ax
    jmp command_term
string_var_restore:
    pop si
    push si
    push di
    mov di,INPUTKW
    call match_word
    pop di
    jc string_plain_var
    pop ax
    jmp input_term
string_plain_var:
    pop si
    mov bx,CURDIRFUN
    call bool_keyword
    jnc string_curdir
    xor dx,dx
    mov bx,DATEFUN
    call bool_keyword
    jnc string_clock
    inc dx
    mov bx,TIMEFUN
    call bool_keyword
    jnc string_clock
    mov bx,DIRFUN
    call bool_keyword
    jnc string_dir
    jmp string_other_functions
string_dir:
    ; Allocate one DOS enumeration state per application and one result
    ; buffer per call site. A second Dir$ never overwrites the first result.
    mov cx,13
    call skip_horizontal
    cmp byte ptr [si],40
    jne string_dir_next
    inc si
    call string_term
    jc string_curdir_bad
    call function_close
    jc string_curdir_bad
    call emit_str_ax
    mov dx,12
    jmp string_dir_state
string_dir_next:
    mov dx,13
string_dir_state:
    push dx
    cmp word ptr [DIRSTATE],0
    jne string_dir_ready
    mov cx,44
    call reserve_text
    jc string_dir_bad
    mov word ptr [DIRSTATE],ax
string_dir_ready:
    mov ax,word ptr [DIRSTATE]
    call emit_imm_186
    mov cx,13
    call reserve_temp_text
    jc string_dir_bad
    push ax
    call emit_str_si
    mov bx,sp
    mov cx,word ptr [bx+2]
    call fileutil_call
    pop ax
    pop dx
    jc string_curdir_bad
    mov cx,12
    clc
    ret
string_dir_bad:
    pop dx
    jmp string_curdir_bad
string_clock:
    push dx
    mov cx,11
    call reserve_temp_text
    pop dx
    jc string_curdir_bad
    push ax
    call emit_imm_191
    mov ax,dx
    call emit_imm_184
    push si
    mov si,UTIL8
    mov cx,UTIL8LEN
    mov bx,CLOCKBASE
    call emit_shared_string
    pop si
    pop ax
    mov cx,10
    clc
    ret
string_curdir:
    mov cx,68
    call reserve_temp_text
    jc string_curdir_bad
    push ax
    call emit_imm_184
    mov cx,11
    mov word ptr [FIOSELECT],0
    call bin_call
    pop ax
    jc string_curdir_bad
    mov cx,67
    clc
    ret
string_curdir_bad:
    jmp string_fail
string_other_functions:
    mov dx,1
    mov bx,LTRIMFUN
    call bool_keyword
    jnc string_operation
    inc dx
    mov bx,RTRIMFUN
    call bool_keyword
    jnc string_operation
    inc dx
    mov bx,TRIMFUN
    call bool_keyword
    jnc string_operation
    inc dx
    mov bx,UCASEFUN
    call bool_keyword
    jnc string_operation
    inc dx
    mov bx,LCASEFUN
    call bool_keyword
    jnc string_operation
    inc dx
    mov bx,LEFTFUN
    call bool_keyword
    jnc string_operation
    inc dx
    mov bx,RIGHTFUN
    call bool_keyword
    jnc string_operation
    inc dx
    mov bx,MIDFUN
    call bool_keyword
    jnc string_operation
    mov bx,CHRFUN
    call bool_keyword
    jnc string_chr
    call read_name
    jc compact_island_micro_6957 ; compact branch to string_fail
    call skip_horizontal
    cmp byte ptr [si],46
    je string_native_atom
    call lookup_name
    jc string_function_atom
    cmp byte ptr [bx+3],3
    je string_array_atom
    call skip_horizontal
    cmp byte ptr [si],40
    je string_function_atom
    cmp word ptr [bx+6],32759
    je tag_frame_string
    cmp word ptr [bx+6],32758
    je tag_frame_string
    cmp word ptr [bx+6],32763
    je tag_dyn_string
    cmp word ptr [bx+6],1
    jb compact_island_micro_6957 ; compact branch to string_fail
    cmp word ptr [bx+6],28672
    ja compact_island_micro_6957 ; compact branch to string_fail
    mov cx,word ptr [bx+6]
    clc
    ret
compact_island_micro_6957:
    jmp string_fail ; shared distant error exit
string_native_atom:
string_native_form:
    cmp word ptr [FORMMODE],0
    je compact_island_micro_6957 ; compact branch to string_fail
    mov ax,4
    call flow_record
    jc compact_island_micro_6957 ; compact branch to string_fail
    mov bx,word ptr [bx+8]
    or bx,bx
    jz compact_island_micro_6957 ; compact branch to string_fail
    cmp word ptr [bx],FLIST
    je string_list_atom
    call native_text_selector
    jc string_native_fs
    xor dx,dx ; native window text entry
    jmp string_gui_atom
string_list_atom:
    inc si
    push di
    mov di,TEXTKW
    call form_try_property
    pop di
    mov dx,SELECTEDGUIOFF
    jnc string_gui_atom
    push di
    mov di,ITEMFUN
    call form_try_property
    pop di
    jc compact_island_micro_6957
    push bx
    call function_open
    jc string_list_bad
    call expression
    jc string_list_bad
    call function_close
    jc string_list_bad
    pop bx
    mov ax,49801 ; MOV DX,AX (89 C2)
    call emit_word
    mov dx,LISTGUIOFF
    jmp string_gui_atom
string_list_bad:
    pop bx
    jmp string_fail
string_gui_atom:
    push dx
    push bx
    call reserve_temp_dyn_string
    pop bx
    pop dx
    jc compact_island_micro_6957
    push ax
    push dx
    push bx
    call emit_imm_184
    call emit_op_187
    pop ax
    sub ax,TEXTPOOL-DATAPREFIXLEN
    call emit_common_07
    mov ax,word ptr [DYNEMPTY]
    call emit_word
    pop ax ; optional GUI fragment entry offset
    call dyn_gui_call
    pop ax
    jmp tag_dyn_string
string_native_fs:
    call fs_read_selector
    jc compact_island_micro_7035 ; compact branch to string_fail
    push bx
    push dx
    mov cx,128
    call reserve_temp_text
    pop dx
    pop bx
    jc compact_island_micro_7035 ; compact branch to string_fail
    push ax
    push ax
    push bx
    push dx
    call install_fsm
    pop dx
    pop bx
    call crush_emit_pair ; b122 shared exact sequence
    pop ax
    call emit_common_07
    mov ax,128
    call emit_common_02
    mov ax,word ptr [FSMBASE]
    call emit_relative_word
    pop ax
    mov cx,127
    clc
    ret
compact_island_micro_7035:
    jmp string_fail ; shared distant error exit
; String function calls use the existing typed call machinery. Transfer the
; returned allocation to a normal temporary descriptor (one owner).
string_function_atom:
    call function_open
    jc compact_island_micro_7035 ; compact branch to string_fail
    mov ax,2
    call flow_record
    jc compact_island_micro_7035 ; compact branch to string_fail
    push bx
    call call_arguments
    pop bx
    jc compact_island_micro_7035 ; compact branch to string_fail
    cmp word ptr [NUMWIDE],3
    jne compact_island_micro_7035 ; compact branch to string_fail
    mov al,232
    call flow_reference
    jc compact_island_micro_7035 ; compact branch to string_fail
    call reserve_temp_dyn_string
    jc compact_island_micro_7035 ; compact branch to string_fail
    push ax
    call emit_op_187
    pop ax
    push ax
    call emit_word
    ; guest MOV CX,DX, then take returned allocation
    mov ax,53641
    call emit_word
    mov cx,12
    call dyn_mode_call
    pop ax
    jmp tag_dyn_string
; Frame tags use the unused range above the initialized-pool tags. Encode
; the existing compiler symbol index, not a separate lookup table.
tag_frame_string:
    mov ax,VARTABLE
    sub ax,bx
    shr ax,1
    shr ax,1
    shr ax,1
    add ax,65024
    mov cx,65535
    clc
    ret
frame_string_symbol:
    sub ax,65024
    shl ax,1
    shl ax,1
    shl ax,1
    mov bx,VARTABLE
    sub bx,ax
    mov ax,word ptr [bx+4]
    ret
; BX=compiler symbol, AX=frame offset; emit native descriptor address BX.
frame_string_bx:
    cmp word ptr [bx+6],32758
    mov bx,40589 ; LEA BX,[BP+disp16]
    jne frame_string_bx_emit
    mov bx,40587 ; MOV BX,[BP+disp16]
frame_string_bx_emit:
    jmp emit_opcode_offset
; Encoded string reference: ordinary near pointer <=62974, or tag
; 62976 + offset into the 2048-byte initialized pool. Never sent to guest.
tag_dyn_string:
    add ax,62976-DATAPREFIXLEN
    mov cx,65535 ; variable length, not a static capacity
    clc
    ret
ensure_dyn_empty:
    mov word ptr [DYNSTRUSED],1
    cmp word ptr [DYNEMPTY],0
    jne ensure_empty_done
    mov cx,1
    call reserve_text
    jc dyn_string_reserve_done
    mov word ptr [DYNEMPTY],ax
ensure_empty_done:
    clc
    ret
reserve_dyn_string:
    call ensure_dyn_empty
    jc dyn_string_reserve_done
dyn_string_desc:
    mov cx,4
    call reserve_text
    jc dyn_string_reserve_done
    mov bx,ax
    add bx,TEXTPOOL-DATAPREFIXLEN
    mov dx,word ptr [DYNEMPTY]
    mov word ptr [bx],dx
    clc
dyn_string_reserve_done:
    ret
; AX tagged/static source, DX raw descriptor, CX operation 3/4.
dyn_string_emit:
    call emit_str_ax
    cmp dx,65024
    jb dyn_string_static_dest
    mov ax,dx
    call frame_string_symbol
    call frame_string_bx
    jmp dyn_mode_call
dyn_string_static_dest:
    call emit_op_187
    mov ax,dx
    call emit_word
dyn_mode_call:
    call emit_common_15
    xor ax,ax
    jmp dyn_call
; Shared literal/address load. Static programs retain identical bytes.
; BL = MOV reg,imm16 opcode, BH = MOV reg,[disp16] ModRM.
emit_str_ax:
    push bx
    mov bx,1720 ; 06 B8
    jmp emit_str_ref
emit_str_cx:
    push bx
    mov bx,3769 ; 0E B9
    jmp emit_str_ref
emit_str_dx:
    push bx
    mov bx,5818 ; 16 BA
    jmp emit_str_ref
emit_str_si:
    push bx
    mov bx,14014 ; 36 BE
    jmp emit_str_ref
emit_str_di:
    push bx
    mov bx,16063 ; 3E BF
emit_str_ref:
    cmp ax,65024
    jae emit_str_frame
    push ax
    cmp ax,62976
    jae emit_str_indirect
    mov al,bl
    call emit_byte
    pop ax
    jmp emit_str_address
emit_str_indirect:
    mov al,139
    mov ah,bh
    call emit_word
    pop ax
    sub ax,62976-DATAPREFIXLEN
    call emit_word
    add ax,62976-DATAPREFIXLEN
    pop bx
    ret
emit_str_address:
    call emit_word
    pop bx
    ret
emit_str_frame:
    push ax
    push cx
    mov cx,bx ; opcode + register ModRM
    call frame_string_symbol
    cmp word ptr [bx+6],32758
    je emit_str_frame_ref
    mov bx,cx
    or bh,128 ; [BP+disp16]
    mov bl,139
    call emit_opcode_offset
    jmp emit_str_frame_done
emit_str_frame_ref:
    call frame_string_bx
    mov ax,cx
    mov al,139
    or ah,1 ; [BX]
    call emit_word
emit_str_frame_done:
    pop cx
    pop ax
    pop bx
    ret
; Shared ASCII case/trim/slice routine. Output storage is exactly the
; compile-time source capacity, not a fixed per-function string quota.
string_operation:
    push dx
    call function_open
    jc string_op_first_bad
    call string_term
    jc string_op_first_bad
    pop dx
    push cx
    push ax
    push dx
    cmp dx,6
    jb string_op_close
    call instr_comma
    jc compact_island_micro_7244 ; compact branch to string_op_bad
    call expression
    jc compact_island_micro_7244 ; compact branch to string_op_bad
    pop dx
    push dx
    cmp dx,8
    jne string_op_close
    call emit_op_80 ; start on runtime stack
    call skip_horizontal
    cmp byte ptr [si],44
    jne string_mid_rest
    inc si
    call expression
    jc compact_island_micro_7244 ; compact branch to string_op_bad
    jmp string_mid_ready
compact_island_micro_7244:
    jmp string_op_bad ; shared distant error exit
string_mid_rest:
    call emit_op_184
    mov ax,32767 ; remaining characters within signed INTEGER range
    call emit_word
string_mid_ready:
    mov al,90 ; POP DX (one-based start)
    call emit_byte
string_op_close:
    call function_close
    jc compact_island_micro_7244 ; compact branch to string_op_bad
    pop dx
    pop ax
    pop cx
    cmp cx,65535
    je dynamic_string_operation
    push cx
    push dx
    push ax
    inc cx
    call reserve_temp_scratch
    jc string_op_bad
    call emit_imm_191
    pop bx ; source
    push ax ; saved result pointer (emit_word preserves AX)
    push bx
    call emit_op_190
    pop ax
    call emit_word
    ; host stack: capacity, mode, result pointer
    pop bx
    pop ax
    call crush_string_ops ; b122 shared exact sequence
    pop cx
    clc
    ret
dynamic_string_operation:
    push dx ; mode
    push ax ; source ref
    call reserve_temp_dyn_string
    pop bx
    jc dyn_string_op_bad
    push ax ; result raw descriptor
    mov dx,ax
    mov ax,bx
    ; Preserve slice parameters AX/DX while copying the source.
    push ax
    mov ax,21072 ; PUSH AX / PUSH DX
    call emit_word
    pop ax
    mov cx,3
    call dyn_string_emit
    pop ax
    push ax
    add ax,62976-DATAPREFIXLEN
    call emit_str_si
    call emit_str_di
    mov ax,22618 ; POP DX / POP AX
    call emit_word
    pop bx
    pop ax ; mode
    call crush_string_ops ; b122 shared exact sequence
    jmp tag_dyn_string
dyn_string_op_bad:
    pop ax
    jmp string_fail
string_op_bad:
    pop ax
    pop ax
string_op_first_bad:
    pop ax
compact_tail_micro_7340:
    stc
    ret
string_chr:
    call function_open
    jc compact_tail_micro_7340 ; compact branch to string_fail
    call expression
    jc compact_tail_micro_7340 ; compact branch to string_fail
    call function_close
    jc compact_tail_micro_7340 ; compact branch to string_fail
    mov cx,2
    call reserve_temp_text
    jc compact_tail_micro_7340 ; compact branch to string_fail
    push ax
    mov al,162 ; MOV [disp16],AL; second byte remains NUL
    call emit_byte
    pop ax
    call emit_word
    mov cx,1
    clc
    ret
input_term:
    cmp word ptr [INPUTDEPTH],0
    jne compact_tail_micro_7340 ; compact branch to string_fail
    inc word ptr [INPUTDEPTH]
    call function_open
    jc input_term_bad
    call string_term
    jc input_term_bad
    push ax
    call function_close
    jc input_term_pop_bad
    cmp word ptr [INPUTBASE],0
    jne input_term_ready
    cmp di,TEMPLATE+CODEOFF+CODECAP-INPUTLEN-20
    ja input_term_pop_bad
    mov cx,130
    call reserve_text
    jc input_term_pop_bad
    mov word ptr [INPUTSTATE],ax
    call emit_jump
    push bx
    mov word ptr [INPUTBASE],di
    push si
    mov si,INPUTBYTES
    mov cx,INPUTLEN
    call emit_fragment
    pop si
    mov bx,word ptr [INPUTBASE]
    mov ax,bx
    sub ax,TEMPLATE+CODEOFF
    add ax,INPUTPROC
    mov word ptr [bx+INPUTPATCH],ax
    mov ax,word ptr [INPUTSTATE]
    mov word ptr [bx+INPUTSTATEPATCH],ax
    pop bx
    call patch_relative
input_term_ready:
    pop ax
    call emit_str_ax
    call emit_op_187
    mov ax,word ptr [INPUTSTATE]
    call emit_word
    cmp word ptr [FORMMODE],0
    je input_no_owner
    mov ax,5771 ; MOV DX,[disp16] (8B 16)
    call emit_word
    mov ax,FHWND
    call emit_word
    jmp input_emit_call
input_no_owner:
    call emit_common_10
input_emit_call:
    call emit_op_232
    mov ax,word ptr [INPUTBASE]
    call emit_relative_word
    mov ax,word ptr [INPUTSTATE]
    add ax,2
    dec word ptr [INPUTDEPTH]
    mov cx,127
    clc
    ret
input_term_pop_bad:
    pop ax
input_term_bad:
    dec word ptr [INPUTDEPTH]
    stc
    ret
command_term:
    mov ax,word ptr [CMDSTATE]
    or ax,ax
    jnz command_ready
    cmp di,TEMPLATE+CODEOFF+CODECAP-CMDLEN-3
    ja string_fail
    mov cx,128
    call reserve_text
    jc string_fail
    mov word ptr [CMDSTATE],ax
    call emit_jump
    push bx
    ; Patch 4-byte MOV [APPINST],DI at entry +17 to CALL rel16/NOP.
    mov ax,di
    sub ax,TEMPLATE+CODEOFF+20
    mov byte ptr [TEMPLATE+CODEOFF+17],232
    mov word ptr [TEMPLATE+CODEOFF+18],ax
    mov byte ptr [TEMPLATE+CODEOFF+20],144
    push si
    mov si,CMDBYTES
    mov cx,CMDLEN
    call emit_fragment
    pop si
    mov ax,word ptr [CMDSTATE]
    mov word ptr [di-CMDLEN+CMDPATCH],ax
    pop bx
    call patch_relative
    mov ax,word ptr [CMDSTATE]
command_ready:
    mov cx,127
    clc
    ret

string_literal:
    inc si
    push si
    xor cx,cx
string_scan:
    lodsb
    cmp al,34
    je string_scanned
    cmp al,32
    jb string_unclosed
    inc cx
    cmp cx,127
    jbe string_scan
    mov word ptr [ERRREASON],LITERALERR
    jmp string_scan_bad
string_unclosed:
    mov word ptr [ERRREASON],QUOTEERR
string_scan_bad:
    pop ax
string_fail:
    stc
    ret
string_scanned:
    inc cx
    call reserve_text
    jc string_scan_bad
    pop bx
    push si
    push di
    push ax
    mov si,bx
    mov di,ax
    add di,TEXTPOOL-DATAPREFIXLEN
    dec cx
    push cx
    call copy_bytes
    pop cx
    pop ax
    pop di
    pop si
    clc
    ret
function_open:
    call skip_horizontal
    cmp byte ptr [si],40
    jne string_fail
    inc si
    clc
    ret
function_close:
    call skip_horizontal
    cmp byte ptr [si],41
    jne string_fail
    inc si
    clc
    ret
; One-time host-only DATA expansion. The loader prefix and profile flag
; remain intact; copy compressed bytes to the existing output scratch before
; expanding over their disk representation. All startup registers/flags
; and ES are preserved. The guest exporter never calls this routine.
host_unpack:
    pushf
    push ax
    push cx
    push si
    push di
    mov cx,HOSTPACKLEN
    jcxz host_unpack_done
    mov si,HOSTPACKSTART+8
    mov di,TEMPLATE
    push es
    push ds
    pop es
    rep movsb
    mov si,TEMPLATE
    mov di,HOSTPACKSTART
    cmp byte ptr [HOSTPACKSTART+3],51
    jne host_unpack_legacy
    push dx
    mov dx,word ptr [HOSTPACKSTART+6]
    add dx,di
    call host_unpack_gamma
    pop dx
    jmp host_unpack_end
host_unpack_legacy:
    call packed_room
host_unpack_end:
    pop es
host_unpack_done:
    pop di
    pop si
    pop cx
    pop ax
    popf
    ret

 ; Host-only NBP3. DX=end, DS:SI=packed, ES:DI=expanded.
; Interlaced gamma-coded match lengths and high distance byte, raw low byte.
; DX is an MSB-first sentinel bit reservoir; BX/BP preserved.
host_unpack_gamma:
    push bx
    push bp
    mov bp,dx
    xor dx,dx
host_gamma_next:
    cmp di,bp
    jae host_gamma_done
    call host_gamma_bit
    jc host_gamma_match
    lodsb
    stosb
    jmp host_gamma_next
host_gamma_match:
    call host_gamma_value
    dec ax
    mov ah,al
    lodsb
    mov bx,di
    sub bx,ax
    dec bx
    call host_gamma_value
    mov cx,ax
    inc cx
host_gamma_copy:
    mov al,byte ptr es:[bx]
    stosb
    inc bx
    loop host_gamma_copy
    jmp host_gamma_next
host_gamma_done:
    pop bp
    pop bx
    ret
host_gamma_value:
    mov ax,1
host_gamma_more:
    call host_gamma_bit
    jc host_gamma_value_done
    call host_gamma_bit
    rcl ax,1
    jmp host_gamma_more
host_gamma_value_done:
    ret
host_gamma_bit:
    shl dx,1
    jnz host_gamma_bit_done
    mov dh,byte ptr [si]
    inc si
    mov dl,128
    shl dx,1
host_gamma_bit_done:
    ret

emit_packed_code:
    ; CS source, original DS destination; caller checks bounds.
    push ds
    push es
    push ds
    pop es
    push cs
    pop ds
    call packed_room
    pop es
    pop ds
    ret
emit_raw_fragment:
    mov ax,di
    add ax,cx
    cmp ax,TEMPLATE+CODEOFF+CODECAP-1
    jbe raw_data_room
    jmp emit_limit
raw_data_room:
    push es
    push ds
    pop es
    rep movsb
    pop es
    xor ax,ax
    ret
packed_room:
    push bx
packed_token:
    xor cx,cx
    lodsb
    mov cl,al
    jcxz packed_done
    test al,128
    jnz packed_backref
packed_literal:
    lodsb
    mov byte ptr es:[di],al
    inc di
    loop packed_literal
    jmp packed_token
packed_backref:
    ; Host DATA only: reserved 128 = length + word distance;
    ; 129 = packed 4-bit length (4..19) and 12-bit distance.
    ; Existing runtime fragment tokens 131..255 remain unchanged.
    cmp al,128
    je packed_long
    cmp al,129
    je packed_medium
    and cl,127
    lodsb
    xor ah,ah
    jmp packed_distance
packed_long:
    lodsb
    mov cl,al
    lodsw
    jmp packed_distance
packed_medium:
    lodsw
    mov cl,ah
    shr cx,1
    shr cx,1
    shr cx,1
    shr cx,1
    add cl,4
    and ah,15
packed_distance:
    mov bx,di
    sub bx,ax
packed_repeat:
    mov al,byte ptr es:[bx]
    mov byte ptr es:[di],al
    inc bx
    inc di
    loop packed_repeat
    jmp packed_token
packed_done:
    pop bx
    ret

; Install a demand-linked near helper only once per emitted application.
; BX = host base slot; SI/CX = immutable fragment; DI = output cursor.
emit_shared_string:
    cmp word ptr [bx],0
    jne shared_string_call
    push bx
    call emit_jump
    mov dx,bx
    pop bx
    mov word ptr [bx],di
    push bx
    push dx
    call emit_fragment
    call emit_op_195
    pop bx
    call patch_relative
    pop bx
shared_string_call:
    call emit_op_232
    mov ax,word ptr [bx]
    jmp emit_relative_word
emit_fragment:
    lodsb
    call emit_byte
    loop emit_fragment
    ret

; Direct integer emission, using the NOWN16 A1/A3 accumulator load/store
; encoding. DI is the output cursor; SI is source. No interpreter.
compile_assignment:
    mov di,word ptr [CODEEND]
    call read_name
    jc assignment_bad
    call lookup_name
    jc assignment_unknown
    cmp byte ptr [bx+3],3
    je string_array_assignment
    cmp word ptr [bx+6],32759
    je frame_string_assignment
    cmp word ptr [bx+6],32758
    je frame_string_assignment
    cmp word ptr [bx+6],32763
    je dynamic_string_assignment
    cmp word ptr [bx+6],32761
    je long_assignment
    cmp word ptr [bx+6],32760
    je ref_assignment
    cmp word ptr [bx+6],32765
    je ref_assignment
    cmp word ptr [bx+6],32764
    je ref_assignment
    cmp word ptr [bx+6],32762
    je long_assignment
    cmp word ptr [bx+6],32767
    je long_assignment
    cmp word ptr [bx+6],32766
    je long_assignment
    cmp word ptr [bx+6],65535
    je assignment_const
    cmp word ptr [bx+6],65534
    je result_assignment
    cmp word ptr [bx+6],65533
    je stack_assignment
    cmp word ptr [bx+6],65532
    je dynamic_array_assignment
    cmp word ptr [bx+6],32768
    jb assignment_scalar
    cmp word ptr [bx+6],65533
    jb array_assignment
assignment_scalar:
    push word ptr [bx+6]
    push ax
    call skip_horizontal
    cmp byte ptr [si],61
    jne compact_island_micro_7692 ; compact branch to assignment_pop_bad
    inc si
    pop ax
    pop cx
    push cx
    push ax
    or cx,cx
    jnz string_assignment
    call integer_assignment_expr
    jc compact_island_micro_7692 ; compact branch to assignment_pop_bad
    call end_line
    jc compact_island_micro_7692 ; compact branch to assignment_pop_bad
    mov al,163
    call emit_byte
    pop ax
    call emit_word
    pop cx
    jmp assignment_done
ref_assignment:
long_assignment:
    push word ptr [bx+6]
    push ax
    call form_equals
    jc long_assign_bad
    mov bx,sp
    cmp word ptr [bx+2],32765
    jne numeric_assign_wide
    call integer_assignment_expr
    jc long_assign_bad
    jmp numeric_assign_rhs
compact_island_micro_7692:
    jmp assignment_pop_bad ; shared distant error exit
numeric_assign_wide:
    call typed_expression
    jc long_assign_bad
    mov bx,sp
    cmp word ptr [bx+2],32760
    je numeric_assign_single
    cmp word ptr [bx+2],32761
    je numeric_assign_single
    cmp word ptr [bx+2],32762
    jne numeric_assign_long
numeric_assign_single:
    call to_single
    jmp numeric_assign_rhs
numeric_assign_long:
    call widen_ax
numeric_assign_rhs:
    call end_line
    jc long_assign_bad
    pop ax
    pop dx
    call emit_numeric_store
    jmp assignment_done
long_assign_bad:
    pop ax
    pop ax
    jmp assignment_bad
frame_string_assignment:
    call tag_frame_string
dynamic_string_assignment:
    push ax
    call form_equals
    jc dyn_string_assign_bad
    call skip_horizontal
    push si
    push di
    mov di,RAWINPUTFUN
    call match_word
    pop di
    jc dyn_assign_normal
    pop ax
    call raw_input_args
    jc dyn_string_assign_bad
    call fio_emit_mark
    call emit_common_05
    pop ax
    cmp ax,65024
    jb dyn_raw_static
    call frame_string_symbol
    call frame_string_bx
    jmp dyn_raw_ready
dyn_raw_static:
    call emit_imm_187
dyn_raw_ready:
    call emit_op_185
    mov ax,word ptr [FIOSTATE]
    call emit_word
    mov ax,7
    call emit_imm_186
    call dyn_file_call
    jmp assignment_done
dyn_assign_normal:
    pop si
    call string_term
    jc dyn_string_assign_bad
    call crush_check_line ; b122 shared exact sequence
    jc dyn_string_assign_bad
    pop dx
    mov cx,3
    call dyn_string_emit
    jmp assignment_done
dyn_string_assign_bad:
    pop ax
    jmp assignment_bad
string_assignment:
    call skip_horizontal
    push si
    push di
    mov di,RAWINPUTFUN
    call match_word
    pop di
    jc string_assign_other
    pop ax ; discard saved source cursor after matching INPUT$
    call raw_input_args
    jc raw_input_bad
    call fio_install
    jc raw_input_bad
    call fio_emit_state
    pop ax ; destination offset
    call emit_imm_186
    pop ax ; destination capacity
    call emit_imm_185
    mov ax,7
    call emit_imm_184
    call emit_op_232
    mov ax,word ptr [FIOBASE]
    call emit_relative_word
    call error_file_check
    jmp assignment_done
raw_input_args:
    call function_open
    jc raw_input_fail
    call expression
    jc raw_input_fail
    call instr_comma
    jc raw_input_fail
    call fio_channel
    jc raw_input_fail
    call function_close
    jc raw_input_fail
    call end_line
    jc raw_input_fail
    call fio_state
    jc raw_input_fail
    mov ax,50825 ; MOV SI,AX (89 C6) requested byte count
    call emit_word
    clc
raw_input_fail:
    ret
raw_input_bad:
    jmp assignment_pop_bad
string_assign_other:
    pop si
    ; Recognize a complete native EDIT.Text RHS before ordinary string terms.
    ; Emit straight into destination: no second document-sized allocation.
    cmp word ptr [FORMMODE],0
    je string_assignment_normal
    push si
    call read_name
    jc string_assignment_restore
    call skip_horizontal
    cmp byte ptr [si],46
    jne string_assignment_restore
    pop ax
    push ax
    mov ax,4
    call flow_record
    pop dx ; original RHS cursor
    jc compact_island_micro_7783 ; compact branch to assignment_pop_bad
    mov bx,word ptr [bx+8]
    or bx,bx
    jz compact_island_micro_7783 ; compact branch to assignment_pop_bad
    cmp word ptr [bx],FLIST
    jne string_assign_window
    mov si,dx
    jmp string_assignment_normal
string_assign_window:
    call native_text_selector
    jc string_fs_read
    call end_line
    jc compact_island_micro_7783 ; compact branch to assignment_pop_bad
    ; AX=destination, CX=buffer capacity including NUL, BX=descriptor.
    call emit_op_184
    pop ax
    call emit_common_07
    pop ax
    inc ax
    call emit_word
    call emit_op_187
    mov ax,bx
    sub ax,TEXTPOOL-DATAPREFIXLEN
    call emit_common_02
    mov ax,FORMGETTEXT+TEMPLATE+CODEOFF
    call emit_relative_word
    jmp assignment_done
compact_island_micro_7783:
    jmp assignment_pop_bad ; shared distant error exit
string_fs_read:
    call fs_read_selector
    jc compact_island_micro_7783 ; compact branch to assignment_pop_bad
    call end_line
    jc compact_island_micro_7783 ; compact branch to assignment_pop_bad
    push dx
    push bx
    call install_fsm
    pop bx
    pop dx
    call crush_emit_pair ; b122 shared exact sequence
    pop ax
    call emit_common_07
    pop ax
    inc ax
    call emit_common_02
    mov ax,word ptr [FSMBASE]
    call emit_relative_word
    jmp assignment_done
 ; Select a live native window text member, never a menu record.
 ; SI remains at the dot on failure so the filesystem selector can retry.
native_text_selector:
    cmp bx,TEXTPOOL+FMENUCOUNT-DATAPREFIXLEN
    jb native_text_window
    cmp bx,TEXTPOOL+FORMDATALEN
    jb fs_selector_fail
native_text_window:
    cmp word ptr [bx],FPICT
    je fs_selector_fail
    cmp word ptr [bx],FTIMER
    je fs_selector_fail
    cmp word ptr [bx],FSCROLL
    je fs_selector_fail
    cmp word ptr [bx],FLIST
    je fs_selector_fail
    call crush_check_fs ; b122 shared exact sequence
    je fs_selector_fail
    push si
    inc si
    push di
    mov di,CAPTIONKW
    cmp word ptr [bx],FEDIT
    jne native_text_match
    mov di,TEXTKW
native_text_match:
    call form_try_property
    pop di
    jc native_text_restore
    pop ax
    clc
    ret
native_text_restore:
    pop si
    stc
    ret
fs_read_selector:
    call crush_check_fs ; b122 shared exact sequence
    jne fs_selector_fail
    inc si
    push di
    mov di,TEXTKW
    call form_try_property
    mov dx,0
    jnc string_fs_keyword
    call fs_member_type
    push ax
    mov di,SELECTPATHKW
    call form_try_property
    pop ax
    jc string_fs_standard
    mov dx,4 ; drive root
    cmp ax,49152
    je string_fs_keyword
    inc dx ; directory selection
    cmp ax,32784
    je string_fs_keyword
    jmp string_fs_bad
string_fs_standard:
    cmp ax,49152
    jne string_fs_pattern
    mov di,DRIVEKW
    call form_try_property
    mov dx,1
    jmp string_fs_keyword
string_fs_pattern:
    push ax
    mov di,FSPATHKW
    call form_try_property
    pop ax
    mov dx,3
    jnc string_fs_keyword
    or ax,ax
    jnz string_fs_bad
    mov di,PATTERNKW
    call form_try_property
    mov dx,2
string_fs_keyword:
    pop di
    ret
string_fs_bad:
    pop di
fs_selector_fail:
compact_tail_micro_7864:
    stc
    ret
string_assignment_restore:
    pop si
string_assignment_normal:
    call string_term
    jc assignment_pop_bad
    call crush_check_line ; b122 shared exact sequence
    jc assignment_pop_bad
    call emit_str_si
    call emit_op_191
    pop ax
    call emit_common_07
    pop ax
    call emit_word
    call crush_copy_string ; b122 shared exact sequence
    jmp assignment_done
 ; String arrays share the 4-byte descriptors, index helper and string
; allocator. Read copies to an owned temporary so later RHS calls cannot
; invalidate it; bounds errors return empty / ignore write.
string_array_atom:
    push ax
    call function_open
    jc str_array_read_bad
    call expression
    jc str_array_read_bad
    call function_close
    jc str_array_read_bad
    pop ax
    mov dx,4
    call dyn_emit_args
    mov ax,DYNINDEXOFF
    call dyn_call
    ; AX = empty pointer initially. If BX valid and [BX]!=0, use that.
    call reserve_temp_dyn_string
    jc compact_tail_micro_7864 ; compact branch to string_fail
    push ax
    call emit_common_05
    call emit_common_11
    mov ax,1908 ; JZ +7
    call emit_word
    mov ax,16259 ; CMP word ptr [BX],0 (83 3F 00)
    call emit_word
    xor al,al
    call emit_byte
    mov ax,628 ; JZ +2
    call emit_common_12
    call emit_op_187
    pop ax
    push ax
    call emit_word
    mov ax,5
    call str_array_mode
    pop ax
    jmp tag_dyn_string
str_array_read_bad:
    pop ax
    jmp string_fail
string_array_assignment:
    push ax
    call function_open
    jc str_array_write_bad
    call expression
    jc str_array_write_bad
    call function_close
    jc str_array_write_bad
    call emit_op_80 ; preserve index while RHS runs
    call form_equals
    jc str_array_write_bad
    call string_term
    jc str_array_write_bad
    call crush_check_line ; b122 shared exact sequence
    jc str_array_write_bad
    call emit_str_ax
    ; POP CX; PUSH AX; MOV AX,CX (index)
    mov ax,20569
    call emit_word
    mov ax,51337
    call emit_word
    pop ax
    mov dx,4
    call dyn_emit_args
    mov ax,DYNINDEXOFF
    call dyn_call
    mov al,88 ; POP AX (source)
    call emit_byte
    call emit_common_11
    mov ax,1652 ; JZ +6
    call emit_word
    call str_array_replace
    jmp assignment_done
str_array_write_bad:
    pop ax
    jmp assignment_bad
str_array_replace:
    mov ax,3
str_array_mode:
    call emit_imm_186
    xor ax,ax
    jmp dyn_call
; Dynamic numeric array support. Descriptor offsets are stable, data
; pointers are resolved on every access, including after a recursive RHS.
; BX symbol, AX descriptor -> DX element width (2/4), preserve AX.
dyn_width:
    mov dx,2
    cmp byte ptr [bx+3],0
    je dyn_width_done
    shl dx,1
    cmp byte ptr [bx+3],2
    jne dyn_width_done
    inc dx
dyn_width_done:
    ret
; AX descriptor, DX element width: emit MOV BX,descriptor / MOV CX,width.
dyn_emit_args:
    call emit_imm_187
    call emit_op_185
    mov ax,dx
    and ax,65534
    jmp emit_word
; Demand-link a single allocation/index runtime, with ordinary NE imports.
dyn_install:
    cmp word ptr [DYNBASE],0
    jne dyn_installed
    call emit_jump
    push bx
    mov word ptr [DYNBASE],di
    push si
    mov si,DYNBYTES
    mov cx,DYNLEN
    call emit_fragment
    pop si
    pop bx
    call patch_relative
dyn_installed:
    ret
; Optional activation runtime. CS metadata tables are emitted after a
; procedure's RET, shared heap dispatch is a single patched near jump.
temp_runtime_call:
    push ax
    cmp word ptr [TEMPRTBASE],0
    jne temp_runtime_ready
    call dyn_install
    call emit_jump
    push bx
    mov word ptr [TEMPRTBASE],di
    push si
    mov si,TEMPRTBYTES
    mov cx,TEMPRTLEN
    call emit_fragment
    pop si
    mov ax,word ptr [DYNBASE]
    call emit_relative_word
    pop bx
    call patch_relative
temp_runtime_ready:
    call emit_op_232
    pop ax
    add ax,word ptr [TEMPRTBASE]
    jmp emit_relative_word
; Called before native frame cleanup. Main has no callable entry; omit
; wrappers for leaf non-GUI procedures with only fixed scratch.
temp_leave_emit:
    cmp word ptr [TEMPCOUNT],0
    je temp_leave_emit_done
    cmp word ptr [TEMPDYN],0
    jne temp_leave_emit_needed
    cmp word ptr [PROCCALLS],0
    jne temp_leave_emit_needed
    jmp temp_leave_emit_done
temp_leave_emit_needed:
    mov cx,2
    call reserve_text
    jc temp_leave_emit_fail
    mov word ptr [TEMPSTATE],ax
    call emit_op_187
    mov word ptr [TEMPLEAVEPATCH],di
    call emit_common_09
    mov ax,TEMPLEAVEOFF
    call temp_runtime_call
temp_leave_emit_done:
compact_tail_micro_8071:
    clc
temp_leave_emit_fail:
    ret
; Late wrapper preserves old entry code for ordinary helpers; only routines
; with live scratch and reentry risk receive it. Event offsets already
; published in native descriptors use their initial JMP to reach it.
temp_finish_wrapper:
    cmp word ptr [TEMPLEAVEPATCH],0
    je compact_tail_micro_8071 ; compact branch to temp_finish_done
    mov ax,di
    sub ax,TEMPLATE+CODEOFF
    mov word ptr [TEMPTABLE],ax
    mov bx,word ptr [TEMPLEAVEPATCH]
    mov word ptr [bx],ax
    mov ax,word ptr [TEMPSTATE]
    call emit_word
    mov ax,word ptr [TEMPTOTAL]
    call emit_word
    mov ax,word ptr [DYNEMPTY]
    call emit_word
    ; Metadata is contiguous at the bottom of current procedure symbols.
    mov bx,word ptr [VARCOUNT]
    sub bx,word ptr [TEMPCOUNT]
    shl bx,1
    shl bx,1
    shl bx,1
    neg bx
    add bx,VARTABLE
    mov cx,word ptr [TEMPCOUNT]
temp_table_next:
    mov ax,word ptr [bx]
    call emit_word
    mov ax,word ptr [bx+4]
    call emit_word
    sub bx,8
    loop temp_table_next
    call emit_common_09
    cmp word ptr [PROCKIND],3
    je temp_wrapper_event
    mov bx,word ptr [PROCID]
    mov ax,word ptr [bx+8]
    mov word ptr [bx+8],di
    jmp temp_wrapper_target
temp_wrapper_event:
    mov bx,word ptr [TEMPEVENTJUMP]
    call patch_relative
    lea ax,[bx+2]
temp_wrapper_target:
    push ax
    call emit_op_187
    mov ax,word ptr [TEMPTABLE]
    call emit_word
    xor ax,ax
    call temp_runtime_call
    call emit_common_03
    mov ax,884 ; JZ +3 (skip jump to original body on allocation failure)
    call emit_word
    mov al,233
    call emit_byte
    pop ax
    call emit_relative_word
    ; Failed nested allocation did not touch outer data. Release only
    ; owned incoming BYVAL strings; return the type's default value.
    call enter_sub_frame
    mov word ptr [TEMPCLEANPARAMS],1
    call cleanup_local_strings
    mov word ptr [TEMPCLEANPARAMS],0
    call leave_sub_frame
    call emit_common_01
    call emit_common_10
    cmp word ptr [PROCKIND],2
    jne temp_failure_return
    cmp word ptr [PROCRET],3
    jne temp_failure_return
    call emit_common_05
temp_failure_return:
    mov ax,word ptr [PARAMCOUNT]
    or ax,ax
    jz temp_failure_plain
    push ax
    mov al,194
    call emit_byte
    pop ax
    call emit_word
    jmp temp_finish_check
temp_failure_plain:
    call emit_op_195
temp_finish_check:
    cmp di,TEMPLATE+CODEOFF+CODECAP
    jae temp_finish_fail
temp_finish_done:
    clc
    ret
temp_finish_fail:
    stc
    ret
; Optional file reader: one tail jump links all allocation/free requests
; back to the common heap core. Dynamic-only apps omit this fragment.
dyn_file_call:
    call dyn_install
    cmp word ptr [DYNFIOBASE],0
    jne dyn_file_linked
    call emit_jump
    push bx
    mov word ptr [DYNFIOBASE],di
    push si
    mov si,DYNFIOBYTES
    mov cx,DYNFIOLEN
    call emit_fragment
    pop si
    mov ax,word ptr [DYNBASE]
    call emit_relative_word
    pop bx
    call patch_relative
dyn_file_linked:
    call emit_op_232
    mov ax,word ptr [DYNFIOBASE]
    call emit_relative_word
    jmp error_file_check
dyn_gui_call:
    push ax ; entry offset, 0 for window text
    call dyn_install
    cmp word ptr [DYNGUIBASE],0
    jne dyn_gui_linked
    call emit_jump
    push bx
    mov word ptr [DYNGUIBASE],di
    push si
    mov si,DYNGUIBYTES
    mov cx,DYNGUILEN
    call emit_fragment
    pop si
    mov ax,word ptr [DYNBASE]
    call emit_relative_word
    pop bx
    call patch_relative
dyn_gui_linked:
    call emit_op_232
    pop ax
    add ax,word ptr [DYNGUIBASE]
    jmp emit_relative_word
; AX entry offset in dynamic runtime.
dyn_call:
    push ax
    call dyn_install
    call emit_op_232
    pop ax
    add ax,word ptr [DYNBASE]
    jmp emit_relative_word
compile_dyn_statement:
    mov di,word ptr [CODEEND]
    push dx
    call read_name
    jc dyn_stmt_bad_one
    call lookup_name
    jc dyn_stmt_bad_one
    cmp word ptr [bx+6],65532
    jne dyn_stmt_bad_one
    cmp byte ptr [bx+3],3
    jne dyn_stmt_numeric
    ; mark string-array ownership in high byte of resize operation.
    mov bx,sp
    or word ptr [bx],256
    mov dx,4
    jmp dyn_stmt_width_ready
dyn_stmt_numeric:
    call dyn_width
dyn_stmt_width_ready:
    push ax
    push dx
    mov bx,sp
    cmp byte ptr [bx+4],2
    je dyn_stmt_end
    call function_open
    jc dyn_stmt_bad
    call expression
    jc dyn_stmt_bad
    call function_close
    jc dyn_stmt_bad
dyn_stmt_end:
    call end_line
    jc dyn_stmt_bad
    pop dx
    pop ax
    call dyn_emit_args
    pop ax
    call emit_imm_186
    xor ax,ax
    call dyn_call
    jmp assignment_done
dyn_stmt_bad:
    pop ax
    pop ax
dyn_stmt_bad_one:
    stc
    pop ax
    ret
; Same evaluated index order as fixed arrays. Re-resolve after RHS calls.
dynamic_array_assignment:
    call dyn_width
    push ax
    push dx
    call function_open
    jc compact_island_micro_8313 ; compact branch to dyn_assign_bad
    call expression
    jc compact_island_micro_8313 ; compact branch to dyn_assign_bad
    call function_close
    jc compact_island_micro_8313 ; compact branch to dyn_assign_bad
    call emit_op_80
    call form_equals
    jc dyn_assign_bad
    mov bx,sp
    cmp word ptr [bx],4
    jae dyn_assign_long
    call expression
    jc dyn_assign_bad
    jmp dyn_assign_rhs
dyn_assign_long:
    call typed_expression
    jc dyn_assign_bad
    mov bx,sp
    cmp word ptr [bx],5
    jne dyn_assign_convert_long
    call to_single
    jmp dyn_assign_rhs
compact_island_micro_8313:
    jmp dyn_assign_bad ; shared distant error exit
dyn_assign_convert_long:
    call widen_ax
dyn_assign_rhs:
    call end_line
    jc dyn_assign_bad
    ; POP CX (index), PUSH AX, PUSH DX, MOV AX,CX
    mov ax,20569
    call emit_word
    mov ax,35154
    call emit_word
    mov al,200
    call emit_byte
    pop dx
    pop ax
    push dx
    call dyn_emit_args
    mov ax,DYNINDEXOFF
    call dyn_call
    ; POP DX, POP AX; OR BX,BX; JZ +2/+5; MOV [BX],AX; optional high word.
    mov ax,22618
    call emit_word
    call emit_common_11
    pop dx
    mov ax,628
    cmp dx,4
    jb dyn_assign_skip
    mov ax,1396
dyn_assign_skip:
    call emit_word
    mov ax,1929
    call emit_word
    cmp dx,4
    jb dyn_assign_done
    mov ax,22409 ; MOV [BX+2],DX: 89 57 02
    call emit_common_08
dyn_assign_done:
    jmp assignment_done
dyn_assign_bad:
    pop ax
    pop ax
    jmp assignment_bad
dynamic_array_atom:
    call dyn_width
    push ax
    push dx
    inc si
    call expression
    jc dyn_atom_bad
    call function_close
    jc dyn_atom_bad
    pop dx
    pop ax
    push dx
    call dyn_emit_args
    mov ax,DYNINDEXOFF
    call dyn_call
    ; zero default; load only if BX!=0
    call emit_common_01
    pop dx
    cmp dx,4
    jae dyn_atom_long
    call emit_common_11
    mov ax,628
    call emit_common_12
    jmp atom_word_done
dyn_atom_long:
    sub dx,3
    mov word ptr [NUMWIDE],dx
    call emit_common_10
    call emit_common_11
    mov ax,1396
    call emit_common_12
    mov ax,22411 ; MOV DX,[BX+2]
    call emit_common_08
    jmp atom_ok
dyn_atom_bad:
    pop ax
    pop ax
    jmp atom_bad

; Array accesses are checked using unsigned bounds (negative indexes fail).
; Invalid reads yield zero; invalid writes are ignored. No pointer aliasing.
array_assignment:
    push ax
    mov ax,word ptr [bx+6]
    and ax,32767
    push ax
    xor ax,ax
    mov al,byte ptr [bx+3]
    push ax
    call function_open
    jc compact_island_micro_8439 ; compact branch to array_assign_bad
    call expression
    jc compact_island_micro_8439 ; compact branch to array_assign_bad
    call function_close
    jc compact_island_micro_8439 ; compact branch to array_assign_bad
    call emit_op_80
    call form_equals
    jc array_assign_bad
    pop bx
    push bx
    or bx,bx
    jz array_assign_word
    call typed_expression
    jc array_assign_bad
    mov bx,sp
    cmp word ptr [bx],2
    jne array_assign_convert_long
    call to_single
    jmp array_assign_rhs
array_assign_convert_long:
    call widen_ax
    jmp array_assign_rhs
compact_island_micro_8439:
    jmp array_assign_bad ; shared distant error exit
array_assign_word:
    call expression
    jc array_assign_bad
array_assign_rhs:
    call end_line
    jc array_assign_bad
    mov al,91 ; POP BX (index)
    call emit_byte
    mov ax,64385 ; CMP BX,imm16 (81 FB)
    call emit_word
    pop bx ; array kind
    pop ax
    call emit_word
    or bx,bx
    jnz array_assign_wide
    mov ax,1655 ; JA +6 (skip shift/store)
    call emit_word
    mov ax,58321 ; SHL BX,1 (D1 E3)
    call emit_word
    mov ax,34697 ; MOV [BX+disp16],AX (89 87)
    call emit_word
    pop ax
    call emit_word
    jmp assignment_done
array_assign_wide:
    mov ax,3191 ; JA +12
    call emit_word
    mov ax,58321 ; SHL BX,1 twice
    call emit_word
    call emit_word
    mov ax,34697 ; store low
    call emit_word
    pop ax
    call emit_word
    add ax,2
    mov bx,38793 ; MOV [BX+disp16],DX (89 97)
    call emit_opcode_offset
    jmp assignment_done
array_assign_bad:
    pop ax
    jmp assignment_pop_bad
stack_assignment:
    push ax
    call form_equals
    jc stack_assign_bad
    call integer_assignment_expr
    jc stack_assign_bad
    call end_line
    jc stack_assign_bad
    mov ax,34441 ; MOV [BP+disp16],AX (89 86)
    call emit_word
    pop ax
    call emit_word
    jmp assignment_done
stack_assign_bad:
    pop ax
    jmp assignment_bad
result_assignment:
    call skip_horizontal
    inc si ; named_statement already verified equals
    call integer_assignment_expr
    jc assignment_bad
    call end_line
    jc assignment_bad
    mov ax,18057 ; 89 46
    call emit_common_16
    jmp assignment_done
assignment_done:
    call crush_save_end ; b122 shared exact sequence
    ret
assignment_pop_bad:
    pop ax
    pop cx
    jmp assignment_bad
assignment_unknown:
    mov word ptr [ERRREASON],UNKNOWNERR
    jmp assignment_bad
assignment_const:
    mov word ptr [ERRREASON],IMMUTABLEERR
assignment_bad:
    stc
    ret
emit_op_191:
    mov al,191
    jmp emit_byte
emit_op_161:
    mov al,161
    jmp emit_byte
emit_op_195:
    mov al,195
    jmp emit_byte
emit_op_254:
    mov al,254
    jmp emit_byte
emit_op_184:
    mov al,184
    jmp emit_byte
emit_op_232:
    mov al,232
    jmp emit_byte
emit_op_186:
    mov al,186
    jmp emit_byte
emit_op_187:
    mov al,187
    jmp emit_byte
emit_op_80:
    mov al,80
    jmp emit_byte
emit_op_185:
    mov al,185
    jmp emit_byte
emit_op_190:
    mov al,190
    jmp emit_byte
patch_relative:
    mov ax,di
crush_patch_ax:
    sub ax,bx
    sub ax,2
    mov word ptr [bx],ax
    ret
; Emit a two-byte instruction prefix followed by a 16-bit offset.
; AX=offset, BX=opcode; AX restored to offset for adjacent wide word.
 ; AX = target offset, DI = displacement field. Shared by relative CALL/JMP emission.
emit_relative_word:
    sub ax,di
    sub ax,2
    jmp emit_word
emit_imm_184:
    push ax
    call emit_op_184
    pop ax
    jmp emit_word
emit_imm_185:
    push ax
    call emit_op_185
    pop ax
    jmp emit_word
emit_imm_186:
    push ax
    call emit_op_186
    pop ax
    jmp emit_word
emit_imm_187:
    push ax
    call emit_op_187
    pop ax
    jmp emit_word
emit_imm_191:
    push ax
    call emit_op_191
    pop ax
    jmp emit_word
emit_opcode_offset:
    xchg ax,bx
    call emit_word
    xchg ax,bx
    jmp emit_word
emit_byte:
    cmp di,TEMPLATE+CODEOFF+CODECAP-1
    jae emit_limit
    mov byte ptr [di],al
    inc di
    ret
emit_word:
    cmp di,TEMPLATE+CODEOFF+CODECAP-1
    jae emit_limit
    mov word ptr [di],ax
    add di,2
    ret
emit_limit:
    mov word ptr [ERRREASON],CODEERR
    mov di,TEMPLATE+CODEOFF+CODECAP
    ret

; Recursive descent: XOR > OR > AND > comparison > arithmetic > signed atom.
; Logical operands are eagerly evaluated and normalized to canonical 0/1.
; BX = keyword, preserve output DI; restore SI if token does not match.
bool_keyword:
    push si
    push di
    mov di,bx
    call match_word
    pop di
    jc bool_kw_fail
    mov al,byte ptr [si]
    cmp al,95
    je bool_kw_fail
    cmp al,36
    je bool_kw_fail
    cmp al,48
    jb bool_kw_ok
    cmp al,57
    jbe bool_kw_fail
    and al,223
    cmp al,65
    jb bool_kw_ok
    cmp al,90
    jbe bool_kw_fail
bool_kw_ok:
    pop ax
    clc
    ret
bool_kw_fail:
    pop si
    stc
    ret
; Emit OR AX,AX followed by Boolean conversion; AL=conditional jump
; which skips INC AX on false. MOV preserves the comparison flags.
truth_ax:
    call truth_operand
    call emit_common_03
    mov al,116 ; JZ
    jmp truth_flags
truth_not:
    call truth_operand
    call emit_common_03
    mov al,117 ; JNZ
    jmp truth_flags
truth_operand:
    cmp word ptr [NUMWIDE],0
    je truth_operand_done
    cmp word ptr [NUMWIDE],2
    jne truth_wide
    call emit_common_17
truth_wide:
    mov ax,53257 ; OR AX,DX (09 D0)
    call emit_word
    call clear_numwide
truth_operand_done:
    ret
truth_flags:
    push ax
    call emit_op_184
    call emit_common_09
    pop ax
    mov ah,1
    call emit_word
    mov al,64 ; INC AX
    jmp emit_byte
; Normalize both operands, leaving lhs on the generated stack.
logic_push:
    call truth_ax
    jmp emit_op_80
logic_pop:
    push ax
    call truth_ax
    mov al,91
    call emit_byte
    pop ax
    jmp emit_word
integer_assignment_expr:
    call typed_expression
    jc compact_tail_micro_8677 ; compact branch to logic_return
    cmp word ptr [NUMWIDE],2
    jne integer_expression_check
    call single_narrow
    call clear_numwide
    clc
compact_tail_micro_8677:
    ret
single_narrow:
    cmp word ptr [NUMWIDE],2
    jne single_narrow_done
    mov ax,offset fp_f2w
    call fp_call
single_narrow_done:
    ret
expression:
    call typed_expression
    jc logic_return
integer_expression_check:
    cmp word ptr [NUMWIDE],0
    jne wide_integer_error
    clc
    ret
wide_integer_error:
    mov word ptr [ERRREASON],NUMERR
    stc
    ret
typed_expression:
    call logic_or
    jc logic_return
logic_xor_more:
    mov bx,XORKW
    call bool_keyword
    jc logic_ok
    call logic_push
    call logic_or
    jc logic_return
    mov ax,55345 ; XOR AX,BX (31 D8)
    call logic_pop
    jmp logic_xor_more
logic_or:
    call logic_and
    jc logic_return
logic_or_more:
    mov bx,ORKW
    call bool_keyword
    jc logic_ok
    call logic_push
    call logic_and
    jc logic_return
    mov ax,55305 ; OR AX,BX (09 D8)
    call logic_pop
    jmp logic_or_more
logic_and:
    call relation
    jc logic_return
logic_and_more:
    mov bx,ANDKW
    call bool_keyword
    jc logic_ok
    call logic_push
    call relation
    jc logic_return
    mov ax,55329 ; AND AX,BX (21 D8)
    call logic_pop
    jmp logic_and_more
logic_ok:
    clc
logic_return:
    ret

; Generated intermediate values use the application's stack, not compiler RAM.
; Typed arithmetic values: INTEGER in AX, LONG in DX:AX. Save only
; the words required at each expression site; widen signed operands on demand.
widen_ax:
    cmp word ptr [NUMWIDE],2
    jne widen_word
    mov ax,offset fp_f2i
    call fp_call
    mov word ptr [NUMWIDE],1
    ret
widen_word:
    cmp word ptr [NUMWIDE],0
    jne widen_done
    mov al,153 ; CWD
    call emit_byte
widen_done:
    ret
num_push:
    cmp word ptr [NUMWIDE],0
    je num_push_low
    mov al,82 ; PUSH DX
    call emit_byte
num_push_low:
    call emit_op_80
    mov ax,word ptr [NUMWIDE]
compact_tail_micro_8766:
    ret
; Arithmetic and comparisons require explicit CSNG for mixed SINGLE operands.
; MIN/MAX retain their documented implicit INTEGER promotion.
require_single_pair:
    cmp ax,2
    je require_single_left
    cmp word ptr [NUMWIDE],2
    je require_single_bad
    clc
    ret
require_single_left:
    cmp word ptr [NUMWIDE],2
    je require_single_ok
require_single_bad:
    mov word ptr [ERRREASON],NUMERR
    stc
    ret
require_single_ok:
    clc
    ret
num_pop:
    ; AX is left width, NUMWIDE is right width. Return combined width.
    cmp ax,2
    je num_pop_single
    cmp word ptr [NUMWIDE],2
    je num_pop_single
    push ax
    or ax,word ptr [NUMWIDE]
    jz num_pop_integer
    call widen_ax
    mov word ptr [NUMWIDE],1
    mov al,91 ; POP BX
    call emit_byte
    pop ax
    or ax,ax
    jz num_pop_extend
    mov al,89 ; POP CX
    jmp emit_byte
num_pop_extend:
    mov ax,55689 ; MOV CX,BX (89 D9)
    call emit_word
    mov ax,57809 ; SHL CX,1 (D1 E1)
    call emit_word
    mov ax,51481 ; SBB CX,CX (19 C9)
    jmp emit_word
num_pop_integer:
    pop ax
    mov al,91
    jmp emit_byte
arithmetic:
    call term
    jc compact_tail_micro_8766 ; compact branch to expr_return
expr_more:
    call skip_horizontal
    mov al,byte ptr [si]
    cmp al,43
    je expr_op
    cmp al,45
    jne expr_ok
expr_op:
    inc si
    push ax
    call num_push
    push ax
    call term
    pop ax
    pop bx
    jc expr_return
    call require_single_pair
    jc expr_return
    call num_pop
    cmp word ptr [NUMWIDE],2
    je expr_single
    cmp word ptr [NUMWIDE],0
    jne expr_wide
    cmp bl,43
    jne expr_sub
    mov ax,55297
    call emit_word
    jmp expr_more
expr_sub:
    mov ax,49961
    call emit_common_04
    jmp expr_more
expr_single:
    xor ax,ax
    cmp bl,43
    je expr_single_emit
    inc ax
expr_single_emit:
    call fp_emit_binary
    jmp expr_more
expr_wide:
    cmp bl,43
    jne expr_wide_sub
    mov ax,55297 ; ADD AX,BX
    call emit_word
    mov ax,51729 ; ADC DX,CX (11 CA)
    call emit_word
    jmp expr_more
expr_wide_sub:
    mov ax,49961 ; SUB BX,AX
    call emit_word
    mov ax,53529 ; SBB CX,DX (19 D1)
    call emit_common_04
    mov ax,51849 ; MOV DX,CX (89 CA)
    call emit_word
    jmp expr_more
expr_ok:
compact_tail_micro_8858:
    clc
expr_return:
compact_tail_micro_8860:
    ret
term:
    call atom
    jc compact_tail_micro_8860 ; compact branch to term_return
term_more:
    call skip_horizontal
    mov al,byte ptr [si]
    cmp al,42
    je term_symbol
    cmp al,47
    je term_symbol
    push di
    mov di,MODKW
    call try_keyword
    pop di
    jc compact_tail_micro_8858 ; compact branch to term_ok
    mov al,37
    jmp term_operator
term_symbol:
    inc si
term_operator:
    push ax
    call num_push
    push ax
    call atom
    pop ax
    pop bx
    jc compact_tail_micro_8860 ; compact branch to term_return
    call require_single_pair
    jc compact_tail_micro_8860
    call num_pop
    cmp word ptr [NUMWIDE],2
    je term_single
    cmp word ptr [NUMWIDE],0
    jne term_wide
    cmp bl,42
    jne term_divide
    mov ax,60407
    call emit_word
    jmp term_more
term_divide:
    ; NOWN16 integer semantics: divide/MOD by zero produce zero.
    ; Inline 8086 IDIV with zero and -1 guards; no runtime import.
    ; AX=quotient, DX=remainder, including wrapped -32768/-1.
    push si
    mov si,DIVBYTES
    mov cx,DIVLEN
term_div_byte:
    lodsb
    call emit_byte
    loop term_div_byte
    pop si
    cmp bl,37
    jne term_more
    mov ax,53385
    call emit_word
    jmp term_more
term_single:
    cmp bl,37
    je wide_integer_error
    mov ax,2
    cmp bl,42
    je term_single_emit
    inc ax
term_single_emit:
    call fp_emit_binary
    jmp term_more
term_wide:
    push bx
    push si
    cmp bl,42
    jne term_wide_div
    mov si,LONGMULBYTES
    mov cx,LONGMULLEN
    mov bx,LONGMULBASE
    jmp term_wide_call
term_wide_div:
    mov si,LONGDIVBYTES
    mov cx,LONGDIVLEN
    mov bx,LONGDIVBASE
term_wide_call:
    call emit_shared_string
    pop si
    pop bx
    cmp bl,37
    jne term_more
    mov ax,55433 ; remainder low -> AX
    call emit_word
    mov ax,51849 ; remainder high -> DX
    call emit_word
    jmp term_more
term_ok:
    clc
term_return:
    ret
atom:
    inc word ptr [DEPTH]
    cmp word ptr [DEPTH],16
    jbe atom_room
    mov word ptr [ERRREASON],EXPRERR
compact_jump_micro_8958:
    jmp atom_bad
atom_room:
    call clear_numwide
    call skip_horizontal
    mov bx,NOTKW
    call bool_keyword
    jc atom_try_true
    call atom
    jc compact_jump_micro_8958 ; compact branch to atom_bad
    call truth_not
    jmp atom_ok
atom_try_true:
    mov bx,TRUEKW
    call bool_keyword
    jc atom_try_false
    mov bx,1
    jmp atom_immediate
atom_try_false:
    mov bx,FALSEKW
    call bool_keyword
    jc atom_numeric
    xor bx,bx
    jmp atom_immediate
atom_numeric:
    mov al,byte ptr [si]
    cmp al,40
    je atom_paren
    cmp al,45
    je atom_sign
    cmp al,43
    je atom_sign
    cmp al,46
    je atom_real
    cmp al,48
    jb atom_var
    cmp al,57
    ja atom_var
    push si
atom_real_scan:
    inc si
    mov al,byte ptr [si]
    cmp al,48
    jb atom_real_test
    cmp al,57
    jbe atom_real_scan
atom_real_test:
    pop si
    cmp al,46
    je atom_real
    cmp al,33
    je atom_real
    and al,223
    cmp al,69
    je atom_real
    call read_number
    jc atom_bad
    cmp byte ptr [si],38 ; explicit LONG literal suffix &
    jne atom_number_width
    inc si
    jmp atom_number_long
atom_real:
    call real_literal
    jc atom_bad
    mov word ptr [NUMWIDE],2
    call emit_common_15
    jmp atom_immediate
atom_number_width:
    or cx,cx
    jz atom_immediate
atom_number_long:
    mov word ptr [NUMWIDE],1
    call emit_common_15
atom_immediate:
    call emit_op_184
    mov ax,bx
    call emit_word
    jmp atom_ok
; Expression literals retain the historical unsigned word bit pattern for
; 0..65535. Larger literals are LONG bit patterns, up to 0xffffffff.
; Return CX:BX, preserve BP and DI.
read_number:
    xor bx,bx
    xor cx,cx
    push bp
    mov bp,10
read_number_more:
    mov al,byte ptr [si]
    sub al,48
    cmp al,9
    ja read_number_done
    xor ah,ah
    push ax
    mov ax,bx
    mul bp
    push ax
    push dx
    mov ax,cx
    mul bp
    or dx,dx
    jnz read_number_bad3
    pop dx
    add ax,dx
    jc read_number_bad2
    mov cx,ax
    pop bx
    pop ax
    add bx,ax
    adc cx,0
    jc read_number_bad0
    inc si
    jmp read_number_more
read_number_bad3:
    pop ax
read_number_bad2:
    pop ax
    pop ax
read_number_bad0:
    pop bp
    jmp decimal_range
read_number_done:
    pop bp
    clc
    ret
; Parse one or more decimal digits, return BX; reject overflow.
read_decimal:
    mov al,byte ptr [si]
    sub al,48
    cmp al,9
    ja decimal_bad
    xor bx,bx
number_more:
    mov al,byte ptr [si]
    sub al,48
    cmp al,9
    ja number_done
    xor ah,ah
    push ax
    mov ax,bx
    mov bx,10
    mul bx
    pop bx
    or dx,dx
    jnz decimal_range
    add ax,bx
    jc decimal_range
    mov bx,ax
    inc si
    jmp number_more
number_done:
    clc
    ret
decimal_range:
    mov word ptr [ERRREASON],NUMERR
decimal_bad:
    stc
    ret
atom_var:
    mov bx,ERRNUMBERKW
    call bool_keyword
    jnc atom_error_number
    mov bx,ERRKW
    call bool_keyword
    jc atom_try_mouse
    cmp byte ptr [si],46
    je atom_error_bad
atom_error_number:
    call error_scope
    jc atom_error_bad
    mov ax,word ptr [ERRSTATE]
    call emit_imm_161
    jmp atom_word_done
atom_error_bad:
    jmp atom_bad
atom_try_mouse:
    mov bx,MOUSEXKW
    mov dx,FMOUSEPOS
    call bool_keyword
    jnc atom_global_mouse
    mov bx,MOUSEYKW
    mov dx,FMOUSEPOS+2
    call bool_keyword
    jnc atom_global_mouse
    mov bx,MOUSEBUTTONSKW
    mov dx,FMOUSEPOS+4
    call bool_keyword
    jc atom_not_mouse
atom_global_mouse:
    cmp word ptr [FORMMODE],0
    je atom_mouse_zero
    mov ax,dx
    call emit_imm_161
    jmp atom_word_done
atom_mouse_zero:
    call emit_common_01
    jmp atom_word_done
atom_not_mouse:
    xor dx,dx
    mov bx,SYSVER
    call bool_keyword
    jnc atom_system
    inc dx
    mov bx,SYSWIDTH
    call bool_keyword
    jnc atom_system
    inc dx
    mov bx,SYSHEIGHT
    call bool_keyword
    jnc atom_system
    inc dx
    mov bx,SYSDEPTH
    call bool_keyword
    jnc atom_system
    inc dx
    mov bx,SYSMEM
    call bool_keyword
    jnc atom_system
    xor dx,dx
    mov bx,ABSFUN
    call bool_keyword
    jnc atom_unary_math
    mov dx,12
    mov bx,SGNFUN
    call bool_keyword
    jnc atom_unary_math
    mov dx,125 ; JGE skips selecting lhs for MIN
    mov bx,MINFUN
    call bool_keyword
    jnc atom_minmax
    inc dx ; JLE for MAX
    mov bx,MAXFUN
    call bool_keyword
    jnc atom_minmax
    mov bx,RNDFUN
    call bool_keyword
    jnc atom_random
    jmp atom_conversion
atom_system:
    push dx
    mov ax,dx
    call emit_imm_184
    push si
    mov si,SYSBYTES
    mov cx,SYSLEN
    mov bx,SYSBASE
    call emit_shared_string
    pop si
    pop dx
    cmp dx,4
    jne atom_word_done
    mov word ptr [NUMWIDE],1
    jmp atom_ok
atom_random:
    call function_open
    jc atom_math_error
    call function_close
    jc atom_math_error
    call rnd_state
    jc atom_math_error
    mov ax,word ptr [RNDSTATE]
    call emit_imm_187
    push si
    mov si,UTIL6
    mov cx,UTIL6LEN
    mov bx,RNDBASE
    call emit_shared_string
    pop si
    jmp atom_word_done
atom_unary_math:
    push dx
    call fp_conversion_arg
    pop dx
    jc atom_math_error
    mov bx,word ptr [NUMWIDE]
    shl bx,1
    shl bx,1
    add bx,dx
    push si
    mov si,word ptr [bx+UNARYTABLE]
    mov cx,word ptr [bx+UNARYTABLE+2]
    call emit_fragment
    pop si
    or dx,dx
    jnz atom_math_word
    jmp atom_ok
atom_math_word:
    jmp atom_word_done
atom_math_error:
    jmp atom_bad
atom_minmax:
    push dx
    call function_open
    jc atom_minmax_bad
    call typed_expression
    jc atom_minmax_bad
    call num_push
    push ax
    call instr_comma
    jc atom_minmax_two_bad
    call typed_expression
    jc atom_minmax_two_bad
    call function_close
    jc atom_minmax_two_bad
    pop ax
    pop bx
    call num_pop
    push bx
    cmp word ptr [NUMWIDE],0
    jne minmax_wide
    mov ax,49977 ; CMP BX,AX
    call emit_word
    pop ax
    mov ah,2
    call emit_common_04
    jmp atom_ok
minmax_wide:
    ; Preserve both operands around the shared comparison helper.
    mov ax,21072 ; PUSH AX / PUSH DX (50 52)
    call emit_word
    mov ax,20819 ; PUSH BX / PUSH CX (53 51)
    call emit_word
    call emit_compare_wide
    mov ax,23385 ; POP CX / POP BX (59 5B)
    call emit_word
    mov ax,22618 ; POP DX / POP AX (5A 58)
    call emit_word
    pop ax
    mov ah,4
    call emit_common_04
    mov ax,51849 ; MOV DX,CX
    call emit_word
    jmp atom_ok
atom_minmax_two_bad:
    pop ax
atom_minmax_bad:
    pop ax
    jmp atom_bad
atom_conversion:
    mov bx,CSNGKW
    call bool_keyword
    jnc atom_convert_single
    mov bx,CLNGKW
    call bool_keyword
    jnc atom_convert_long
    mov bx,CINTKW
    call bool_keyword
    jnc atom_convert_int
    jmp atom_var_old
atom_convert_single:
    call function_open
    jc compact_island_micro_9157 ; compact branch to atom_bad
    call string_starts
    jc atom_convert_single_numeric
    call string_term
    jc compact_island_micro_9157 ; compact branch to atom_bad
    push ax
    call function_close
    pop ax
    jc compact_island_micro_9157 ; compact branch to atom_bad
    call emit_str_si
    mov ax,offset fp_parse
    call fp_call
    mov word ptr [NUMWIDE],2
    jmp atom_ok
atom_convert_single_numeric:
    call typed_expression
    jc compact_island_micro_9157 ; compact branch to atom_bad
    call function_close
    jc compact_island_micro_9183 ; compact branch to atom_bad
    call to_single
    jmp atom_ok
atom_convert_long:
    call fp_conversion_arg
    jc compact_island_micro_9183 ; compact branch to atom_bad
    call widen_ax
    mov word ptr [NUMWIDE],1
    jmp atom_ok
compact_island_micro_9157:
    jmp atom_bad ; shared distant error exit
atom_convert_int:
    call fp_conversion_arg
    jc compact_island_micro_9183 ; compact branch to atom_bad
    call single_narrow
    call clear_numwide
    jmp atom_ok
fp_conversion_arg:
    call function_open
    jc fp_conversion_done
    call typed_expression
    jc fp_conversion_done
    call function_close
fp_conversion_done:
    ret
atom_var_old:
    push si
    mov bx,LOWORDK
    call bool_keyword
    jnc atom_lowword
    mov bx,HIWORDK
    call bool_keyword
    jnc atom_hiword
    mov bx,MAKELONGK
    call bool_keyword
    jnc atom_makelong
    jmp atom_wide_name_restore
compact_island_micro_9183:
    jmp atom_bad ; shared distant error exit
atom_hiword:
    call function_open
    jc atom_wide_name_restore
    pop ax
    call typed_expression
    jc compact_island_micro_9183 ; compact branch to atom_bad
    call widen_ax
    call function_close
    jc compact_island_micro_9183 ; compact branch to atom_bad
    mov ax,53385 ; MOV AX,DX
    call emit_word
    jmp atom_word_done
atom_lowword:
    call function_open
    jc atom_wide_name_restore
    pop ax
    call typed_expression
    jc compact_island_micro_9183 ; compact branch to atom_bad
    call function_close
    jc compact_island_micro_9183 ; compact branch to atom_bad
atom_word_done:
    call clear_numwide
    jmp atom_ok
atom_makelong:
    call function_open
    jc atom_wide_name_restore
    pop ax
    call expression
    jc compact_island_micro_9183 ; compact branch to atom_bad
    call emit_op_80
    call instr_comma
    jc compact_island_micro_9183 ; compact branch to atom_bad
    call expression
    jc compact_island_micro_9183 ; compact branch to atom_bad
    call function_close
    jc atom_bad
    mov ax,49801 ; MOV DX,AX (89 C2)
    call emit_word
    mov al,88 ; POP AX
    call emit_byte
    mov word ptr [NUMWIDE],1
    jmp atom_ok
atom_wide_name_restore:
    pop si
atom_var_existing:
    push si
    mov bx,UBOUNDFUN
    call bool_keyword
    jnc atom_upper_bound
    mov bx,LBOUNDFUN
    call bool_keyword
    jc atom_try_asc
    xor dx,dx
    jmp atom_bound_open
atom_upper_bound:
    mov dx,32767
atom_bound_open:
    call function_open
    jc atom_name_restore
    pop ax
    push dx
    call read_name
    jc atom_bound_bad
    call lookup_name
    jc atom_bound_bad
    cmp word ptr [bx+6],65532
    jne atom_bound_bad
dynamic_array_bound:
    push ax
    call function_close
    pop ax
    jc atom_bound_bad
    add ax,2
    call emit_imm_161
    pop dx
    or dx,dx
    jnz dynamic_bound_dec
    ; OR AX,AX; JZ +3; MOV AX,1; DEC AX
    call emit_common_03
    mov ax,884
    call emit_word
    call emit_common_13
dynamic_bound_dec:
    mov al,72
    call emit_byte
    jmp atom_word_done
atom_bound_bad:
    pop dx
compact_jump_micro_9288:
    jmp atom_bad
atom_try_asc:
    mov bx,ASCFUN
    call bool_keyword
    jc atom_try_val
    call function_open
    jc atom_name_restore
    pop ax
    call string_term
    jc compact_jump_micro_9288 ; compact branch to atom_bad
    call function_close
    jc compact_jump_micro_9288 ; compact branch to atom_bad
    cmp ax,62976
    jae atom_asc_dynamic
    push ax
    call emit_common_01
    mov al,160 ; MOV AL,[disp16]
    call emit_byte
    pop ax
    call emit_word
    call clear_numwide
    jmp atom_ok
atom_asc_dynamic:
    call emit_str_si
    call emit_common_01
    mov ax,1162 ; MOV AL,[SI] (8A 04)
    call emit_word
    jmp atom_word_done
atom_try_val:
    push di
    mov di,VALFUN
    call match_word
    pop di
    jc atom_try_len
    ; Recognize VAL only when followed by an opening parenthesis, so
    ; integer variables named Value or Val are not accidentally consumed.
    call function_open
    jc atom_name_restore
    pop ax
    call string_term
    jc compact_island_micro_9363 ; compact branch to atom_bad
    call function_close
    jc compact_island_micro_9363 ; compact branch to atom_bad
    call emit_str_si
    push si
    mov si,VALBYTES
    mov cx,VALLEN
    call emit_fragment
    pop si
    call clear_numwide
    jmp atom_ok
atom_try_len:
    pop si
    push si
    push di
    mov di,LENFUN
    call match_word
    pop di
    jc atom_try_instr
    call function_open
    jc atom_name_restore
    pop ax
    call string_term
    jc compact_island_micro_9363 ; compact branch to atom_bad
    call function_close
    jc compact_island_micro_9363 ; compact branch to atom_bad
    call emit_str_si
    push si
    mov si,LENBYTES
    mov cx,LENLEN
    call emit_fragment
    pop si
    call clear_numwide
    jmp atom_ok
compact_island_micro_9363:
    jmp atom_bad ; shared distant error exit
atom_try_instr:
    pop si
    push si
    push di
    mov di,INSTRFUN
    call match_word
    pop di
    jc atom_try_exists
    call function_open
    jc atom_name_restore
    pop ax
    ; Count top-level commas without modifying source or compiler state.
    push si
    xor bx,bx
    xor cx,cx
instr_scan:
    lodsb
    cmp al,32
    jb instr_scan_control
    cmp al,34
    je instr_scan_quote
    cmp al,40
    je instr_scan_open
    cmp al,41
    je instr_scan_close
    cmp al,44
    jne instr_scan
    or bx,bx
    jnz instr_scan
    inc cx
    jmp instr_scan
instr_scan_control:
    cmp al,9
    je instr_scan
    jmp instr_scan_bad
instr_scan_quote:
    lodsb
    cmp al,32
    jb instr_scan_bad
    cmp al,34
    jne instr_scan_quote
    jmp instr_scan
instr_scan_open:
    inc bx
    jmp instr_scan
instr_scan_close:
    or bx,bx
    jz instr_scan_done
    dec bx
    jmp instr_scan
instr_scan_bad:
    pop si
compact_jump_micro_9416:
    jmp atom_bad
instr_scan_done:
    pop si
    cmp cx,1
    je instr_default
    cmp cx,2
    jne compact_jump_micro_9416 ; compact branch to atom_bad
    call expression
    jc compact_jump_micro_9416 ; compact branch to atom_bad
    call instr_comma
    jc compact_jump_micro_9416 ; compact branch to atom_bad
    jmp instr_start_push
instr_default:
    call emit_common_13
instr_start_push:
    mov al,80 ; push runtime start
    call emit_byte
    call string_term
    jc compact_jump_micro_9416 ; compact branch to atom_bad
    cmp ax,62976
    jb instr_text_ready
    push ax
    call reserve_temp_dyn_string
    pop bx
    jc compact_jump_micro_9416 ; compact branch to atom_bad
    push ax
    mov dx,ax
    mov ax,bx
    mov cx,3
    call dyn_string_emit
    pop ax
    add ax,62976-DATAPREFIXLEN
instr_text_ready:
    call emit_str_ax
    mov al,80 ; push text pointer across second expression
    call emit_byte
    call instr_comma
    jc compact_jump_micro_9416 ; compact branch to atom_bad
    call string_term
    jc atom_bad
    call function_close
    jc atom_bad
    call emit_str_di
    mov ax,22622 ; POP SI / POP AX (5E 58)
    call emit_word
    push si
    mov si,INSTRBYTES
    mov cx,INSTRLEN
    call emit_fragment
    pop si
    call clear_numwide
    jmp atom_ok
instr_comma:
    call skip_horizontal
    cmp byte ptr [si],44
    jne instr_comma_bad
    inc si
    clc
    ret
instr_comma_bad:
    stc
    ret
atom_try_exists:
    pop si
    push si
    push di
    mov di,FILEEXISTSFUN
    call match_word
    pop di
    jc atom_try_eof
    call function_open
    jc atom_name_restore
    pop ax
    call string_term
    jc compact_island_micro_9525 ; compact branch to atom_bad
    call function_close
    jc compact_island_micro_9525 ; compact branch to atom_bad
    call emit_str_dx
    push si
    mov si,EXISTSBYTES
    mov cx,EXISTSLEN
    call emit_fragment
    pop si
    call clear_numwide
    jmp atom_ok
atom_try_eof:
    pop si
    push si
    push di
    mov di,EOFFUN
    call match_word
    pop di
    jc atom_try_bin
    call function_open
    jc atom_name_restore
    pop ax
    call fio_channel_number
    jc compact_island_micro_9525 ; compact branch to atom_bad
    call function_close
    jc compact_island_micro_9525 ; compact branch to atom_bad
    mov ax,5
    xor cx,cx
    xor dx,dx
    call fio_emit
    jc compact_island_micro_9525 ; compact branch to atom_bad
    jmp atom_ok
compact_island_micro_9525:
    jmp atom_bad ; shared distant error exit
atom_try_bin:
    pop si
    push si
    mov dx,6
    mov bx,LOCFUN
    call bool_keyword
    jnc atom_position
    inc dx
    mov bx,LOFFUN
    call bool_keyword
    jnc atom_position
    inc dx
    mov bx,CHDIRFUN
    call bool_keyword
    jnc atom_directory
    inc dx
    mov bx,MKDIRFUN
    call bool_keyword
    jnc atom_directory
    inc dx
    mov bx,RMDIRFUN
    call bool_keyword
    jc atom_try_network
atom_directory:
    call function_open
    jc atom_name_restore
    pop ax
    push dx
    call string_term
    jc atom_bin_bad
    call function_close
    jc atom_bin_bad
    call emit_str_ax
    mov word ptr [FIOSELECT],0
    pop cx
    call bin_call
    jc atom_bin_error
    jmp atom_word_done
atom_position:
    call function_open
    jc atom_name_restore
    pop ax
    push dx
    call fio_channel_number
    jc atom_bin_bad
    call function_close
    jc atom_bin_bad
    pop cx
    call bin_call
    jc atom_bin_error
    mov word ptr [NUMWIDE],1
    jmp atom_ok
atom_bin_bad:
    pop dx
atom_bin_error:
    jmp atom_bad
atom_try_network:
    jmp atom_try_filecopy
atom_try_filecopy:
    pop si
    push si
    mov dx,14
    mov bx,FILECOPYFUN
    call bool_keyword
    jnc atom_file_pair
    mov dx,16
    mov bx,FILERENAMEFUN
    call bool_keyword
    jnc atom_file_pair
    mov bx,FILEKILLFUN
    call bool_keyword
    jc atom_try_fileerror
    call function_open
    jc atom_name_restore
    pop ax
    call string_term
    jc atom_bin_error
    call function_close
    jc atom_bin_error
    call emit_str_ax
    mov cx,15
    call fileutil_call
    jc atom_bin_error
    jmp atom_word_done
atom_file_pair:
    call function_open
    jc atom_name_restore
    pop ax
    push dx
    call string_term
    jc atom_file_pair_bad
    ; Copy source path into a bounded per-site buffer before evaluating
    ; destination, which can call a function that changes source storage.
    push ax
    mov cx,128
    call reserve_temp_text
    pop dx
    jc atom_file_pair_bad
    push ax
    xchg ax,dx
    call emit_str_si
    pop ax
    push ax
    call emit_imm_191
    mov ax,127
    call emit_imm_185
    call crush_copy_string ; b122 shared exact sequence
    call instr_comma
    jc atom_file_pair_temp_bad
    call string_term
    jc atom_file_pair_temp_bad
    call function_close
    jc atom_file_pair_temp_bad
    call emit_str_dx
    pop ax
    call emit_imm_184
    pop cx
    call fileutil_call
    jc atom_bin_error
    jmp atom_word_done
atom_file_pair_temp_bad:
    pop ax
atom_file_pair_bad:
    pop ax
    jmp atom_bad
atom_try_fileerror:
atom_try_shellerror:
    pop si
    push si
    push di
    mov di,SHELLERRORFUN
    call match_word
    pop di
    jc atom_name_restore
    call function_open
    jc atom_name_restore
    pop ax
    call function_close
    jc compact_island_micro_9564 ; compact branch to atom_bad
    call shell_install
    jc compact_island_micro_9564 ; compact branch to atom_bad
    call emit_op_161
    mov ax,word ptr [SHELLSTATE]
    call emit_word
    jmp atom_ok
compact_island_micro_9564:
    jmp atom_bad ; shared distant error exit
atom_name_restore:
    pop si
    call read_name
    jc compact_island_micro_9564 ; compact branch to atom_bad
    call skip_horizontal
    cmp byte ptr [si],40
    jne atom_lookup
    call lookup_name
    jc atom_call
    cmp word ptr [bx+6],32768
    jb atom_call
    cmp word ptr [bx+6],65533
    jb atom_array
atom_call:
    inc si
    mov ax,2
    call flow_record
    jc compact_island_micro_9564 ; compact branch to atom_bad
    push bx
    call call_arguments
    pop bx
    jc compact_island_micro_9564 ; compact branch to atom_bad
    cmp word ptr [NUMWIDE],3
    je compact_island_micro_9564 ; compact branch to atom_bad
    mov al,232
    call flow_reference
    jc compact_island_micro_9564 ; compact branch to atom_bad
    jmp atom_ok
atom_array:
    cmp byte ptr [bx+3],3
    je compact_island_micro_9564 ; compact branch to atom_bad
    cmp word ptr [bx+6],65532
    je dynamic_array_atom
    push ax
    mov ax,word ptr [bx+6]
    and ax,32767
    push ax
    xor ax,ax
    mov al,byte ptr [bx+3]
    push ax
    inc si
    call expression
    jc atom_array_bad
    call function_close
    jc atom_array_bad
    mov al,61 ; CMP AX,imm16
    call emit_byte
    pop bx
    pop ax
    call emit_word
    or bx,bx
    jnz atom_array_wide
    mov ax,2423 ; JA +9 -> zero result (77 09)
    call emit_word
    mov ax,57553 ; SHL AX,1 (D1 E0)
    call emit_common_14
    pop ax
    call emit_word
    mov ax,747 ; JMP +2 (EB 02)
    call emit_word
    call emit_common_01
    jmp atom_ok
atom_array_wide:
    mov word ptr [NUMWIDE],bx
    mov ax,3959 ; JA +15
    call emit_word
    mov ax,57553 ; SHL AX,1 twice
    call emit_word
    call emit_common_14
    pop ax
    call emit_word
    add ax,2
    mov bx,38795 ; MOV DX,[BX+disp16] (8B 97)
    call emit_opcode_offset
    mov ax,1259 ; JMP +4
    call emit_word
    call emit_common_01
    call emit_common_10
    jmp atom_ok
atom_array_bad:
    pop ax
    pop ax
    pop ax
    jmp atom_bad
atom_lookup:
    cmp byte ptr [si],46
    je atom_selection
    call lookup_name
    jnc atom_found
    mov word ptr [ERRREASON],UNKNOWNERR
compact_jump_micro_9666:
    jmp atom_bad
atom_selection:
atom_selection_form:
    cmp word ptr [FORMMODE],0
    je compact_jump_micro_9666 ; compact branch to atom_bad
    mov ax,4
    call flow_record
    jc compact_jump_micro_9666 ; compact branch to atom_bad
    mov bx,word ptr [bx+8]
    or bx,bx
    jz compact_jump_micro_9666 ; compact branch to atom_bad
    cmp bx,TEXTPOOL+FMENUCOUNT-DATAPREFIXLEN
    jb atom_aux_ok
    cmp bx,TEXTPOOL+FORMDATALEN
    jb compact_jump_micro_9666 ; compact branch to atom_bad
atom_aux_ok:
    inc si
    cmp word ptr [bx],FTIMER
    jne atom_window_property
    push di
    call timer_keyword
    pop di
    jc compact_jump_micro_9666
    mov ax,bx
    sub ax,TEXTPOOL-DATAPREFIXLEN
    add ax,dx
    call emit_imm_161
    jmp atom_ok
atom_window_property:
    push di
    mov di,VISIBLEKW
    mov dx,4096
    call form_try_property
    jnc atom_state_found
    mov di,ENABLEDKW
    mov dx,2048
    call form_try_property
    jnc atom_state_found
    cmp word ptr [bx],FCLASS
    je atom_not_state
    cmp word ptr [bx],FLABEL
    je atom_not_state
    mov di,TABSTOPKW
    mov dx,1
    call form_try_property
    jc atom_not_state
atom_state_found:
    pop di
    mov cx,FORMGETSTATE
    jmp atom_native_read
atom_not_state:
    call geometry_keyword
    jc atom_not_geometry
    pop di
    sub dx,8
    mov cx,FORMGEOMETRY
    jmp atom_native_read
atom_not_geometry:
    pop di
    cmp word ptr [bx],FCLASS
    jne atom_edit_selection
    cmp bx,TEXTPOOL+FROOT-DATAPREFIXLEN
    je atom_startup_client
    push di
    mov di,CLIENTWKW
    mov dx,16
    call form_try_property
    jnc atom_aux_client
    mov di,CLIENTHKW
    mov dx,18
    call form_try_property
atom_aux_client:
    pop di
    jc compact_jump_micro_9666
    mov cx,FORMGEOMETRY
    jmp atom_native_read
atom_startup_client:
    push di
 atom_client_width:
    mov di,CLIENTWKW
    call form_try_property
    mov dx,FRECT+4
    jnc atom_client_done
    mov di,CLIENTHKW
    call form_try_property
    mov dx,FRECT+6
atom_client_done:
    pop di
    jc atom_bad
    call emit_op_161
    mov ax,dx
    call emit_word
    jmp atom_ok
atom_edit_selection:
    cmp word ptr [bx],FPICT
    jne atom_other_selection
    push di
    mov di,PICTUREWKW
    mov dx,2
    call form_try_property
    jnc atom_picture_dimension
    mov di,PICTUREHKW
    mov dx,4
    call form_try_property
atom_picture_dimension:
    pop di
    jc atom_bad
    mov ax,word ptr [bx+6]
    add ax,dx
    call emit_imm_161
    jmp atom_ok
atom_other_selection:
    cmp word ptr [bx],FSCROLL
    jne atom_list_test
    push di
    call scroll_keyword
    pop di
    jc compact_island_micro_9771
    mov ax,word ptr [bx+6]
    add ax,dx
    call emit_imm_161
    jmp atom_ok
atom_list_test:
    cmp word ptr [bx],FLIST
    jne atom_fs_test
    push di
    mov di,COUNTKW
    call form_try_property
    pop di
    jc atom_list_value
    mov dx,1036 ; LB_GETCOUNT
    jmp atom_list_read
atom_list_value:
    push di
    call try_value_property
    pop di
    jc atom_list_selected
    mov dx,1033
    jmp atom_list_read
atom_list_selected:
    test byte ptr [bx+4],8
    jz compact_island_micro_9771
    push di
    mov di,SELECTEDKW
    call form_try_property
    pop di
    jc compact_island_micro_9771
    push bx
    call function_open
    jc atom_list_selected_bad
    call expression
    jc atom_list_selected_bad
    call function_close
    jc atom_list_selected_bad
    pop bx
    mov dx,1032 ; LB_GETSEL
    mov cx,FORMLISTSEL
    jmp atom_native_read
atom_list_selected_bad:
    pop bx
    jmp atom_bad
atom_list_read:
    call emit_common_01
    mov cx,FORMSETCHECK
    jmp atom_native_read
atom_fs_test:
    call crush_check_fs ; b122 shared exact sequence
    jne atom_edit_normal
    push di
    call try_value_property
    pop di
    jc compact_island_micro_9771 ; compact branch to atom_bad
    call emit_common_01
    mov dx,1033 ; Win16 LB_GETCURSEL (WM_USER+9)
    mov cx,FORMSETCHECK
    jmp atom_native_read
atom_edit_normal:
    cmp word ptr [bx],FBUTTON
    jne atom_edit_only
    ; Only CHECKBOX/RADIO have a nonzero button style.
    cmp word ptr [bx+4],0
    je compact_island_micro_9771
    push di
    call try_value_property
    pop di
    jc compact_island_micro_9771
    call emit_common_01
    mov dx,1024 ; early Win16 BM_GETCHECK
    cmp word ptr [WIN3PROFILE],0
    je atom_check_read
    mov dx,240 ; Windows 3 BM_GETCHECK
atom_check_read:
    mov cx,FORMSETCHECK
    jmp atom_native_read
atom_edit_only:
    cmp word ptr [bx],FEDIT
    jne compact_island_micro_9771 ; compact branch to atom_bad
    push di
    call selection_keyword
    pop di
    jc compact_island_micro_9771 ; compact branch to atom_bad
    mov cx,FORMGETSEL
atom_native_read:
    push cx
    call emit_common_06
    call emit_op_187
    mov ax,bx
    sub ax,TEXTPOOL-DATAPREFIXLEN
    call emit_common_02
    pop ax
    add ax,TEMPLATE+CODEOFF
    call emit_relative_word
    jmp atom_ok
atom_found:
    cmp word ptr [bx+6],65534
    jne atom_const
    mov ax,18059 ; 8B 46
    call emit_common_16
    jmp atom_ok
compact_island_micro_9771:
    jmp atom_bad ; shared distant error exit
atom_const:
    cmp word ptr [bx+6],65535
    jne atom_integer
    mov bx,ax
    jmp atom_immediate
atom_integer:
    cmp word ptr [bx+6],65533
    jne atom_static_integer
    mov bx,34443 ; MOV AX,[BP+disp16] (8B 86)
    call emit_opcode_offset
    jmp atom_ok
atom_static_integer:
    cmp word ptr [bx+6],32760
    je atom_reference
    cmp word ptr [bx+6],32761
    je atom_single_local
    cmp word ptr [bx+6],32765
    je atom_reference
    cmp word ptr [bx+6],32764
    je atom_reference
    cmp word ptr [bx+6],32766
    je atom_long_local
    cmp word ptr [bx+6],32762
    je atom_single
    cmp word ptr [bx+6],32767
    je atom_long
    cmp word ptr [bx+6],0
    jne compact_island_micro_9771 ; compact branch to atom_bad
    call emit_imm_161
    jmp atom_ok
atom_reference:
    push word ptr [bx+6]
    call ref_pointer
    mov ax,1931 ; MOV AX,[BX] (8B 07)
    call emit_word
    pop bx
    cmp bx,32760
    jne atom_ref_not_single
    mov word ptr [NUMWIDE],2
    jmp atom_ref_wide
atom_ref_not_single:
    cmp bx,32764
    jne atom_ok
    mov word ptr [NUMWIDE],1
atom_ref_wide:
    mov ax,22411 ; MOV DX,[BX+2] (8B 57 02)
    call emit_common_08
    jmp atom_ok
atom_single_local:
    mov word ptr [NUMWIDE],2
    jmp atom_wide_local
atom_long_local:
    mov word ptr [NUMWIDE],1
atom_wide_local:
    mov bx,34443 ; MOV AX,[BP+disp16]
    call emit_opcode_offset
    add ax,2
    mov bx,38539 ; MOV DX,[BP+disp16] (8B 96)
    call emit_opcode_offset
    jmp atom_ok
atom_single:
    mov word ptr [NUMWIDE],2
    jmp atom_wide_global
atom_long:
    mov word ptr [NUMWIDE],1
atom_wide_global:
    call emit_imm_161
    add ax,2
    mov bx,5771 ; MOV DX,[disp16] (8B 16)
    call emit_opcode_offset
    jmp atom_ok
atom_paren:
    inc si
    call typed_expression
    jc atom_bad
    call skip_horizontal
    cmp byte ptr [si],41
    jne atom_bad
    inc si
    jmp atom_ok
atom_sign:
    inc si
    push ax
    call atom
    pop bx
    jc atom_bad
    cmp bl,45
    jne atom_ok
    cmp word ptr [NUMWIDE],2
    jne atom_neg_integer
    mov ax,62081 ; XOR DX,8000 (81 F2)
    call emit_word
    mov ax,32768
    call emit_word
    jmp atom_ok
atom_neg_integer:
    cmp word ptr [NUMWIDE],0
    je atom_neg_word
    mov ax,56055 ; NEG DX (F7 DA)
    call emit_word
atom_neg_word:
    mov ax,55543 ; NEG AX
    call emit_word
    cmp word ptr [NUMWIDE],0
    je atom_ok
    mov ax,55939 ; SBB DX,0 (83 DA 00)
    call emit_word
    xor ax,ax
    call emit_byte
atom_ok:
    dec word ptr [DEPTH]
    clc
    ret
atom_bad:
    dec word ptr [DEPTH]
compact_tail_micro_9895:
    stc
    ret

; Shared structured block stack. Each 12-byte frame holds false patch,
; kind/start, chained exits, and FOR variable/limit/step offsets.
; 0 = IF, FFFF = ELSE, FFFE = FOR, FFFD/FFFC = SELECT/CASE ELSE.
; Other values are DO loop start offsets.
compile_if:
    xor ax,ax
    jmp compile_condition
compile_do:
    call skip_horizontal
    mov bx,WHILEKW
    call bool_keyword
    jnc do_pre_while
    mov bx,UNTILKW
    call bool_keyword
    jc do_unconditional
    call error_retry_target
    call compile_condition
    jc compact_tail_micro_9895 ; compact branch to if_bad
    call top_block
    mov bx,word ptr [bx]
    xor byte ptr [bx-3],1
    clc
    ret
do_pre_while:
    call error_retry_target
    jmp compile_condition
do_unconditional:
    call end_line
    jc compact_tail_micro_9895 ; compact branch to if_bad
    call block_room
    jc compact_tail_micro_9895 ; compact branch to if_bad
    mov bx,word ptr [BLOCKPTR]
    mov word ptr [bx],0
    mov ax,word ptr [CODEEND]
    mov word ptr [bx+2],ax
    mov word ptr [bx+4],0
    add word ptr [BLOCKPTR],12
    clc
    ret
compile_condition:
    call block_room
    jc compact_tail_micro_9895 ; compact branch to if_bad
    push ax
    mov di,word ptr [CODEEND]
    call comparison
    pop dx
    jc compact_island_micro_9969 ; compact branch to if_bad
    mov ax,bx
    mov bx,word ptr [BLOCKPTR]
    mov word ptr [bx],ax
    mov word ptr [bx+2],dx
    mov word ptr [bx+4],0
    add word ptr [BLOCKPTR],12
    mov word ptr [CODEEND],di
    or dx,dx
    jnz condition_do
    call skip_horizontal
    mov di,THENKW
    jmp match_line
condition_do:
    jmp end_line
 ; Condition expression: direct signed comparison remains the compact old
; branch when it is the final operation. All other expressions test AX.
comparison:
    mov word ptr [BOOLTAIL],0
    call typed_expression
    jc compact_island_micro_9969 ; compact branch to if_bad
    cmp di,word ptr [BOOLTAIL]
    jne condition_truth
    sub di,6 ; remove MOV AX,0 / inverse Jcc / INC AX
    mov al,byte ptr [BOOLJCC]
    jmp condition_branch
compact_island_micro_9969:
    jmp if_bad ; shared distant error exit
condition_truth:
    call truth_operand
    call emit_common_03
    mov al,117
condition_branch:
    mov ah,3
    call emit_word
    call emit_jump
    cmp di,TEMPLATE+CODEOFF+CODECAP
    jae compact_island_micro_9969 ; compact branch to if_bad
compact_tail_micro_9981:
    clc
    ret
; Signed integer relation returns canonical 0/1; arithmetic alone is valid.
relation:
    call string_starts
    jnc string_relation
    call arithmetic
    jc compact_island_micro_9969 ; compact branch to if_bad
    call relation_operator
    jc compact_tail_micro_9981 ; compact branch to logic_ok
    push bx
    call num_push
    push ax
    call arithmetic
    pop ax
    pop bx
    jc compact_island_micro_9969 ; compact branch to if_bad
    call require_single_pair
    jc compact_island_micro_9969
    call num_pop
    push bx
    cmp word ptr [NUMWIDE],0
    jne relation_long
    mov ax,49977 ; CMP BX,AX
    call emit_word
    pop bx
    jmp relation_truth
relation_long:
    call emit_compare_wide
    pop bx
    jmp relation_truth
emit_compare_wide:
    cmp word ptr [NUMWIDE],2
    jne relation_integer_long
    mov ax,offset fp_compare
    call fp_call
    jmp relation_wide_flags
relation_integer_long:
    call crush_long_cmp ; b122 shared exact sequence
relation_wide_flags:
    mov ax,49161 ; OR AX,AX (helper returns signed -1/0/+1)
    jmp emit_word
; Detect a string expression without speculative code emission. Names are
; normalized in the private source buffer just as in ordinary lookup.
string_starts:
    push si
    call skip_horizontal
    cmp byte ptr [si],34
    je string_starts_yes
    call read_name
    jc string_starts_no
    cmp byte ptr [si],36
    je string_starts_yes
    call lookup_name
    jc string_starts_function
    cmp word ptr [bx+6],32759
    je string_starts_yes
    cmp word ptr [bx+6],32758
    je string_starts_yes
    cmp byte ptr [bx+3],3
    je string_starts_yes
    cmp word ptr [bx+6],32763
    je string_starts_yes
    cmp word ptr [bx+6],1
    jb string_starts_no
    cmp word ptr [bx+6],28672
    ja string_starts_no
    jmp string_starts_yes
string_starts_function:
    call skip_horizontal
    cmp byte ptr [si],46
    jne string_starts_call
    cmp word ptr [FORMMODE],0
    je string_starts_no
    inc si
    push di
    mov di,TEXTKW
    call form_try_property
    jnc string_starts_member_done
    mov di,CAPTIONKW
    call form_try_property
    jnc string_starts_member_done
    mov di,DRIVEKW
    call form_try_property
    jnc string_starts_member_done
    mov di,PATTERNKW
    call form_try_property
    jnc string_starts_member_done
    mov di,FSPATHKW
    call form_try_property
    jnc string_starts_member_done
    mov di,SELECTPATHKW
    call form_try_property
string_starts_member_done:
    pop di
    jc string_starts_no
    jmp string_starts_yes
string_starts_call:
    cmp byte ptr [si],40
    jne string_starts_no
    call is_string_function
    jc string_starts_no
string_starts_yes:
    pop si
    clc
    ret
string_starts_no:
    pop si
    stc
    ret
; Find matching FUNCTION declaration and inspect return type. This is
; lookahead only, never allocates a symbol for numeric intrinsics.
is_string_function:
    push ax
    push bx
    push cx
    push dx
    push si
    push di
    push word ptr [LINESTART]
    mov si,SOURCEBUF
is_string_fn_line:
    call next_line
    cmp byte ptr [si],0
    je is_string_fn_no
    mov di,FUNHEAD
    call try_keyword
    jc is_string_fn_skip
    push dx
    push cx
    call read_name
    jc is_string_fn_mismatch
    mov bx,sp
    cmp cx,word ptr [bx]
    jne is_string_fn_mismatch
    push si
    mov si,dx
    mov di,word ptr [bx+2]
is_string_fn_chars:
    lodsb
    cmp al,byte ptr [di]
    jne is_string_fn_diff
    inc di
    loop is_string_fn_chars
    pop si
    pop cx
    pop dx
    call function_open
    jc is_string_fn_no
is_string_fn_params:
    lodsb
    cmp al,41
    je is_string_fn_type
    or al,al
    jz is_string_fn_no
    cmp al,13
    je is_string_fn_no
    cmp al,10
    jne is_string_fn_params
    jmp is_string_fn_no
is_string_fn_type:
    call skip_horizontal
    mov bx,STRKW
    call bool_keyword
    jmp is_string_fn_return
is_string_fn_diff:
    pop si
is_string_fn_mismatch:
    pop cx
    pop dx
is_string_fn_skip:
    mov al,byte ptr [si]
    or al,al
    jz is_string_fn_no
    cmp al,13
    je is_string_fn_line
    cmp al,10
    je is_string_fn_line
    inc si
    jmp is_string_fn_skip
is_string_fn_no:
    stc
is_string_fn_return:
    pop ax
    mov word ptr [LINESTART],ax
    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    ret
string_relation:
    call string_term
    jc if_bad
    push ax
    push cx
    call relation_operator
    pop cx
    jc string_rel_bad_one
    pop ax
    push bx
    cmp cx,65535
    je string_relation_dynamic
    push ax
    inc cx
    call reserve_temp_scratch
    jc string_rel_bad_two
    mov bx,ax
    pop ax
    push bx
    push ax
    call emit_op_191
    mov ax,bx
    call emit_word
    pop ax
    dec cx
    call emit_copy_term
    pop ax
    pop bx
    jmp string_relation_rhs
string_relation_dynamic:
    push ax
    call reserve_temp_dyn_string
    pop dx
    jc string_rel_bad_one
    push ax
    xchg ax,dx
    mov cx,3
    call dyn_string_emit
    pop ax
    add ax,62976-DATAPREFIXLEN
    pop bx
string_relation_rhs:
    push ax
    push bx
    call string_term
    jc string_rel_bad_two
    call emit_str_di
    pop bx
    pop ax
    push bx
    call emit_str_si
    push si
    mov si,CMPSTRBYTES
    mov cx,CMPSTRLEN
    mov bx,CMPSTRBASE
    call emit_shared_string
    pop si
    call emit_common_03
    pop bx
    jmp relation_truth
string_rel_bad_two:
    pop ax
string_rel_bad_one:
    pop ax
    jmp if_bad
relation_operator:
    call skip_horizontal
    mov al,byte ptr [si]
    mov bl,116
    cmp al,61
    je relation_op
    mov bl,124
    cmp al,60
    je if_less
    mov bl,127
    cmp al,62
    jne if_bad
    inc si
    cmp byte ptr [si],61
    jne relation_op_done
    mov bl,125
    inc si
    jmp relation_op_done
relation_op:
    inc si
    jmp relation_op_done
if_less:
    inc si
    cmp byte ptr [si],62
    jne if_le
    mov bl,117
    inc si
    jmp relation_op_done
if_le:
    cmp byte ptr [si],61
    jne relation_op_done
    mov bl,126
    inc si
relation_op_done:
    clc
    ret
relation_truth:
    call clear_numwide
    mov al,bl
    mov byte ptr [BOOLJCC],al
    xor al,1
    call truth_flags
    mov word ptr [BOOLTAIL],di
    clc
    ret
if_bad:
    stc
    ret
; Get current block frame, CF if empty. Does not alter DI.
top_block:
    mov bx,word ptr [BLOCKPTR]
    cmp bx,BLOCKS
    je if_bad
    sub bx,12
    clc
    ret
block_room:
    cmp word ptr [BLOCKPTR],BLOCKS+96
    jb block_available
    mov word ptr [ERRREASON],NESTERR
compact_tail_micro_10297:
    stc
    ret
block_available:
    clc
    ret
; BX frame, DI code cursor. Chain a forward jump in frame +4.
block_exit_jump:
    push bx
    call emit_jump
    mov dx,bx
    pop bx
    mov ax,word ptr [bx+4]
    cmp di,TEMPLATE+CODEOFF+CODECAP
    jae block_exit_full
    mov word ptr [bx+4],dx
    push bx
    mov bx,dx
    mov word ptr [bx],ax
    pop bx
block_exit_full:
    ret
compile_else:
    call top_block
    jc if_bad
    cmp word ptr [bx+2],0
    jne if_bad
    mov di,word ptr [CODEEND]
    call block_exit_jump
    call patch_block
    mov word ptr [bx],0
    mov word ptr [bx+2],65535
    call crush_save_end ; b122 shared exact sequence
    ret
compile_elseif:
    call compile_else
    jc if_bad
    push bx
    call comparison
    mov dx,bx
    pop bx
    jc if_bad
    mov word ptr [bx],dx
    mov word ptr [bx+2],0
    mov word ptr [CODEEND],di
    mov di,THENKW
    jmp match_line
compile_loop:
    call top_block
    jc compact_tail_micro_10297 ; compact branch to if_bad
    mov dx,word ptr [bx+2]
    or dx,dx
    jz compact_island_micro_10361 ; compact branch to if_bad
    cmp dx,65532
    jae compact_island_micro_10361 ; compact branch to if_bad
    call end_line
    jnc loop_plain
    mov bx,WHILEKW
    call bool_keyword
    jnc loop_post_while
    mov bx,UNTILKW
    call bool_keyword
    jc compact_island_micro_10361 ; compact branch to if_bad
    xor ax,ax
    jmp loop_post_test
compact_island_micro_10361:
    jmp if_bad ; shared distant error exit
loop_post_while:
    mov ax,1
loop_post_test:
    push ax
    mov di,word ptr [CODEEND]
    call comparison
    pop ax
    jc compact_island_micro_10361 ; compact branch to if_bad
    or ax,ax
    jz loop_post_patch
    xor byte ptr [bx-3],1
loop_post_patch:
    push bx
    call end_line
    pop bx
    jc compact_island_micro_10361 ; compact branch to if_bad
    push bx
    call top_block
    mov dx,word ptr [bx+2]
    pop bx
    mov ax,dx
    call crush_patch_ax
    call top_block
    jmp finish_block
loop_plain:
    mov di,word ptr [CODEEND]
    call block_back
    jmp finish_block
block_back:
    push bx
    call emit_jump
    cmp di,TEMPLATE+CODEOFF+CODECAP
    jae block_back_full
    mov ax,dx
    sub ax,di
    mov word ptr [bx],ax
block_back_full:
    pop bx
    ret
finish_block:
    mov word ptr [CODEEND],di
    call close_block
    clc
    ret
close_block:
    cmp word ptr [bx],0
    je close_exits
    call patch_block
close_exits:
    mov bx,word ptr [bx+4]
    call patch_chain
    sub word ptr [BLOCKPTR],12
    ret
patch_chain:
    or bx,bx
    jz patch_chain_done
    mov dx,word ptr [bx]
    call patch_relative
    mov bx,dx
    jmp patch_chain
patch_chain_done:
    ret
; EXIT finds the nearest active loop of the requested kind, even inside IF.
compile_exit:
    mov bx,word ptr [BLOCKPTR]
exit_search:
    cmp bx,BLOCKS
    je compact_island_micro_10449 ; compact branch to if_bad
    sub bx,12
    mov ax,word ptr [bx+2]
    cmp dx,65534
    je exit_for_search
    or ax,ax
    jz exit_search
    cmp ax,65532
    jae exit_search
    jmp exit_found
exit_for_search:
    cmp ax,dx
    jne exit_search
exit_found:
    mov di,word ptr [CODEEND]
    call block_exit_jump
    call crush_save_end ; b122 shared exact sequence
    ret
compact_island_micro_10449:
    jmp if_bad ; shared distant error exit
; FOR stores the evaluated limit and step once in guest data. The loop
; counter must be a declared mutable INTEGER or LONG. NEXT optionally names it.
compile_for:
    call block_room
    jc compact_island_micro_10449 ; compact branch to if_bad
    call read_name
    jc compact_island_micro_10449 ; compact branch to if_bad
    call lookup_name
    jc compact_island_micro_10449 ; compact branch to if_bad
    call loop_counter_offset
    jc compact_island_micro_10449 ; compact branch to if_bad
    mov bx,word ptr [BLOCKPTR]
    mov word ptr [bx+6],ax
    call skip_horizontal
    cmp byte ptr [si],61
    jne compact_island_micro_10449 ; compact branch to if_bad
    inc si
    mov di,word ptr [CODEEND]
    call for_expression
    jc compact_island_micro_10449 ; compact branch to if_bad
    mov bx,word ptr [BLOCKPTR]
    call for_counter_store
    mov bx,TOKW
    call bool_keyword
    jc compact_island_micro_10449 ; compact branch to if_bad
    call for_expression
    jc compact_island_micro_10449 ; compact branch to if_bad
    mov cx,4
    mov bx,word ptr [BLOCKPTR]
    call for_width
    jz for_reserve
    shl cx,1
for_reserve:
    call reserve_temp_text
    jc compact_jump_micro_10528 ; compact branch to if_bad
    mov bx,word ptr [BLOCKPTR]
    mov word ptr [bx+8],ax
    add ax,2
    push ax
    call for_width
    pop ax
    jz for_limit_offset
    add ax,2
for_limit_offset:
    mov word ptr [bx+10],ax
    mov ax,word ptr [bx+8]
    call for_temp_store
    mov bx,STEPKW
    call bool_keyword
    jc for_default_step
    ; A literal zero is rejected, while a runtime zero skips the loop.
    call skip_horizontal
    push si
    cmp byte ptr [si],43
    je for_step_sign
    cmp byte ptr [si],45
    jne for_step_number
for_step_sign:
    inc si
    call skip_horizontal
for_step_number:
    call read_decimal
    jc for_step_expression
    or bx,bx
    jnz for_step_expression
    cmp byte ptr [si],38 ; explicit LONG zero
    jne for_step_zero_check
    inc si
for_step_zero_check:
    call end_line
    jnc for_zero_literal
for_step_expression:
    pop si
    call for_expression
    jc compact_jump_micro_10528 ; compact branch to if_bad
    jmp for_step_value
for_zero_literal:
    pop si
compact_jump_micro_10528:
    jmp if_bad
for_default_step:
    call emit_common_13
    mov bx,word ptr [BLOCKPTR]
    call for_width
    jz for_step_value
    cmp ax,2
    jne for_default_long
    call clear_numwide
    call to_single
    jmp for_step_value
for_default_long:
    call emit_common_10
for_step_value:
    call end_line
    jc compact_jump_micro_10528 ; compact branch to if_bad
    mov bx,word ptr [BLOCKPTR]
    mov ax,word ptr [bx+10]
    call for_temp_store
    call for_width
    cmp ax,2
    jne for_step_ready
    call fp_install
for_step_ready:
    mov word ptr [bx],0
    mov word ptr [bx+2],65534
    mov word ptr [bx+4],0
    ; start offset stored in frame +0 temporarily? +0 is normally false
    ; patch; FOR uses no separate false patch, so store it there and clear
    ; it before close_block. All conditional exits use the chain at +4.
    mov word ptr [bx],di
    mov ax,word ptr [bx+10]
    call for_temp_load
    call for_width
    jz for_test_word
    cmp ax,2
    jne for_test_long
    ; Preserve DX sign for subsequent signed step test.
    mov ax,20562 ; PUSH DX, PUSH AX
    call emit_word
    call emit_common_17
    mov ax,53257
    call emit_word
    mov ax,23128 ; POP AX, POP DX (flags unchanged)
    call emit_word
    jmp for_test_zero
for_test_long:
    mov ax,53257 ; OR AX,DX (09 D0)
    call emit_word
    jmp for_test_zero
for_test_word:
    call emit_common_03
for_test_zero:
    mov ax,885 ; JNZ +3
    call emit_word
    call block_exit_jump
    call for_width
    jz for_test_sign
    mov ax,53769 ; OR DX,DX (09 D2)
    call emit_word
for_test_sign:
    ; Patch the sign branch from actual generated length, not guessed size.
    mov ax,120 ; JS short
    call emit_word
    push di
    call for_compare
    mov ax,894 ; JLE +3
    call emit_word
    call block_exit_jump
    mov ax,235 ; JMP short
    call emit_word
    pop dx
    mov ax,di
    sub ax,dx
    push bx
    mov bx,dx
    mov byte ptr [bx-1],al
    pop bx
    push di
    call for_compare
    mov ax,893 ; JGE +3
    call emit_word
    call block_exit_jump
    pop dx
    mov ax,di
    sub ax,dx
    push bx
    mov bx,dx
    mov byte ptr [bx-1],al
    pop bx
    add word ptr [BLOCKPTR],12
    call crush_save_end ; b122 shared exact sequence
    ret
; Keep the counter symbol pointer, preserving its type and storage class.
loop_counter_offset:
    mov dx,word ptr [bx+6]
    or dx,dx
    jz loop_counter_ok
    cmp dx,65533
    je loop_counter_ok
    cmp dx,32760
    je loop_counter_ok
    cmp dx,32761
    je loop_counter_ok
    cmp dx,32762
    je loop_counter_ok
    sub dx,32764
    cmp dx,3
    ja if_bad
loop_counter_ok:
    mov ax,bx ; stable symbol record, not tagged/truncated frame offset
    clc
    ret
; BX is block frame. AX=0 for INTEGER, 1 for LONG; ZF matches width.
for_width:
    push bx
    mov bx,word ptr [bx+6]
    mov ax,word ptr [bx+6]
    cmp ax,32760
    je for_single_width
    cmp ax,32761
    je for_single_width
    cmp ax,32762
    je for_single_width
    cmp ax,32764
    je for_wide
    cmp ax,32766
    je for_wide
    cmp ax,32767
    je for_wide
    xor ax,ax
    jmp for_width_done
for_single_width:
    mov ax,2
    jmp for_width_done
for_wide:
    mov ax,1
for_width_done:
    or ax,ax
    pop bx
    ret
for_expression:
    mov bx,word ptr [BLOCKPTR]
    call for_width
    jz expression
    call typed_expression
    jc for_expr_done
    mov bx,word ptr [BLOCKPTR]
    call for_width
    cmp ax,2
    jne for_expr_long
    call to_single
    jmp for_expr_ok
for_expr_long:
    call widen_ax
for_expr_ok:
    clc
for_expr_done:
    ret
for_counter_load:
    push bx
    mov bx,word ptr [bx+6]
    mov ax,word ptr [bx+4]
    call clear_numwide
    inc word ptr [DEPTH] ; atom_found shares atom_ok's balancing decrement
    call atom_found
    pop bx
    ret
for_counter_store:
    push bx
    mov bx,word ptr [bx+6]
    mov ax,word ptr [bx+4]
    mov dx,word ptr [bx+6]
    call emit_numeric_store
    pop bx
    ret
; AX = storage offset, DX = symbol kind. Shared assignment/FOR emitter.
emit_numeric_store:
    cmp dx,32760
    je for_ref_store
    cmp dx,32761
    je for_local_store
    cmp dx,32764
    je for_ref_store
    cmp dx,32765
    je for_ref_store
    cmp dx,65533
    je for_local_store
    cmp dx,32766
    je for_local_store
    call for_store
    cmp dx,32762
    je numeric_store_high
    cmp dx,32767
    jne for_counter_done
numeric_store_high:
    add ax,2
    mov bx,5769 ; MOV [disp16],DX
    call emit_opcode_offset
    jmp for_counter_done
for_local_store:
    mov bx,34441
    call emit_opcode_offset
    cmp dx,32761
    je local_store_high
    cmp dx,32766
    jne for_counter_done
local_store_high:
    add ax,2
    mov bx,38537
    call emit_opcode_offset
    jmp for_counter_done
for_ref_store:
    call ref_pointer
    mov ax,1929
    call emit_word
    cmp dx,32760
    je ref_store_high
    cmp dx,32764
    jne for_counter_done
ref_store_high:
    mov ax,22409
    call emit_common_08
for_counter_done:
    ret
for_temp_store:
    push ax
    call for_width
    pop ax
    pushf
    call for_store
    popf
    jz for_temp_done
    add ax,2
    push bx
    mov bx,5769
    call emit_opcode_offset
    pop bx
for_temp_done:
    ret
for_temp_load:
    push ax
    call for_width
    pop ax
    pushf
    call for_load
    popf
    jz for_temp_done
    add ax,2
    push bx
    mov bx,5771
    call emit_opcode_offset
    pop bx
    ret
for_load:
    push ax
    mov al,161
    jmp for_absolute
for_store:
    push ax
    mov al,163
for_absolute:
    call emit_byte
    pop ax
    jmp emit_word
for_compare:
    call for_counter_load
    call for_width
    jnz for_compare_wide
    mov ax,1595 ; CMP AX,[disp16]
    call emit_word
    mov ax,word ptr [bx+8]
    jmp emit_word
for_compare_wide:
    call emit_common_18
    mov ax,word ptr [bx+8]
    call for_temp_load
    call for_width
    cmp ax,2
    jne for_compare_long
    mov ax,offset fp_compare
    call fp_call
    jmp for_compare_flags
for_compare_long:
    push bx
    call crush_long_cmp ; b122 shared exact sequence
    pop bx
for_compare_flags:
    mov ax,49161
    jmp emit_word
compact_island_micro_10835:
    jmp if_bad ; shared distant error exit
compile_next:
    call top_block
    jc compact_island_micro_10835 ; compact branch to if_bad
    cmp word ptr [bx+2],65534
    jne compact_island_micro_10835 ; compact branch to if_bad
    call end_line
    jnc next_counter_ok
    push bx
    call read_name
    jc compact_island_micro_10877 ; compact branch to next_bad_pop
    call lookup_name
    jc compact_island_micro_10877 ; compact branch to next_bad_pop
    call loop_counter_offset
    jc compact_island_micro_10877 ; compact branch to next_bad_pop
    pop bx
    cmp ax,word ptr [bx+6]
    jne compact_island_micro_10835 ; compact branch to if_bad
    call end_line
    jc compact_island_micro_10835 ; compact branch to if_bad
next_counter_ok:
    mov di,word ptr [CODEEND]
    call for_counter_load
    call for_width
    cmp ax,2
    je next_single
    mov ax,1539 ; ADD AX,[disp16]
    call emit_word
    mov ax,word ptr [bx+10]
    call emit_word
    call for_width
    jz next_overflow
    mov ax,5651 ; ADC DX,[disp16] (13 16)
    call emit_word
    mov ax,word ptr [bx+10]
    add ax,2
    call emit_word
next_overflow:
    ; Signed overflow ends the loop rather than wrapping forever.
    mov ax,881 ; JNO +3
    call emit_word
    call block_exit_jump
    jmp next_store
compact_island_micro_10877:
    jmp next_bad_pop ; shared distant error exit
next_single:
    ; Save previous counter on stack; add step via common SINGLE core.
    mov ax,20562 ; PUSH DX, PUSH AX
    call emit_word
    call emit_common_18
    mov ax,word ptr [bx+10]
    call for_temp_load
    xor ax,ax
    call fp_emit_binary
    mov ax,22875 ; POP BX, POP CX
    call emit_word
    ; If new value equals old (rounding/saturation), stop rather than spin.
    mov ax,49977 ; CMP BX,AX
    call emit_word
    mov ax,1909 ; JNE +7
    call emit_word
    mov ax,53561 ; CMP CX,DX (39 D1)
    call emit_word
    mov ax,885 ; JNE +3
    call emit_word
    call block_exit_jump
next_store:
    call for_counter_store
    mov dx,word ptr [bx]
    mov word ptr [bx],0
    call block_back
    jmp finish_block
next_bad_pop:
    pop bx
compact_jump_micro_10910:
    jmp if_bad
 ; SELECT evaluates the selector once, then shares the existing forward
; branch chains for CASE lists, inclusive ranges and END SELECT.
compile_select:
    call block_room
    jc compact_jump_micro_10910 ; compact branch to if_bad
    mov di,word ptr [CODEEND]
    call typed_expression
    jc compact_jump_micro_10910 ; compact branch to if_bad
    call end_line
    jc compact_jump_micro_10910 ; compact branch to if_bad
    mov cx,2
    cmp word ptr [NUMWIDE],0
    je select_reserve
    shl cx,1
select_reserve:
    call reserve_temp_text
    jc compact_jump_micro_10910 ; compact branch to if_bad
    mov bx,word ptr [BLOCKPTR]
    mov word ptr [bx+6],ax
    call for_store
    cmp word ptr [NUMWIDE],0
    je select_saved
    add ax,2
    push bx
    mov bx,5769
    call emit_opcode_offset
    pop bx
    ; Pool offsets fit below 16384. Tag selector width in the top two bits.
    or word ptr [bx+6],16384
    cmp word ptr [NUMWIDE],1
    je select_saved
    xor word ptr [bx+6],49152
select_saved:
    mov word ptr [bx],0
    mov word ptr [bx+2],65533
    mov word ptr [bx+4],0
    mov word ptr [bx+8],0
    add word ptr [BLOCKPTR],12
    mov word ptr [CODEEND],di
    ; First CASE must immediately follow SELECT (blank/comments allowed).
    call next_line
    mov di,CASEKW
    call try_keyword
    jc compact_island_micro_10978 ; compact branch to if_bad
compile_case:
    call top_block
    jc compact_island_micro_10978 ; compact branch to if_bad
    cmp word ptr [bx+2],65533
    jne compact_island_micro_10978 ; compact branch to if_bad
    mov di,word ptr [CODEEND]
    cmp word ptr [bx+8],0
    je case_first
    call block_exit_jump
    call patch_block
case_first:
    mov word ptr [bx+8],1
    mov word ptr [bx],0
    mov word ptr [bx+10],0
    push si
    push di
    mov di,ELSEKW
    call skip_horizontal
    call match_line
    pop di
    jc case_values
    pop ax
    mov word ptr [bx+2],65532
    jmp case_body
compact_island_micro_10978:
    jmp if_bad ; shared distant error exit
case_values:
    pop si
case_value_next:
    call typed_expression
    jc compact_jump_micro_11009 ; compact branch to if_bad
    call top_block
    call case_compare
    ; For a range, skip high expression if low > selector. Otherwise
    ; compare high >= selector. Both success forms join the same chain.
    mov bx,TOKW
    call bool_keyword
    jc case_single
    mov ax,894 ; JLE +3
    call emit_word
    call emit_jump
    cmp di,TEMPLATE+CODEOFF+CODECAP
    jae compact_jump_micro_11009 ; compact branch to if_bad
    push bx
    call typed_expression
    jc case_range_bad
    call top_block
    call case_compare
    mov ax,892 ; JL +3: high < selector, so no match
    call emit_word
    call case_hit
    pop bx
    call patch_relative
    jmp case_value_done
case_range_bad:
    pop bx
compact_jump_micro_11009:
    jmp if_bad
case_single:
    mov ax,885 ; JNE +3: value differs
    call emit_word
    call case_hit
case_value_done:
    call skip_horizontal
    cmp byte ptr [si],44
    jne case_last
    inc si
    jmp case_value_next
case_last:
    call end_line
    jc compact_jump_micro_11009 ; compact branch to if_bad
    call emit_jump
    cmp di,TEMPLATE+CODEOFF+CODECAP
    jae compact_jump_micro_11009 ; compact branch to if_bad
    mov dx,bx
    call top_block
    mov word ptr [bx],dx
    mov bx,word ptr [bx+10]
    call patch_chain
case_body:
    call crush_save_end ; b122 shared exact sequence
    ret
case_compare:
    cmp word ptr [NUMWIDE],0
    jne case_compare_typed
    test word ptr [bx+6],49152
    jnz case_compare_typed
    mov ax,1595 ; CMP AX,[selector]
    call emit_word
    mov ax,word ptr [bx+6]
    jmp emit_word
case_compare_typed:
    call num_push
    push ax
    mov ax,word ptr [bx+6]
    call clear_numwide
    test ax,16384
    jz case_single_type
    inc word ptr [NUMWIDE]
case_single_type:
    test ax,32768
    jz case_type_done
    mov word ptr [NUMWIDE],2
case_type_done:
    and ax,16383
    call for_load
    cmp word ptr [NUMWIDE],0
    je case_pop
    add ax,2
    mov bx,5771
    call emit_opcode_offset
case_pop:
    pop ax
    call num_pop
    cmp word ptr [NUMWIDE],2
    jne case_compare_long
    mov ax,offset fp_compare
    call fp_call
    jmp case_flags
case_compare_long:
    call crush_long_cmp ; b122 shared exact sequence
case_flags:
    mov ax,49161
    jmp emit_word
case_hit:
    call top_block
    add bx,6 ; same chain helper, but +10 rather than +4
    call block_exit_jump
    ret
emit_jump:
    mov al,233
    call emit_byte
    mov bx,di
    call emit_common_09
    ret
patch_block:
    push bx
    mov bx,word ptr [bx]
    call patch_relative
    pop bx
    ret

; SI source, DI uppercase keyword; embedded spaces require one or more spaces/tabs.
match_word:
    mov ah,byte ptr [di]
    or ah,ah
    jz match_ok
    mov al,byte ptr [si]
    cmp ah,32
    jne match_letter
    cmp al,32
    je match_space
    cmp al,9
    jne match_bad
match_space:
    call skip_horizontal
    inc di
    jmp match_word
match_letter:
    cmp al,97
    jb match_case
    cmp al,122
    ja match_case
    sub al,32
match_case:
    cmp al,ah
    jne match_bad
    inc si
    inc di
    jmp match_word
match_ok:
    clc
    ret
match_bad:
    stc
    ret
match_line:
    call match_word
    jc match_line_done
    call end_line
match_line_done:
    ret
skip_horizontal:
    cmp byte ptr [si],32
    je skip_one
    cmp byte ptr [si],9
    jne skip_done
skip_one:
    inc si
    jmp skip_horizontal
skip_done:
    ret
end_line:
    call skip_horizontal
    mov al,byte ptr [si]
    cmp al,0
    je line_good
    cmp al,13
    je line_good
    cmp al,10
    je line_good
    cmp al,39
    je line_good
    stc
    ret
line_good:
    clc
    ret
next_line:
    call skip_horizontal
    mov al,byte ptr [si]
    cmp al,13
    je next_one
    cmp al,10
    je next_one
    cmp al,39
    jne next_done
next_comment:
    inc si
    mov al,byte ptr [si]
    cmp al,0
    je next_done
    cmp al,13
    je next_one
    cmp al,10
    jne next_comment
next_one:
    inc si
    jmp next_line
next_done:
    mov word ptr [LINESTART],si
    ret

; Used only by diagnostic expansion. Production omits this block entirely.
@DIAG_BEGIN
trace_box:
    pushf
    push ax
    push bx
    push cx
    push dx
    push si
    push di
    push bp
    push ds
    push es
    call message_box_raw
    pop es
    pop ds
    pop bp
    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    popf
    ret
@DIAG_END

@INCLUDE FPCOMP
@INCLUDE SINGLERT

; b83: shared emitter sequences; tail jumps retain original final flags.

emit_common_01: ; shared exact emitter sequence (13 sites)
    mov ax,49201 ; XOR AX,AX
    jmp emit_word

emit_common_02: ; shared exact emitter sequence (10 sites)
    call emit_word
    jmp emit_op_232

emit_common_03: ; shared exact emitter sequence (7 sites)
    mov ax,49161 ; OR AX,AX
    jmp emit_word

emit_common_04: ; shared exact emitter sequence (4 sites)
    call emit_word
    mov ax,55433
    jmp emit_word

emit_common_05: ; shared exact emitter sequence (4 sites)
    call emit_op_184
    mov ax,word ptr [DYNEMPTY]
    jmp emit_word

emit_common_06: ; shared exact emitter sequence (4 sites)
    call emit_op_186
    mov ax,dx
    jmp emit_word

emit_common_07: ; shared exact emitter sequence (6 sites)
    call emit_word
    jmp emit_op_185

emit_common_08: ; shared exact emitter sequence (4 sites)
    call emit_word
    mov al,2
    jmp emit_byte

emit_common_09: ; shared exact emitter sequence (7 sites)
    xor ax,ax
    jmp emit_word

emit_common_10: ; shared exact emitter sequence (5 sites)
    mov ax,53809 ; XOR DX,DX (31 D2)
    jmp emit_word

emit_common_11: ; shared exact emitter sequence (5 sites)
    mov ax,56073 ; OR BX,BX
    jmp emit_word

emit_common_12: ; shared exact emitter sequence (3 sites)
    call emit_word
    mov ax,1931 ; MOV AX,[BX]
    jmp emit_word

emit_common_13: ; shared exact emitter sequence (3 sites)
    call emit_op_184
    mov ax,1
    jmp emit_word

emit_common_14: ; shared exact emitter sequence (2 sites)
    call emit_word
    mov al,147 ; XCHG AX,BX
    call emit_byte
    mov ax,34699 ; MOV AX,[BX+disp16] (8B 87)
    jmp emit_word

emit_common_15: ; shared exact emitter sequence (3 sites)
    call emit_op_186
    mov ax,cx
    jmp emit_word

emit_common_16: ; shared exact emitter sequence (4 sites)
    call emit_word
    jmp emit_op_254

emit_common_17: ; shared exact emitter sequence (2 sites)
    mov ax,57985 ; AND DX,7fff (81 E2 FF 7F)
    call emit_word
    mov ax,32767
    jmp emit_word

emit_common_18: ; shared exact emitter sequence (2 sites)
    mov ax,50057 ; MOV BX,AX (89 C3)
    call emit_word
    mov ax,53641 ; MOV CX,DX (89 D1)
    jmp emit_word

; A1 direct word load, paired with existing immediate emitters.
emit_imm_161:
    push ax
    call emit_op_161
    pop ax
    jmp emit_word

emit_expr_at_end:
    mov di,word ptr [CODEEND]
    jmp expression

emit_string_at_end:
    mov di,word ptr [CODEEND]
    jmp string_term

copy_to_capbuf:
    mov di,CAPBUF
    jmp path_copyz

try_value_property:
    mov di,VALUEKW
    jmp form_try_property

clear_numwide:
    mov word ptr [NUMWIDE],0
    ret

clear_propselect:
    mov word ptr [PROPSELECT],0
    ret


crush_copyz_end: ; exact sequence, 21 sites
    call path_copyz
    dec di
    ret

crush_error_state: ; exact sequence, 7 sites
    mov ax,word ptr [ERRSTATE]
    jmp emit_imm_187

crush_frame_clear: ; exact sequence, 3 sites
    mov ax,0
    mov word ptr [PROCFRAME],ax
    mov word ptr [PROCLOCALS],ax
    mov word ptr [PARAMCOUNT],ax
    ret

crush_long_cmp: ; exact sequence, 3 sites
    push si
    mov si,LONGCMPBYTES
    mov cx,LONGCMPLEN
    mov bx,LONGCMPBASE
    call emit_shared_string
    pop si
    ret

crush_match_single: ; exact sequence, 4 sites
    mov si,dx
    push si
    mov di,SINGLEKW
    call match_line
    pop dx
    ret

crush_match_long: ; exact sequence, 4 sites
    mov si,dx
    push si
    mov di,LONGKW
    call match_line
    pop dx
    ret

crush_copy_string: ; exact sequence, 3 sites
    push si
    mov si,COPYSTRBYTES
    mov cx,COPYSTRLEN
    call emit_fragment
    pop si
    ret

crush_match_integer: ; exact sequence, 3 sites
    call skip_horizontal
    push si
    mov di,ASKW
    call match_line
    pop dx
    ret

crush_string_ops: ; exact sequence, 2 sites
    push bx
    call emit_imm_187
    push si
    mov si,STROPBYTES
    mov cx,STROPLEN
    mov bx,STROPBASE
    call emit_shared_string
    pop si
    pop ax
    ret

crush_emit_pair: ; exact sequence, 2 sites
    push bx
    push dx
    call emit_op_186
    pop ax
    call emit_word
    call emit_op_187
    pop ax
    sub ax,TEXTPOOL-DATAPREFIXLEN
    call emit_word
    jmp emit_op_184

crush_local_slot: ; exact sequence, 2 sites
    mov ax,word ptr [PROCLOCALS]
    neg ax
    mov word ptr [bx+4],ax
    mov word ptr [bx+6],cx
    inc word ptr [VARCOUNT]
    ret

crush_global_slot: ; exact sequence, 2 sites
    mov bx,VARTABLE
    mov ax,word ptr [GLOBALCOUNT]
    shl ax,1
    shl ax,1
    shl ax,1
    sub bx,ax
    ret

crush_str_match: ; exact sequence, 3 sites
    mov si,dx
    mov di,STRKW
    jmp match_line

crush_check_fs: ; exact sequence, 8 sites
    mov ax,word ptr [FSCLASS]
    cmp word ptr [bx],ax
    ret

crush_save_end: ; exact sequence, 10 sites
    mov word ptr [CODEEND],di
    clc
    ret

crush_check_line: ; exact sequence, 7 sites
    push ax
    call end_line
    pop ax
    ret

crush_check_formedit: ; exact sequence, 4 sites
    mov bx,word ptr [FORMREC]
    cmp word ptr [bx],FEDIT
    ret

crush_get_form_rec: ; exact sequence, 4 sites
    mov bx,word ptr [FORMREC]
    mov bx,word ptr [bx+6]
    ret

crush_patch_fix: ; exact sequence, 2 sites
    mov dx,word ptr [FIXLIST]
    mov word ptr [bx],dx
    mov word ptr [FIXLIST],ax
    inc word ptr [MSGCOUNT]
    ret

@PICBLOB
