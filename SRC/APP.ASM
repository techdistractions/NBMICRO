; Native code fragments, not a fixed executable template.
; Startup order from NOWN16, failure branch stays within the prefix.
start:
    @CALL KERNEL 91
    or ax,ax
    jz failed
nb_cmd_start:
    mov word ptr [APPINST],di
nb_cmd_end:
    xor ax,ax
    push ax
    @CALL KERNEL 30
    push ss
    pop ds
    push word ptr [APPINST]
    @CALL USER 5
    or ax,ax
    jz failed
    push ss
    pop ds
    jmp body
failed:
    mov ax,19457
    int 33
body:
    @MARK 1
    ; Compact adaptation of NOWN16 L18 semt_emit: Pascal USER MessageBox.
    @PUSH 0
nb_msg_text:
    @PTR APPTEXT
    @PTR APPTITLE
    @PUSH 0
    @CALL USER 1
    push ss
    pop ds
    @MARK 2
    mov ax,19456
    int 33
