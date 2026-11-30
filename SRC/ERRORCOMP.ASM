; Invocation-local structured error compiler.
check_error_stmt:
    push si
    mov di,ONERRORNEXTKW
    call match_line
    pop si
    jc error_try_off
    mov di,ONERRORNEXTKW
    call match_line
    mov dx,1
    jmp error_mode_stmt
error_try_off:
    push si
    mov di,ONERROROFFKW
    call match_line
    pop si
    jc error_try_label
    mov di,ONERROROFFKW
    call match_line
    xor dx,dx
error_mode_stmt:
    mov di,word ptr [CODEEND]
    push dx
    call error_scope
    pop dx
    jc error_stmt_bad
    call error_emit_mode
    jmp error_stmt_done
error_try_label:
    mov di,ONERRORLABELKW
    call try_keyword
    jc error_try_resume
    mov di,word ptr [CODEEND]
    call error_scope
    jc error_stmt_bad
    call read_name
    jc error_stmt_bad
    call end_line
    jc error_stmt_bad
    mov ax,3
    call flow_record
    jc error_stmt_bad
    push bx
    mov dx,di
    add dx,12
    sub dx,TEMPLATE+CODEOFF
    call error_emit_mode
    call emit_jump
    pop ax
    push bx
    mov bx,ax
    mov al,233
    call flow_reference
    pop bx
    jc error_stmt_bad
    call patch_relative
    jmp error_stmt_done
error_try_resume:
    push si
    mov di,RESUMENEXTKW
    call match_line
    pop si
    jc error_try_plain
    mov di,RESUMENEXTKW
    call match_line
    mov dx,2
    jmp error_resume_stmt
error_try_plain:
    push si
    mov di,RESUMEKW
    call match_line
    pop si
    jc error_try_resume_label
    mov di,RESUMEKW
    call match_line
    mov dx,1
error_resume_stmt:
    mov di,word ptr [CODEEND]
    push dx
    call error_scope
    pop dx
    jc error_stmt_bad
    call error_emit_invoke
    jmp error_stmt_done
error_try_resume_label:
    mov di,RESUMEKW
    call try_keyword
    jc error_try_raise
    mov di,word ptr [CODEEND]
    call error_scope
    jc error_stmt_bad
    call read_name
    jc error_stmt_bad
    call end_line
    jc error_stmt_bad
    mov ax,3
    call flow_record
    jc error_stmt_bad
    push bx
    mov dx,3
    call error_emit_invoke
    pop bx
    mov al,233
    call flow_reference
    jc error_stmt_bad
    jmp error_stmt_done
error_try_raise:
    mov di,ERRORKW
    call try_keyword
    jc error_not_stmt
    call emit_expr_at_end
    jc error_stmt_bad
    call end_line
    jc error_stmt_bad
    call error_scope
    jc error_stmt_bad
    xor dx,dx
    call error_emit_invoke
    jmp error_stmt_done
error_emit_mode:
    push dx
    call crush_error_state ; b122 shared exact sequence
    pop ax
    call emit_imm_186
    mov ax,21
    jmp error_runtime_call
error_emit_invoke:
    push dx
    ; Preserve evaluated guest AX; BX and DX are dispatch parameters.
    call crush_error_state ; b122 shared exact sequence
    pop ax
    or ax,ax
    jz error_invoke_raise
    call emit_imm_186
    mov ax,12
    jmp error_runtime_call
error_invoke_raise:
    mov ax,9
    jmp error_runtime_call
error_stmt_done:
    call crush_save_end ; b122 shared exact sequence
    jmp named_done
error_not_stmt:
    jmp check_file_io
error_stmt_bad:
    jmp bad_grammar
error_scope:
    cmp word ptr [ERRUSED],0
    je error_scope_bad
    clc
    ret
error_scope_bad:
    mov word ptr [ERRREASON],ERRSCOPEMSG
    stc
    ret
; Scan exact keywords outside comments and quoted strings; avoid error runtime
; in applications that do not use it. The source remains unchanged.
error_scan_source:
    push si
    push di
    mov si,SOURCEBUF
error_scan_next:
    mov al,byte ptr [si]
    or al,al
    jz error_scan_done
    cmp al,39
    je error_scan_comment
    cmp al,34
    je error_scan_quote
    and al,223
    cmp al,65
    jb error_scan_advance
    cmp al,90
    ja error_scan_advance
    mov di,ERRSCANKEYS
error_scan_key:
    mov bx,word ptr [di]
    or bx,bx
    jz error_scan_skip_name
    call bool_keyword
    jnc error_scan_yes
    add di,2
    jmp error_scan_key
error_scan_skip_name:
    inc si
    mov al,byte ptr [si]
    cmp al,95
    je error_scan_skip_name
    cmp al,36
    je error_scan_skip_name
    cmp al,48
    jb error_scan_next
    cmp al,57
    jbe error_scan_skip_name
    and al,223
    cmp al,65
    jb error_scan_next
    cmp al,90
    jbe error_scan_skip_name
    jmp error_scan_next
error_scan_comment:
    inc si
    mov al,byte ptr [si]
    or al,al
    jz error_scan_done
    cmp al,13
    je error_scan_next
    cmp al,10
    jne error_scan_comment
    jmp error_scan_next
error_scan_quote:
    inc si
    mov al,byte ptr [si]
    or al,al
    jz error_scan_done
    cmp al,13
    je error_scan_next
    cmp al,10
    je error_scan_next
    cmp al,34
    jne error_scan_quote
error_scan_advance:
    inc si
    jmp error_scan_next
error_scan_yes:
    mov word ptr [ERRUSED],1
error_scan_done:
    pop di
    pop si
    ret
error_enter_emit:
    cmp word ptr [ERRUSED],0
    je error_enter_done
    cmp word ptr [ERRSTATE],0
    jne error_enter_ready
    mov cx,23
    call reserve_text
    jc error_enter_bad
    mov word ptr [ERRSTATE],ax
    mov bx,ax
    add bx,TEXTPOOL-DATAPREFIXLEN+6
    mov word ptr [bx+0],30034
    mov word ptr [bx+2],29806
    mov word ptr [bx+4],28009
    mov word ptr [bx+6],8293
    mov word ptr [bx+8],29285
    mov word ptr [bx+10],28530
    mov word ptr [bx+12],8306
    mov word ptr [bx+14],12336
    call emit_jump
    push bx
    mov word ptr [ERRBASE],di
    push si
    mov si,ERRORBYTES
    mov cx,ERRORLEN
    call emit_fragment
    pop si
    pop bx
    call patch_relative
    mov bx,word ptr [ERRBASE]
    add bx,ERRORFIX
    mov ax,bx
    sub ax,TEMPLATE+CODEOFF
    call crush_patch_fix ; b122 shared exact sequence
error_enter_ready:
    call crush_error_state ; b122 shared exact sequence
    call emit_op_185
    mov word ptr [ERREXIT],di
    xor ax,ax
    call emit_word
    xor ax,ax
    call error_runtime_call
error_enter_done:
    clc
    ret
error_enter_bad:
    stc
    ret
error_runtime_call:
    push ax
    call emit_op_232
    pop ax
    add ax,word ptr [ERRBASE]
    jmp emit_relative_word
; Patch previous checkpoint to the next source statement/epilogue.
error_boundary:
    push ax
    push bx
    mov bx,word ptr [ERRNEXT]
    or bx,bx
    jz error_boundary_done
    mov ax,word ptr [CODEEND]
    sub ax,TEMPLATE+CODEOFF
    mov word ptr [bx],ax
    mov word ptr [ERRNEXT],0
error_boundary_done:
    pop bx
    pop ax
    ret
error_checkpoint:
    cmp word ptr [ERRUSED],0
    je error_checkpoint_done
    mov di,word ptr [CODEEND]
    mov word ptr [ERRRETRY],di
    call crush_error_state ; b122 shared exact sequence
    mov ax,3
    call error_runtime_call
    mov word ptr [ERRNEXT],di
    xor ax,ax
    call emit_word
    mov word ptr [CODEEND],di
error_checkpoint_done:
    ret
error_retry_target:
    mov ax,word ptr [CODEEND]
    cmp word ptr [ERRUSED],0
    je error_retry_done
    mov ax,word ptr [ERRRETRY]
error_retry_done:
    ret
error_epilogue:
    cmp word ptr [ERRUSED],0
    je error_epilogue_done
    mov bx,word ptr [ERREXIT]
    mov ax,di
    sub ax,TEMPLATE+CODEOFF
    mov word ptr [bx],ax
error_epilogue_done:
    ret
error_leave_emit:
    cmp word ptr [ERRUSED],0
    je error_leave_done
    call crush_error_state ; b122 shared exact sequence
    mov ax,6
    call error_runtime_call
error_leave_done:
    ret
error_call_check:
    cmp word ptr [ERRUSED],0
    je error_check_done
    call crush_error_state ; b122 shared exact sequence
    mov ax,15
    jmp error_runtime_call
error_file_check:
    cmp word ptr [ERRUSED],0
    je error_check_done
    call crush_error_state ; b122 shared exact sequence
    mov ax,word ptr [FIOSTATE]
    add ax,2
    call emit_imm_185
    mov ax,18
    jmp error_runtime_call
error_check_done:
    ret
