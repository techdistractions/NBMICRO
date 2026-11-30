; Contextual native QuickHelp. Read-only HELP.TXT beside startup CWD.
; No extra guest code, permanent text buffer, or secondary EXE.
; SOURCEBUF is compiler scratch: first 1024 bytes = one topic, next 512
; = DOS read block. CAPBUF holds at most 31 normalized token characters.
; The native EDIT is never modified; no change to source/target paths.
qh_init:
    cld
    mov byte ptr [QHPATH],0
    mov si,QHFILE
    mov di,PATHINPUT
    call path_copyz
    call resolve_path
    jc qh_init_done
    mov si,FILEPATH
    mov di,QHPATH
    call path_copyz
qh_init_done:
    ret

quick_help:
    call read_editor
    jnc qh_read_ok
    ret
qh_read_ok:
    push ax
    push word ptr [HWNDEDIT]
    @PUSH 1024 ; EM_GETSEL: start AX, end DX (Win16)
    xor ax,ax
    push ax
    push ax
    push ax
    @CALL USER SendMessage
    push ss
    pop ds
    pop cx
    cmp ax,cx
    ja qh_guide
    mov si,SOURCEBUF
    add si,ax
    ; Walk left to the start of the token, including caret-at-end.
qh_left:
    cmp si,SOURCEBUF
    je qh_word
    mov al,byte ptr [si-1]
    call qh_char
    jc qh_word
    dec si
    jmp qh_left
qh_word:
    mov di,CAPBUF
    mov cx,31
qh_word_loop:
    mov al,byte ptr [si]
    call qh_char
    jc qh_word_end
    mov byte ptr [di],al
    inc si
    inc di
    loop qh_word_loop
    ; 31 characters is legal only if the next byte is a delimiter.
    mov al,byte ptr [si]
    call qh_char
    jnc qh_guide
qh_word_end:
    mov byte ptr [di],0
    cmp di,CAPBUF
    je qh_guide
    cmp byte ptr [QHPATH],0
    je qh_error
    mov dx,QHPATH
    mov ax,15616 ; DOS open read-only
    int 33
    jc qh_error
    mov bx,ax
    mov di,SOURCEBUF
qh_block:
    mov dx,SOURCEBUF+1024
    mov cx,512
    mov ah,63
    int 33
    jc qh_bad_close
    or ax,ax
    jz qh_eof
    mov cx,ax
    mov si,SOURCEBUF+1024
qh_byte:
    lodsb
    cmp di,SOURCEBUF+1023
    jae qh_bad_close
    mov byte ptr [di],al
    inc di
    cmp al,10
    jne qh_next
    cmp di,SOURCEBUF+4
    jb qh_next
    cmp word ptr [di-4],2573 ; CRLF CRLF separates topics
    jne qh_next
    cmp word ptr [di-2],2573
    jne qh_next
    call qh_match
    jnc qh_found
    mov di,SOURCEBUF
qh_next:
    loop qh_byte
    jmp qh_block
qh_eof:
    call qh_match
    jnc qh_found
    mov dx,QHUNKNOWN
    jmp qh_close
qh_found:
    mov dx,SOURCEBUF
qh_close:
    push dx
    mov ah,62
    int 33
    pop dx
    jc qh_error
    jmp qh_show
qh_bad_close:
    mov ah,62
    int 33
qh_error:
    mov dx,QHERROR
    jmp message_box
qh_guide:
    mov dx,QHGUIDE
    jmp message_box

; Check first line of a paragraph. Match complete tokens following the
; heading category (STATEMENT, CONTROL, PROPERTY, etc.), including a
; member after a dot. First matching topic wins; no type inference.
; Preserve all streaming registers. DI is the end of collected bytes.
qh_match:
    mov byte ptr [di],0
    push si
    push di
    mov si,SOURCEBUF
qh_category:
    lodsb
    cmp al,32
    je qh_candidate
    cmp al,65
    jb qh_miss
    cmp al,90
    jbe qh_category
    jmp qh_miss
qh_candidate:
    ; Skip repeated separators; stop at line end.
    mov al,byte ptr [si]
    cmp al,13
    je qh_miss
    cmp al,10
    je qh_miss
    or al,al
    jz qh_miss
    push si
    mov di,CAPBUF
    call match_word
    jc qh_no_match
    mov al,byte ptr [si]
    call qh_char
    jc qh_hit
qh_no_match:
    pop si
qh_skip_token:
    lodsb
    cmp al,32
    je qh_candidate
    cmp al,46
    je qh_candidate
    cmp al,13
    je qh_miss
    cmp al,10
    je qh_miss
    or al,al
    jnz qh_skip_token
qh_miss:
    pop di
    pop si
    stc
    ret
qh_hit:
    pop si
    pop di
    pop si
    clc
    ret

; Normalize ASCII keyword/name characters. Dollar is part of string names.
qh_char:
    cmp al,97
    jb qh_upper
    cmp al,122
    ja qh_upper
    sub al,32
qh_upper:
    cmp al,65
    jb qh_other
    cmp al,90
    jbe qh_valid
    cmp al,95
    je qh_valid
    jmp qh_invalid
qh_other:
    cmp al,36
    je qh_valid
    cmp al,48
    jb qh_invalid
    cmp al,57
    ja qh_invalid
qh_valid:
    clc
    ret
qh_invalid:
    stc
    ret

; DX = existing ASCIIZ topic in scratch, or unknown-topic text. Modal
; resource #3 is host-only. Fall back to the old MessageBox if unavailable.
qh_show:
    mov word ptr [QHTEXT],dx
    push cs
    mov ax,offset qh_proc
    push ax
    push word ptr [HINST]
    @CALL KERNEL 51
    push ss
    pop ds
    mov bx,ax
    mov cx,ax
    or bx,dx
    jz qh_fallback
    push dx
    push cx
    push word ptr [HINST]
    @PUSH 0
    @PUSH 3
    push word ptr [HWNDMAIN]
    push dx
    push cx
    @CALL USER 87
    push ss
    pop ds
    mov word ptr [QHRESULT],ax
    @CALL KERNEL 52
    push ss
    pop ds
    cmp word ptr [QHRESULT],65535
    je qh_fallback
    ret
qh_fallback:
    mov dx,word ptr [QHTEXT]
    jmp message_box

; Native Win16 dialog proc: edit ID 200, Select All 201, Copy 202.
; EDIT text is editable; neither selection nor edits affect the source.
qh_proc:
    push bp
    mov bp,sp
    push ds
    push bx
    push si
    push di
    push ss
    pop ds
    cmp word ptr [bp+12],272 ; WM_INITDIALOG
    je qh_dialog_init
    cmp word ptr [bp+12],16 ; WM_CLOSE
    je qh_dialog_close
    cmp word ptr [bp+12],273 ; WM_COMMAND
    jne qh_dialog_unhandled
    mov ax,word ptr [bp+10]
    cmp ax,1
    je qh_dialog_close
    cmp ax,2
    je qh_dialog_close
    cmp ax,201
    je qh_dialog_select
    cmp ax,202
    jne qh_dialog_unhandled
    call qh_get_edit
    or ax,ax
    jz qh_dialog_handled
    push ax
    @PUSH 769 ; WM_COPY, selected text only
    xor ax,ax
    push ax
    push ax
    push ax
    @CALL USER SendMessage
    push ss
    pop ds
    jmp qh_dialog_handled
qh_dialog_select:
    call qh_get_edit
    or ax,ax
    jz qh_dialog_handled
    push ax ; saved HWND for EM_SETSEL
    push ax ; saved HWND for SetFocus
    push ax
    @PUSH 14 ; WM_GETTEXTLENGTH
    xor ax,ax
    push ax
    push ax
    push ax
    @CALL USER SendMessage
    push ss
    pop ds
    mov cx,ax
    pop bx ; saved HWND
    pop dx ; saved HWND
    push dx ; keep handle for focus
    push bx
    @PUSH 1025 ; EM_SETSEL: LPARAM = end:start
    @PUSH 0
    push cx
    @PUSH 0
    @CALL USER SendMessage
    push ss
    pop ds
    @CALL USER 22 ; focus returns to EDIT
    push ss
    pop ds
    jmp qh_dialog_handled
qh_dialog_init:
    mov ax,word ptr [bp+14]
    call font_dialog
    push word ptr [bp+14]
    @PUSH 200
    push ds
    push word ptr [QHTEXT]
    @CALL USER 92 ; SetDlgItemText
    push ss
    pop ds
    jmp qh_dialog_handled
qh_dialog_close:
    push word ptr [bp+14]
    @PUSH 1
    @CALL USER 88
    push ss
    pop ds
qh_dialog_handled:
    mov ax,1
    jmp qh_dialog_return
qh_dialog_unhandled:
    xor ax,ax
qh_dialog_return:
    pop di
    pop si
    pop bx
    pop ds
    pop bp
    retf 10
qh_get_edit:
    push word ptr [bp+14]
    @PUSH 200
    @CALL USER 91 ; GetDlgItem
    push ss
    pop ds
    ret
