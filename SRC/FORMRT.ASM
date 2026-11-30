; Compact native Win2 form startup and dispatch, adapted from MICRO's
; NOWN16-derived WNDCLASS, CreateWindow and far Pascal window procedure.
; FORMBASE compensates for the runtime fragment's placement after APP prefix.
start:
    jmp form_start
; Shared native runtime assignment. BX points at a descriptor whose class
; field becomes the actual HWND immediately after native CreateWindow.
; AX is the NUL-terminated text offset in application DGROUP.
form_set_text:
    push word ptr [bx]
    push ds
    push ax
    @CALL USER SetWindowText
    push ss
    pop ds
    ret
; BX descriptor HWND, DX native message ID, AX requested check state.
form_set_check:
    push word ptr [bx]
    push dx
    push ax
    xor ax,ax
    push ax
    push ax
form_send:
    @CALL USER SendMessage
    push ss
    pop ds
    ret
form_start:
    cld
    mov ax,offset form_wndproc
    add ax,FORMBASE
    mov word ptr [FWCLASS+2],ax
    mov ax,cs
    mov word ptr [FWCLASS+4],ax
    mov ax,word ptr [APPINST]
    mov word ptr [FWCLASS+10],ax
    ; Native class icon: load RT_ICON #1 from this executable, not a file.
    push ax
    @PUSH 0
    @PUSH 1
    @CALL USER 174
    push ss
    pop ds
    mov word ptr [FWCLASS+12],ax
    ; The native class owns its background brush. Zero marker means DEFAULT.
    call form_background
    mov ax,ds
    mov word ptr [FWCLASS+24],ax
    @PTR FWCLASS
    @CALL USER 57
    push ss
    pop ds
    or ax,ax
    jz form_fail
    call form_make_menu
    jc form_fail
    mov si,FROOT
    call create_control
    or ax,ax
    jz form_fail
    mov word ptr [FHWND],ax
    mov word ptr [FROOT],ax
    ; Register and create auxiliary roots before their children. The main
    ; descriptor retains the actual startup HWND throughout.
    mov si,word ptr [FEXTRA]
aux_create_loop:
    or si,si
    jz aux_created
    lea ax,[si+26]
    mov word ptr [FWCLASS+22],ax
    mov word ptr [FWCLASS+16],6 ; default system brush
    mov ax,word ptr [si+24]
    or ah,ah
    jz aux_register
    xor ah,ah
    push ax
    push word ptr [si+22]
    @CALL GDI 66
    push ss
    pop ds
    or ax,ax
    jz aux_register
    mov word ptr [FWCLASS+16],ax
aux_register:
    @PTR FWCLASS
    @CALL USER 57
    push ss
    pop ds
    or ax,ax
    jz form_fail
    mov bx,word ptr [si+18]
    xor ax,ax
    or bx,bx
    jz aux_parent_ready
    mov ax,word ptr [bx]
aux_parent_ready:
    mov word ptr [FHWND],ax
    mov word ptr [FID],0
    call create_control
    or ax,ax
    jz form_fail
    mov word ptr [si],ax
    mov si,word ptr [si+20]
    jmp aux_create_loop
aux_created:
    mov si,FCHILD
    mov word ptr [FID],1
child_loop:
    mov bx,word ptr [FID]
    cmp bx,word ptr [FCHILDCOUNT]
    ja children_done
    dec bx
    shl bx,1
    add bx,word ptr [FOWNERS]
    mov bx,word ptr [bx]
    mov ax,word ptr [bx]
    mov word ptr [FHWND],ax
    cmp word ptr [si],FTIMER
    jne child_native_create
    mov word ptr [si],ax ; owner HWND, no child window
    mov ax,word ptr [FID]
    mov word ptr [si+6],ax
    mov bx,si
    mov dx,10
    mov ax,word ptr [si+10]
    call form_timer
    jmp child_check_done
child_native_create:
    cmp word ptr [si],FLIST
    jne child_standard_create
    call create_control
    or ax,ax
    jz form_fail
    mov word ptr [si],ax
    call form_list_seed
    jmp child_check_done
child_standard_create:
    cmp word ptr [si],FSCROLL
    jne child_other_create
    call create_control
    or ax,ax
    jz form_fail
    mov word ptr [si],ax
    mov bx,si
    mov di,word ptr [si+6]
    mov ax,word ptr [di]
    xor dx,dx
    call form_scroll
    jmp child_check_done
nb_pic_hook:
child_other_create:
    call create_control
    or ax,ax
    jz form_fail
    mov word ptr [si],ax
    ; Compiler-only initial check flag is cleared before native creation.
    ; Actual descriptor retains it until this post-create initialization.
    test byte ptr [si+5],128
    jz child_check_done
    mov bx,si
    mov dx,1025
    test byte ptr [si+5],64
    jz child_check_message
    mov dx,241
child_check_message:
    and word ptr [si+4],16383
    mov ax,1
    call form_set_check
child_check_done:
    add si,18
    inc word ptr [FID]
    jmp child_loop
children_done:
    mov ax,word ptr [FROOT]
    mov word ptr [FHWND],ax
    ; Initialise the native client rectangle before Load, even if no WM_SIZE
    ; was sent during creation. WM_SIZE updates right/bottom thereafter.
    push word ptr [FHWND]
    @PTR FRECT
    @CALL USER GetClientRect
    push ss
    pop ds
    mov ax,word ptr [FROOT+2]
    test ah,16
    jz form_initial_hidden
    push word ptr [FHWND]
    @PUSH 1
    @CALL USER 42
    push ss
    pop ds
    push word ptr [FHWND]
    @CALL USER 124
    push ss
    pop ds
form_initial_hidden:
    mov si,word ptr [FEXTRA]
aux_show_loop:
    or si,si
    jz aux_show_done
    test byte ptr [si+3],16
    jz aux_show_next
    push word ptr [si]
    @PUSH 1
    @CALL USER 42
    push ss
    pop ds
aux_show_next:
    mov si,word ptr [si+20]
    jmp aux_show_loop
aux_show_done:
    mov ax,word ptr [FROOT+16]
    call run_event
    call run_resize
form_loop:
    @PTR FMSG
    @PUSH 0
    @PUSH 0
    @PUSH 0
    @CALL USER 108
    push ss
    pop ds
    or ax,ax
    jz form_exit
    ; Last delivered client mouse message, not screen cursor.
    mov ax,word ptr [FMSG+2]
    cmp ax,512
    jb form_no_mouse
    cmp ax,521
    ja form_no_mouse
    mov ax,word ptr [FMSG+6]
    mov word ptr [FMOUSEPOS],ax
    mov ax,word ptr [FMSG+8]
    mov word ptr [FMOUSEPOS+2],ax
    mov ax,word ptr [FMSG+4]
    mov dx,ax
    and ax,3
    and dx,16
    shr dx,1
    shr dx,1
    or ax,dx
    mov word ptr [FMOUSEPOS+4],ax
form_no_mouse:
    @PTR FMSG
    @CALL USER 113
    push ss
    pop ds
    @PTR FMSG
    @CALL USER 114
    push ss
    pop ds
    mov ax,word ptr [FPENDING]
    mov word ptr [FPENDING],0
    call run_event
    call run_resize
    jmp form_loop
run_resize:
    cmp word ptr [FRESIZEPENDING],0
    je resize_done
    mov word ptr [FRESIZEPENDING],0
    mov ax,word ptr [FRESIZE]
    call run_event
resize_done:
    ret
run_event:
    or ax,ax
    jz event_done
    call ax
    push ss
    pop ds
 event_done:
    ret
form_exit:
    mov ax,19456
    int 33
form_fail:
    mov ax,19457
    int 33
; SI descriptor: class, style high/low, text, x/y/w/h, near event offset.
create_control:
    push si
    push ds
    mov ax,word ptr [si]
    cmp ax,FCLASS
    jne create_class_ready
    cmp si,FROOT
    je create_class_ready
    lea ax,[si+26]
create_class_ready:
    push ax
    mov dx,word ptr [si+6]
    cmp word ptr [si],FLIST
    je create_empty_caption
    cmp word ptr [si],FSCROLL
    jne create_caption_type
create_empty_caption:
    mov dx,FEMPTY
create_caption_type:
    cmp word ptr [si],FEDIT
    jne create_caption_edit_done
    test word ptr [si+4],32768
    jz create_caption_edit_done
    mov bx,dx
    mov dx,word ptr [bx]
create_caption_edit_done:
    ; Each declared button caption is a private literal. Win1 renders &
    ; literally; normalize only BUTTON (includes CHECKBOX and RADIO).
    ; Never alter EDIT text, static labels, root captions or Win2+ text.
    cmp word ptr [si],FBUTTON
    jne create_caption_ready
    call form_native_caption
create_caption_ready:
    push ds
    push dx
    mov ax,word ptr [si+2]
    cmp word ptr [si],FCLASS
    jne create_style
    and ax,61439 ; root is shown only after all children exist
create_style:
    push ax
    mov ax,word ptr [si+4]
    cmp word ptr [si],FBUTTON
    je create_mask_style
    cmp word ptr [si],FEDIT
    je create_mask_style
    cmp word ptr [si],FSCROLL
    jne create_low_style
create_mask_style:
    and ax,16383 ; do not pass compiler-only flags to USER
create_low_style:
    push ax
    push word ptr [si+8]
    push word ptr [si+10]
    push word ptr [si+12]
    push word ptr [si+14]
    push word ptr [FHWND]
    push word ptr [FID]
    push word ptr [APPINST]
    @PUSH 0
    @PUSH 0
    @CALL USER 41
    push ss
    pop ds
    pop si
    cmp word ptr [si],FEDIT
    jne create_control_done
    test word ptr [si+4],32768
    jz create_control_done
    and word ptr [si+4],32767
    mov bx,word ptr [si+6]
    mov dx,word ptr [bx]
    mov word ptr [si+6],dx
    or ax,ax
    jz create_control_done
    push ax
    push ax
    @PUSH 1045
    push word ptr [bx+2]
    @PUSH 0
    @PUSH 0
    @CALL USER SendMessage
    push ss
    pop ds
    pop ax
create_control_done:
    ret
form_wndproc:
    push bp
    mov bp,sp
    push ds
    push ss
    pop ds
    mov ax,word ptr [bp+12]
    cmp ax,276 ; WM_HSCROLL
    je form_scroll_notify
    cmp ax,277 ; WM_VSCROLL
    je form_scroll_notify
    cmp ax,275 ; WM_TIMER
    jne form_command_test
    mov ax,word ptr [bp+10]
    or ax,ax
    jz form_notify_default
    cmp ax,word ptr [FCHILDCOUNT]
    ja form_notify_default
    dec ax
    mov bx,18
    mul bx
    mov bx,ax
    add bx,FCHILD
    cmp word ptr [bx+2],0 ; non-visual TIMER marker
    jne form_notify_default
    mov ax,word ptr [bp+14]
    cmp ax,word ptr [bx]
    jne form_notify_default
    cmp word ptr [bx+10],0
    je form_handled
    mov ax,word ptr [bx+16]
    or ax,ax
    jz form_handled
    jmp form_queue_event
form_scroll_notify:
    ; Win16 lParam: low position, high source HWND. Only native controls.
    mov dx,word ptr [bp+8]
    or dx,dx
    jz form_notify_default
    mov bx,FCHILD
    mov cx,word ptr [FCHILDCOUNT]
    jcxz scroll_notify_default
scroll_find:
    cmp dx,word ptr [bx]
    jne scroll_find_next
    test word ptr [bx+4],32768
    jnz scroll_found
scroll_find_next:
    add bx,18
    loop scroll_find
scroll_notify_default:
    jmp form_notify_default
scroll_found:
    push si
    mov si,word ptr [bx+6]
    mov ax,word ptr [si+2]
    mov dx,word ptr [bp+10]
    cmp dx,4
    jae scroll_thumb
    mov cx,word ptr [si+4]
    test dl,2
    jz scroll_step
    mov cx,word ptr [si+6]
scroll_step:
    test dl,1
    jz scroll_minus
    add ax,cx
    jno scroll_commit
    mov ax,32767
    jmp scroll_commit
scroll_minus:
    sub ax,cx
    jmp scroll_commit
scroll_thumb:
    cmp dx,5
    ja scroll_end
    mov ax,word ptr [bp+6]
    jmp scroll_commit
scroll_end:
    cmp dx,6
    jne scroll_bottom
    xor ax,ax
    jmp scroll_commit
scroll_bottom:
    cmp dx,7
    jne scroll_no_change
    mov ax,word ptr [si]
scroll_commit:
    call scroll_clamp
    cmp ax,word ptr [si+2]
    je scroll_no_change
    mov dx,2
    call form_scroll
    mov ax,word ptr [bx+16]
    pop si
    or ax,ax
    jz form_handled
    jmp form_queue_event
scroll_no_change:
    pop si
    jmp form_handled
form_command_test:
    cmp word ptr [bp+12],273
    jne form_size
    ; Win16 WM_COMMAND: wParam child ID, HIWORD(lParam) notification.
    ; EN_CHANGE is native EDIT notification 0300h. Ignore creation-time
    ; messages until the descriptor has its real HWND. Do not clear a
    ; pending event when an EDIT has no Change handler.
    cmp word ptr [bp+8],1 ; LBN_SELCHANGE
    je form_list_notify
    cmp word ptr [bp+8],768
    jne form_notify_gate
    jmp form_text_notify
form_list_notify:
    mov ax,word ptr [bp+10]
    or ax,ax
    jz form_notify_default
    cmp ax,word ptr [FCHILDCOUNT]
    ja form_notify_default
    dec ax
    mov bx,18
    mul bx
    mov bx,ax
    mov ax,word ptr [bx+FCHILD+4]
    and ax,65525 ; LBS_NOTIFY, with optional sort and multiselect
    cmp ax,1
    jne form_notify_default
    mov ax,word ptr [bp+6]
    cmp ax,word ptr [bx+FCHILD]
    jne form_notify_default
    mov ax,word ptr [bx+FCHILD+16]
    or ax,ax
    jz form_notify_default
    jmp form_queue_event
form_text_notify:
    mov ax,word ptr [bp+10]
    cmp ax,1
    jb form_notify_default
    cmp ax,word ptr [FCHILDCOUNT]
    ja form_notify_default
    dec ax
    mov bx,18
    mul bx
    mov bx,ax
    mov ax,word ptr [bp+6]
    cmp ax,word ptr [bx+FCHILD]
    jne form_notify_default
    mov ax,word ptr [bx+FCHILD+16]
    or ax,ax
    jz form_notify_default
    jmp form_queue_event
form_notify_gate:
    cmp word ptr [bp+8],0
    jne form_notify_default
nb_notify_resume:
    mov ax,word ptr [bp+10]
    cmp ax,100
    jae form_menu_command
    cmp ax,1
    jb form_default
    cmp ax,word ptr [FCHILDCOUNT]
    ja form_default
    dec ax
    mov bx,18
    mul bx
    mov bx,ax
    mov ax,word ptr [bx+FCHILD+16]
form_queue_event:
    mov word ptr [FPENDING],ax
    jmp form_handled
form_menu_command:
    cmp word ptr [bp+6],0 ; native menu command, not child notification
    jne form_default
    sub ax,100
    cmp ax,word ptr [FMENUCOUNT]
    jae form_default
    mov bx,6
    mul bx
    mov bx,ax
    add bx,FMENU
    cmp word ptr [bx],2
    jne form_default
    mov ax,word ptr [bx+4]
    mov word ptr [FPENDING],ax
    jmp form_handled
form_notify_default:
    jmp form_default
form_size:
    ; Only the startup root owns FRECT, Resize and the message loop.
    cmp word ptr [FEXTRA],0
    je main_form_message
    mov ax,word ptr [bp+14]
    cmp ax,word ptr [FROOT]
    je main_form_message
    cmp word ptr [bp+12],16 ; WM_CLOSE on an auxiliary hides it for reuse
    jne form_default
    push ax
    @PUSH 0
    @CALL USER 42
    jmp form_handled
main_form_message:
    cmp word ptr [bp+12],5 ; WM_SIZE
    jne form_destroy
    cmp word ptr [bp+10],1 ; SIZE_MINIMIZED
    je form_handled
    mov ax,word ptr [bp+6]
    mov word ptr [FRECT+4],ax
    mov ax,word ptr [bp+8]
    mov word ptr [FRECT+6],ax
    mov word ptr [FRESIZEPENDING],1
    jmp form_handled
form_destroy:
    cmp word ptr [bp+12],2
    jne form_default
    @PUSH 0
    @CALL USER 6
form_handled:
    xor ax,ax
    xor dx,dx
    jmp form_return
form_default:
    push word ptr [bp+14]
nb_default_resume:
    push word ptr [bp+12]
    push word ptr [bp+10]
    push word ptr [bp+8]
    push word ptr [bp+6]
    @CALL USER 107
form_return:
    pop ds
    mov sp,bp
    pop bp
    retf 10

; Native bounded text read: BX descriptor, AX destination, CX capacity+1.
; USER GetWindowText guarantees a terminated string for a nonzero capacity.
; Clear first for an empty/failed native read. No shadow EDIT buffer.
form_get_text:
    mov di,ax
    mov byte ptr [di],0
    push word ptr [bx]
    push ds
    push ax
    push cx
    @CALL USER GetWindowText
    push ss
    pop ds
    ret

; Win16 native EDIT selection, following NOWN16 NOWNLOW.INC.
; EM_GETSEL returns DX:end, AX:start; EM_SETSEL packs end:start in LPARAM.
; Both Win16 export profiles use WM_USER+0/+1 (not Win32 EDIT messages).
; BX descriptor, DX=0 for start or 1 for length.
form_get_selection:
    push dx
    mov bx,word ptr [bx]
    call selection_query
    pop cx
    jcxz selection_read_done
    xchg ax,dx
    sub ax,dx
selection_read_done:
    ret
; AX requested signed INTEGER; preserve other half of current selection.
form_set_selection:
    push si
    push di
    push bp
    mov si,word ptr [bx]
    mov di,ax
    mov bp,dx
    or di,di
    jns selection_nonnegative
    xor di,di
selection_nonnegative:
    mov bx,si
    call selection_query
    or bp,bp
    jnz selection_length
    sub dx,ax
    mov ax,di
    mov di,dx
selection_length:
    mov bp,ax
    ; Bound start and end against actual native text length.
    push si
    @PUSH 14
    @PUSH 0
    @PUSH 0
    @PUSH 0
    @CALL USER SendMessage
    push ss
    pop ds
    cmp bp,ax
    jbe selection_start_ok
    mov bp,ax
selection_start_ok:
    add di,bp
    jc selection_clamp
    cmp di,ax
    jbe selection_end_ok
selection_clamp:
    mov di,ax
selection_end_ok:
    push si
    @PUSH 1025
    @PUSH 0
    push di
    push bp
    @CALL USER SendMessage
    push ss
    pop ds
    pop bp
    pop di
    pop si
    ret
selection_query:
    push bx
    @PUSH 1024
    @PUSH 0
    @PUSH 0
    @PUSH 0
    @CALL USER SendMessage
    push ss
    pop ds
    ret

; Native MoveWindow. Four source expressions pushed left-to-right;
; BX is descriptor. Pascal API arguments are pushed in declaration order.
; Startup WM_SIZE is deferred by the message loop.
form_move:
    push bp
    mov bp,sp
    push word ptr [bx]
    push word ptr [bp+10]
    push word ptr [bp+8]
    push word ptr [bp+6]
    push word ptr [bp+4]
    @PUSH 1
    @CALL USER MoveWindow
    push ss
    pop ds
    pop bp
    ret 8

; Native visibility and enable setters. AX boolean; BX descriptor.
form_visible:
    push word ptr [bx]
    or ax,ax
    jz visible_arg
    mov ax,1 ; SW_SHOWNORMAL, not a random ShowWindow mode
visible_arg:
    push ax
    @CALL USER 42
    push ss
    pop ds
    ret
form_enable:
    push word ptr [bx]
    push ax
    @CALL USER 34
    push ss
    pop ds
    ret
; Native GDI class brush for FORM declaration BackColor=RGB.
form_background:
    mov ax,word ptr [FBACK+2]
    or ah,ah
    jz background_done
    xor ah,ah
    push ax ; COLORREF high word (blue)
    push word ptr [FBACK] ; low word (red, green)
    @CALL GDI 66
    push ss
    pop ds
    or ax,ax
    jz background_done
    mov word ptr [FWCLASS+16],ax
background_done:
    ret

; Native current own-window style, independent of parent visibility.
; DX = high-word mask for WS_VISIBLE or WS_DISABLED; return 0/1.
form_get_state:
    push dx
    push word ptr [bx]
    @PUSH 65520 ; GWL_STYLE = -16
    @CALL USER 135
    push ss
    pop ds
    pop cx
    and dx,cx
    xor ax,ax
    cmp cx,2048
    jne state_visible
    xor dx,cx ; WS_DISABLED is inverse of Enabled
state_visible:
    or dx,dx
    jz state_done
    inc ax
state_done:
    ret

; Build native menus using the same early USER ChangeMenu ABI as the IDE.
; FID temporarily holds the root menu handle for top-level CreateWindow.
; FHWND temporarily holds the current popup until root creation.
; Restore FHWND=0 so the form is an unowned top-level window.
form_make_menu:
    ; Needed even when there is no menu: child captions use this before
    ; FMSG becomes the live message record. Actual host, not export NE.
    push es
    @CALL KERNEL 3
    pop es
    push ss
    pop ds
    mov byte ptr [FMSG],al
    cmp word ptr [FMENUCOUNT],0
    je form_menu_done
    @CALL USER CreateMenu
    push ss
    pop ds
    or ax,ax
    jz form_menu_fail
    mov word ptr [FID],ax
    mov si,FMENU
    mov cx,word ptr [FMENUCOUNT]
    mov di,100
form_menu_loop:
    push cx
    push di
    push si
    cmp word ptr [si],1
    jne form_menu_item
    @CALL USER CreateMenu
    push ss
    pop ds
    pop si
    push si
    or ax,ax
    jz form_menu_fail_pop
    mov word ptr [FHWND],ax
    push word ptr [FID]
    @PUSH 0
    call form_menu_caption
    push ds
    push dx
    push word ptr [FHWND]
    @PUSH 272 ; MF_APPEND | MF_POPUP
    jmp form_menu_append
form_menu_item:
    push word ptr [FHWND]
    @PUSH 0
    cmp word ptr [si],3
    jne form_menu_text
    xor ax,ax
    push ax
    push ax
    push ax
    @PUSH 2304 ; MF_APPEND | MF_SEPARATOR
    jmp form_menu_append
form_menu_text:
    call form_menu_caption
    push ds
    push dx
    push di
    @PUSH 256 ; MF_APPEND
form_menu_append:
    @CALL USER ChangeMenu
    push ss
    pop ds
    or ax,ax
    jz form_menu_fail_pop
    pop si
    pop di
    pop cx
    add si,6
    inc di
    loop form_menu_loop
    mov word ptr [FHWND],0
form_menu_done:
    clc
    ret
form_menu_fail_pop:
    pop si
    pop di
    pop cx
form_menu_fail:
    stc
    ret
form_menu_caption:
    mov dx,word ptr [si+2]
form_native_caption:
    cmp byte ptr [FMSG],2
    jae form_menu_caption_done
    push si
    mov si,dx
    mov bx,dx
form_menu_caption_next:
    lodsb
    cmp al,38
    jne form_caption_store
    ; Doubled ampersand denotes one literal ampersand.
    cmp byte ptr [si],38
    jne form_menu_caption_next
    inc si
form_caption_store:
    mov byte ptr [bx],al
    inc bx
    or al,al
    jnz form_menu_caption_next
    pop si
form_menu_caption_done:
    ret

; Live geometry. BX descriptor, DX=0/2/4/6 read or 8/10/12/14 write,
; AX requested value. Native outer bounds; child origins are parent-client
; relative. Stack-local rectangle avoids shared event/graphics scratch.
form_geometry:
    push bp
    mov bp,sp
    sub sp,8
    push ax
    push dx
    push bx
    push si
    push di
    push word ptr [bx]
    push ss
    lea ax,[bp-8]
    push ax
    cmp dx,16
    jb geometry_outer
    @CALL USER GetClientRect
    push ss
    pop ds
    mov si,word ptr [bp-12]
    mov ax,word ptr [bp+si-20] ; right or bottom
    jmp geometry_done
geometry_outer:
    @CALL USER 32 ; GetWindowRect
    push ss
    pop ds
    mov ax,word ptr [bp-8]
    sub word ptr [bp-4],ax
    mov ax,word ptr [bp-6]
    sub word ptr [bp-2],ax
    mov bx,word ptr [bp-14]
    test word ptr [bx+2],16384 ; WS_CHILD
    jz geometry_select
    push word ptr [bx]
    @CALL USER 46 ; GetParent (only for actual children, not owned popups)
    push ss
    pop ds
    or ax,ax
    jz geometry_select
    push ax
    push ss
    lea ax,[bp-8]
    push ax
    @CALL USER 29 ; ScreenToClient
    push ss
    pop ds
geometry_select:
    mov si,word ptr [bp-12]
    cmp si,8
    jae geometry_write
    mov ax,word ptr [bp+si-8]
    jmp geometry_done
geometry_write:
    sub si,8
    mov ax,word ptr [bp-10]
    cmp si,4
    jb geometry_store
    or ax,ax
    jle geometry_done ; do not set nonpositive width/height
geometry_store:
    mov word ptr [bp+si-8],ax
    mov bx,word ptr [bp-14]
    push word ptr [bx]
    push word ptr [bp-8]
    push word ptr [bp-6]
    push word ptr [bp-4]
    push word ptr [bp-2]
    @PUSH 1
    @CALL USER MoveWindow
    push ss
    pop ds
geometry_done:
    pop di
    pop si
    mov sp,bp
    pop bp
    ret

; TIMER descriptor: owner HWND, zero style, ID, interval, enabled.
; BX descriptor, DX=8 Interval / 10 Enabled, AX new value.
form_timer:
    cmp dx,8
    jne timer_set_enabled
    cmp ax,55
    jb timer_done
    cmp ax,32767
    ja timer_done
    mov word ptr [bx+8],ax
    cmp word ptr [bx+10],0
    je timer_done
    jmp timer_start
timer_set_enabled:
    or ax,ax
    jnz timer_start
    mov word ptr [bx+10],0
    push word ptr [bx]
    push word ptr [bx+6]
    @CALL USER 12 ; KillTimer
    push ss
    pop ds
    ret
timer_start:
    push bx
    push word ptr [bx]
    push word ptr [bx+6]
    push word ptr [bx+8]
    @PUSH 0
    @PUSH 0
    @CALL USER 10 ; SetTimer (NULL callback -> WM_TIMER)
    push ss
    pop ds
    pop bx
    mov word ptr [bx+10],0
    or ax,ax
    jz timer_done
    inc word ptr [bx+10]
timer_done:
    ret

; Native LISTBOX AddItem. BX descriptor, AX NUL text, DX message.
form_list_add:
    push word ptr [bx]
    push dx
    push cx
    push ds
    push ax
    @CALL USER 111
    push ss
    pop ds
    ret
; Seed from private pipe-separated literal and apply initial selection.
form_list_seed:
    push si
    push di
    mov di,word ptr [si+6]
    push word ptr [di]
    mov di,word ptr [di+2]
    cmp byte ptr [di],0
    je list_seed_selection
list_seed_next:
    mov ax,di
list_seed_scan:
    cmp byte ptr [di],0
    je list_seed_last
    cmp byte ptr [di],124
    je list_seed_split
    inc di
    jmp list_seed_scan
list_seed_split:
    mov byte ptr [di],0
    call list_seed_add
    mov byte ptr [di],124
    inc di
    jmp list_seed_next
list_seed_last:
    call list_seed_add
list_seed_selection:
    pop ax
    mov bx,si
    test byte ptr [bx+4],8
    jz list_seed_single
    or ax,ax
    js list_seed_done
    mov cx,ax
    mov ax,1
    mov dx,1030
    call form_list_selected
    jmp list_seed_done
list_seed_single:
    mov dx,1031
    call form_set_check
list_seed_done:
    pop di
    pop si
    ret
list_seed_add:
    mov bx,si
    xor cx,cx
    mov dx,1025
    jmp form_list_add

; SCROLLBAR: BX descriptor, DX=0 Maximum or 2 Value, AX signed request.
; Cached state is the native application's authoritative scroll position.
form_scroll:
    push bx
    push si
    mov si,word ptr [bx+6]
    or dx,dx
    jnz scroll_set_value
    or ax,ax
    js scroll_set_done
    mov word ptr [si],ax
    push bx
    push word ptr [bx]
    @PUSH 2 ; SB_CTL
    @PUSH 0
    push word ptr [si]
    @PUSH 1
    @CALL USER 64 ; SetScrollRange
    push ss
    pop ds
    pop bx
    mov ax,word ptr [si+2]
scroll_set_value:
    call scroll_clamp
    mov word ptr [si+2],ax
    push word ptr [bx]
    @PUSH 2 ; SB_CTL (AX overwritten by @PUSH, use state)
    push word ptr [si+2]
    @PUSH 1
    @CALL USER 62 ; SetScrollPos
    push ss
    pop ds
scroll_set_done:
    pop si
    pop bx
    ret
scroll_clamp:
    or ax,ax
    jns scroll_nonnegative
    xor ax,ax
scroll_nonnegative:
    cmp ax,word ptr [si]
    jbe scroll_clamped
    mov ax,word ptr [si]
scroll_clamped:
    ret

; LB_SETSEL uses wParam=Boolean, low lParam=index; LB_GETSEL uses
; wParam=index. Return canonical 0/1, including invalid-index read.
form_list_selected:
    cmp dx,1030
    jne list_selected_read
    or cx,cx
    js list_selected_done ; no hidden "select all" index
    push word ptr [bx]
    push dx
    or ax,ax
    jz list_selected_bool
    mov ax,1
list_selected_bool:
    push ax
    xor ax,ax
    push ax
    push cx
    @CALL USER 111
    push ss
    pop ds
list_selected_done:
    ret
list_selected_read:
    call form_set_check
    or ax,ax
    jle list_selected_false
    mov ax,1
    ret
list_selected_false:
    xor ax,ax
    ret
