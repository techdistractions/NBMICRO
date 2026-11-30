; Installed only for Command$: startup call replaces original APPINST store.
start:
    mov word ptr [APPINST],di
    push di
nb_patch_cmd:
    mov di,4660 ; patched guest command buffer offset
    call copy_command
    pop di
    ret
@INCLUDE CMDTAIL
