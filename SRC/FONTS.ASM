; b50: Win3 NE-only native stock font selection. No COMMDLG or owned fonts.
; Shared CODE/DATA, NE packer sets FONTNE3 only in NBMICRO3.EXE.
; Stock GDI handles are never deleted. Early Windows never calls font APIs.
fonts_available:
    cmp byte ptr [FONTNE3],1
    jne fonts_unavailable
    cmp byte ptr [HOSTMAJOR],3
    jb fonts_unavailable
    clc
    ret
fonts_unavailable:
    stc
    ret

font_menu:
    call fonts_available
    jc font_menu_skip
    push word ptr [HMENUROOT]
    mov ax,word ptr [HVIEWMENU]
    mov word ptr [HMENUROOT],ax
    mov dx,FONTLBL
    mov si,FONTITEMS
    call make_popup
    jc font_menu_restore
    mov ax,word ptr [HMENUPOP]
    mov word ptr [HFONTMENU],ax
    mov dx,UIFONTLBL
    mov si,UIFONTITEMS
    call make_popup
    mov ax,word ptr [HMENUPOP]
    mov word ptr [HUIFONTMENU],ax
font_menu_restore:
    pop ax
    mov word ptr [HMENUROOT],ax
    ret
font_menu_skip:
    clc
    ret

font_defaults:
    call fonts_available
    jc font_defaults_done
    mov ax,116 ; ANSI_FIXED_FONT
    call font_choose
    mov ax,121 ; ANSI_VAR_FONT
    call font_choose
font_defaults_done:
    ret

; AX = menu command 115..122. Each group maps to stock IDs 10..13.
font_choose:
    call fonts_available
    jc font_choose_done
    cmp ax,115
    jb font_choose_done
    cmp ax,122
    ja font_choose_done
    push ax
    sub ax,115
    and ax,3
    add ax,10
    push ax
    @CALL GDI 87 ; GetStockObject
    push ss
    pop ds
    mov dx,ax
    pop ax
    or dx,dx
    jz font_choose_done
    mov bx,EDITORFONT
    cmp ax,119
    jb font_store
    mov bx,UIFONT
font_store:
    ; Pair: stock handle, selected command. Update checkmarks only on success.
    mov word ptr [bx],dx
    push ax
    push bx
    mov ax,word ptr [bx+2]
    xor dx,dx
    call font_mark
    pop bx
    pop ax
    mov word ptr [bx+2],ax
    push bx
    mov dx,8
    call font_mark
    pop bx
    cmp bx,EDITORFONT
    jne font_choose_done
    mov dx,word ptr [EDITORFONT]
    mov ax,word ptr [HWNDEDIT]
    call font_set
font_choose_done:
    ret

; AX=menu command, DX=MF_CHECKED / MF_UNCHECKED; zero means no old selection.
font_mark:
    or ax,ax
    jz font_mark_done
    mov cx,word ptr [HFONTMENU]
    cmp ax,119
    jb font_mark_menu
    mov cx,word ptr [HUIFONTMENU]
font_mark_menu:
    push cx
    push ax
    push dx
    @CALL USER CheckMenuItem
    push ss
    pop ds
font_mark_done:
    ret

; AX=control HWND, DX=HFONT. Win16 SendMessage(HWND, WM_SETFONT, font, 1L).
font_set:
    or ax,ax
    jz font_set_done
    or dx,dx
    jz font_set_done
    push ax
    @PUSH 48
    push dx
    @PUSH 0
    @PUSH 1
    @CALL USER SendMessage
    push ss
    pop ds
font_set_done:
    ret

; AX=modal IDE dialog. Apply chosen UI font only to its native children.
; Both existing dialogs use IDs 1,2 and 200..208. Absent IDs are ignored.
; Do not apply to guest form previews (they represent target defaults).
font_dialog:
    push ax
    call fonts_available
    pop ax
    jc font_dialog_done
    cmp word ptr [UIFONT],0
    je font_dialog_done
    push bx
    push si
    push di
    mov di,ax
    mov si,1
font_dialog_next:
    push di
    push si
    push di
    push si
    @CALL USER 91 ; GetDlgItem
    push ss
    pop ds
    mov dx,word ptr [UIFONT]
    call font_set
    pop si
    pop di
    inc si
    cmp si,3
    jne font_dialog_range
    mov si,200
font_dialog_range:
    cmp si,209
    jb font_dialog_next
    pop di
    pop si
    pop bx
font_dialog_done:
    ret
