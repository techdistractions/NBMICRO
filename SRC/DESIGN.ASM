; b48: native snapshot of the compiler's form declaration metadata.
; No event execution or exported file; reuse the compiler declaration parser.
; On Win1 use an owned popup; Win2/3 use an independent top-level window.
; Designer owns a separate global text block. Main EDIT stays editable; sync is explicit.
view_code:
    call stage_guard
    jc stage_done
    push word ptr [HWNDMAIN]
    @CALL USER 59
    push ss
    pop ds
    push word ptr [HWNDEDIT]
    @CALL USER 22
    push ss
    pop ds
stage_done:
compact_tail_design_9:
    ret
stage_open:
    cmp word ptr [STAGEWND],0
    jne stage_ready
    call read_editor
    jc stage_read_fail
    mov word ptr [STAGELEN],ax
    call stage_new
    jc stage_report
    mov word ptr [STAGEWND],ax
    mov byte ptr [CODECHANGED],0
    mov byte ptr [STAGEDIRTY],0
    mov byte ptr [STAGEBAD],0
    mov byte ptr [PROPSTALE],0
stage_ready:
    clc
    ret
stage_report:
    call message_box
stage_read_fail:
    stc
    ret
 ; Allocate a movable block containing length + exact NUL-terminated text.
; No additional native EDIT or application local heap usage. AX=handle, CF on failure.
stage_new:
    cld
    mov cx,word ptr [STAGELEN]
    cmp cx,16383
    ja stage_invalid
    mov si,SOURCEBUF
    jcxz stage_new_term
stage_new_scan:
    lodsb
    or al,al
    jz stage_invalid
    loop stage_new_scan
stage_new_term:
    cmp byte ptr [si],0
    jne stage_invalid
    @PUSH 2
    @PUSH 0
    mov ax,word ptr [STAGELEN]
    add ax,3
    push ax
    @CALL KERNEL 15
    push ss
    pop ds
    or ax,ax
    jz stage_alloc_fail
    push ax
    push ax
    @CALL KERNEL 18
    push ss
    pop ds
    or dx,dx
    jz stage_lock_fail
    push es
    push dx
    pop es
    mov di,ax
    mov cx,word ptr [STAGELEN]
    mov word ptr es:[di],cx
    add di,2
    inc cx
    mov si,SOURCEBUF
    cld
    rep movsb
    pop es
    pop ax
    push ax
    push ax
    @CALL KERNEL 19
    push ss
    pop ds
    pop ax
    clc
    ret
stage_lock_fail:
    pop ax
    call stage_free
stage_alloc_fail:
    mov dx,STAGEFAILMSG
    stc
    ret
stage_invalid:
    mov dx,STAGELENGTHMSG
    stc
    ret
; AX=owned handle (or zero). Never free while locked.
stage_free:
    or ax,ax
    jz stage_free_done
    push ax
    @CALL KERNEL 17
    push ss
    pop ds
stage_free_done:
    ret
; Read the draft into the existing compiler source workspace.
stage_read:
    mov ax,word ptr [STAGEWND]
stage_read_handle:
    or ax,ax
    jz stage_alloc_fail
    push ax
    push ax
    @CALL KERNEL 18
    push ss
    pop ds
    or dx,dx
    jz stage_read_unlock_fail
    push es
    push ds
    mov si,ax
    push dx
    pop ds
    mov cx,word ptr [si]
    cmp cx,16383
    ja stage_read_bad
    add si,2
    pop es ; host DS saved above; copy far source to host
    mov di,SOURCEBUF
    push cx
    inc cx
    cld
    rep movsb
    push ss
    pop ds
    pop cx
    pop es
    pop ax
    push cx
    push ax
    @CALL KERNEL 19
    push ss
    pop ds
    pop ax
    mov bx,ax
    cmp byte ptr [SOURCEBUF+bx],0
    jne stage_invalid
    clc
    ret
stage_read_bad:
    pop ds
    pop es
    pop ax
    push ax
    @CALL KERNEL 19
    push ss
    pop ds
    jmp stage_invalid
stage_read_unlock_fail:
    pop ax
    jmp stage_alloc_fail
stage_swap:
    ; Legacy name: select the source provider, never swap HWNDs.
    xor byte ptr [STAGESWAPPED],1
    ret
stage_guard:
    cmp byte ptr [STAGEDIRTY],0
    jne stage_pending
    call stage_end
    clc
    ret
stage_pending:
    mov dx,STAGEPENDINGMSG
    call message_box
    stc
    ret
stage_end:
    cmp word ptr [STAGEWND],0
    je stage_end_done
    call preview_close
stage_drop:
    xor ax,ax
    xchg ax,word ptr [STAGEWND]
    call stage_free
    call stage_backup_free
    mov byte ptr [STAGESWAPPED],0
    mov byte ptr [STAGEDIRTY],0
    mov byte ptr [STAGEBAD],0
    mov byte ptr [CODECHANGED],0
    mov byte ptr [SYNCNEED],1
    call update_caption
stage_end_done:
    ret
sync_refresh:
    cmp byte ptr [SYNCNEED],0
    je sync_refresh_done
    cmp byte ptr [STAGESWAPPED],0
    jne sync_refresh_done
    cmp word ptr [HWNDEDIT],0
    je sync_refresh_done
    cmp word ptr [BUSY],0
    jne sync_refresh_done
    mov byte ptr [SYNCNEED],0
    push word ptr [HWNDEDIT]
    @PTR SOURCEBUF
    @PUSH 16385
    @CALL USER GetWindowText
    push ss
    pop ds
    cmp ax,16383
    ja sync_no_source
    mov bx,ax
    mov byte ptr [SOURCEBUF+bx],0
    call insert_startup
    jc sync_no_source
    or al,al
    jnz sync_have_form
sync_no_source:
    cmp word ptr [PREVIEWFORMS],0
    jne sync_have_form
    cmp byte ptr [STAGEDIRTY],0
    jne sync_have_form
    mov al,1
    jmp sync_state
sync_have_form:
    xor ax,ax
sync_state:
    inc al
    cmp al,byte ptr [SYNCCACHED]
    je sync_refresh_done
    mov byte ptr [SYNCCACHED],al
    push word ptr [HMENUROOT]
    @PUSH 3
    xor ax,ax
    mov al,byte ptr [SYNCCACHED]
    dec ax
    or ax,1024
    push ax
    @CALL USER 155
    push ss
    pop ds
    push word ptr [HWNDMAIN]
    @CALL USER 160
    push ss
    pop ds
sync_refresh_done:
    ret
stage_reload:
    cmp byte ptr [STAGEBAD],0
    jne stage_recover
    cmp byte ptr [STAGEDIRTY],0
    je stage_reload_now
    mov dx,STAGEDISCARDMSG
    mov bx,260 ; default No
    call confirm_flags
    cmp ax,6
    jne stage_done
stage_reload_now:
    call read_editor
    jc stage_done
    call insert_startup
    jc stage_reload_form
    or al,al
    jnz stage_reload_form
    call stage_end
    jmp sync_refresh
stage_reload_form:
    call stage_end
    call stage_open
    jc stage_done
    call stage_swap
    call view_form_properties
    call stage_swap
    jmp sync_refresh
stage_sync:
    cmp word ptr [STAGEWND],0
    je stage_done
    cmp byte ptr [STAGEDIRTY],0
    je stage_done
    cmp byte ptr [STAGEBAD],0
    jne stage_recover
    cmp byte ptr [CODECHANGED],0
    je stage_sync_commit
    mov dx,STAGECONFLICTMSG
    mov bx,260 ; MB_YESNO, default No
    call confirm_flags
    cmp ax,6
    jne stage_done
stage_sync_commit:
    ; Snapshot current visible code in independent memory before any edit.
    call read_editor_ui
    jc stage_done
    mov word ptr [STAGELEN],ax
    call stage_new
    jc stage_report
    mov word ptr [STAGEBACKUP],ax
    mov al,byte ptr [DIRTY]
    mov byte ptr [STAGEOLDDIRTY],al
    call stage_read
    jc stage_sync_fail
    mov word ptr [STAGELEN],ax
    call stage_set_verify
    jc stage_sync_rollback
    mov byte ptr [STAGEDIRTY],0
    mov byte ptr [CODECHANGED],0
    mov byte ptr [DIRTY],1
    mov byte ptr [SYNCNEED],1
    call stage_backup_free
    call update_caption
    call sync_refresh
    push word ptr [HWNDEDIT]
    @CALL USER 22
    push ss
    pop ds
    ret
stage_recover:
    cmp word ptr [STAGEBACKUP],0
    je stage_pending
stage_sync_rollback:
    mov ax,word ptr [STAGEBACKUP]
    call stage_read_handle
    jc stage_restore_failed
    mov word ptr [STAGELEN],ax
    call stage_set_verify
    jc stage_restore_failed
    mov al,byte ptr [STAGEOLDDIRTY]
    mov byte ptr [DIRTY],al
    mov byte ptr [STAGEBAD],0
    call update_caption
    mov dx,STAGECONTENTMSG
    jmp stage_sync_fail
stage_restore_failed:
    mov byte ptr [DIRTY],1
    ; Keep the backup allocated for the next Sync recovery attempt.
    mov byte ptr [STAGEBAD],1
    call update_caption
    mov dx,STAGERESTOREMSG
    jmp message_box
stage_sync_fail:
    push dx
    call stage_backup_free
    pop dx
    jmp message_box
stage_backup_free:
    xor ax,ax
    xchg ax,word ptr [STAGEBACKUP]
    jmp stage_free
stage_set_verify:
    ; Suppress change notifications while writing the visible editor.
    mov byte ptr [STAGESWAPPED],1
    mov dx,SOURCEBUF
    call set_editor
    mov byte ptr [STAGESWAPPED],0
    push word ptr [HWNDEDIT]
    @PTR TEMPLATE
    @PUSH 16385
    @CALL USER GetWindowText
    push ss
    pop ds
    cmp ax,word ptr [STAGELEN]
    jne stage_set_bad
    mov cx,ax
    inc cx
    mov si,SOURCEBUF
    mov di,TEMPLATE
    cld
    jmp prop_compare
stage_set_bad:
    stc
    ret
view_form_properties:
    mov word ptr [PREVIEWINDEX],0
    call clear_propselect
    jmp view_form

view_form:
    cmp byte ptr [PROPSTALE],0
    je preview_parse
    call clear_propselect
preview_parse:
    call prop_parse
    jc compact_tail_design_9 ; compact branch to preview_done
    mov byte ptr [PROPSTALE],1
    ; Preserve the existing snapshot when a source declaration is invalid.
    call preview_position
    mov byte ptr [PROPBUILDING],1
    call preview_destroy
    mov byte ptr [PROPBUILDING],0
    cmp word ptr [PREVIEWWND],0
    jne preview_close_error
    call design_register_class
    jc preview_register_error
preview_create:
    mov bx,word ptr [PREVIEWROOT]
    add bx,22
    cmp word ptr [PREVIEWINDEX],0
    jne preview_color_ready
    mov bx,TEXTPOOL+FBACK-DATAPREFIXLEN
preview_color_ready:
    mov ax,word ptr [bx]
    mov word ptr [PREVIEWCOLOR],ax
    mov ax,word ptr [bx+2]
    mov word ptr [PREVIEWCOLOR+2],ax
    cld
    ; Construct the caption in existing temporary caption scratch.
    mov si,DESIGNPREFIX
    mov di,CAPBUF
    mov cx,9
    call copy_bytes
    mov bx,word ptr [PREVIEWROOT]
    mov si,word ptr [bx+6]
    add si,TEXTPOOL-DATAPREFIXLEN
    call path_copyz
    mov si,word ptr [PREVIEWROOT]
    @PTR PREVIEWCLASS
    @PTR CAPBUF
    mov ax,word ptr [si+2]
    ; Root must remain accessible even when declared hidden or disabled.
    and ax,2047
    or ax,192 ; keep caption, respect declared SystemMenu/resize/min/max
    xor dx,dx
    cmp byte ptr [HOSTMAJOR],2
    jae preview_root_style
    and ax,8 ; Win1 owned popup cannot use SDI min/max/resize chrome
    or ax,32960
    mov dx,word ptr [HWNDMAIN]
preview_root_style:
    push ax
    mov ax,word ptr [si+4]
    cmp word ptr [si],FSCROLL
    jne preview_low_style
    and ax,32767
preview_low_style:
    push ax
    push word ptr [PREVIEWPLACE]
    push word ptr [PREVIEWPLACE+2]
    push word ptr [si+12]
    push word ptr [si+14]
    push dx
    @PUSH 0
    push word ptr [HINST]
    xor ax,ax
    push ax
    push ax
    @CALL USER 41
    push ss
    pop ds
    or ax,ax
    jz preview_root_error
    mov word ptr [PREVIEWWND],ax
    mov bx,word ptr [PREVIEWINDEX]
    mov word ptr [PREVIEWPLACEDINDEX],bx
    mov bx,word ptr [PREVIEWROOT]
    mov dx,word ptr [bx+8]
    mov word ptr [PREVIEWDECLPOS],dx
    mov dx,word ptr [bx+10]
    mov word ptr [PREVIEWDECLPOS+2],dx
    push ax
    @PTR TIMERRECT
    @CALL USER GetClientRect
    push ss
    pop ds
    mov ax,word ptr [TIMERRECT+4]
    sub ax,26
    jns preview_timer_limit
    xor ax,ax
preview_timer_limit:
    mov word ptr [TIMERLIMIT],ax
    mov ax,word ptr [TIMERRECT+6]
    sub ax,26
    jns preview_timer_bottom
    xor ax,ax
preview_timer_bottom:
    mov word ptr [TIMERRECT+2],ax
    mov word ptr [TIMERRECT],2
    mov word ptr [TIMERRECT+4],24
    mov word ptr [TIMERRECT+6],24
    mov ax,word ptr [FORMCOUNT]
    mov word ptr [PROPNATIVECOUNT],ax
    mov si,word ptr [PREVIEWCHILD]
    mov cx,word ptr [FORMCOUNT]
    or cx,cx
    jz preview_show
preview_child:
    push si
    push cx
    push ds
    mov ax,word ptr [si]
    cmp ax,FPICT
    je preview_class_static
    cmp ax,FTIMER
    jne preview_class_native
    mov ax,PREVIEWCLASS ; designer-only clock child
    jmp preview_class_push
preview_class_static:
    mov ax,FLABEL
preview_class_native:
    add ax,TEXTPOOL-DATAPREFIXLEN
preview_class_push:
    push ax
    mov dx,word ptr [si+6]
    cmp word ptr [si],FTIMER
    je preview_empty_caption
    cmp word ptr [si],FPICT
    je preview_empty_caption
    cmp word ptr [si],FLIST
    je preview_empty_caption
    cmp word ptr [si],FSCROLL
    jne preview_text_native
preview_empty_caption:
    mov dx,FEMPTY
preview_text_native:
    cmp word ptr [si],FEDIT
    jne preview_edit_caption_done
    test word ptr [si+4],32768
    jz preview_edit_caption_done
    mov bx,dx
    mov dx,word ptr [bx+TEXTPOOL-DATAPREFIXLEN]
preview_edit_caption_done:
    add dx,TEXTPOOL-DATAPREFIXLEN
    cmp byte ptr [HOSTMAJOR],2
    jae preview_child_caption
    cmp word ptr [si],FBUTTON
    jne preview_child_caption
    push si
    mov si,dx
    mov di,CAPBUF
    call path_copyz
    pop si
    mov dx,CAPBUF
    call menu_caption
preview_child_caption:
    push ds
    push dx
    mov ax,word ptr [si+2]
    cmp word ptr [si],FTIMER
    jne preview_child_style
    mov ax,20480 ; visible child even if runtime TIMER disabled
    push ax
    @PUSH 0
    push word ptr [TIMERRECT]
    push word ptr [TIMERRECT+2]
    push word ptr [TIMERRECT+4]
    push word ptr [TIMERRECT+6]
    jmp preview_child_parent
preview_child_style:
    or ax,4096 ; expose hidden controls in layout mode only
    push ax
    mov ax,word ptr [si+4]
    cmp word ptr [si],FBUTTON
    je preview_mask_style
    cmp word ptr [si],FEDIT
    je preview_mask_style
    cmp word ptr [si],FSCROLL
    jne preview_low_child
preview_mask_style:
    and ax,16383
preview_low_child:
    push ax
    push word ptr [si+8]
    push word ptr [si+10]
    push word ptr [si+12]
    push word ptr [si+14]
preview_child_parent:
    push word ptr [PREVIEWWND]
    mov ax,word ptr [FORMCOUNT]
    sub ax,cx
    inc ax
    push ax
    push word ptr [HINST]
    xor ax,ax
    push ax
    push ax
    @CALL USER 41
    push ss
    pop ds
    pop cx
    pop si
    or ax,ax
    jz preview_child_failed
    push bx
    mov bx,word ptr [FORMCOUNT]
    sub bx,cx
    mov byte ptr [PROPTIMER+bx],0
    cmp word ptr [si],FTIMER
    jne preview_cache_handle
    mov byte ptr [PROPTIMER+bx],1
preview_cache_handle:
    shl bx,1
    mov word ptr [PROPCHILDREN+bx],ax
    shl bx,1
    shl bx,1
    cmp word ptr [si],FTIMER
    jne preview_cache_standard
    mov ax,word ptr [TIMERRECT]
    mov word ptr [PROPRECTS+bx],ax
    mov ax,word ptr [TIMERRECT+2]
    mov word ptr [PROPRECTS+bx+2],ax
    mov word ptr [PROPRECTS+bx+4],24
    mov word ptr [PROPRECTS+bx+6],24
    add word ptr [TIMERRECT],26
    mov ax,word ptr [TIMERRECT]
    cmp ax,word ptr [TIMERLIMIT]
    jbe preview_cached
    mov word ptr [TIMERRECT],2
    sub word ptr [TIMERRECT+2],26
    jns preview_cached
    mov word ptr [TIMERRECT+2],0
    jmp preview_cached
preview_cache_standard:
    mov ax,word ptr [si+8]
    mov word ptr [PROPRECTS+bx],ax
    mov ax,word ptr [si+10]
    mov word ptr [PROPRECTS+bx+2],ax
    mov ax,word ptr [si+12]
    mov word ptr [PROPRECTS+bx+4],ax
    mov ax,word ptr [si+14]
    mov word ptr [PROPRECTS+bx+6],ax
    push si
    push cx
    shr bx,1
    shr bx,1
    mov ax,word ptr [PROPCHILDREN+bx]
    call preview_initial_state
    pop cx
    pop si
preview_cached:
    pop bx
    add si,18
    dec cx
    jnz preview_child
preview_show:
    push word ptr [PREVIEWWND]
    @PUSH 1
    @CALL USER 42
    push ss
    pop ds
    push word ptr [PREVIEWWND]
    @CALL USER 124
    push ss
    pop ds
    push word ptr [PREVIEWWND]
    @CALL USER 59
    push ss
    pop ds
    mov byte ptr [PROPSTALE],0
preview_done:
    ret
preview_child_failed:
    ; SI still identifies the failed descriptor; report its class name.
    mov ax,word ptr [si]
    cmp ax,FTIMER
    jne preview_failed_native
    mov ax,TIMERKW
    jmp preview_failed_name
preview_failed_native:
    add ax,TEXTPOOL-DATAPREFIXLEN
preview_failed_name:
    push ax
    call preview_close
    cld
    mov si,PREVIEWCHILDFAIL
    mov di,CAPBUF
    call crush_copyz_end ; b122 shared exact sequence
    pop si
    call path_copyz
    mov dx,CAPBUF
    jmp message_box
preview_register_error:
    mov dx,PREVIEWREGFAIL
    jmp message_box
preview_root_error:
    mov dx,PREVIEWROOTFAIL
    jmp message_box
preview_close_error:
    mov dx,PREVIEWCLOSEFAIL
    jmp message_box

; Rebuilding child snapshots must not move the design window. Save its
; current screen coordinates, not the compiled application's declaration.
; Switching forms uses the new declaration. A deliberate source Left/Top
; change overrides just that axis. The old HWND remains valid here; do not
; use PREVIEWRECT, which can be overwritten by reentrant paint callbacks.
preview_position:
    mov ax,word ptr [PREVIEWWND]
    or ax,ax
    jz preview_position_decl
    mov bx,word ptr [PREVIEWINDEX]
    cmp bx,word ptr [PREVIEWPLACEDINDEX]
    jne preview_position_decl
    push ax
    @PTR PREVIEWPLACE
    @CALL USER 32 ; GetWindowRect: both SDI and owned popup use screen coordinates
    push ss
    pop ds
    mov bx,word ptr [PREVIEWROOT]
    mov ax,word ptr [bx+8]
    cmp ax,word ptr [PREVIEWDECLPOS]
    je preview_position_y
    mov word ptr [PREVIEWPLACE],ax
preview_position_y:
    mov ax,word ptr [bx+10]
    cmp ax,word ptr [PREVIEWDECLPOS+2]
    je preview_position_done
    mov word ptr [PREVIEWPLACE+2],ax
preview_position_done:
    ret
preview_position_decl:
    mov bx,word ptr [PREVIEWROOT]
    mov ax,word ptr [bx+8]
    mov word ptr [PREVIEWPLACE],ax
    mov ax,word ptr [bx+10]
    mov word ptr [PREVIEWPLACE+2],ax
    ret

preview_close:
    mov word ptr [PREVIEWFORMS],0
    mov word ptr [PREVIEWINDEX],0
    call insert_destroy
preview_destroy:
    call drag_cancel
    mov ax,word ptr [PREVIEWWND]
    or ax,ax
    jz preview_closed
    push ax
    @CALL USER 53
    push ss
    pop ds
    or ax,ax
    jz preview_closed
    mov word ptr [PREVIEWWND],0
preview_closed:
    ret

; Native default processing for a separate window. Never post WM_QUIT.
; Discard child notifications: controls are a visual snapshot, not live BASIC.
preview_proc:
    push bp
    mov bp,sp
    push ds
    push ss
    pop ds
    mov ax,word ptr [bp+14]
    cmp ax,word ptr [INSERTWND]
    jne preview_root_proc
    jmp insert_proc
preview_root_proc:
    cmp ax,word ptr [PREVIEWWND]
    je preview_root_message
    cmp word ptr [bp+12],15 ; WM_PAINT on clock child
    jne preview_default
    jmp preview_clock_paint
preview_root_message:
    cmp word ptr [bp+12],20 ; WM_ERASEBKGND
    jne preview_cancel_mode
    cmp ax,word ptr [PREVIEWWND]
    jne preview_default
    cmp byte ptr [SHOWGRID],0
    je preview_solid
    call preview_grid
    or ax,ax
    jnz preview_painted
preview_solid:
    mov ax,word ptr [bp+14]
    cmp byte ptr [PREVIEWCOLOR+3],0
    je preview_default_erase
    ; Do not modify the shared palette class brush. Use a temporary GDI
    ; brush, released immediately after painting. Color is cached outside
    ; compiler scratch so a subsequent compile cannot alter the preview.
    push ax
    @PTR PREVIEWRECT
    @CALL USER GetClientRect
    push ss
    pop ds
    xor ax,ax
    mov al,byte ptr [PREVIEWCOLOR+2]
    push ax
    push word ptr [PREVIEWCOLOR]
    @CALL GDI 66
    push ss
    pop ds
    or ax,ax
    jz preview_default
    mov bx,ax
    push bx ; retained brush for DeleteObject
    push word ptr [bp+10]
    @PTR PREVIEWRECT
    push bx
    @CALL USER 81
    push ss
    pop ds
    pop bx ; retained brush
    push ax ; FillRect result
    push bx
    @CALL GDI 69
    push ss
    pop ds
    pop ax
    or ax,ax
    jz preview_default
preview_painted:
    call preview_outline
    mov ax,1
    xor dx,dx
    jmp preview_return
preview_cancel_mode:
    cmp word ptr [bp+12],31 ; WM_CANCELMODE
    jne preview_root_destroy
    call drag_cancel
    jmp preview_default
preview_root_destroy:
    cmp word ptr [bp+12],2
    jne preview_command
    mov ax,word ptr [bp+14]
    cmp ax,word ptr [PREVIEWWND]
    jne preview_default
    call drag_cancel
    mov word ptr [PREVIEWWND],0
    cmp byte ptr [PROPBUILDING],0
    jne preview_handled
    mov word ptr [PENDING],127
    jmp preview_handled
preview_command:
    cmp word ptr [bp+12],273
    jne preview_default
preview_handled:
    xor ax,ax
    xor dx,dx
    jmp preview_return
preview_default_erase:
    call preview_default_call
    push dx
    push ax
    push ss
    pop ds
    call preview_outline
    pop ax
    pop dx
    jmp preview_return
preview_default:
    call preview_default_call
    jmp preview_return
preview_default_call:
    push word ptr [bp+14]
    push word ptr [bp+12]
    push word ptr [bp+10]
    push word ptr [bp+8]
    push word ptr [bp+6]
    @CALL USER 107
compact_tail_design_352:
    ret
preview_return:
    pop ds
    mov sp,bp
    pop bp
    retf 10

; Clock face uses native stock pen/brush and no extra bitmap resource.
preview_clock_paint:
    sub sp,34 ; DS saved at BP-2, PAINTSTRUCT at BP-34, HDC at BP-36
    push word ptr [bp+14]
    push ss
    lea ax,[bp-34]
    push ax
    @CALL USER 39
    push ss
    pop ds
    mov word ptr [bp-36],ax
    or ax,ax
    jz preview_clock_end
    push ax
    @PUSH 2
    @PUSH 2
    @PUSH 22
    @PUSH 22
    @CALL GDI 24 ; Ellipse
    push ss
    pop ds
    push word ptr [bp-36]
    @PUSH 12
    @PUSH 6
    @CALL GDI 20 ; MoveTo
    push ss
    pop ds
    push word ptr [bp-36]
    @PUSH 12
    @PUSH 12
    @CALL GDI 19 ; LineTo
    push ss
    pop ds
    push word ptr [bp-36]
    @PUSH 17
    @PUSH 15
    @CALL GDI 19
    push ss
    pop ds
preview_clock_end:
    push word ptr [bp+14]
    push ss
    lea ax,[bp-34]
    push ax
    @CALL USER 40
    push ss
    pop ds
    add sp,34
    jmp preview_handled

; Snapshot initial native values without mutating the compiler descriptor.
; AX=child HWND, SI=descriptor. No timers or BASIC events run here.
preview_initial_state:
    mov bx,ax
    cmp word ptr [si],FSCROLL
    jne preview_init_list
    mov di,word ptr [si+6]
    add di,TEXTPOOL-DATAPREFIXLEN
    push bx
    push di
    push bx
    @PUSH 2
    @PUSH 0
    push word ptr [di]
    @PUSH 1
    @CALL USER 64
    push ss
    pop ds
    pop di
    pop bx
    push bx
    @PUSH 2
    push word ptr [di+2]
    @PUSH 1
    @CALL USER 62
    push ss
    pop ds
    ret
preview_init_list:
    cmp word ptr [si],FLIST
    jne preview_init_check
    mov di,word ptr [si+6]
    add di,TEXTPOOL-DATAPREFIXLEN
    push word ptr [di]
    mov di,word ptr [di+2]
    add di,TEXTPOOL-DATAPREFIXLEN
    cmp byte ptr [di],0
    je preview_list_selection
preview_list_next:
    mov dx,di
preview_list_scan:
    cmp byte ptr [di],0
    je preview_list_last
    cmp byte ptr [di],124
    je preview_list_split
    inc di
    jmp preview_list_scan
preview_list_split:
    mov byte ptr [di],0
    call preview_list_add
    mov byte ptr [di],124
    inc di
    jmp preview_list_next
preview_list_last:
    call preview_list_add
preview_list_selection:
    pop ax
    test byte ptr [si+4],8
    jz preview_list_single
    or ax,ax
    js preview_init_done
    push bx
    @PUSH 1030
    @PUSH 1
    ; Reload the initial index; @PUSH uses AX.
    mov di,word ptr [si+6]
    add di,TEXTPOOL-DATAPREFIXLEN
    @PUSH 0
    push word ptr [di]
    jmp preview_send
preview_list_single:
    push bx
    mov dx,ax
    @PUSH 1031
    push dx
    jmp preview_send_zero
preview_list_add:
    push bx
    push si
    push di
    push bx
    @PUSH 1025
    @PUSH 0
    push ds
    push dx
    @CALL USER SendMessage
    push ss
    pop ds
    pop di
    pop si
    pop bx
    ret
preview_init_check:
    cmp word ptr [si],FEDIT
    jne preview_init_button
    test word ptr [si+4],32768
    jz preview_init_done
    mov di,word ptr [si+6]
    push bx
    @PUSH 1045
    push word ptr [di+TEXTPOOL-DATAPREFIXLEN+2]
    jmp preview_send_zero
preview_init_button:
    cmp word ptr [si],FBUTTON
    jne preview_init_done
    test byte ptr [si+5],128
    jz preview_init_done
    push bx
    mov dx,1025
    cmp byte ptr [HOSTMAJOR],3
    jb preview_check_msg
    mov dx,241
preview_check_msg:
    push dx
    @PUSH 1
preview_send_zero:
    @PUSH 0
    @PUSH 0
preview_send:
    @CALL USER SendMessage
    push ss
    pop ds
preview_init_done:
    ret

; Paint a narrow frame just outside the selected native child. Geometry
; is the displayed snapshot, not compiler scratch. During drag the native
; child moves live; the stable outline returns after release/cancel.
preview_outline:
    cmp word ptr [DRAGCHILD],0
    jne compact_tail_design_352 ; compact branch to outline_done
    mov si,word ptr [PROPSELECT]
    or si,si
    jz compact_tail_design_352 ; compact branch to outline_done
    cmp si,word ptr [PROPNATIVECOUNT]
    ja compact_tail_design_352 ; compact branch to outline_done
    dec si
    shl si,1
    shl si,1
    shl si,1
    cmp word ptr [PROPRECTS+si],65535
    je outline_done
    mov ax,word ptr [PROPRECTS+si]
    mov dx,ax
    dec ax
    mov word ptr [OUTLINERECT],ax
    add dx,word ptr [PROPRECTS+si+4]
    inc dx
    mov word ptr [OUTLINERECT+4],dx
    mov ax,word ptr [PROPRECTS+si+2]
    mov dx,ax
    dec ax
    mov word ptr [OUTLINERECT+2],ax
    add dx,word ptr [PROPRECTS+si+6]
    inc dx
    mov word ptr [OUTLINERECT+6],dx
    @PUSH 4 ; BLACK_BRUSH, native stock object (never delete)
    @CALL GDI 87
    push ss
    pop ds
    or ax,ax
    jz outline_done
    mov bx,ax
    push bx ; keep stock brush for the resize handle
    push word ptr [bp+10]
    @PTR OUTLINERECT
    push bx
    @CALL USER 83 ; FrameRect
    push ss
    pop ds
    pop bx
    mov si,word ptr [PROPSELECT]
    dec si
    cmp byte ptr [PROPTIMER+si],0
    jne outline_done
    ; 5px square outside lower right, on the parent client surface.
    mov ax,word ptr [OUTLINERECT+4]
    dec ax
    mov word ptr [OUTLINERECT],ax
    add ax,5
    mov word ptr [OUTLINERECT+4],ax
    mov ax,word ptr [OUTLINERECT+6]
    dec ax
    mov word ptr [OUTLINERECT+2],ax
    add ax,5
    mov word ptr [OUTLINERECT+6],ax
    push word ptr [bp+10]
    @PTR OUTLINERECT
    push bx
    @CALL USER 83
    push ss
    pop ds
outline_done:
    ret
outline_invalidate:
    mov ax,word ptr [PREVIEWWND]
    or ax,ax
    jz outline_done
    push ax
    xor ax,ax
    push ax
    push ax
    @PUSH 1
    @CALL USER 125
    push ss
    pop ds
compact_tail_design_437:
    ret

; b51: source ranges are captured by the declaration parser, not a second
; parser. Each record = body start/end, name pointer/length. Root properties
; must be contiguous before the first child/menu; split roots are read-only.
; Preserve all parser registers, and never affect guest compilation.
prop_root_begin:
    cmp byte ptr [PREVIEWMODE],0
    je compact_tail_design_437 ; compact branch to prop_hook_done
    mov ax,word ptr [TEXTPOOL+FEXCOUNT-DATAPREFIXLEN]
    cmp ax,word ptr [PREVIEWINDEX]
    jne prop_root_range
    mov ax,word ptr [CURRENTROOT]
    mov word ptr [PREVIEWROOT],ax
    mov ax,word ptr [FORMCOUNT]
    mov word ptr [PREVIEWFIRST],ax
    push bx
    mov bx,18
    mul bx
    pop bx
    add ax,TEXTPOOL+FCHILD-DATAPREFIXLEN
    mov word ptr [PREVIEWCHILD],ax
prop_root_range:
    mov ax,word ptr [CURRENTROOT]
    cmp ax,word ptr [PREVIEWROOT]
    jne prop_skip_range
    mov word ptr [PROPCUR],PROPRANGES
    ret
prop_skip_range:
    mov word ptr [PROPCUR],PROPDUMMY
    ret
prop_child_range:
    cmp byte ptr [PREVIEWMODE],0
    je prop_hook_done
    push ax
    mov ax,word ptr [CURRENTROOT]
    cmp ax,word ptr [PREVIEWROOT]
    pop ax
    jne prop_skip_range
    mov bx,word ptr [FORMCOUNT]
    sub bx,word ptr [PREVIEWFIRST]
    inc bx
    shl bx,1
    shl bx,1
    shl bx,1
    add bx,PROPRANGES
    mov word ptr [PROPCUR],bx
    ret
prop_finish_parse:
    cmp word ptr [PREVIEWROOT],0
    je prop_compare_bad
    mov ax,word ptr [TEXTPOOL+FEXCOUNT-DATAPREFIXLEN]
    inc ax
    mov word ptr [PREVIEWFORMS],ax
    mov ax,word ptr [PREVIEWLOCAL]
    mov word ptr [FORMCOUNT],ax
    clc
    ret
prop_name:
    cmp byte ptr [PREVIEWMODE],0
    je prop_hook_done
    push ax
    push di
    mov di,word ptr [PROPCUR]
    mov ax,word ptr [bx]
    mov word ptr [di+4],ax
    mov ax,word ptr [bx+2]
    mov word ptr [di+6],ax
    mov word ptr [di+2],0
    pop di
    pop ax
prop_hook_done:
    ret
prop_start:
    cmp byte ptr [PREVIEWMODE],0
    je prop_hook_done
    push si
    push bx
    ; end_line leaves SI at newline, comment, or EOF. Skip header line only.
prop_header_scan:
    cmp byte ptr [si],0
    je prop_header_end
    cmp byte ptr [si],13
    je prop_header_cr
    cmp byte ptr [si],10
    je prop_header_lf
    inc si
    jmp prop_header_scan
prop_header_cr:
    inc si
    cmp byte ptr [si],10
    jne prop_header_end
prop_header_lf:
    inc si
prop_header_end:
    mov bx,word ptr [PROPCUR]
    mov word ptr [bx],si
    pop bx
    pop si
    ret
prop_end:
    cmp byte ptr [PREVIEWMODE],0
    je prop_hook_done
    push bx
    mov bx,word ptr [PROPCUR]
    cmp word ptr [bx+2],0
    jne prop_end_done
    push si
    mov si,word ptr [LINESTART]
    ; Preserve the indentation of the following declaration/end line.
prop_end_scan:
    cmp si,SOURCEBUF
    jbe prop_end_found
    cmp byte ptr [si-1],13
    je prop_end_found
    cmp byte ptr [si-1],10
    je prop_end_found
    dec si
    jmp prop_end_scan
prop_end_found:
    mov word ptr [bx+2],si
    pop si
prop_end_done:
    pop bx
    ret
prop_root_check:
    cmp byte ptr [PREVIEWMODE],0
    je prop_hook_done
    cmp word ptr [PROPCUR],PROPRANGES
    jne prop_hook_done
    cmp word ptr [PROPRANGES+2],0
    je prop_hook_done
    mov word ptr [PROPRANGES+2],65535
    ret

; Capture exact END FORM start, including indentation. SI is after keyword.
prop_form_end:
    cmp byte ptr [PREVIEWMODE],0
    je prop_form_end_done
    push si
    mov si,word ptr [LINESTART]
    call declaration_line_start
    mov ax,word ptr [CURRENTROOT]
    cmp ax,word ptr [PREVIEWROOT]
    jne prop_last_end
    mov word ptr [INSERTAT],si
    mov ax,word ptr [FORMCOUNT]
    sub ax,word ptr [PREVIEWFIRST]
    mov word ptr [PREVIEWLOCAL],ax
prop_last_end:
    call declaration_line_end
    mov word ptr [LASTFORMEND],si
    pop si
prop_form_end_done:
    ret
declaration_line_start:
    cmp si,SOURCEBUF
    jbe declaration_start_done
    cmp byte ptr [si-1],13
    je declaration_start_done
    cmp byte ptr [si-1],10
    je declaration_start_done
    dec si
    jmp declaration_line_start
declaration_start_done:
    ret

prop_parse:
    mov byte ptr [PREVIEWMODE],1
    call compile_source
    mov byte ptr [PREVIEWMODE],0
    jnc prop_parse_done
    mov byte ptr [PROPSTALE],1
    stc
prop_parse_done:
    ret
prop_command:
    cmp ax,137
    jne prop_command_sync
    mov dx,TITLE
    jmp message_box
prop_command_sync:
    cmp ax,123
    je stage_sync
    cmp ax,126
    je prop_select_click
    cmp ax,127
    je insert_destroy
    cmp ax,132
    je grid_toggle
    cmp ax,133
    je grid_toggle
    cmp ax,128
    je stage_command
    cmp ax,131
    je stage_command
    cmp word ptr [STAGEWND],0
    je stage_cmd_done
stage_command:
    push ax
    call stage_open
    pop ax
    jc stage_cmd_done
    push ax
    call stage_swap
    pop ax
    call stage_action
    call stage_swap
    call sync_refresh
stage_cmd_done:
    ret
stage_action:
    cmp byte ptr [STAGEBAD],0
    jne stage_pending
    cmp ax,128
    je insert_open
    cmp ax,130
    je insert_add
    cmp ax,131
    je next_form
    cmp word ptr [PREVIEWWND],0
    je stage_cmd_done
    cmp ax,129
    je prop_remove
    cmp ax,134
    je prop_remove_form
    ret
next_form:
    mov ax,word ptr [PREVIEWINDEX]
    inc ax
    cmp ax,word ptr [PREVIEWFORMS]
    jb next_form_ready
    xor ax,ax
next_form_ready:
    mov word ptr [PREVIEWINDEX],ax
    call clear_propselect
    jmp view_form
prop_remove_form:
    cmp word ptr [PROPSELECT],0
    jne prop_apply_reject
    jmp prop_remove_root

palette_children:
prop_create_child:
    push si
    push di
    push ds
    push word ptr [si]
    mov dx,word ptr [si+2]
    call menu_caption
    push ds
    push dx
    push word ptr [si+4]
    push word ptr [si+6]
    push word ptr [si+8]
    push word ptr [si+10]
    push word ptr [si+12]
    push word ptr [si+14]
    push word ptr [PALETTEPARENT]
    push word ptr [si+16]
    push word ptr [HINST]
    xor ax,ax
    push ax
    push ax
    @CALL USER 41
    push ss
    pop ds
    pop di
    pop si
    or ax,ax
    jz palette_children_fail
    mov word ptr [di],ax
    push si
    push di
    mov dx,word ptr [UIFONT]
    call font_set
    pop di
    pop si
    add si,18
    add di,2
    cmp di,word ptr [PALETTEEND]
    jb prop_create_child
    clc
    ret
palette_children_fail:
    stc
    ret
prop_proc_queue:
    mov word ptr [PENDING],ax
    jmp preview_handled
prop_range:
    mov bx,word ptr [PROPSELECT]
    shl bx,1
    shl bx,1
    shl bx,1
    add bx,PROPRANGES
    ret
prop_click:
    cmp word ptr [PREVIEWWND],0
    je prop_click_no
    cmp word ptr [MSGREC+2],256
    jne prop_click_mouse
    cmp word ptr [MSGREC+4],46
    jne prop_click_no
    mov ax,word ptr [MSGREC]
    cmp ax,word ptr [PREVIEWWND]
    jne prop_click_no
prop_click_delete:
    mov word ptr [PENDING],129
    stc
    ret
prop_click_mouse:
    cmp word ptr [MSGREC+2],513
    jne prop_click_no
    mov ax,word ptr [MSGREC]
    cmp ax,word ptr [PREVIEWWND]
    je prop_click_root
    mov bx,0
prop_click_scan:
    mov dx,word ptr [PROPNATIVECOUNT]
    shl dx,1
    cmp bx,dx
    jae prop_click_no
    cmp ax,word ptr [PROPCHILDREN+bx]
    je prop_click_child
    add bx,2
    jmp prop_click_scan
prop_click_child:
    shr bx,1
    inc bx
    cmp bx,word ptr [PROPNATIVECOUNT]
    ja prop_click_no
    jmp prop_click_queue
prop_click_root:
    ; STATIC and disabled children may route clicks to their parent.
    ; Use the geometry of the displayed snapshot, not mutable compiler scratch.
    mov bx,word ptr [PROPNATIVECOUNT]
    mov si,bx
    shl si,1
    shl si,1
    shl si,1
prop_hit_next:
    or bx,bx
    jz prop_click_queue
    sub si,8
    mov ax,word ptr [MSGREC+6]
    sub ax,word ptr [PROPRECTS+si]
    cmp ax,word ptr [PROPRECTS+si+4]
    jae prop_hit_skip
    cmp word ptr [PROPRECTS+si],65535
    je prop_hit_skip
    mov ax,word ptr [MSGREC+8]
    sub ax,word ptr [PROPRECTS+si+2]
    cmp ax,word ptr [PROPRECTS+si+6]
    jb prop_click_queue
prop_hit_skip:
    dec bx
    jmp prop_hit_next
prop_click_queue:
    mov word ptr [PROPSELECT],bx
    mov word ptr [PENDING],126
    stc
    ret
prop_click_no:
    clc
    ret
prop_select_click:
    jmp outline_invalidate
prop_select_done:
compact_tail_design_1200:
    ret

; Apply is transactional at the source boundary: reparse current document,
; splice only the selected property span in scratch, validate the candidate,
; then a verified replacement of the hidden draft EDIT. Visible code is unchanged.
prop_remove:
    cmp word ptr [PROPSELECT],0
    je prop_remove_startup
    mov byte ptr [PROPMODE],2
    jmp prop_apply_start
prop_remove_root:
    cmp word ptr [PREVIEWINDEX],0
    je prop_remove_startup
    mov byte ptr [PROPMODE],4
    jmp prop_apply_start
prop_remove_startup:
    mov dx,REMOVEROOTMSG
    jmp message_box
prop_apply_start:
    cmp byte ptr [PROPSTALE],0
    jne prop_apply_stale
    call prop_parse
    jc compact_tail_design_1200 ; compact branch to prop_apply_done
    mov ax,word ptr [PROPSELECT]
    cmp ax,word ptr [FORMCOUNT]
    ja prop_apply_stale
    mov ax,word ptr [FORMCOUNT]
    mov word ptr [PROPOLDCOUNT],ax
    call prop_range
    mov ax,word ptr [bx]
    mov word ptr [PROPOLDSTART],ax
    mov dx,word ptr [bx+2]
    mov word ptr [PROPOLDEND],dx
    sub dx,ax
    cmp dx,1023
    ja prop_apply_limit
    call read_editor
    jc prop_apply_done
    mov word ptr [PROPSRCLEN],ax
    cmp byte ptr [PROPMODE],4
    je prop_remove_range
    cmp byte ptr [PROPMODE],2
    je prop_remove_range
    cmp byte ptr [PROPMODE],3
    je drag_build
    ret
prop_splice:
    mov word ptr [PROPNEWLEN],ax
    call prop_build_candidate
    jc prop_apply_limit
    cmp byte ptr [PROPMODE],3
    je prop_commit
    cmp byte ptr [PROPMODE],4
    jae prop_check_structure
    mov byte ptr [PREVIEWMODE],1
    call compile_buffer
    mov byte ptr [PREVIEWMODE],0
    jc prop_apply_done
    mov ax,word ptr [FORMCOUNT]
    cmp ax,word ptr [PROPOLDCOUNT]
    jne prop_apply_reject
    jmp prop_rebuild_candidate
prop_check_structure:
    ; Validate complete application including event/member references, but do not export.
    mov byte ptr [DESIGNCHECK],1
    call compile_buffer
    mov byte ptr [DESIGNCHECK],0
    jc prop_apply_done
prop_rebuild_candidate:
    ; The compiler normalizes identifiers in SOURCEBUF. Read the untouched
    ; old draft again and rebuild exactly the same splice to preserve spelling.
    call read_editor
    jc prop_apply_done
    mov word ptr [PROPSRCLEN],ax
    call prop_build_candidate
    jc prop_apply_limit
    jmp prop_commit
prop_build_candidate:
    mov ax,word ptr [PROPNEWLEN]
    add ax,word ptr [PROPOLDSTART]
    mov word ptr [PROPNEWEND],ax
    sub ax,word ptr [PROPOLDEND]
    add ax,word ptr [PROPSRCLEN]
    cmp ax,16383
    ja prop_candidate_limit
    mov bx,word ptr [PROPSRCLEN]
    add bx,SOURCEBUF
    mov word ptr [PROPSRCLEN],ax ; expected final length
    ; Tail including NUL: move backwards on growth, forwards on shrink.
    mov si,word ptr [PROPOLDEND]
    mov di,word ptr [PROPNEWEND]
    mov cx,bx
    sub cx,si
    inc cx
    cmp di,si
    jbe prop_apply_forward
    add si,cx
    add di,cx
prop_apply_back:
    dec si
    dec di
    mov al,byte ptr [si]
    mov byte ptr [di],al
    loop prop_apply_back
    jmp prop_apply_copy
prop_apply_forward:
    call copy_bytes
prop_apply_copy:
    mov si,PROPBUF
    mov di,word ptr [PROPOLDSTART]
    mov cx,word ptr [PROPNEWLEN]
    call copy_bytes
    clc
    ret
prop_candidate_limit:
    stc
    ret
prop_commit:
    ; Replace only the independent draft block after allocation succeeds.
    mov ax,word ptr [PROPSRCLEN]
    mov word ptr [STAGELEN],ax
    call stage_new
    jc prop_new_failed
    xchg ax,word ptr [STAGEWND]
    call stage_free
    mov byte ptr [STAGEDIRTY],1
    mov byte ptr [SYNCNEED],1
    call update_caption
prop_apply_verified:
    cmp byte ptr [PROPMODE],3
    jne prop_verified_other
    mov bx,word ptr [PROPSELECT]
    dec bx
    shl bx,1
    mov ax,word ptr [PROPCHILDREN+bx]
    push ax
    shl bx,1
    shl bx,1
    mov di,PROPRECTS
    add di,bx
    mov si,DRAGNEW
    mov cx,8
    call copy_bytes
    pop ax
    mov si,DRAGNEW
    call drag_move_handle
    jmp outline_invalidate
prop_verified_other:
    cmp byte ptr [PROPMODE],5
    jne prop_verified_remove_form
    mov ax,word ptr [PREVIEWFORMS]
    mov word ptr [PREVIEWINDEX],ax
    jmp prop_verified_root
prop_verified_remove_form:
    cmp byte ptr [PROPMODE],4
    jne prop_verified_control
    mov word ptr [PREVIEWINDEX],0
prop_verified_root:
    call clear_propselect
    jmp prop_verified_selection
prop_verified_control:
    cmp byte ptr [PROPMODE],2
    jne prop_verified_insert
    call clear_propselect
    jmp prop_verified_selection
prop_verified_insert:
    cmp byte ptr [PROPMODE],1
    jne prop_verified_selection
    mov ax,word ptr [PROPOLDCOUNT]
    mov word ptr [PROPSELECT],ax
prop_verified_selection:
    mov byte ptr [PROPSTALE],0
    cmp byte ptr [PROPMODE],6
    jne prop_verified_preview
    call view_form_properties
    jmp insert_open ; repopulate palette with controls and auxiliary forms
prop_verified_preview:
    jmp view_form
prop_new_failed:
    ; Compiler metadata is for the rejected candidate; force a reparse.
    mov byte ptr [PROPSTALE],1
    jmp message_box
prop_apply_reject:
    mov dx,PROPERR
    jmp message_box
prop_apply_stale:
    mov dx,PROPSTALEMSG
    jmp message_box
prop_apply_limit:
    mov dx,PROPLIMIT
    jmp message_box
prop_apply_done:
    ret

; Remove the complete declaration, never unrelated events or references.
; The isolated draft protects against competing code edits. Conservative
; case-insensitive name search outside the span refuses referenced controls.
prop_remove_range:
    mov si,word ptr [PROPOLDSTART]
    cmp si,SOURCEBUF
    jbe prop_apply_reject
    dec si
    cmp byte ptr [si],10
    jne remove_header
    cmp byte ptr [si-1],13
    jne remove_header
    dec si
remove_header:
    call declaration_line_start
    mov word ptr [PROPOLDSTART],si
    mov si,word ptr [PROPOLDEND]
    cmp byte ptr [PROPMODE],4
    jne remove_line_end
    mov si,word ptr [INSERTAT]
remove_line_end:
    call declaration_line_end
    mov word ptr [PROPOLDEND],si
    call prop_range
    mov si,word ptr [bx+4]
    mov cx,word ptr [bx+6]
    cmp cx,31
    ja prop_apply_reject
    mov di,PROPBASENAME
    call copy_bytes
    mov byte ptr [di],0
    mov si,PROPBASENAME
remove_upper:
    mov al,byte ptr [si]
    or al,al
    jz remove_scan_init
    cmp al,97
    jb remove_upper_next
    cmp al,122
    ja remove_upper_next
    sub al,32
    mov byte ptr [si],al
remove_upper_next:
    inc si
    jmp remove_upper
remove_scan_init:
    mov si,SOURCEBUF
remove_scan:
    cmp si,word ptr [PROPOLDSTART]
    jne remove_test
    mov si,word ptr [PROPOLDEND]
remove_test:
    cmp byte ptr [si],0
    je remove_clear
    mov di,PROPBASENAME
    push si
    call match_word
    pop si
    jnc remove_referenced
    inc si
    jmp remove_scan
remove_clear:
    dec word ptr [PROPOLDCOUNT]
    mov byte ptr [PROPBUF],0
    xor ax,ax
    jmp prop_splice
remove_referenced:
    mov dx,REMOVEREFMSG
    jmp message_box
; SI at start of line -> after CR/LF or EOF. Never consume following lines.
declaration_line_end:
    cmp byte ptr [si],0
    je declaration_end_done
    cmp byte ptr [si],13
    je declaration_end_cr
    cmp byte ptr [si],10
    je declaration_end_lf
    inc si
    jmp declaration_line_end
declaration_end_cr:
    inc si
    cmp byte ptr [si],10
    jne declaration_end_done
declaration_end_lf:
    inc si
declaration_end_done:
compact_tail_design_1524:
    ret

; Both preview and Insert can register the shared class independently.
design_register_class:
    cmp byte ptr [PREVIEWCLASSREADY],0
    jne design_class_ok
    ; Independent WNDCLASS. Rebuild live far pointers at registration:
    ; never mutate the editor class or reuse its saved segment values.
    mov word ptr [DESIGNWCLASS+2],offset preview_proc
    mov ax,cs
    mov word ptr [DESIGNWCLASS+4],ax
    mov ax,word ptr [HINST]
    mov word ptr [DESIGNWCLASS+10],ax
    mov ax,word ptr [WCLASS+12]
    mov word ptr [DESIGNWCLASS+12],ax
    mov ax,ds
    mov word ptr [DESIGNWCLASS+24],ax
    @PTR DESIGNWCLASS
    @CALL USER 57
    push ss
    pop ds
    or ax,ax
    jz design_class_fail
    mov byte ptr [PREVIEWCLASSREADY],1
design_class_ok:
    clc
    ret
design_class_fail:
    stc
    ret

; Independent native Insert palette; common class, child factory and fonts.
insert_open:
    call read_editor
    jc insert_done
    call insert_startup
    jc first_form_missing
    mov byte ptr [INSERTMODE],al
    or al,al
    jnz insert_with_form
    ; A SUB project needs no form preview. Discard obsolete form windows.
    cmp word ptr [PREVIEWWND],0
    je insert_ready
    call preview_destroy
    jmp insert_ready
insert_with_form:
    cmp word ptr [PREVIEWWND],0
    je insert_preview
    cmp byte ptr [PROPSTALE],0
    je insert_ready
insert_preview:
    mov word ptr [PREVIEWINDEX],0
    call clear_propselect
    call view_form
    cmp word ptr [PREVIEWWND],0
    je insert_done
    cmp byte ptr [PROPSTALE],0
    jne insert_done
insert_ready:
    cmp word ptr [INSERTWND],0
    jne insert_refresh
    call design_register_class
    jc preview_register_error
    @PTR PREVIEWCLASS
    @PTR INSERTTITLE
    mov ax,32968 ; WS_POPUP | WS_CAPTION | WS_SYSMENU
    mov dx,word ptr [HWNDMAIN]
    push ax
    @PUSH 0
    @PUSH 275
    @PUSH 185
    @PUSH 152
    @PUSH 168
    push dx
    @PUSH 0
    push word ptr [HINST]
    xor ax,ax
    push ax
    push ax
    @CALL USER 41
    push ss
    pop ds
    or ax,ax
    jz insert_fail
    mov word ptr [INSERTWND],ax
    mov word ptr [PALETTEPARENT],ax
    mov word ptr [PALETTEEND],INSERTBUTTON+2
    mov si,INSERTCONTROLS
    mov di,INSERTLIST
    call palette_children
    jc insert_fail
insert_refresh:
    push word ptr [INSERTLIST]
    @PUSH 1029 ; LB_RESETCONTENT
    xor ax,ax
    push ax
    push ax
    push ax
    @CALL USER SendMessage
    push ss
    pop ds
    cmp byte ptr [INSERTMODE],0
    jne insert_fill_controls
    mov ax,FIRSTFORMLBL
    call insert_list_item
    jc insert_fail
    jmp insert_select_first
insert_fill_controls:
    mov si,INSERTTYPES
insert_fill:
    push si
    mov ax,word ptr [si]
    call insert_list_item
    pop si
    jc insert_fail
    add si,4
    cmp si,INSERTTYPES+64
    jb insert_fill
insert_select_first:
    push word ptr [INSERTLIST]
    @PUSH 1031
    xor ax,ax
    push ax
    push ax
    push ax
    @CALL USER SendMessage
    push ss
    pop ds
insert_show:
    push word ptr [INSERTWND]
    @PUSH 1
    @CALL USER 42
    push ss
    pop ds
    push word ptr [INSERTWND]
    @CALL USER 59 ; SetActiveWindow: explicitly activate an existing palette
    push ss
    pop ds
    push word ptr [INSERTLIST]
    @CALL USER 22 ; SetFocus
    push ss
    pop ds
insert_done:
    ret
insert_list_item:
    mov bx,ax
    push word ptr [INSERTLIST]
    @PUSH 1025
    @PUSH 0
    push ds
    push bx
    @CALL USER SendMessage
    push ss
    pop ds
    cmp ax,32768
    cmc ; carry on negative list result
    ret
insert_fail:
    call insert_destroy
    mov dx,INSERTFAIL
    jmp message_box
insert_destroy:
    mov ax,word ptr [INSERTWND]
    or ax,ax
    jz insert_done
    push ax
    @CALL USER 53
    push ss
    pop ds
    or ax,ax
    jz insert_done
    mov word ptr [INSERTWND],0
compact_tail_design_1616:
    ret
insert_proc:
    cmp word ptr [bp+12],2
    jne insert_proc_command
    mov word ptr [INSERTWND],0
    jmp preview_handled
insert_proc_command:
    cmp word ptr [bp+12],273
    jne preview_default
    cmp word ptr [bp+10],205
    jne insert_proc_list
    cmp word ptr [bp+8],0
    jne preview_handled
    jmp insert_queue
insert_proc_list:
    cmp word ptr [bp+10],204
    jne preview_handled
    cmp word ptr [bp+8],2 ; LBN_DBLCLK
    jne preview_handled
insert_queue:
    mov ax,130
    jmp prop_proc_queue
insert_add:
    cmp word ptr [INSERTWND],0
    je insert_done
    push word ptr [INSERTLIST]
    @PUSH 1033
    xor ax,ax
    push ax
    push ax
    push ax
    @CALL USER SendMessage
    push ss
    pop ds
    cmp ax,16
    jae compact_tail_design_1616
    push ax
    call read_editor
    jc insert_add_discard
    call insert_startup
    jc insert_add_discard
    cmp al,byte ptr [INSERTMODE]
    jne insert_add_refresh
    or al,al
    pop ax
    jnz insert_add_control
    or ax,ax
    jnz insert_done
    jmp first_form
insert_add_discard:
    pop ax
    ret
insert_add_refresh:
    pop ax
    jmp insert_open ; stale list must never execute an old selection
insert_add_control:
    shl ax,1
    shl ax,1
    add ax,INSERTTYPES
    mov word ptr [INSERTTYPE],ax
    call prop_parse
    jc insert_done
    call read_editor
    jc insert_done
    mov word ptr [PROPSRCLEN],ax
    ; Generate type-specific name, refusing any spelling already in source.
    mov bx,word ptr [INSERTTYPE]
    mov si,word ptr [bx]
    cmp bx,INSERTTYPES+48
    jb insert_name_prefix
    mov si,FORMKW
insert_name_prefix:
    mov di,CAPBUF
    call crush_copyz_end ; b122 shared exact sequence
    mov word ptr [INSERTDIGIT],di
    mov word ptr [INSERTNUMBER],1
insert_name_scan:
    mov di,word ptr [INSERTDIGIT]
    mov ax,word ptr [INSERTNUMBER]
    call drag_decimal
    mov byte ptr [di],0
    mov si,SOURCEBUF
insert_name_next:
    cmp byte ptr [si],0
    je insert_name_ready
    mov di,CAPBUF
    push si
    call match_word
    pop si
    jnc insert_name_taken
    inc si
    jmp insert_name_next
insert_name_taken:
    inc word ptr [INSERTNUMBER]
    jnz insert_name_scan
    mov dx,INSERTNAMEFAIL
    jmp message_box
insert_name_ready:
    cmp word ptr [INSERTTYPE],INSERTTYPES+48
    jae insert_new_form
    mov di,PROPBUF
    mov si,INSERTINDENT
    call crush_copyz_end ; b122 shared exact sequence
    mov bx,word ptr [INSERTTYPE]
    mov si,word ptr [bx]
    call crush_copyz_end ; b122 shared exact sequence
    mov al,32
    mov byte ptr [di],al
    inc di
    mov si,CAPBUF
    call crush_copyz_end ; b122 shared exact sequence
    ; Default compiler geometry, but a visible caption for native buttons/labels.
    mov bx,word ptr [INSERTTYPE]
    cmp bx,INSERTTYPES+20
    jae insert_endline
    cmp bx,INSERTTYPES+8 ; TEXTBOX uses Text, omit default caption
    je insert_endline
    mov si,INSERTCAPTION
    call crush_copyz_end ; b122 shared exact sequence
    mov si,CAPBUF
    call crush_copyz_end ; b122 shared exact sequence
    mov al,34
    mov byte ptr [di],al
    inc di
insert_endline:
    mov si,INSERTLINE
    call crush_copyz_end ; b122 shared exact sequence
    mov bx,word ptr [INSERTTYPE]
    mov si,word ptr [bx+2]
    call crush_copyz_end ; b122 shared exact sequence
    mov word ptr [di],2573
    add di,2
    mov byte ptr [di],0
    mov ax,di
    sub ax,PROPBUF
    mov dx,word ptr [INSERTAT]
    mov word ptr [PROPOLDSTART],dx
    mov word ptr [PROPOLDEND],dx
    mov dx,word ptr [FORMCOUNT]
    inc dx
    mov word ptr [PROPOLDCOUNT],dx
    mov byte ptr [PROPMODE],1
    jmp prop_splice

; Explicit conversion of a SUB startup to a startup form. Keep Main and
; every other declaration/procedure; invoke Main from the new Load event.
; Candidate compiled without export before verified draft replacement.
first_form:
    call read_editor
    jc first_form_done
    mov word ptr [PROPSRCLEN],ax
    call insert_startup
    jc first_form_missing
    or ax,ax
    jnz first_form_missing
    mov word ptr [PROPOLDEND],si
    mov ax,word ptr [LINESTART]
    mov word ptr [PROPOLDSTART],ax
    mov si,FIRSTFORMTEXT
    mov di,PROPBUF
    call crush_copyz_end ; b122 shared exact sequence
    mov ax,di
    sub ax,PROPBUF
    mov byte ptr [PROPMODE],6
    jmp prop_splice
first_form_missing:
    mov dx,FIRSTFORMFAIL
    jmp message_box
first_form_done:
    ret

insert_startup:
    mov si,SOURCEBUF
first_form_scan:
    call next_line
    cmp byte ptr [si],0
    je insert_startup_bad
    mov di,STARTFORMKW
    call try_keyword
    jnc insert_startup_form
    mov si,word ptr [LINESTART]
    mov di,STARTKW
    call match_line
    jnc first_form_found
    mov si,word ptr [LINESTART]
first_form_skip:
    lodsb
    or al,al
    jz insert_startup_bad
    cmp al,13
    je first_form_scan
    cmp al,10
    je first_form_scan
    jmp first_form_skip
first_form_found:
    xor ax,ax
    ret
insert_startup_form:
    mov ax,1
    clc
    ret
insert_startup_bad:
    stc
    ret

; New forms append after the last declaration, before event procedures.
; Use the existing unique-name generator and transactional source splice.
insert_new_form:
    mov di,PROPBUF
    mov si,NEWFORMHEADER
    call crush_copyz_end ; b122 shared exact sequence
    mov si,CAPBUF
    call crush_copyz_end ; b122 shared exact sequence
    mov si,NEWFORMSTYLE
    call crush_copyz_end ; b122 shared exact sequence
    mov bx,word ptr [INSERTTYPE]
    mov si,word ptr [bx+2]
    call crush_copyz_end ; b122 shared exact sequence
    cmp word ptr [INSERTTYPE],INSERTTYPES+48
    je insert_form_end
    mov si,NEWFORMOWNER
    call crush_copyz_end ; b122 shared exact sequence
    mov bx,word ptr [FORMROOTREC]
    mov si,word ptr [bx]
    mov cx,word ptr [bx+2]
    call copy_bytes
insert_form_end:
    mov si,NEWFORMEND
    call crush_copyz_end ; b122 shared exact sequence
    mov ax,di
    sub ax,PROPBUF
    mov dx,word ptr [LASTFORMEND]
    mov word ptr [PROPOLDSTART],dx
    mov word ptr [PROPOLDEND],dx
    mov byte ptr [PROPMODE],5
    jmp prop_splice

; Compare CX bytes, DS:SI against DS:DI, without changing the source.
prop_compare:
    jcxz prop_compare_ok
prop_compare_next:
    lodsb
    cmp al,byte ptr [di]
    jne prop_compare_bad
    inc di
    loop prop_compare_next
prop_compare_ok:
compact_tail_design_1795:
    clc
    ret
prop_compare_bad:
compact_tail_design_1798:
    stc
    ret

; b53: native mouse capture, live geometry feedback and source-backed commit.
; Win1/2/3 all use USER 18/19/56. MSG.pt is a signed screen point.
; A normal click still selects. Shift-drag resizes; Ctrl bypasses 4px grid.
; Layout changes are staged in the hidden native editor.
drag_mouse:
    cmp word ptr [DRAGCHILD],0
    jne drag_active
    cmp word ptr [STAGEWND],0
    je compact_tail_design_1795
    cmp byte ptr [STAGEBAD],0
    jne compact_tail_design_1795
    cmp byte ptr [PROPSTALE],0
    jne compact_tail_design_1795 ; compact branch to drag_pass
    cmp word ptr [MSGREC+2],513
    jne compact_tail_design_1795 ; compact branch to drag_pass
    mov word ptr [DRAGMODE],0
    call drag_handle_hit
    jc drag_selected
    call prop_click
    jnc compact_tail_design_1795 ; compact branch to drag_pass
drag_selected:
    mov bx,word ptr [PROPSELECT]
    or bx,bx
    jz compact_tail_design_1798 ; compact branch to drag_consume
    dec bx
    shl bx,1
    mov ax,word ptr [PROPCHILDREN+bx]
    mov word ptr [DRAGCANDIDATE],ax
    mov ax,word ptr [MSGREC+4]
    and ax,4
    or word ptr [DRAGMODE],ax
    mov ax,word ptr [MSGREC+4]
    and ax,8
    mov word ptr [DRAGNOSNAP],ax
    mov ax,word ptr [MSGREC+14]
    mov word ptr [DRAGXY],ax
    mov ax,word ptr [MSGREC+16]
    mov word ptr [DRAGXY+2],ax
    ; Select synchronously before capture. Do not capture stale/rebuilt HWNDs.
    mov word ptr [PENDING],0
    call prop_select_click
    cmp byte ptr [PROPSTALE],0
    jne drag_consume
    mov bx,word ptr [PROPSELECT]
    or bx,bx
    jz drag_consume
    dec bx
    cmp byte ptr [PROPTIMER+bx],0
    jne drag_consume
    shl bx,1
    mov ax,word ptr [PROPCHILDREN+bx]
    cmp ax,word ptr [DRAGCANDIDATE]
    jne drag_consume
    mov word ptr [DRAGCHILD],ax
    call outline_invalidate
    mov si,word ptr [PROPSELECT]
    dec si
    shl si,1
    shl si,1
    shl si,1
    add si,PROPRECTS
    mov di,DRAGORIG
    mov cx,8
    call copy_bytes
    mov si,DRAGORIG
    mov di,DRAGNEW
    mov cx,8
    call copy_bytes
    mov si,DRAGORIG
    mov di,DRAGLAST
    mov cx,8
    call copy_bytes
    push word ptr [PREVIEWWND]
    @CALL USER 22
    push ss
    pop ds
    push word ptr [PREVIEWWND]
    @CALL USER 18
    push ss
    pop ds
    jmp drag_consume
; The handle is outside the child, so parent client coordinates suffice.
; Compute from the displayed geometry, not mutable compiler descriptors.
drag_handle_hit:
    mov ax,word ptr [MSGREC]
    cmp ax,word ptr [PREVIEWWND]
    jne drag_handle_miss
    mov si,word ptr [PROPSELECT]
    or si,si
    jz drag_handle_miss
    cmp si,word ptr [PROPNATIVECOUNT]
    ja drag_handle_miss
    dec si
    cmp byte ptr [PROPTIMER+si],0
    jne drag_handle_miss
    shl si,1
    shl si,1
    shl si,1
    mov ax,word ptr [PROPRECTS+si]
    cmp ax,65535
    je drag_handle_miss
    add ax,word ptr [PROPRECTS+si+4]
    mov dx,word ptr [MSGREC+6]
    sub dx,ax
    cmp dx,5
    jae drag_handle_miss
    mov ax,word ptr [PROPRECTS+si+2]
    add ax,word ptr [PROPRECTS+si+6]
    mov dx,word ptr [MSGREC+8]
    sub dx,ax
    cmp dx,5
    jae drag_handle_miss
    mov word ptr [DRAGMODE],4
    stc
    ret
drag_handle_miss:
    clc
    ret
drag_pass:
    clc
    ret
drag_consume:
    stc
    ret
drag_active:
    cmp word ptr [MSGREC+2],256
    jne drag_mouse_event
    cmp word ptr [MSGREC+4],27
    jne drag_pass
    call drag_cancel
    jmp drag_consume
drag_mouse_event:
    mov ax,word ptr [MSGREC+2]
    cmp ax,512
    jb drag_pass
    cmp ax,514
    ja drag_pass
    mov ax,word ptr [MSGREC]
    cmp ax,word ptr [PREVIEWWND]
    jne drag_abort
    cmp word ptr [MSGREC+2],512
    jne drag_up
    test word ptr [MSGREC+4],1
    jz drag_abort
    call drag_compute
    mov si,DRAGNEW
    mov di,DRAGLAST
    mov cx,8
    call prop_compare
    jnc drag_consume
    mov si,DRAGNEW
    mov di,DRAGLAST
    mov cx,8
    call copy_bytes
    mov si,DRAGNEW
    call drag_move_native
    jmp drag_consume
drag_up:
    cmp word ptr [MSGREC+2],514
    jne drag_pass
    call drag_compute
    call drag_cancel
    mov si,DRAGORIG
    mov di,DRAGNEW
    mov cx,8
    call prop_compare
    jnc drag_consume
    mov word ptr [DRAGSPANS],0
    mov word ptr [DRAGSPANS+4],0
    mov byte ptr [PROPMODE],3
    call stage_swap
    call prop_apply_start
    call stage_swap
    mov byte ptr [PROPMODE],0
    jmp drag_consume
drag_abort:
    call drag_cancel
    jmp drag_pass

drag_cancel:
    mov ax,word ptr [DRAGCHILD]
    or ax,ax
    jz drag_cancel_done
    ; Clear active before releasing: native WM_CANCELMODE may be reentrant.
    mov word ptr [DRAGCHILD],0
    push ax
    @CALL USER 19
    push ss
    pop ds
    pop ax
    mov si,DRAGORIG
    call drag_move_handle
    jmp outline_invalidate
drag_cancel_done:
    ret
drag_move_native:
    mov ax,word ptr [DRAGCHILD]
drag_move_handle:
    push ax
    push word ptr [si]
    push word ptr [si+2]
    push word ptr [si+4]
    push word ptr [si+6]
    @PUSH 1
    @CALL USER MoveWindow
    push ss
    pop ds
    ret

; Change the selected pair only. Clamp positions to >=0, dimensions >=4.
; No movement on an axis means no rounding or source change on that axis.
drag_compute:
    mov bx,word ptr [DRAGMODE]
    mov si,0
drag_axis:
    mov ax,word ptr [MSGREC+14+si]
    sub ax,word ptr [DRAGXY+si]
    mov dx,ax
    mov ax,word ptr [DRAGORIG+bx]
    cmp dx,0
    je drag_axis_store
    add ax,dx
    cmp ax,0
    jge drag_axis_cap
    cmp dx,0
    jl drag_axis_min
    mov ax,32764
    jmp drag_axis_cap
drag_axis_min:
    xor ax,ax
drag_axis_cap:
    cmp ax,32764
    jbe drag_axis_snap
    mov ax,32764
drag_axis_snap:
    cmp byte ptr [SNAPGRID],0
    je drag_axis_floor
    cmp word ptr [DRAGNOSNAP],0
    jne drag_axis_floor
    add ax,2
    and ax,65532
drag_axis_floor:
    cmp word ptr [DRAGMODE],0
    je drag_axis_store
    cmp ax,4
    jae drag_axis_store
    mov ax,4
drag_axis_store:
    mov word ptr [DRAGNEW+bx],ax
    add bx,2
    add si,2
    cmp si,4
    jb drag_axis
    ret

; Capture only the last literal for each dragged property during the normal
; declaration parser pass. AX=value, CX=start, SI=end, DX=descriptor offset.
; All parser registers preserved. No additional parser or persistent model.
drag_record_number:
    cmp byte ptr [PREVIEWMODE],0
    je drag_record_done
    cmp byte ptr [PROPMODE],3
    jne drag_record_done
    push bx
    push dx
    push ax
    call prop_range
    cmp bx,word ptr [PROPCUR]
    jne drag_record_pop
    mov bx,dx
    sub bx,8
    sub bx,word ptr [DRAGMODE]
    cmp bx,2
    ja drag_record_pop
    shl bx,1
    mov word ptr [DRAGSPANS+bx],cx
    mov word ptr [DRAGSPANS+bx+2],si
drag_record_pop:
    pop ax
    pop dx
    pop bx
drag_record_done:
    ret

; Source is the isolated layout draft; spans were captured by prop_parse.
; Copy the property body byte-for-byte except the two numeric literal spans.
; Absent properties are appended. Preserve earlier duplicates and comments.
drag_build:
    mov ax,word ptr [PROPOLDEND]
    sub ax,word ptr [PROPOLDSTART]
    cmp ax,960
    ja prop_apply_limit
    mov bx,word ptr [DRAGMODE]
    mov ax,word ptr [DRAGNEW+bx]
    cmp ax,word ptr [DRAGORIG+bx]
    jne drag_build_second
    mov word ptr [DRAGSPANS],65535
drag_build_second:
    mov ax,word ptr [DRAGNEW+bx+2]
    cmp ax,word ptr [DRAGORIG+bx+2]
    jne drag_build_copy
    mov word ptr [DRAGSPANS+4],65535
drag_build_copy:
    mov si,word ptr [PROPOLDSTART]
    mov di,PROPBUF
drag_build_next:
    cmp si,word ptr [PROPOLDEND]
    jae drag_build_append
    cmp si,word ptr [DRAGSPANS]
    jne drag_build_test_second
    mov si,word ptr [DRAGSPANS+2]
    mov bx,word ptr [DRAGMODE]
    mov ax,word ptr [DRAGNEW+bx]
    call drag_decimal
    jmp drag_build_next
drag_build_test_second:
    cmp si,word ptr [DRAGSPANS+4]
    jne drag_build_byte
    mov si,word ptr [DRAGSPANS+6]
    mov bx,word ptr [DRAGMODE]
    mov ax,word ptr [DRAGNEW+bx+2]
    call drag_decimal
    jmp drag_build_next
drag_build_byte:
    lodsb
    mov byte ptr [di],al
    inc di
    jmp drag_build_next
drag_build_append:
    mov bx,word ptr [DRAGMODE]
    cmp word ptr [DRAGSPANS],0
    jne drag_append_second
    call drag_append
drag_append_second:
    cmp word ptr [DRAGSPANS+4],0
    jne drag_build_done
    mov bx,word ptr [DRAGMODE]
    add bx,2
    call drag_append
drag_build_done:
    mov byte ptr [di],0
    mov ax,di
    sub ax,PROPBUF
    jmp prop_splice
drag_append:
    push bx
    mov si,INSERTINDENT
    call crush_copyz_end ; b122 shared exact sequence
    mov si,word ptr [DRAGKEYS+bx]
    call crush_copyz_end ; b122 shared exact sequence
    mov word ptr [di],15648 ; space, '='
    mov byte ptr [di+2],32
    add di,3
    pop bx
    mov ax,word ptr [DRAGNEW+bx]
    call drag_decimal
    mov word ptr [di],2573
    add di,2
    ret
; Unsigned AX -> ASCII decimal at DS:DI, no leading zeroes.
drag_decimal:
    xor cx,cx
    mov bx,10
drag_decimal_push:
    xor dx,dx
    div bx
    push dx
    inc cx
    or ax,ax
    jnz drag_decimal_push
drag_decimal_pop:
    pop ax
    add al,48
    mov byte ptr [di],al
    inc di
    loop drag_decimal_pop
    ret

; Session-only independent designer settings. Use native menu checkmarks.
grid_toggle:
    mov bx,SHOWGRID
    cmp ax,132
    je grid_toggle_flag
    mov bx,SNAPGRID
grid_toggle_flag:
    xor byte ptr [bx],1
    push ax
    push word ptr [HVIEWMENU]
    push ax
    xor ax,ax
    mov al,byte ptr [bx]
    shl ax,1
    shl ax,1
    shl ax,1
    push ax
    @CALL USER CheckMenuItem
    push ss
    pop ds
    pop ax
    cmp ax,132
    jne grid_done
    mov ax,word ptr [PREVIEWWND]
    or ax,ax
    jz grid_done
    push ax
    xor ax,ax
    push ax
    push ax
    @PUSH 1
    @CALL USER 125 ; InvalidateRect(hwnd,NULL,TRUE)
    push ss
    pop ds
    push word ptr [PREVIEWWND]
    @CALL USER 124
    push ss
    pop ds
grid_done:
    ret

; An 8x8 monochrome pattern with four-pixel dots. One FillRect, not thousands
; of SetPixel calls on the XT. Save and restore the paint DC's state.
preview_grid:
    push word ptr [bp+10]
    @CALL GDI 30 ; SaveDC
    push ss
    pop ds
    or ax,ax
    jz grid_paint_fail
    push word ptr [bp+10]
    xor ax,ax
    mov al,byte ptr [PREVIEWCOLOR+2]
    mov dx,word ptr [PREVIEWCOLOR]
    cmp byte ptr [PREVIEWCOLOR+3],0
    jne grid_bg
    mov ax,255
    mov dx,65535
grid_bg:
    push ax
    push dx
    @CALL GDI 1 ; SetBkColor
    push ss
    pop ds
    push word ptr [bp+10]
    xor ax,ax
    push ax
    push ax
    @CALL GDI 9 ; SetTextColor
    push ss
    pop ds
    @PUSH 8
    @PUSH 8
    @PUSH 1
    @PUSH 1
    @PTR GRIDBITS
    @CALL GDI 48 ; CreateBitmap
    push ss
    pop ds
    or ax,ax
    jz grid_restore_fail
    push ax
    push ax
    @CALL GDI 60 ; CreatePatternBrush
    push ss
    pop ds
    pop bx
    push ax
    push bx
    @CALL GDI 69
    push ss
    pop ds
    pop ax
    or ax,ax
    jz grid_restore_fail
    push ax
    push word ptr [bp+14]
    @PTR PREVIEWRECT
    @CALL USER GetClientRect
    push ss
    pop ds
    pop bx
    push bx
    push word ptr [bp+10]
    @PTR PREVIEWRECT
    push bx
    @CALL USER 81
    push ss
    pop ds
    pop bx
    push ax
    push bx
    @CALL GDI 69
    push ss
    pop ds
    pop ax
    jmp grid_restore
 grid_restore_fail:
    xor ax,ax
grid_restore:
    push ax
    push word ptr [bp+10]
    @PUSH 65535
    @CALL GDI 39 ; RestoreDC
    push ss
    pop ds
    pop ax
    ret
grid_paint_fail:
    xor ax,ax
    ret
