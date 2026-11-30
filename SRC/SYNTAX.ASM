; b121 Syntax highlighting. EDIT remains authoritative. Immediate active line after
; native input; one-shot viewport timer for structural changes and repaint. Early Windows viewport is
; derived from the focused caret (MS KB Q68572), not EM_GETFIRSTVISIBLELINE.
; On unsupported or ambiguous alignment, leave native EDIT paint untouched.
hl_toggle:
    cmp byte ptr [HLON],0
    jne hl_disable
    ; Use the normal NE ordinal import (USER.183) only in the renderer.
    ; No dynamic name lookup or rendering during the enable command.
    mov byte ptr [HLON],1
    mov word ptr [HLPREVHEIGHT],0
    mov word ptr [HLPITCH],0
    mov byte ptr [HLANCHOR],1
    mov byte ptr [HLREQUEST],1
    mov dx,8
    jmp hl_mark
hl_disable:
    mov byte ptr [HLON],0
    mov byte ptr [HLREQUEST],0
    call hl_cancel
    call hl_native
    xor dx,dx
hl_mark:
    push word ptr [HVIEWMENU]
    @PUSH 138
    push dx
    @CALL USER CheckMenuItem
    push ss
    pop ds
    ret

; Called once before GetMessage. Coalesce requests into one timer.
hl_arm:
    cmp byte ptr [HLON],0
    je hl_arm_done
    cmp byte ptr [HLREQUEST],0
    je hl_arm_done
    mov byte ptr [HLREQUEST],0
    cmp byte ptr [HOSTMAJOR],2
    jb hl_win1_request ; one coalesced synchronous pass; no timer
    cmp byte ptr [HLARMED],0
    jne hl_arm_done
    push word ptr [HWNDMAIN]
    @PUSH 911
    @PUSH 160
    @PUSH 0
    push ax
    @CALL USER 10 ; SetTimer(HWND,id,ms,NULL)
    push ss
    pop ds
    or ax,ax
    jz hl_arm_done
    mov byte ptr [HLARMED],1
hl_arm_done:
    ret
hl_win1_request:
    mov byte ptr [HLMODE],0
    jmp hl_render
hl_cancel:
    cmp byte ptr [HLARMED],0
    je hl_arm_done
    mov byte ptr [HLARMED],0
    push word ptr [HWNDMAIN]
    @PUSH 911
    @CALL USER 12
    push ss
    pop ds
    ret

; Called after native dispatch. Scroll without moving the caret is ambiguous
; on Win1/2/3.0: use native text until another caret-navigation action.
hl_event:
    cmp byte ptr [HLON],0
    je hl_event_done
    mov ax,word ptr [MSGREC]
    cmp ax,word ptr [HWNDEDIT]
    je hl_edit_event
    ; A Win1 parent repaint can also erase the child overlay.
    cmp byte ptr [HOSTMAJOR],2
    jae hl_event_done
    cmp ax,word ptr [HWNDMAIN]
    jne hl_event_done
    cmp word ptr [MSGREC+2],15
    je hl_request
    ret
hl_edit_event:
    mov ax,word ptr [MSGREC+2]
    cmp ax,276 ; WM_HSCROLL
    je hl_lost_anchor
    cmp ax,277 ; WM_VSCROLL
    je hl_lost_anchor
    cmp ax,256 ; WM_KEYDOWN
    jne hl_not_keydown
    mov ax,word ptr [MSGREC+4]
    cmp ax,33 ; navigation keys, not mere modifier presses
    jb hl_event_done
    cmp ax,40
    jbe hl_anchor
    cmp ax,46 ; Delete may merge lines
    je hl_structural
    ret
hl_not_keydown:
    cmp ax,258 ; WM_CHAR
    jne hl_not_char
    mov ax,word ptr [MSGREC+4]
    cmp ax,32
    jae hl_immediate
    cmp ax,13
    je hl_enter
    ; Backspace, Enter, clipboard control chars may affect other rows.
    jmp hl_structural
hl_not_char:
    cmp ax,513 ; WM_LBUTTONDOWN
    je hl_anchor
    cmp ax,514 ; WM_LBUTTONUP
    je hl_anchor
    cmp ax,515 ; WM_LBUTTONDBLCLK
    je hl_anchor
    cmp ax,512 ; mouse move while selecting
    jne hl_other
    test word ptr [MSGREC+4],1
    jnz hl_anchor
    ret
hl_other:
    cmp ax,15 ; WM_PAINT, restore overlay after uncover
    je hl_request
    cmp ax,7 ; WM_SETFOCUS
    je hl_anchor
    cmp ax,8 ; WM_KILLFOCUS
    je hl_lost_anchor
    ret
; Ordinary typing is rendered now, not at timer expiry. EN_CHANGE alone
; requests a deferred pass (2), unless a full viewport pass (1) is pending.
hl_immediate:
    cmp byte ptr [HLREQUEST],2
    jne hl_now
    mov byte ptr [HLREQUEST],0
    jmp hl_now
hl_enter:
    cmp byte ptr [HOSTMAJOR],2
    jb hl_anchor ; finish caption/resize/native paint before overlay
    ; Native EDIT has already changed its lines. Do one viewport colour pass
    ; immediately rather than active-row + delayed viewport, on all hosts.
    call hl_cancel
    mov byte ptr [HLREQUEST],0
    mov byte ptr [HLANCHOR],1
    mov byte ptr [HLMODE],0
    jmp hl_render
hl_structural:
    mov byte ptr [HLREQUEST],1
hl_now:
    cmp byte ptr [HOSTMAJOR],2
    jb hl_anchor ; Win1 native EDIT may repaint every row after input
    mov byte ptr [HLANCHOR],1
    mov byte ptr [HLMODE],1
    jmp hl_render
hl_lost_anchor:
    mov word ptr [HLPREVHEIGHT],0
    mov byte ptr [HLANCHOR],0
    jmp hl_request
hl_anchor:
    mov byte ptr [HLANCHOR],1
hl_request:
    mov byte ptr [HLREQUEST],1
hl_event_done:
    ret

; EN_CHANGE/focus notifications also cover synchronous menu operations.
; AX=notification. Preserve AX for the existing dirty-state code.
hl_notify:
    cmp byte ptr [HLON],0
    je hl_event_done
    cmp ax,768
    jne hl_notify_other
    cmp byte ptr [HLREQUEST],0
    jne hl_event_done
    mov byte ptr [HLREQUEST],2
    ret
hl_notify_other:
    cmp ax,256
    je hl_anchor
    cmp ax,512
    je hl_lost_anchor
    cmp ax,1537
    je hl_lost_anchor
    cmp ax,1538
    je hl_lost_anchor
    ret

hl_native:
    push word ptr [HWNDEDIT]
    @PUSH 0
    push ax
    @PUSH 1
    @CALL USER 125 ; InvalidateRect
    push ss
    pop ds
    push word ptr [HWNDEDIT]
    @CALL USER 124 ; UpdateWindow (native synchronous paint)
    push ss
    pop ds
    ret

; Timer path, outside USER callbacks. No source/parser scratch touched.
hl_idle:
    cmp byte ptr [HLARMED],0
    je hl_event_done
    call hl_cancel
    mov byte ptr [HLMODE],0
hl_render:
    cmp byte ptr [HLON],0
    je hl_event_done
    cmp byte ptr [STAGESWAPPED],0
    jne hl_event_done
    ; Native EDIT owns painting. No forced whole-editor repaint on timeout.
    cmp byte ptr [HLANCHOR],0
    je hl_event_done
    cmp word ptr [MINIMIZED],0
    jne hl_event_done
    @CALL USER 23 ; GetFocus
    push ss
    pop ds
    cmp ax,word ptr [HWNDEDIT]
    jne hl_event_done
    cmp byte ptr [HOSTMAJOR],2
    jae hl_selection
    ; Flush pending native EDIT paint before drawing. UpdateWindow alone
    ; never invalidates; no timer or recursive paint from a window proc.
    push word ptr [HWNDEDIT]
    @CALL USER 124
    push ss
    pop ds
hl_selection:
    mov ax,1024 ; EM_GETSEL
    xor dx,dx
    call hl_send
    cmp ax,dx ; don't overpaint native selection
    jne hl_event_done
    mov word ptr [HLSEL],ax
    cmp byte ptr [HOSTMAJOR],2
    jb hl_win1_snapshot
    mov dx,ax
    mov ax,1049 ; EM_LINEFROMCHAR
    call hl_send
    cmp ax,65535
    je hl_event_done
    mov word ptr [HLLINE],ax
    mov dx,ax
    mov ax,1035 ; EM_LINEINDEX
    call hl_send
    mov dx,word ptr [HLSEL]
    sub dx,ax
    jc hl_event_done
    cmp dx,255
    ja hl_event_done
    mov word ptr [HLCOL],dx
    jmp hl_have_line
hl_win1_snapshot:
    ; Win1 may not implement the later EDIT line messages. Use the same
    ; bounded text snapshot as sync_refresh, without touching parser state.
    ; Never overwrite source scratch while the compiler/designer is busy.
    cmp word ptr [BUSY],0
    jne hl_event_done
    mov word ptr [GUARD],42330
    mov byte ptr [SOURCEBUF],0
    push word ptr [HWNDEDIT]
    @PTR SOURCEBUF
    @PUSH 16385
    @CALL USER GetWindowText
    push ss
    pop ds
    cmp word ptr [GUARD],42330
    jne hl_event_done
    cmp ax,16383
    ja hl_event_done
    mov dx,word ptr [HLSEL]
    cmp dx,ax
    ja hl_event_done
    mov bx,ax
    mov byte ptr [SOURCEBUF+bx],0
    add dx,SOURCEBUF
    mov si,SOURCEBUF
    mov bx,si ; start of current logical line
    xor ax,ax ; zero-based line number
hl_snapshot_scan:
    cmp si,dx
    jne hl_snapshot_next
    mov word ptr [HLLINE],ax
    mov word ptr [HLACTIVE],ax
    mov cx,si
    sub cx,bx
    mov word ptr [HLCOL],cx
hl_snapshot_next:
    cmp byte ptr [si],0
    je hl_snapshot_done
    inc si
    cmp byte ptr [si-1],10
    jne hl_snapshot_scan
    inc ax
    mov bx,si
    jmp hl_snapshot_scan
hl_snapshot_done:
    ; Ensure an embedded NUL cannot leave stale selection coordinates.
    cmp si,dx
    jb hl_event_done
    cmp word ptr [HLCOL],255
    ja hl_event_done
    inc ax
    mov word ptr [HLCOUNT],ax
    mov word ptr [HLROWPTR],SOURCEBUF
    mov word ptr [HLROWIDX],0
hl_have_line:
    ; Formatting rectangle and caret are in client coordinates.
    mov word ptr [HLRECT],0
    mov word ptr [HLRECT+2],0
    mov word ptr [HLRECT+4],0
    mov word ptr [HLRECT+6],0
    cmp byte ptr [HOSTMAJOR],2
    jb hl_win1_rect
    push word ptr [HWNDEDIT]
    @PUSH 1026 ; EM_GETRECT
    @PUSH 0
    @PTR HLRECT
    @CALL USER SendMessage
    push ss
    pop ds
    jmp hl_validate_rect
hl_win1_rect:
    ; Win1 native EDIT leaves EM_GETRECT empty on the tested fixture.
    ; Obtain client bounds instead, then infer small text insets below.
    push word ptr [HWNDEDIT]
    @PTR HLRECT
    @CALL USER GetClientRect
    push ss
    pop ds
hl_validate_rect:
    mov ax,word ptr [HLRECT+4]
    cmp ax,word ptr [HLRECT]
    jle hl_event_done
    mov ax,word ptr [HLRECT+6]
    cmp ax,word ptr [HLRECT+2]
    jle hl_event_done
    mov word ptr [HLPOINT],32767
    mov word ptr [HLPOINT+2],32767
    @PTR HLPOINT
    @CALL USER 183 ; GetCaretPos (POINT FAR*)
    push ss
    pop ds
    mov ax,word ptr [HLPOINT]
    cmp ax,word ptr [HLRECT]
    jl hl_event_done
    cmp ax,word ptr [HLRECT+4]
    jge hl_event_done
    mov ax,word ptr [HLPOINT+2]
    cmp ax,word ptr [HLRECT+2]
    jl hl_event_done
    cmp ax,word ptr [HLRECT+6]
    jge hl_event_done
    push word ptr [HWNDEDIT]
    @CALL USER 66 ; GetDC
    push ss
    pop ds
    or ax,ax
    jz hl_event_done
    mov word ptr [HLDC],ax
    push ax
    @CALL GDI 30 ; SaveDC
    push ss
    pop ds
    or ax,ax
    jz hl_release
    mov ax,word ptr [EDITORFONT]
    or ax,ax
    jz hl_metrics
    push word ptr [HLDC]
    push ax
    @CALL GDI 45 ; SelectObject
    push ss
    pop ds
    or ax,ax
    jz hl_restore
hl_metrics:
    push word ptr [HLDC]
    @PUSH 24 ; NUMCOLORS (negative for direct colour)
    @CALL GDI 80
    push ss
    pop ds
    cmp ax,2
    je hl_restore ; monochrome native fallback
    push word ptr [HLDC]
    @PTR HLMETRIC
    @CALL GDI 93 ; GetTextMetrics
    push ss
    pop ds
    or ax,ax
    jz hl_restore
    mov ax,word ptr [HLMETRIC]
    cmp ax,4
    jl hl_restore
    cmp ax,128
    ja hl_restore
    mov word ptr [HLHEIGHT],ax
    mov ax,word ptr [HLMETRIC+10] ; tmAveCharWidth
    cmp ax,word ptr [HLMETRIC+12] ; tmMaxCharWidth
    je hl_width
    xor ax,ax ; proportional: measure prefix with GDI
hl_width:
    mov word ptr [HLWIDTH],ax
    ; Anchor horizontally using actual caret column and line prefix. Tabs and
    ; clipped/ambiguous lines fall back instead of drawing at wrong offsets.
    call hl_getline
    jc hl_restore
    cmp ax,word ptr [HLCOL]
    jb hl_restore
    mov cx,word ptr [HLCOL]
    call hl_prefix
    cmp byte ptr [HOSTMAJOR],2
    jae hl_check_x
    ; Client bounds have no text inset. Actual caret minus measured prefix
    ; gives the origin; reject scrolled or implausibly wide margins.
    mov dx,word ptr [HLPOINT]
    sub dx,ax
    jc hl_restore
    cmp dx,8
    ja hl_restore
    add word ptr [HLRECT],dx
    add ax,dx
hl_check_x:
    sub ax,word ptr [HLPOINT]
    inc ax ; caret can be displaced one pixel by native EDIT
    cmp ax,2
    ja hl_restore
    cmp byte ptr [HOSTMAJOR],2
    jb hl_win1_pitch
    mov ax,word ptr [HLPOINT+2]
    sub ax,word ptr [HLRECT+2]
    xor dx,dx
    div word ptr [HLHEIGHT]
hl_check_y:
    cmp dx,2 ; tolerate small internal-leading/caret offsets
    ja hl_restore
    cmp byte ptr [HLMODE],0
    jne hl_active_geometry
    sub word ptr [HLLINE],ax
    jc hl_restore
    cmp byte ptr [HOSTMAJOR],2
    jb hl_viewport_y ; Win1 line count already obtained from the snapshot
    mov ax,1034 ; EM_GETLINECOUNT
    xor dx,dx
    call hl_send
    mov word ptr [HLCOUNT],ax
hl_viewport_y:
    mov ax,word ptr [HLRECT+2]
    mov word ptr [HLY],ax
    jmp hl_clip
hl_win1_pitch:
    ; Native EDIT may include external leading in its line advance. Try
    ; that pitch first, then tmHeight alone. Never subtract a viewport
    ; row from a smaller logical line index (the b119 regression).
    mov byte ptr [HLMODE],0
    call hl_win1_learn
    mov ax,word ptr [HLPITCH]
    or ax,ax
    jz hl_win1_metric_pitch
    mov word ptr [HLHEIGHT],ax
    call hl_win1_row
    jnc hl_win1_row_ok
    mov ax,word ptr [HLMETRIC]
    mov word ptr [HLHEIGHT],ax
hl_win1_metric_pitch:
    mov ax,word ptr [HLMETRIC+8] ; tmExternalLeading
    cmp ax,8
    ja hl_win1_base_pitch
    add word ptr [HLHEIGHT],ax
    call hl_win1_row
    jnc hl_win1_row_ok
hl_win1_base_pitch:
    mov ax,word ptr [HLMETRIC]
    mov word ptr [HLHEIGHT],ax
    call hl_win1_row
    jc hl_win1_caret_only
hl_win1_row_ok:
    add word ptr [HLRECT+2],dx
    sub word ptr [HLLINE],ax
    jmp hl_viewport_y
hl_win1_caret_only:
    ; Preserve b118 active-line highlighting even if the document-to-
    ; viewport transform is not trustworthy. Use the actual caret Y.
    mov byte ptr [HLMODE],1
    mov ax,word ptr [HLPOINT+2]
    jmp hl_active_y
; Learn real pitch from adjacent logical lines with a corresponding
; native caret displacement. Reject scrolling/no movement and unrelated
; geometry. No active manipulation of the native selection or caret.
hl_win1_learn:
    mov ax,word ptr [HLMETRIC]
    cmp ax,word ptr [HLPREVHEIGHT]
    je hl_learn_delta
    mov word ptr [HLPITCH],0
    jmp hl_learn_store
hl_learn_delta:
    mov ax,word ptr [HLACTIVE]
    sub ax,word ptr [HLPREVLINE]
    mov dx,word ptr [HLPOINT+2]
    sub dx,word ptr [HLPREVY]
    cmp ax,1
    je hl_learn_check
    cmp ax,65535
    jne hl_learn_store
    neg dx
hl_learn_check:
    cmp dx,word ptr [HLMETRIC]
    jb hl_learn_store
    mov ax,word ptr [HLMETRIC]
    add ax,8
    cmp dx,ax
    ja hl_learn_store
    mov word ptr [HLPITCH],dx
hl_learn_store:
    mov ax,word ptr [HLMETRIC]
    mov word ptr [HLPREVHEIGHT],ax
    mov ax,word ptr [HLACTIVE]
    mov word ptr [HLPREVLINE],ax
    mov ax,word ptr [HLPOINT+2]
    mov word ptr [HLPREVY],ax
    ret
hl_win1_row:
    mov ax,word ptr [HLPOINT+2]
    sub ax,word ptr [HLRECT+2]
    xor dx,dx
    div word ptr [HLHEIGHT]
    cmp dx,8
    ja hl_win1_row_bad
    cmp ax,word ptr [HLLINE]
    ja hl_win1_row_bad
    clc
    ret
hl_win1_row_bad:
    stc
    ret
hl_active_geometry:
    ; AX = caret row relative to first visible line. Keep the active line
    ; index and use a one-row loop bound. No document-wide line-count query.
    mul word ptr [HLHEIGHT]
    add ax,word ptr [HLRECT+2]
hl_active_y:
    mov word ptr [HLY],ax
    mov ax,word ptr [HLLINE]
    inc ax
    mov word ptr [HLCOUNT],ax
hl_clip:
    push word ptr [HLDC]
    push word ptr [HLRECT]
    push word ptr [HLRECT+2]
    push word ptr [HLRECT+4]
    push word ptr [HLRECT+6]
    @CALL GDI 22 ; IntersectClipRect
    push ss
    pop ds
    cmp ax,1
    jbe hl_restore
    push word ptr [HLDC]
    @PUSH 1 ; TRANSPARENT
    @CALL GDI 2
    push ss
    pop ds
    push word ptr [HWNDEDIT]
    @CALL USER 166 ; HideCaret
    push ss
    pop ds
hl_row:
    mov ax,word ptr [HLLINE]
    cmp ax,word ptr [HLCOUNT]
    jae hl_rows_done
    mov ax,word ptr [HLY]
    add ax,word ptr [HLHEIGHT]
    cmp ax,word ptr [HLRECT+6]
    jg hl_rows_done
    call hl_getline
    jc hl_row_next
    mov si,HLLINEBUF
hl_token:
    cmp byte ptr [si],0
    je hl_row_next
    call hl_lex
    or al,al
    jnz hl_paint_run
    cmp byte ptr [HLMODE],0
    jne hl_plain_row
    cmp byte ptr [HOSTMAJOR],2
    jae hl_token
    ; Win1 whole viewport: repaint plain runs on the edited/caret row
    ; only, so invalidated keywords return to black without extra GDI
    ; work on every other row.
    mov ax,word ptr [HLLINE]
    cmp ax,word ptr [HLACTIVE]
    jne hl_token
hl_plain_row:
    ; Repaint ordinary runs too: a formerly blue keyword may no longer
    ; be a keyword. Merge adjacent plain tokens (including whitespace).
    push dx
hl_plain_more:
    cmp byte ptr [si],0
    je hl_plain_ready
    call hl_lex
    or al,al
    jz hl_plain_more
    mov si,dx ; next coloured token will be handled by the main loop
hl_plain_ready:
    pop dx
    mov cx,si
    sub cx,dx
    xor ax,ax
hl_paint_run:
    ; DX=start, CX=length, SI=next. Paint contiguous runs.
    push si
    push dx
    push cx
    xor ah,ah
    shl ax,1
    shl ax,1
    mov bx,ax
    push word ptr [HLDC]
    push word ptr [HLCOLORS+bx+2]
    push word ptr [HLCOLORS+bx]
    @CALL GDI 9 ; SetTextColor
    push ss
    pop ds
    pop cx
    pop dx
    push dx
    push cx
    mov cx,dx
    sub cx,HLLINEBUF
    call hl_prefix
    pop cx
    pop dx
    cmp ax,word ptr [HLRECT+4]
    jge hl_skip_run
    push word ptr [HLDC]
    push ax
    push word ptr [HLY]
    push ds
    push dx
    push cx
    @CALL GDI 33 ; TextOut
    push ss
    pop ds
hl_skip_run:
    pop si
    jmp hl_token
hl_row_next:
    inc word ptr [HLLINE]
    mov ax,word ptr [HLHEIGHT]
    add word ptr [HLY],ax
    jmp hl_row
hl_rows_done:
    push word ptr [HWNDEDIT]
    @CALL USER 167 ; ShowCaret
    push ss
    pop ds
hl_restore:
    push word ptr [HLDC]
    @PUSH 65535
    @CALL GDI 39 ; RestoreDC(-1)
    push ss
    pop ds
hl_release:
    push word ptr [HWNDEDIT]
    push word ptr [HLDC]
    @CALL USER 68
    push ss
    pop ds
    ret

; One bounded logical line. Reject tabs, nonprinting chars and long lines.
hl_getline:
    mov dx,word ptr [HLLINE]
    cmp byte ptr [HOSTMAJOR],2
    jb hl_snapshot_line
    call editor_getline
    jmp hl_line_length
hl_snapshot_line:
    ; Cache the line start so a viewport pass does not rescan the document
    ; for every row. Rewind when the viewport begins above the caret.
    mov si,word ptr [HLROWPTR]
    mov bx,word ptr [HLROWIDX]
    cmp dx,bx
    jae hl_snapshot_seek
    mov si,SOURCEBUF
    xor bx,bx
hl_snapshot_seek:
    cmp bx,dx
    je hl_snapshot_copy
    cmp byte ptr [si],0
    je hl_line_bad
    inc si
    cmp byte ptr [si-1],10
    jne hl_snapshot_seek
    inc bx
    jmp hl_snapshot_seek
hl_snapshot_copy:
    mov word ptr [HLROWPTR],si
    mov word ptr [HLROWIDX],bx
    mov bx,HLLINEBUF
    xor cx,cx
hl_snapshot_copy_next:
    mov al,byte ptr [si]
    or al,al
    jz hl_snapshot_copy_done
    cmp al,10
    je hl_snapshot_copy_done
    mov byte ptr [bx],al
    inc si
    inc bx
    inc cx
    cmp cx,256
    jb hl_snapshot_copy_next
hl_snapshot_copy_done:
    mov ax,cx
hl_line_length:
    cmp ax,256
    jae hl_line_bad
    mov bx,ax
    ; Some implementations include line terminators: strip trailing CR/LF.
hl_trim_line:
    or bx,bx
    jz hl_trim_done
    cmp byte ptr [HLLINEBUF+bx-1],13
    je hl_trim_one
    cmp byte ptr [HLLINEBUF+bx-1],10
    jne hl_trim_done
hl_trim_one:
    dec bx
    jmp hl_trim_line
hl_trim_done:
    mov ax,bx
    mov byte ptr [HLLINEBUF+bx],0
    mov si,HLLINEBUF
    mov cx,ax
    jcxz hl_line_good
hl_line_check:
    cmp byte ptr [si],32
    jb hl_line_bad
    inc si
    loop hl_line_check
hl_line_good:
    clc
    ret
hl_line_bad:
    stc
    ret
; CX=prefix character count, return absolute x. For fixed fonts no GDI call.
hl_prefix:
    mov ax,word ptr [HLWIDTH]
    or ax,ax
    jz hl_prefix_variable
    mul cx
    jmp hl_prefix_add
hl_prefix_variable:
    xor ax,ax
    jcxz hl_prefix_add
    push word ptr [HLDC]
    @PTR HLLINEBUF
    push cx
    @CALL GDI 91 ; GetTextExtent
    push ss
    pop ds
hl_prefix_add:
    add ax,word ptr [HLRECT]
    ret

; DS:SI line -> AL class 0=plain 1=keyword 2=string 3=comment,
; DX=start, CX=length, SI=next. Reuse compiler's immutable keyword strings.
hl_lex:
    cld
    mov dx,si
    lodsb
    cmp al,39
    je hl_comment
    cmp al,34
    je hl_string
    call hl_ident
    jnc hl_plain
hl_ident_more:
    mov al,[si]
    call hl_ident
    jnc hl_lookup
    inc si
    jmp hl_ident_more
hl_lookup:
    push bp
    mov bp,si
    mov bx,dx
    mov al,[bx]
    and al,223
    sub al,65
    cmp al,25
    ja hl_miss
    xor ah,ah
    shl ax,1
    mov bx,ax
    mov bx,word ptr [HLKEYS+bx]
    or bx,bx
    jz hl_miss
hl_candidate:
    mov di,word ptr [bx]
    add bx,2
    or di,di
    jz hl_miss
    mov si,dx
hl_compare:
    mov al,[di]
    or al,al
    jz hl_boundary
    cmp si,bp
    je hl_candidate
    lodsb
    cmp al,97
    jb hl_folded
    cmp al,122
    ja hl_folded
    sub al,32
hl_folded:
    cmp al,[di]
    jne hl_candidate
    inc di
    jmp hl_compare
hl_boundary:
    cmp si,bp
    jne hl_candidate
    mov al,1
    jmp hl_lookup_done
hl_miss:
    xor ax,ax
hl_lookup_done:
    mov si,bp
    pop bp
    jmp hl_span
hl_plain:
    xor ax,ax
    jmp hl_span
hl_string:
    mov al,[si]
    or al,al
    jz hl_string_done
    inc si
    cmp al,34
    jne hl_string
    cmp byte ptr [si],34 ; doubled quote stays inside string
    jne hl_string_done
    inc si
    jmp hl_string
hl_string_done:
    mov al,2
    jmp hl_span
hl_comment:
    cmp byte ptr [si],0
    je hl_comment_done
    inc si
    jmp hl_comment
hl_comment_done:
    mov al,3
hl_span:
    mov cx,si
    sub cx,dx
    ret
hl_ident:
    cmp al,36
    je hl_ident_yes
    cmp al,95
    je hl_ident_yes
    cmp al,48
    jb hl_ident_letter
    cmp al,57
    jbe hl_ident_yes
hl_ident_letter:
    and al,223
    cmp al,65
    jb hl_ident_no
    cmp al,90
    ja hl_ident_no
hl_ident_yes:
    stc
    ret
hl_ident_no:
    clc
    ret
