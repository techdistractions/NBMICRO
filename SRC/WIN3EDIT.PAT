diff --git a/SRC/MICRO.ASM b/SRC/MICRO.ASM
--- a/SRC/MICRO.ASM
+++ b/SRC/MICRO.ASM
@@ -149,7 +149,8 @@
     @PUSH 1
     push word ptr [HWNDMAIN]
     @PUSH 100
-    push word ptr [HINST]
+    call edit_heap_instance
+    push ax
     xor ax,ax
     push ax
     push ax
@@ -1103,6 +1104,39 @@
     push ss
     pop ds
     ret
+; Win3 candidate: native multiline EDIT gets a separate growable local heap.
+; GlobalAlloc(GMEM_MOVEABLE | GMEM_ZEROINIT, 256L); USER owns it
+; after successful CreateWindow. In real mode require handle < 2000h.
+; This candidate imports KERNEL.132 (Win3 only); do not build Win1/2 from
+; this branch without a profile-specific guard or alternate implementation.
+edit_heap_instance:
+    @PUSH 66
+    xor ax,ax
+    push ax
+    @PUSH 256
+    @CALL KERNEL 15
+    push ss
+    pop ds
+    or ax,ax
+    jz edit_heap_fallback
+    cmp ax,8192
+    jb edit_heap_done
+    push ax
+    @CALL KERNEL 132
+    push ss
+    pop ds
+    test ax,1
+    pop ax
+    jnz edit_heap_done
+    push ax
+    @CALL KERNEL 17
+    push ss
+    pop ds
+edit_heap_fallback:
+    mov ax,word ptr [HINST]
+edit_heap_done:
+    ret
+
 set_editor:
     mov byte ptr [SYNCNEED],1
     push word ptr [HWNDEDIT]
