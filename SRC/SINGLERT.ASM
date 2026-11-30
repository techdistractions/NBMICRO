; Shared 8086 software SINGLE core. Copy this position-independent code from
; the compiler's CS into emitted apps once, only if SINGLE is used.
; IEEE binary32 finite values. Internal significand has 7 guard bits and
; implicit bit at 30. No x87, no additional segments or API imports.
fp_start:
; DX:AX signed LONG -> SINGLE. DI sign, SI biased exponent.
fp_i2f:
    xor di,di
    or dx,dx
    jns fp_i2f_positive
    mov di,32768
    neg dx
    neg ax
    sbb dx,0
fp_i2f_positive:
    mov si,157
    jmp fp_pack
; Unpack DX:AX into significand, biased exponent SI and sign DI.
fp_unpack:
    mov di,dx
    and di,32768
    mov si,dx
    mov cx,7
fp_unpack_exp:
    shr si,1
    loop fp_unpack_exp
    and si,255
    and dx,127
    or si,si
    jnz fp_unpack_normal
    ; Subnormal input: treat exponent as 1 and normalize before operations.
    inc si
    jmp fp_unpack_shift
fp_unpack_normal:
    or dx,128
fp_unpack_shift:
    mov cx,7
fp_unpack_more:
    shl ax,1
    rcl dx,1
    loop fp_unpack_more
    mov cx,dx
    or cx,ax
    jz fp_unpack_zero
fp_unpack_norm:
    test dx,16384
    jnz fp_unpack_done
    shl ax,1
    rcl dx,1
    dec si
    jmp fp_unpack_norm
fp_unpack_zero:
    xor si,si
    xor di,di
fp_unpack_done:
    ret
; Shift DX:AX right once, preserving discarded nonzero bits as sticky.
fp_shr:
    shr dx,1
    rcr ax,1
    jnc fp_shr_done
    or ax,1
fp_shr_done:
    ret
; Round magnitude to nearest/even, produce binary32. Underflow flushes
; to zero; overflow saturates to maximum finite value with original sign.
fp_pack:
    mov cx,dx
    or cx,ax
    jz fp_zero
    test dx,32768
    jz fp_pack_norm
    call fp_shr
    inc si
fp_pack_norm:
    test dx,16384
    jnz fp_pack_round
    shl ax,1
    rcl dx,1
    dec si
    jmp fp_pack_norm
fp_pack_round:
    cmp si,1
    jl fp_zero
    mov cx,ax
    and cx,127
    cmp cx,64
    ja fp_round_up
    jb fp_round_done
    test ax,128
    jz fp_round_done
fp_round_up:
    add ax,128
    adc dx,0
    test dx,32768
    jz fp_round_done
    call fp_shr
    inc si
fp_round_done:
    cmp si,255
    jge fp_overflow
    mov cx,7
fp_pack_shift:
    shr dx,1
    rcr ax,1
    shl si,1
    loop fp_pack_shift
    and dx,127
    or dx,si
    or dx,di
    ret
fp_zero:
    xor ax,ax
    xor dx,dx
    ret
fp_overflow:
    mov ax,65535
    mov dx,32639
    or dx,di
    ret
; SINGLE -> signed LONG, truncation. Out of range saturates.
fp_f2i:
    call fp_unpack
    or si,si
    jz fp_zero
    cmp si,127
    jl fp_zero
    cmp si,158
    jge fp_i_overflow
    mov cx,157
    sub cx,si
    jcxz fp_i_sign
fp_i_shift:
    shr dx,1
    rcr ax,1
    loop fp_i_shift
fp_i_sign:
    or di,di
    jz fp_i_done
    neg dx
    neg ax
    sbb dx,0
fp_i_done:
    ret
fp_i_overflow:
    mov ax,65535
    mov dx,32767
    or di,di
    jz fp_i_done
    xor ax,ax
    mov dx,32768
    ret
; Compare lhs CX:BX and rhs DX:AX as finite IEEE values.
; AX = signed -1,0,+1. Normalize both signed zero representations.
fp_compare:
    mov si,dx
    and si,32767
    or si,ax
    jnz fp_cmp_lhs
    xor dx,dx
fp_cmp_lhs:
    mov si,cx
    and si,32767
    or si,bx
    jnz fp_cmp_sign
    xor cx,cx
fp_cmp_sign:
    mov si,cx
    xor si,dx
    js fp_cmp_different
    cmp cx,dx
    jb fp_cmp_less_mag
    ja fp_cmp_more_mag
    cmp bx,ax
    jb fp_cmp_less_mag
    ja fp_cmp_more_mag
    xor ax,ax
    ret
fp_cmp_different:
    or cx,cx
    js fp_cmp_less
    jmp fp_cmp_more
fp_cmp_less_mag:
    or cx,cx
    js fp_cmp_more
fp_cmp_less:
    mov ax,65535
    ret
fp_cmp_more_mag:
    or cx,cx
    js fp_cmp_less
fp_cmp_more:
    mov ax,1
    ret
; LHS CX:BX, RHS DX:AX. SI: 0 add, 1 subtract, 2 multiply, 3 divide.
; Stack frame is per call, safe across recursive user functions.
fp_binary:
    push bp
    mov bp,sp
    push si ; -2 op
    cmp si,1
    jne fp_binary_rhs
    xor dx,32768
fp_binary_rhs:
    push bx
    push cx
    call fp_unpack
    pop cx
    pop bx
    push ax ; -4 rhs low
    push dx ; -6 rhs high
    push si ; -8 rhs exponent
    push di ; -10 rhs sign
    mov ax,bx
    mov dx,cx
    call fp_unpack
    push ax ; -12 lhs low
    push dx ; -14 lhs high
    push si ; -16 lhs exponent
    push di ; -18 lhs sign
    cmp word ptr [bp-2],2
    je fp_multiply
    cmp word ptr [bp-2],3
    je fp_divide
    ; Addition/subtraction. Align the smaller magnitude using sticky bits.
    or si,si
    jnz fp_add_lhs_nonzero
    mov ax,word ptr [bp-4]
    mov dx,word ptr [bp-6]
    mov si,word ptr [bp-8]
    mov di,word ptr [bp-10]
    jmp fp_binary_pack
fp_add_lhs_nonzero:
    cmp word ptr [bp-8],0
    je fp_binary_pack
    mov bx,word ptr [bp-4]
    mov cx,word ptr [bp-6]
    cmp si,word ptr [bp-8]
    jge fp_align_rhs
    ; lhs exponent smaller: shift lhs, result exponent rhs.
    mov di,word ptr [bp-8]
    sub di,si
    mov si,word ptr [bp-8]
    cmp di,32
    jb fp_align_lhs_loop
    mov ax,1
    xor dx,dx
    jmp fp_add_aligned
fp_align_lhs_loop:
    call fp_shr
    dec di
    jnz fp_align_lhs_loop
    jmp fp_add_aligned
fp_align_rhs:
    mov di,si
    sub di,word ptr [bp-8]
    jz fp_add_aligned
    cmp di,32
    jb fp_align_rhs_loop
    mov bx,1
    xor cx,cx
    jmp fp_add_aligned
fp_align_rhs_loop:
    shr cx,1
    rcr bx,1
    jnc fp_align_rhs_next
    or bx,1
fp_align_rhs_next:
    dec di
    jnz fp_align_rhs_loop
fp_add_aligned:
    mov di,word ptr [bp-18]
    cmp di,word ptr [bp-10]
    jne fp_add_subtract
    add ax,bx
    adc dx,cx
    jmp fp_binary_pack
fp_add_subtract:
    sub ax,bx
    sbb dx,cx
    jnc fp_binary_pack
    neg dx
    neg ax
    sbb dx,0
    xor di,32768
    jmp fp_binary_pack
; 24x24 product. The product high 32 bits are the extended mantissa.
fp_multiply:
    or si,si
    jz fp_binary_zero
    cmp word ptr [bp-8],0
    je fp_binary_zero
    mov cx,7
fp_multiply_lhs:
    shr dx,1
    rcr ax,1
    loop fp_multiply_lhs
    mov word ptr [bp-12],ax
    mov word ptr [bp-14],dx
    mov ax,word ptr [bp-4]
    mov dx,word ptr [bp-6]
    mov cx,7
fp_multiply_rhs:
    shr dx,1
    rcr ax,1
    loop fp_multiply_rhs
    mov word ptr [bp-4],ax
    mov word ptr [bp-6],dx
    mul word ptr [bp-12]
    push ax ; -20 sticky product low
    mov bx,dx ; middle word
    xor cx,cx ; high word
    mov ax,word ptr [bp-4]
    mul word ptr [bp-14]
    add bx,ax
    adc cx,dx
    mov ax,word ptr [bp-6]
    mul word ptr [bp-12]
    add bx,ax
    adc cx,dx
    mov ax,word ptr [bp-6]
    mul word ptr [bp-14]
    add cx,ax
    mov ax,bx
    mov dx,cx
    cmp word ptr [bp-20],0
    je fp_multiply_exponent
    or ax,1
fp_multiply_exponent:
    mov si,word ptr [bp-16]
    add si,word ptr [bp-8]
    sub si,127
    jmp fp_binary_sign
; Restoring division of extended mantissas, quotient scaled by 2^30.
fp_divide:
    or si,si
    jz fp_binary_zero
    cmp word ptr [bp-8],0
    je fp_binary_zero
    xor bx,bx
    xor cx,cx
    mov si,31
fp_div_loop:
    shl bx,1
    rcl cx,1
    cmp dx,word ptr [bp-6]
    jb fp_div_shift
    ja fp_div_sub
    cmp ax,word ptr [bp-4]
    jb fp_div_shift
fp_div_sub:
    sub ax,word ptr [bp-4]
    sbb dx,word ptr [bp-6]
    inc bx
fp_div_shift:
    shl ax,1
    rcl dx,1
    dec si
    jnz fp_div_loop
    or ax,dx
    jz fp_div_exact
    or bx,1
fp_div_exact:
    mov ax,bx
    mov dx,cx
    mov si,word ptr [bp-16]
    sub si,word ptr [bp-8]
    add si,127
fp_binary_sign:
    mov di,word ptr [bp-18]
    xor di,word ptr [bp-10]
fp_binary_pack:
    call fp_pack
    jmp fp_binary_done
fp_binary_zero:
    xor ax,ax
    xor dx,dx
fp_binary_done:
    mov sp,bp
    pop bp
    ret
 ; Format finite SINGLE in fixed notation for decimal exponents -4..6,
; otherwise scientific. Seven significant digits; trailing zeros removed.
; DX:AX value, DI destination (20 bytes). BP remains intact.
fp_format:
    push bp
    mov bp,sp
    push di ; -2 destination
    xor bx,bx
    push bx ; -4 decimal exponent
    push bx ; -6 digit count
    sub sp,8 ; -14 digit buffer
    push es
    push ds
    pop es
    cld
    mov cx,dx
    and cx,32767
    or cx,ax
    jz fp_fmt_abs_zero
    test dx,32768
    jz fp_fmt_abs
    and dx,32767
    mov byte ptr [di],45
    inc di
    mov word ptr [bp-2],di
fp_fmt_abs:
    mov cx,dx
    or cx,ax
    jnz fp_fmt_normalize
fp_fmt_abs_zero:
    mov byte ptr [di],48
    mov byte ptr [di+1],0
    jmp fp_fmt_done
fp_fmt_normalize:
    cmp dx,16256 ; 1.0
    jae fp_fmt_large
    dec word ptr [bp-4]
    mov si,2
    jmp fp_fmt_scale
fp_fmt_large:
    cmp dx,16672 ; 10.0
    jb fp_fmt_digits
    inc word ptr [bp-4]
    mov si,3
fp_fmt_scale:
    mov bx,ax
    mov cx,dx
    xor ax,ax
    mov dx,16672
    call fp_binary
    jmp fp_fmt_normalize
fp_fmt_digits:
    mov bx,ax
    mov cx,dx
    mov ax,9216 ; 1000000.0 = 49742400
    mov dx,18804
    mov si,2
    call fp_binary
    mov bx,ax
    mov cx,dx
    xor ax,ax
    mov dx,16128 ; 0.5
    xor si,si
    call fp_binary
    call fp_f2i
    cmp dx,152
    jb fp_fmt_extract
    ja fp_fmt_roll
    cmp ax,38528
    jb fp_fmt_extract
fp_fmt_roll:
    mov dx,15
    mov ax,16960
    inc word ptr [bp-4]
fp_fmt_extract:
    lea di,[bp-8] ; last of seven digits
    mov si,7
    mov bx,10
fp_fmt_extract_loop:
    mov cx,ax
    mov ax,dx
    xor dx,dx
    div bx
    xchg ax,cx
    div bx
    add dl,48
    mov byte ptr [di],dl
    dec di
    mov dx,cx
    dec si
    jnz fp_fmt_extract_loop
    lea si,[bp-14]
    mov cx,7
    lea bx,[bp-8]
fp_fmt_trim:
    cmp cx,1
    jbe fp_fmt_count
    cmp byte ptr [bx],48
    jne fp_fmt_count
    dec bx
    dec cx
    jmp fp_fmt_trim
fp_fmt_count:
    mov word ptr [bp-6],cx
    mov di,word ptr [bp-2]
    mov bx,word ptr [bp-4]
    cmp bx,-4
    jl fp_fmt_scientific
    cmp bx,6
    jg fp_fmt_scientific
    or bx,bx
    jns fp_fmt_positive
    mov byte ptr [di],48
    inc di
    mov byte ptr [di],46
    inc di
    neg bx
    dec bx
    jz fp_fmt_copy
fp_fmt_leading:
    mov byte ptr [di],48
    inc di
    dec bx
    jnz fp_fmt_leading
    jmp fp_fmt_copy
fp_fmt_positive:
    inc bx ; integer digits
fp_fmt_intloop:
    mov al,48
    or cx,cx
    jz fp_fmt_intstore
    lodsb
    dec cx
fp_fmt_intstore:
    stosb
    dec bx
    jnz fp_fmt_intloop
    jcxz fp_fmt_terminate
    mov byte ptr [di],46
    inc di
fp_fmt_copy:
    lodsb
    stosb
    loop fp_fmt_copy
    jmp fp_fmt_terminate
fp_fmt_scientific:
    lodsb
    stosb
    dec cx
    jz fp_fmt_exponent
    mov byte ptr [di],46
    inc di
fp_fmt_fraction:
    lodsb
    stosb
    loop fp_fmt_fraction
fp_fmt_exponent:
    mov byte ptr [di],69
    inc di
    mov al,43
    or bx,bx
    jns fp_fmt_exp_sign
    mov al,45
    neg bx
fp_fmt_exp_sign:
    stosb
    mov ax,bx
    mov bx,10
    xor dx,dx
    div bx
    add al,48
    stosb
    mov al,dl
    add al,48
    stosb
fp_fmt_terminate:
    mov byte ptr [di],0
fp_fmt_done:
    pop es
    mov sp,bp
    pop bp
    ret
; Decimal mantissa with up to nine significant digits, explicit exponent.
; Accumulate in 32-bit unsigned integer and convert using shared core.
; Return DX:AX, preserve DI/BP, advance source SI. Fraction/exponent scale
; is applied using SINGLE arithmetic, so decimal conversion is approximate.
fp_parse:
    push bp
    mov bp,sp
    push di
    xor ax,ax
    push ax ; -4 scale
    push ax ; -6 significant digits
    push ax ; -8 dot seen
    push ax ; -10 any digit
    push ax ; -12 negative flag
real_space:
    cmp byte ptr [si],32
    jne real_check_sign
    inc si
    jmp real_space
real_check_sign:
    cmp byte ptr [si],45
    jne real_check_plus
    inc word ptr [bp-12]
    inc si
    jmp real_init
real_check_plus:
    cmp byte ptr [si],43
    jne real_init
    inc si
real_init:
    xor bx,bx
    xor cx,cx
real_digit_loop:
    mov al,byte ptr [si]
    cmp al,46
    jne real_digit
    cmp word ptr [bp-8],0
    jne real_bad
    inc word ptr [bp-8]
    inc si
    jmp real_digit_loop
real_digit:
    sub al,48
    cmp al,9
    ja real_exponent
    inc word ptr [bp-10]
    inc si
    cmp word ptr [bp-6],9
    jae real_discard
    cmp word ptr [bp-8],0
    je real_count
    dec word ptr [bp-4]
real_count:
    or al,al
    jnz real_significant
    cmp word ptr [bp-6],0
    je real_digit_loop
real_significant:
    inc word ptr [bp-6]
    xor ah,ah
    push ax
    mov di,10
    mov ax,bx
    mul di
    push ax
    push dx
    mov ax,cx
    mul di
    pop dx
    add ax,dx
    mov cx,ax
    pop bx
    pop ax
    add bx,ax
    adc cx,0
    jmp real_digit_loop
real_discard:
    cmp word ptr [bp-8],0
    jne real_digit_loop
    inc word ptr [bp-4]
    jmp real_digit_loop
real_exponent:
    cmp word ptr [bp-10],0
    je real_bad
    mov al,byte ptr [si]
    and al,223
    cmp al,69
    jne real_suffix
    inc si
    xor di,di
    cmp byte ptr [si],45
    jne real_exp_plus
    inc di
    inc si
    jmp real_exp_parse
real_exp_plus:
    cmp byte ptr [si],43
    jne real_exp_parse
    inc si
real_exp_parse:
    push bx
    push cx
    xor bx,bx
    mov al,byte ptr [si]
    sub al,48
    cmp al,9
    ja real_exp_bad
real_exp_digits:
    xor ah,ah
    push ax
    mov ax,bx
    mov bx,10
    mul bx
    pop bx
    add bx,ax
    cmp bx,100
    ja real_exp_bad
    inc si
    mov al,byte ptr [si]
    sub al,48
    cmp al,9
    jbe real_exp_digits
    mov ax,bx
    pop cx
    pop bx
    jmp real_exp_signed
real_exp_bad:
    pop cx
    pop bx
    jmp real_bad
real_exp_signed:
    or di,di
    jz real_exp_add
    neg ax
real_exp_add:
    add word ptr [bp-4],ax
real_suffix:
    cmp byte ptr [si],33
    jne real_convert
    inc si
real_convert:
    push si
    mov ax,bx
    mov dx,cx
    call fp_i2f
    mov di,word ptr [bp-4]
    cmp di,100
    jg real_scale_bad
    cmp di,-100
    jl real_scale_bad
real_scale:
    or di,di
    jz real_done
    push di
    mov bx,ax
    mov cx,dx
    xor ax,ax
    mov dx,16672 ; 10.0
    mov si,2
    or di,di
    jns real_scale_call
    inc si
real_scale_call:
    call fp_binary
    pop di
    or di,di
    js real_scale_negative
    dec di
    jmp real_scale
real_scale_negative:
    inc di
    jmp real_scale
real_done:
    pop si
    cmp word ptr [bp-12],0
    je real_positive_result
    xor dx,32768
real_positive_result:
    mov di,word ptr [bp-2]
    mov sp,bp
    pop bp
    clc
    ret
real_scale_bad:
    pop si
real_bad:
    mov di,word ptr [bp-2]
    mov sp,bp
    pop bp
    xor ax,ax
    xor dx,dx
    stc
    ret
 ; Narrow a finite SINGLE to signed word with saturation.
fp_f2w:
    call fp_f2i
    mov bx,dx
    cwd
    cmp dx,bx
    je fp_word_done
    mov ax,32767
    or bx,bx
    jns fp_word_done
    inc ax
fp_word_done:
    ret
fp_end:
