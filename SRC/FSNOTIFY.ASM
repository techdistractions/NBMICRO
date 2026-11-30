; Optional native WM_COMMAND notification gate for filesystem forms.
; Existing zero-notification button/menu dispatch unchanged. Only listbox
; style 3 (LBS_NOTIFY | LBS_SORT) may dispatch LBN_SELCHANGE (1).
start:
    cmp word ptr [bp+8],0
    je fs_notify_command
    cmp word ptr [bp+8],1
    jne fs_notify_default
    mov ax,word ptr [bp+10]
    cmp ax,1
    jb fs_notify_default
    cmp ax,word ptr [FCHILDCOUNT]
    ja fs_notify_default
    dec ax
    mov bx,18
    mul bx
    mov bx,ax
    add bx,FCHILD
    cmp word ptr [bx+4],3
    jne fs_notify_default
fs_notify_command:
    @JMPPATCH
fs_notify_default:
    @JMPPATCH
