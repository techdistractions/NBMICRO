; Demand-linked native FORM graphics. Inserted immediately before Paint body.
; Hook replaces the first PUSH HWND at the original default WndProc path.
; Paint state lives on the callback stack, including the native PAINTSTRUCT.
; BP-8 previous pen, BP-10 owned pen, BP-12 owned brush,
; BP-14/BP-16 RGB low/high, BP-48 PAINTSTRUCT (first word HDC).
; No persistent DC, bitmap or colour objects.
start:
    cmp word ptr [bp+12],15
    je gfx_paint
 gfx_default:
    push word ptr [bp+14]
nb_gfx_patch:
    @JMPPATCH
 gfx_paint:
    push si
    push di
    xor ax,ax
    push ax
    push ax
    push ax
    push ax
    push ax
    sub sp,32 ; Win16 PAINTSTRUCT, on callback stack
    push word ptr [bp+14]
    push ss
    mov ax,bp
    sub ax,48
    push ax
    @CALL USER 39
    push ss
    pop ds
    or ax,ax
    jz gfx_end_paint
    call gfx_body
    call gfx_cleanup
 gfx_end_paint:
    push word ptr [bp+14]
    push ss
    mov ax,bp
    sub ax,48
    push ax
    @CALL USER 40
    push ss
    pop ds
    add sp,42
    pop di
    pop si
 gfx_return:
    xor ax,ax
    xor dx,dx
    pop ds
    mov sp,bp
    pop bp
    retf 10
; AX selects primitive. Five words are supplied by the emitter in source
; order, padding missing arguments with zero. Native stock or RGB objects;
; restore the previous brush after each shape.
 gfx_draw:
    push bp
    mov bp,sp
    push si
    mov si,ax
    mov bx,word ptr [bp]
    push word ptr [bx-48] ; BP-4 HDC
    push word ptr [bx-14] ; BP-6 low colour
    push word ptr [bx-16] ; BP-8 high colour
    push word ptr [bx-12] ; BP-10 optional solid brush
    cmp ax,0
    jne gfx_not_pixel
    push word ptr [bp-4]
    push word ptr [bp+12]
    push word ptr [bp+10]
    push word ptr [bp-8]
    push word ptr [bp-6]
    @CALL GDI 31
    jmp gfx_done
 gfx_not_pixel:
    cmp ax,1
    jne gfx_shape
    push word ptr [bp-4]
    push word ptr [bp+12]
    push word ptr [bp+10]
    @CALL GDI 20
    push ss
    pop ds
    push word ptr [bp-4]
    push word ptr [bp+8]
    push word ptr [bp+6]
    @CALL GDI 19
    jmp gfx_done
 gfx_shape:
    cmp si,4
    jne gfx_brush
    ; Circle: center and radius -> native ellipse bounds.
    mov ax,word ptr [bp+8]
    or ax,ax
    jz gfx_done
    js gfx_done
    mov dx,word ptr [bp+12]
    sub word ptr [bp+12],ax
    add dx,ax
    mov word ptr [bp+8],dx
    mov dx,word ptr [bp+10]
    sub word ptr [bp+10],ax
    add dx,ax
    mov word ptr [bp+6],dx
 gfx_brush:
    mov ax,5 ; NULL_BRUSH
    cmp word ptr [bp+4],0
    je gfx_brush_ready
    mov ax,word ptr [bp-10]
    or ax,ax
    jnz gfx_select_brush
    mov ax,4 ; BLACK_BRUSH
 gfx_brush_ready:
    push ax
    @CALL GDI 87
    push ss
    pop ds
 gfx_select_brush:
    or ax,ax
    jz gfx_done
    push word ptr [bp-4]
    push ax
    @CALL GDI 45
    push ss
    pop ds
    or ax,ax
    jz gfx_done
    push ax ; restore prior brush after drawing
    push word ptr [bp-4]
    push word ptr [bp+12]
    push word ptr [bp+10]
    push word ptr [bp+8]
    push word ptr [bp+6]
    cmp si,2
    jne gfx_ellipse
    @CALL GDI 27
    jmp gfx_restore
 gfx_ellipse:
    @CALL GDI 24
 gfx_restore:
    push ss
    pop ds
    pop ax
    push word ptr [bp-4]
    push ax
    @CALL GDI 45
 gfx_done:
    push ss
    pop ds
    add sp,8
    pop si
    pop bp
    ret 10
; Runtime colour assignment. AX=red/green, DX=blue. Reuse native pen
; for the entire colour span and restore/delete objects at the next colour
; assignment or at the end of Paint. Zero colour uses stock objects.
 gfx_setcolor:
    push ax
    push dx
    call gfx_cleanup
    pop dx
    pop ax
    mov word ptr [bp-14],ax
    mov word ptr [bp-16],dx
    or ax,dx
    jz gfx_color_done
    @PUSH 0 ; PS_SOLID
    @PUSH 1 ; one pixel
    push word ptr [bp-16]
    push word ptr [bp-14]
    @CALL GDI 61
    push ss
    pop ds
    mov word ptr [bp-10],ax
    or ax,ax
    jz gfx_color_brush
    push word ptr [bp-48]
    push ax
    @CALL GDI 45
    push ss
    pop ds
    mov word ptr [bp-8],ax
 gfx_color_brush:
    push word ptr [bp-16]
    push word ptr [bp-14]
    @CALL GDI 66
    push ss
    pop ds
    mov word ptr [bp-12],ax
 gfx_color_done:
    ret
 gfx_cleanup:
    mov ax,word ptr [bp-8]
    or ax,ax
    jz gfx_delete_pen
    push word ptr [bp-48]
    push ax
    @CALL GDI 45
    push ss
    pop ds
    mov word ptr [bp-8],0
 gfx_delete_pen:
    mov ax,word ptr [bp-10]
    call gfx_delete
    mov word ptr [bp-10],0
    mov ax,word ptr [bp-12]
    call gfx_delete
    mov word ptr [bp-12],0
    ret
 gfx_delete:
    or ax,ax
    jz gfx_delete_done
    push ax
    @CALL GDI 69
    push ss
    pop ds
 gfx_delete_done:
    ret
; Shared native repaint request, callable from deferred event handlers.
 gfx_refresh:
    push word ptr [FHWND]
    xor ax,ax
    push ax
    push ax
    inc ax
    push ax
    @CALL USER 125
    push ss
    pop ds
    ret
 gfx_body:
