; ============================================================================
;  aniμ — Animula VM in pure x86 assembly.  Boots from BIOS, no OS, no libc.
;  Runs laco-compiled .lef bytecode unchanged (frame/calling convention and
;  object layout byte-compatible with the animula-linux reference VM).
;
;  esi = VM pc (absolute pointer into code)      edi = VM sp (VM stack lives
;  at physical 0, so stack offsets ARE addresses) ebp = VM register block
; ============================================================================
%ifdef DEBUGMAP
[map symbols anim.map]
%endif
%ifndef SECTORS
%define SECTORS 64
%endif
TINT  equ 0
KW   equ 2
PAIR equ 3
SYM  equ 4
VEC  equ 5
LST  equ 7
TSTR  equ 8
PROC equ 9
PRIM equ 10
CLO  equ 11
REAL equ 13
RATP equ 14
RATN equ 15
MSTR equ 18
CHR  equ 20
BVI  equ 21
MBV  equ 22
BOOL equ 61
NUL  equ 62
NONE equ 63
STOP equ 0
RUN  equ 1
INIT equ 4
EXC  equ 5
EXCC equ 6
FPS  equ 11

VARS   equ 0x80000
V_FP   equ 0
V_LOC  equ 4
V_CODE equ 8
V_CLO  equ 12
V_HP   equ 16
V_GLOB equ 20
V_SYM  equ 24
V_CUR  equ 28
V_ATTR equ 32
V_ST   equ 33
V_OP   equ 34
XN     equ 36
XD     equ 40
YN     equ 44
YD     equ 48
ZR     equ 52
NL     equ 56
NH     equ 60
TMP    equ 64
CW     equ 68
CW2    equ 70
LB     equ 72              ; 5 x u32 bignum limbs for float printing

        bits 16
        org 0x7C00
        xor ax, ax
        mov ds, ax
        mov ss, ax
        mov sp, 0x7C00
        mov si, dap
        mov ah, 0x42                    ; INT13 extended read, dl = boot drive
        int 0x13
%ifdef GFX
        push dx
        mov ax, 0x13                    ; VGA mode 13h: 320x200x256
        int 0x10
        pop dx
%endif
        in al, 0x92                     ; fast A20
        or al, 2
        out 0x92, al
        cli
        lgdt [gdt]
        mov eax, cr0
        inc ax
        mov cr0, eax
        jmp 8:pm
        bits 32
pm:     mov ax, 16
        mov ds, ax
        mov es, ax
        mov ss, ax
        mov esp, 0x90000
        fninit
; ---------------------------------------------------------------- entry
start:  mov ebp, VARS
        mov edi, ebp
        xor eax, eax
        mov ecx, 32
        rep stosd
        mov byte [ebp+V_HP+2], 0x10      ; heap at 1 MB
%ifdef GFX
        mov al, 0x34                     ; PIT ch0 mode 2, 1193182/19886 = 60 Hz
        out 0x43, al
        mov al, 0xAE
        out 0x40, al
        mov al, 0x4D
        out 0x40, al
%endif
        mov edi, 0xB8000
        mov ax, 0x0F20
        mov cx, 2000
        rep stosw
        mov ebx, lef
        mov eax, [ebx+6]                 ; msize
        bswap eax
        lea esi, [ebx+22]                ; body
        lea ecx, [esi+4]
        mov [ebp+V_SYM], ecx
        add esi, eax
        mov [ebp+V_CODE], esi            ; global segment
        mov byte [ebp+V_ST], INIT
        xor edi, edi
        mov byte [ebp+V_ATTR], 0x40
.g:     call step
        cmp byte [ebp+V_ST], INIT
        je .g
        lea eax, [edi+4096]
        call alloc
        mov [ebp+V_GLOB], eax
        mov ecx, edi
        xor esi, esi
        xchg eax, edi
        rep movsb                        ; globals = snapshot of the stack
        mov eax, [lef+10]                ; gsize
        bswap eax
        add [ebp+V_CODE], eax            ; program segment
        mov ecx, [ebp+V_SYM]
        movzx eax, word [ecx-2]
        xchg al, ah
        mov eax, [ecx+eax]               ; entry
        bswap eax
        call setpc
        xor edi, edi
        mov [ebp+V_FP], edi
        mov [ebp+V_LOC], edi
        mov [ebp+V_CLO], edi
        mov byte [ebp+V_ATTR], 0x40
        mov byte [ebp+V_ST], RUN
.r:     call step
        cmp byte [ebp+V_ST], RUN
        je .r
halt:   xor eax, eax
        out 0xF4, al                     ; QEMU isa-debug-exit
.h:     cli
        hlt
        jmp .h

panic:  mov eax, s_panic
        call puts
        jmp halt

; ---------------------------------------------------------------- console
putc:   pusha                            ; al -> COM1 + VGA text
        xchg eax, ebx
        mov dx, 0x3FD
.w:     in al, dx
        test al, 0x20
        jz .w
        mov dl, 0xF8
        mov al, bl
        out dx, al
        mov ecx, [ebp+V_CUR]
        cmp al, 10
        jne .c
        xchg eax, ecx
        mov cl, 80
        div cl
        inc eax
        mul cl
        xchg eax, ecx
        jmp .s
.c:     mov ah, 0x0F
        mov [0xB8000+ecx*2], ax
        inc ecx
.s:     cmp ecx, 2000
        jb .x
        pusha
        mov esi, 0xB8000+160
        mov edi, 0xB8000
        mov ecx, 1920
        rep movsw
        mov ax, 0x0F20
        mov cl, 80
        rep stosw
        popa
        sub ecx, 80
.x:     mov [ebp+V_CUR], ecx
        popa
        ret

puts:   push esi                         ; eax = asciz
        xchg eax, esi
.l:     lodsb
        test al, al
        jz .e
        call putc
        jmp .l
.e:     pop esi
        ret

putd:   test eax, eax
        jns putu
        push eax
        mov al, '-'
        call putc
        pop eax
        neg eax
putu:   xor edx, edx
        push 10
        pop ecx
        div ecx
        push edx
        test eax, eax
        jz .p
        call putu
.p:     pop eax
        add al, '0'
        jmp putc

; ---------------------------------------------------------------- helpers
alloc:  mov edx, [ebp+V_HP]              ; eax = size -> eax = ptr
        add eax, 3
        and al, 0xFC
        add [ebp+V_HP], eax
        xchg eax, edx
        ret

mcpy:   pusha                            ; ebx = dst, eax = src, ecx = n
        xchg esi, eax
        mov edi, ebx
        rep movsb
        popa
        ret

pushnone:
        xor edx, edx
        push NONE
        pop eax
        jmp pusho
retb:   movzx edx, dl
        push BOOL
        pop eax
        jmp pusho
pushp:  mov eax, [ebx]                   ; ebx = O*
        mov edx, [ebx+4]
pusho:  stosd                            ; eax = type, edx = value
        xchg eax, edx
        stosd
        ret
popto:  sub edi, 8                       ; *ebx = pop()
        mov eax, [edi]
        mov [ebx], eax
        mov eax, [edi+4]
        mov [ebx+4], eax
        ret

gdt:    dw 23                    ; GDTR lives in the null descriptor
        dd gdt
        dw 0
        dq 0x00CF9A000000FFFF
        dq 0x00CF92000000FFFF
dap:    db 16, 0
        dw SECTORS
        dw 0, 0x07E0
        dq 1
        times 510-($-$$) db 0
        dw 0xAA55

mknode: push 12                          ; ebx = next -> eax = node{next, pop()}
        pop eax
        call alloc
        mov [eax], ebx
        sub edi, 8
        mov edx, [edi]
        mov [eax+4], edx
        mov edx, [edi+4]
        mov [eax+8], edx
        ret

nx16:   xor eax, eax                     ; big-endian u16 operand
        lodsw
        xchg al, ah
        ret
getpc:  mov eax, esi
        sub eax, [ebp+V_CODE]
        ret
setpc:  add eax, [ebp+V_CODE]
        xchg eax, esi
        ret

fix_pc: mov ebx, [ebp+V_FP]
        cmp word [ebx], -1
        jne .r
        call getpc
        mov [ebx], ax
.r:     ret

; frame: [pc u16][local u16][fp u16][attr u8][closure u32]
frame_push:                              ; ax = saved pc, cx = saved fp
        mov ebx, edi
        stosw
        mov eax, [ebp+V_LOC]
        stosw
        xchg eax, ecx
        stosw
        mov al, [ebp+V_ATTR]
        stosb
        mov eax, [ebp+V_CLO]
        stosd
        mov [ebp+V_FP], ebx
        ret
save_simple:
        call getpc
        mov ecx, [ebp+V_FP]
        call frame_push
        mov [ebp+V_LOC], edi
        ret
restore:                                 ; CF=1: simple (no NOFP fixup)
        mov eax, [edi-8]
        mov edx, [edi-4]
        mov edi, [ebp+V_FP]
        movzx ebx, word [edi+4]
        jc .s
        cmp bx, -1
        jne .s
        xor ebx, ebx
.s:     mov [ebp+V_FP], ebx
        movzx ebx, word [edi+2]
        mov [ebp+V_LOC], ebx
        mov bl, [edi+6]
        mov [ebp+V_ATTR], bl
        mov ebx, [edi+7]
        mov [ebp+V_CLO], ebx
        push eax
        movzx eax, word [edi]
        call setpc
        pop eax
        jmp pusho

; ecx = up, edx = off -> ebx = O*
freev:  mov eax, [ebp+V_CLO]
        mov ebx, [ebp+V_LOC]
        jecxz .have
        test eax, eax
        jz .walk
.sl:    movzx ebx, word [eax+6]          ; static link: definer's local
        mov eax, [eax+8]                 ; ... and definer's closure
        test eax, eax
        jz .have
        loop .sl
        jmp .have
.walk:  mov ebx, [ebp+V_FP]
.hop:   movzx ebx, word [ebx+2]
        dec ecx
        jns .hop
        mov eax, [ebx+7]
        cmp bx, -1
        jne .f
        mov ebx, -FPS
.f:     add ebx, FPS
        test eax, eax
        jz .cb
        movzx ecx, word [eax+4]          ; closure->local
        jmp .cb
.have:  mov ecx, ebx
.cb:    test eax, eax
        jz .plain
        cmp byte [eax+1], 0
        je .plain
        cmp dl, [eax+1]
        jb .env
        sub dl, [eax+1]
        mov ebx, ecx
.plain: lea ebx, [ebx+edx*8]
        ret
.env:   lea ebx, [eax+12+edx*8]
        ret

shadow: movzx ecx, byte [ebp+V_ATTR]     ; -> ecx = bytes copied (0 = none)
        and cl, 31
        jz .r
        cmp edi, [ebp+V_LOC]
        je .z
        shl ecx, 3
        pusha
        mov esi, edi
        sub esi, ecx
        mov edi, [ebp+V_LOC]
        rep movsb
        popa
        ret
.z:     xor ecx, ecx
.r:     ret

proc_call:                               ; eax = entry
        push eax
        call shadow
        jecxz .n
        mov edi, [ebp+V_LOC]
        add edi, ecx
.n:     and dword [ebp+V_CLO], 0
        mov eax, [ebp+V_FP]
        add eax, FPS
        mov [ebp+V_LOC], eax
        pop eax
        jmp setpc

call_obj:                                ; ebx = O*
        mov eax, [ebx]
        mov edx, [ebx+4]
        cmp al, PROC
        jne .nv
        cmp dl, dh
        je .nv
        push eax                         ; variadic: fold rest args into a list
        push edx
        lea ecx, [edi+FPS]
        sub ecx, [ebp+V_FP]
        shr ecx, 3
        sub cl, dh
        movzx ecx, cl
        xor ebx, ebx
.vl:    jecxz .vd
        call mknode
        xchg eax, ebx
        dec ecx
        jmp .vl
.vd:    mov edx, ebx
        push LST
        pop eax
        call pusho
        pop edx
        pop eax
.nv:    push eax
        push edx
        call fix_pc
        pop edx
        pop eax
        cmp al, PROC
        jne .np
        shr edx, 16
        xchg eax, edx
        jmp proc_call
.np:    cmp al, PRIM
        jne .nc
        mov ecx, edx
        jmp call_prim
.nc:    cmp al, CLO
        jne panic
        push edx
        call shadow
        pop ebx
        jecxz .nl
        sub edi, ecx
        jmp .cl
.nl:    movzx eax, byte [ebx]
        shl eax, 3
        neg eax
        add eax, edi
        mov [ebp+V_LOC], eax
.cl:    mov eax, [ebp+V_LOC]
        mov [ebx+4], ax
        mov [ebp+V_CLO], ebx
        movzx eax, word [ebx+2]
        jmp setpc

apply_proc:                              ; ebx = proc O*, ecx = ret O* or 0
        push ecx
        movzx eax, word [ebx+6]
        call setpc
.l:     cmp byte [ebp+V_ST], RUN
        jne .d
        cmp byte [esi], 0xCE             ; (restore) ends the procedure
        je .e
        call step
        jmp .l
.e:     inc esi
.d:     pop ebx
        test ebx, ebx
        jz .p
        call popto
        cmp byte [ebp+V_ST], EXCC
        jne .r
        call getpc
        stosw
        mov eax, edi
        stosw
.r:     ret
.p:     sub edi, 8
        ret

; ---------------------------------------------------------------- interpreter
step:
%ifdef TRACE
        pusha
        mov dx, 0x2F8
        mov al, 'B'
        out dx, al
        movzx eax, byte [esi]
        call trhex
        mov al, ' '
        out dx, al
        mov ebx, s_tpc
        call getpc
        call trnum
        mov ebx, s_tsp
        mov eax, edi
        call trnum
        mov ebx, s_tfp
        mov eax, [ebp+V_FP]
        call trnum
        mov ebx, s_tloc
        mov eax, [ebp+V_LOC]
        call trnum
        mov al, 10
        out dx, al
        popa
%endif
        xor eax, eax
        lodsb
        mov edx, eax
        shr edx, 4
        and al, 15
        cmp dl, 8
        jae .multi
        push edx                         ; single-byte encodings
        xor ecx, ecx
        xchg eax, edx                    ; edx = off = lo, eax = hi
        cmp al, 7
        jne .s1
        lodsb
        xchg eax, edx
        jmp .s3
.s1:    cmp al, 2
        je .fr
        cmp al, 3
        je .fr
        cmp al, 6
        jne .s2
.fr:    lodsb
        mov ecx, eax
        and ecx, 63
        shl edx, 2
        shr al, 6
        or dl, al
        jmp .s3
.s2:    test al, 1
        jz .s3
        add dl, 16
.s3:    call freev
        pop eax
        cmp al, 6
        jae popto
        cmp al, 3
        jb pushp
        jmp call_obj
.multi: movzx ebx, word [htab-16+edx*2]
        jmp ebx

op_clo: dec eax                          ; 0x81 closure-on-heap
        jnz panic
        lodsb
        mov ebx, eax
        call nx16
        push eax
        mov ecx, ebx
        and ecx, 15
        lea eax, [12+ecx*8]
        call alloc
        mov edx, ebx
        shr dl, 4
        mov [eax], dl
        mov [eax+1], cl
        pop edx
        mov [eax+2], edx                 ; entry, local=0
        mov edx, [ebp+V_LOC]
        mov [eax+6], dx                  ; static link: definer local
        mov edx, [ebp+V_CLO]
        mov [eax+8], edx                 ; ... and definer closure
        shl ecx, 3
        sub edi, ecx
        mov ebx, eax
        push eax
        mov eax, edi
        add ebx, 12
        call mcpy
        pop edx
        push CLO
        pop eax
        jmp pusho

op_dbl: xchg eax, ecx                    ; 0xA?
        xor eax, eax
        lodsb
        mov ebx, [ebp+V_GLOB]
        lea ebx, [ebx+eax*8]
        jecxz .prel
        cmp cl, 3
        jb .lh
        je .ga
        cmp cl, 4
        je pushp
        jmp call_obj
.ga:    call popto
        jmp pushnone
.lh:    push ecx
        add al, 32
        xchg eax, edx
        xor ecx, ecx
        call freev
        pop ecx
        cmp cl, 1
        je pushp
        jmp call_obj
.prel:  mov ecx, eax
        shr ecx, 2
        and al, 3
        cmp al, 1
        ja .norm
        je .trec
        and byte [ebp+V_ATTR], 31
        ret
.trec:  mov edi, [ebp+V_LOC]
        lea edi, [edi+ecx*8]
        and cl, 31
        or cl, 0x20
        mov [ebp+V_ATTR], cl
        ret
.norm:  mov ecx, [ebp+V_FP]
        test edi, edi
        jz .k
        test ecx, ecx
        jnz .k
        dec ecx
.k:     or eax, -1
        call frame_push
        mov byte [ebp+V_ATTR], 0x40
        ret

op_tri: xchg eax, ecx                    ; 0xB?
        call nx16
        cmp cl, 3
        jbe .t1
        push eax
        xor eax, eax
        lodsb
        inc ah
        mov ebx, [ebp+V_GLOB]
        lea ebx, [ebx+eax*8]
        pop eax
        cmp cl, 5
        jb .ga
        je pushp
        jmp call_obj
.ga:    call popto
        jmp pushnone
.t1:    jecxz .cp
        cmp cl, 2
        je setpc
        sub edi, 8
        cmp dword [edi], BOOL
        jne .r
        cmp dword [edi+4], 0
        je setpc
.r:     ret
.cp:    push eax
        call fix_pc
        pop eax
        jmp proc_call

op_prim:
        xchg eax, ecx
        jmp call_prim
op_pext:
        shl eax, 8
        lodsb
        add eax, 16
        xchg eax, ecx
        jmp call_prim

op_obj: cmp al, 2
        ja .o3
        je genobj
        xchg eax, edx
        push BOOL
        pop eax
        jmp pusho
.o3:    cmp al, 3
        jne .o6
        xor eax, eax
        lodsb
        xchg eax, edx
        push CHR
        pop eax
        jmp pusho
.o6:    cmp al, 6
        jne .r
        call nx16
        add eax, [ebp+V_SYM]
        xchg eax, edx
        push SYM
        pop eax
        jmp pusho
.r:     ret

op_ctl: cmp al, 15
        jne .r
        mov byte [ebp+V_ST], STOP
.r:     ret

genobj: xor eax, eax
        lodsb
        push eax
        xor edx, edx
        cmp al, PROC
        je .proc
        cmp al, TSTR
        je .str
        cmp al, KW
        je .str
        cmp al, PAIR
        je .pair
        cmp al, LST
        je .lst
        cmp al, VEC
        je .vec
        cmp al, BVI
        je .bv
        cmp al, MBV
        je .bv
        lodsd                            ; int / prim / real / rational
        bswap eax
        xchg eax, edx
        jmp .done
.str:   mov edx, esi
.sl:    lodsb
        test al, al
        jnz .sl
        jmp .done
.proc:  call nx16
        shl eax, 16
        lodsw                            ; arity | opt << 8
        xchg eax, edx
        jmp .done
.pair:  push 16
        pop ecx
        mov eax, ecx
        call alloc
        sub edi, ecx
        mov ebx, eax
        mov eax, edi
        call mcpy
        mov edx, ebx
        jmp .done
.lst:   call nx16
        xchg eax, ecx
        xor ebx, ebx
.ll:    jecxz .ld
        call mknode
        xchg eax, ebx
        dec ecx
        jmp .ll
.ld:    mov edx, ebx
        jmp .done
.vec:   call nx16
        xchg eax, ecx
        lea eax, [8+ecx*8]
        call alloc
        mov [eax], ecx
        lea ebx, [eax+8]
        mov [eax+4], ebx
        push eax
        jecxz .vd
.vl:    call popto
        add ebx, 8
        loop .vl
.vd:    pop edx
        jmp .done
.bv:    call nx16
        xchg eax, ecx
        push 8
        pop eax
        call alloc
        mov [eax], ecx
        mov [eax+4], esi
        xchg eax, edx
        cmp byte [esp], BVI
        je .bi
        lea eax, [ecx+4]
        call alloc
        mov [edx+4], eax
.bi:    add esi, ecx
.done:  pop eax
        jmp pusho

; ---------------------------------------------------------------- printer
print:  mov eax, [ebx+4]                 ; ebx = O*
        mov edx, [ebx]
        cmp dl, TINT
        je putd
        cmp dl, KW
        jne .1
        push eax
        mov eax, s_kw
        call puts
        pop eax
        jmp puts
.1:     cmp dl, TSTR
        je puts
        cmp dl, MSTR
        je puts
        cmp dl, SYM
        je puts
        cmp dl, CHR
        jne .2
        mov eax, s_chr
        call puts
        mov al, [ebx+4]
        jmp putc
.2:     mov ecx, s_prim
        cmp dl, PRIM
        je .num
        mov ecx, s_clo
        cmp dl, CLO
        je .num
        mov ecx, s_proc
        cmp dl, PROC
        jne .3
.num:   xchg eax, ecx
        call puts
        xchg eax, ecx
        call putu
        mov al, '>'
        jmp putc
.3:     cmp dl, PAIR
        jne .4
        mov al, '('
        call putc
        mov ebx, [ebx+4]
        push ebx
        call print
        mov eax, s_dot
        call puts
        pop ebx
        add ebx, 8
        call print
        jmp .close
.4:     cmp dl, LST
        jne .5
        mov al, '('
        call putc
        mov eax, [ebx+4]
.ll:    test eax, eax
        jz .close
        push eax
        lea ebx, [eax+4]
        call print
        pop eax
        mov eax, [eax]
        test eax, eax
        jz .close
        push eax
        mov al, ' '
        call putc
        pop eax
        jmp .ll
.5:     cmp dl, VEC
        jne .6
        mov al, '#'
        call putc
        mov al, '('
        call putc
        mov ebx, [ebx+4]
        mov ecx, [ebx]
        mov ebx, [ebx+4]
        test ecx, ecx
        jz .close
.vl:    push ebx
        push ecx
        call print
        pop ecx
        pop ebx
        add ebx, 8
        dec ecx
        jz .close
        mov al, ' '
        call putc
        jmp .vl
.6:     cmp dl, BOOL
        jne .7
        test eax, eax
        mov eax, s_true
        jnz puts
        mov eax, s_false
        jmp puts
.7:     cmp dl, REAL
        je putreal
        cmp dl, RATN
        jne .8
        push eax
        mov al, '-'
        call putc
        pop eax
        mov dl, RATP
.8:     cmp dl, RATP
        jne .9
        push eax
        shr eax, 16
        call putu
        mov al, '/'
        call putc
        pop eax
        movzx eax, ax
        jmp putu
.9:     cmp dl, BVI
        je .bv
        cmp dl, MBV
        jne .10
.bv:    push eax
        mov eax, s_u8
        call puts
        pop ebx
        mov ecx, [ebx]
        mov ebx, [ebx+4]
        test ecx, ecx
        jz .close
.bl:    movzx eax, byte [ebx]
        push ecx
        call putu
        pop ecx
        inc ebx
        dec ecx
        jz .close
        mov al, ' '
        call putc
        jmp .bl
.10:    mov eax, s_nul
        cmp dl, NUL
        je puts
        mov eax, s_none
        cmp dl, NONE
        je puts
        jmp panic
.close: mov al, ')'
        jmp putc

; %f / %e exactly as glibc prints a float promoted to double
putreal:
        mov eax, [ebx+4]
        test eax, eax
        jns .p
        push eax
        mov al, '-'
        call putc
        pop eax
        btr eax, 31
.p:     mov [ebp+TMP], eax
        xor ecx, ecx
.z:     mov [ebp+LB+ecx*4], edx
        and dword [ebp+LB+ecx*4], 0
        inc ecx
        cmp cl, 5
        jb .z
        cmp eax, 0x4B800000              ; >= 2^24: integral, exact bignum
        jae .big
        fld dword [ebp+TMP]
        cmp eax, 0x3A83126F              ; >= 0.001f: %f
        jae fix6
        xor ecx, ecx                     ; %e
        test eax, eax
        jz .ez
.el:    fld1
        fcomip st0, st1
        jbe .eg
        fimul word [ten]
        dec ecx
        jmp .el
.eg:    fld qword [c9999]
        fcomip st0, st1
        ja .ez
        fidiv word [ten]
        inc ecx
.ez:    push ecx
        call fix6
        mov al, 'e'
        call putc
        pop eax
        mov cl, '+'
        test eax, eax
        jns .es
        mov cl, '-'
        neg eax
.es:    push eax
        mov al, cl
        call putc
        pop eax
        aam
        add ax, '00'
        push eax
        mov al, ah
        call putc
        pop eax
        jmp putc
.big:   mov ecx, eax
        shr ecx, 23
        sub ecx, 150
        and eax, 0x7FFFFF
        bts eax, 23
        xor edx, edx
        shld edx, eax, cl
        shl eax, cl
        shr ecx, 5
        mov [ebp+LB+ecx*4], eax
        mov [ebp+LB+4+ecx*4], edx
        xor ebx, ebx                     ; limbs *= 1e6
        xor ecx, ecx
.ml:    mov eax, [ebp+LB+ecx*4]
        mul dword [mil]
        add eax, ebx
        adc edx, 0
        mov [ebp+LB+ecx*4], eax
        mov ebx, edx
        inc ecx
        cmp cl, 5
        jb .ml
        jmp plimbs
fix6:   fimul dword [mil]                ; st0 -> 6 decimals
        frndint                          ; x87 nearest = half-even
        fistp qword [ebp+LB]
plimbs: push esi                         ; print limbs / 1e6
        xor ecx, ecx
.d:     push 10
        pop ebx
        xor edx, edx
        xor esi, esi
        push ecx
        mov cl, 5
.dv:    mov eax, [ebp+LB-4+ecx*4]
        div ebx
        mov [ebp+LB-4+ecx*4], eax
        or esi, eax
        loop .dv
        pop ecx
        push edx
        inc ecx
        cmp cl, 7
        jb .d
        test esi, esi
        jnz .d
.pl:    pop eax
        add al, '0'
        call putc
        dec ecx
        cmp cl, 6
        jne .n
        mov al, '.'
        call putc
.n:     test ecx, ecx
        jnz .pl
        pop esi
        ret

; ---------------------------------------------------------------- numbers
tof:    mov al, [ebx]                    ; ebx = O* -> st0
        cmp al, REAL
        jne .1
        fld dword [ebx+4]
        ret
.1:     cmp al, TINT
        jne .2
        fild dword [ebx+4]
        ret
.2:     movzx eax, word [ebx+6]
        push eax
        fild dword [esp]
        mov ax, [ebx+4]
        mov [esp], eax
        fidiv dword [esp]
        fstp dword [esp]
        fld dword [esp]
        pop eax
        cmp byte [ebx], RATN
        jne .r
        fchs
.r:     ret

ratof:  mov eax, [ebx+4]                 ; ebx = O* -> eax = num, ecx = den
        xor ecx, ecx
        inc ecx
        cmp byte [ebx], TINT
        je .r
        movzx ecx, ax
        shr eax, 16
        cmp byte [ebx], RATN
        jne .r
        neg eax
.r:     ret

; n = A*B + C*D, d = E*F (64-bit, exact) per op; table of var offsets
ratprod:
        mov ebx, edi
        call ratof
        mov [ebp+XN], eax
        mov [ebp+XD], ecx
        lea ebx, [edi+8]
        call ratof
        cmp byte [ebp+V_OP], 1
        jne .p
        neg eax
.p:     mov [ebp+YN], eax
        mov [ebp+YD], ecx
        movzx ebx, byte [ebp+V_OP]
        lea ebx, [ebx+ebx*2]
        lea ebx, [optab+ebx*2]
        call prod
        mov [ebp+NL], eax
        mov [ebp+NH], edx
        call prod
        add [ebp+NL], eax
        adc [ebp+NH], edx
prod:   movzx eax, byte [ebx]
        movzx edx, byte [ebx+1]
        inc ebx
        inc ebx
        mov eax, [ebp+eax]
        imul dword [ebp+edx]
        ret

arith:  mov [ebp+V_OP], cl               ; 0 + 1 - 2 * 3 /
        cmp cl, 3
        jne .a1
        cmp byte [edi+8], REAL
        je .a1
        cmp dword [edi+12], 0
        je panic
.a1:    mov al, [edi]
        mov ah, [edi+8]
        cmp al, REAL
        je .fl
        cmp ah, REAL
        je .fl
        cmp cl, 3
        je .rat
        test ax, ax
        jnz .rat
        mov eax, [edi+4]                 ; int op int
        mov edx, [edi+12]
        mov ebx, eax
        neg ebx
        jo .fl
        mov ebx, edx
        neg ebx
        jo .fl
        cmp cl, 1
        jb .add
        je .sub
        imul eax, edx
        jmp .ov
.add:   add eax, edx
        jmp .ov
.sub:   sub eax, edx
.ov:    jo .fl
        xchg eax, edx
        xor eax, eax
        jmp pusho
.rat:   call ratprod                     ; exact rational result if it fits
        test edx, edx
        jns .r1
        neg eax
        adc edx, 0
        neg edx
        neg dword [ebp+NL]
        adc dword [ebp+NH], 0
        neg dword [ebp+NH]
.r1:    test edx, edx
        jnz .fl
        cmp eax, 0xFFFF
        ja .fl
        xchg eax, ecx
        mov eax, [ebp+NL]
        mov edx, [ebp+NH]
        xor ebx, ebx
        test edx, edx
        jns .r2
        neg eax
        adc edx, 0
        neg edx
        inc ebx
.r2:    test edx, edx
        jnz .fl
        cmp eax, 0xFFFF
        ja .fl
        test eax, eax
        jz .ri
        push eax
        push ecx
.g:     xor edx, edx
        div ecx
        mov eax, ecx
        mov ecx, edx
        test ecx, ecx
        jnz .g
        xchg eax, ecx
        pop eax
        xor edx, edx
        div ecx
        xchg eax, [esp]                  ; [esp] = rd, eax = n
        xor edx, edx
        div ecx
        pop ecx
        cmp ecx, 1
        jne .rr
        test ebx, ebx
        jz .ri
        neg eax
.ri:    xchg eax, edx
        xor eax, eax
        jmp pusho
.rr:    shl eax, 16
        or eax, ecx
        xchg eax, edx
        lea eax, [ebx+RATP]
        jmp pusho
.fl:    lea ebx, [edi+8]
        call tof
        mov ebx, edi
        call tof
        movzx eax, byte [ebp+V_OP]
        mov al, [fops+eax]
        mov [.fop+1], al                 ; self-modifying: fadd/fsub/fmul/fdiv
.fop:   fadd st0, st1
        fstp dword [ebp+TMP]
        fstp st0
        mov edx, [ebp+TMP]
        push REAL
        pop eax
        jmp pusho

; ---------------------------------------------------------------- equality
equal:  mov eax, [ebx]                   ; ebx, ecx = O*; dh = deep -> eax
        cmp eax, [ecx]
        jne .dt
        mov eax, [ebx+4]
        cmp eax, [ecx+4]
        je .yes
        test dh, dh
        jz .no
        mov al, [ebx]
        cmp al, PAIR
        je .pair
        cmp al, LST
        je .lst
.dt:    test dh, dh
        jz .no
        mov al, [ebx]
        call .iss
        jne .no
        mov al, [ecx]
        call .iss
        jne .no
        push esi
        mov esi, [ebx+4]
        mov ebx, [ecx+4]
.sl:    lodsb
        cmp al, [ebx]
        jne .sn
        inc ebx
        test al, al
        jnz .sl
        pop esi
.yes:   xor eax, eax
        inc eax
        ret
.sn:    pop esi
.no:    xor eax, eax
        ret
.iss:   cmp al, TSTR
        je .r
        cmp al, MSTR
.r:     ret
.pair:  mov ebx, [ebx+4]
        mov ecx, [ecx+4]
        push ebx
        push ecx
        call equal
        pop ecx
        pop ebx
        test eax, eax
        jz .no
        add ebx, 8
        add ecx, 8
        mov dh, 1
        jmp equal
.lst:   mov ebx, [ebx+4]
        mov ecx, [ecx+4]
.ll:    test ebx, ebx
        jz .le
        test ecx, ecx
        jz .no
        push ebx
        push ecx
        add ebx, 4
        add ecx, 4
        mov dh, 1
        call equal
        pop ecx
        pop ebx
        test eax, eax
        jz .no
        mov ebx, [ebx]
        mov ecx, [ecx]
        jmp .ll
.le:    test ecx, ecx
        jz .yes
        jmp .no

mkbv:   lea eax, [ecx+8]                 ; ecx = n -> eax = BV, ebx = bytes
        call alloc
        mov [eax], ecx
        lea ebx, [eax+8]
        mov [eax+4], ebx
        ret

; ---------------------------------------------------------------- primitives
; ecx = prim number.  Args are popped up front (arity from table):
; edi -> A[0], A[1] = edi+8, ...  Handlers push their result.
call_prim:
%ifdef GFX
        cmp ecx, 121
%else
        cmp ecx, 102
%endif
        ja h_bad
        movzx eax, word [ptab+ecx*2]
        mov edx, eax
        shr edx, 13
        shl edx, 3
        sub edi, edx
        and ah, 0x1F
        add eax, HB
        jmp eax

HB:
h_bad:  xchg eax, ecx
        call putu
        jmp panic
h_pop:  test edi, edi
        jz h_ret
        sub edi, 8
h_ret:  ret
h_id:   add edi, 8
        ret
h_restore:
        clc
        jmp restore
h_square:
        mov eax, [edi]
        mov [edi+8], eax
        mov eax, [edi+4]
        mov [edi+12], eax
        mov cl, 4
h_arith:
        sub cl, 2
        jmp arith
h_display:
        mov ebx, edi
        call print
        jmp pushnone
h_not:  cmp dword [edi], BOOL
        jne .f
        cmp dword [edi+4], 0
        sete dl
        jmp retb
.f:     mov dl, 0
        jmp retb
h_cmp:  sub cl, 9
        push ecx
        mov al, [edi]
        mov ah, [edi+8]
        cmp al, REAL
        je .f
        cmp ah, REAL
        je .f
        mov byte [ebp+V_OP], 1
        call ratprod
        mov eax, [ebp+NL]
        mov edx, [ebp+NH]
        xor ecx, ecx
        cmp ecx, eax
        mov ecx, 0
        sbb ecx, edx
        setl bh
        or eax, edx
        setz bl
        jmp .c
.f:     lea ebx, [edi+8]
        call tof
        mov ebx, edi
        call tof
        fcomip st0, st1
        fstp st0
        seta bh
        setz bl
        setnp al
        and bl, al
.c:     add bl, bl
        or bl, bh
        movzx ebx, bl
        pop ecx
        movzx eax, byte [cmask+ecx]
        bt eax, ebx
        setc dl
        jmp retb
h_idiv: mov eax, [edi+4]
        mov ebx, [edi+12]
        test ebx, ebx
        jz panic
        cdq
        idiv ebx
        cmp cl, 17
        je .t
        cmp cl, 88
        ja .t
        test edx, edx
        jz .t
        push eax
        mov eax, edx
        xor eax, ebx
        pop eax
        jns .t
        add edx, ebx
        dec eax
.t:     cmp cl, 86
        je .q
        cmp cl, 89
        jne .r
.q:     xchg eax, edx
.r:     xor eax, eax
        jmp pusho
h_apply:
        push dword [edi+12]
        push dword [edi+8]
        push dword [edi+4]
        push dword [edi]
        mov ebx, [esp+12]
        cmp byte [esp+8], LST
        jne .d
.l:     test ebx, ebx
        jz .d
        push ebx
        add ebx, 4
        call pushp
        pop ebx
        mov ebx, [ebx]
        jmp .l
.d:     call fix_pc
        mov ebx, esp
        cmp byte [ebx], PROC
        jne .c
        lea ecx, [esp+8]
        call apply_proc
        mov eax, [esp+8]
        mov edx, [esp+12]
        add esp, 16
        jmp pusho
.c:     call call_obj
        add esp, 16
        ret
h_map:  sub esp, 40                      ; [0]c [8]proc [16]list [24]node [28]tl [32]h [36]pn
        mov [esp+36], ecx
        lea ebx, [esp+8]
        mov eax, edi
        push 16
        pop ecx
        call mcpy
        and dword [esp+32], 0
        lea eax, [esp+32]
        mov [esp+28], eax
        call save_simple
        mov eax, [esp+20]
        cmp byte [esp+16], LST
        je .l0
        xor eax, eax
.l0:    mov [esp+24], eax
.l:     mov ebx, [esp+24]
        test ebx, ebx
        jz .done
        mov edi, [ebp+V_LOC]
        push PRIM
        pop eax
        xor edx, edx
        call pusho
        add ebx, 4
        call pushp
        lea ebx, [esp+8]
        cmp byte [ebx], PROC
        jne .pr
        mov ecx, esp
        call apply_proc
        jmp .app
.pr:    mov ecx, [ebx+4]
        call call_prim
        mov ebx, esp
        call popto
.app:   push 12
        pop eax
        call alloc
        mov ecx, [esp+28]
        mov [ecx], eax
        mov [esp+28], eax
        and dword [eax], 0
        mov ecx, [esp]
        mov [eax+4], ecx
        mov ecx, [esp+4]
        mov [eax+8], ecx
        mov edi, [ebp+V_LOC]
        mov eax, [esp+24]
        mov eax, [eax]
        mov [esp+24], eax
        jmp .l
.done:  mov edx, [esp+32]
        push LST
        pop eax
        cmp byte [esp+36], 19
        je .m
        mov al, NONE
        xor edx, edx
.m:     add esp, 40
        call pusho
        stc
        jmp restore
h_lref: mov eax, [edi+4]
        mov ecx, [edi+12]
.l:     test eax, eax
        jz panic
        jecxz .f
        mov eax, [eax]
        dec ecx
        jmp .l
.f:     lea ebx, [eax+4]
        jmp pushp
h_cons: mov eax, [edi]
        mov edx, [edi+8]
        cmp cl, 22
        jne .c
        cmp al, LST
        jne .c
        cmp dl, LST
        jne .c
        push dword [edi+12]              ; append: copy x, share y
        mov ecx, esp
        mov ebx, [edi+4]
.l:     test ebx, ebx
        jz .d
        push 12
        pop eax
        call alloc
        mov [ecx], eax
        mov ecx, eax
        mov edx, [edi+12]
        mov [eax], edx
        mov edx, [ebx+4]
        mov [eax+4], edx
        mov edx, [ebx+8]
        mov [eax+8], edx
        mov ebx, [ebx]
        jmp .l
.d:     pop edx
        push LST
        pop eax
        jmp pusho
.c:     cmp dl, NUL
        je .lst
        cmp dl, LST
        jne .pair
.lst:   push 12
        pop eax
        call alloc
        mov edx, [edi+12]
        mov [eax], edx
        mov edx, [edi]
        mov [eax+4], edx
        mov edx, [edi+4]
        mov [eax+8], edx
        xchg eax, edx
        push LST
        pop eax
        jmp pusho
.pair:  push 16
        pop ecx
        mov eax, ecx
        call alloc
        mov ebx, eax
        mov eax, edi
        call mcpy
        mov edx, ebx
        push PAIR
        pop eax
        jmp pusho
h_eq:   cmp cl, 25
        sete dh
        mov ebx, edi
        lea ecx, [edi+8]
        call equal
        xchg eax, edx
        jmp retb
h_car:  mov eax, [edi]
        mov ebx, [edi+4]
        cmp al, PAIR
        jne .l
        cmp cl, 33
        jne pushp
        add ebx, 8
        jmp pushp
.l:     test ebx, ebx
        jz panic
        cmp cl, 32
        jne .cd
        add ebx, 4
        jmp pushp
.cd:    mov edx, [ebx]
        push LST
        pop eax
        test edx, edx
        jnz pusho
        mov al, NUL
        jmp pusho
h_l2s:  xor eax, eax
        inc ah
        call alloc
        mov edx, eax
        mov ebx, [edi+4]
.l:     test ebx, ebx
        jz .e
        mov cl, [ebx+8]
        mov [eax], cl
        inc eax
        mov ebx, [ebx]
        jmp .l
.e:     mov byte [eax], 0
        push MSTR
        pop eax
        jmp pusho
h_np:   mov al, [edi]                    ; null? pair?
        cmp dword [edi+4], 0
        setz dl
        mov ah, NUL
        cmp cl, 41
        jne .c
        xor dl, 1
        mov ah, PAIR
.c:     cmp al, ah
        je .t
        cmp al, LST
        je retb
        mov dl, 0
        jmp retb
.t:     mov dl, 1
        jmp retb
h_weh:  sub esp, 32                      ; [0]res [8]handler [16]thunk [24]l0
        lea ebx, [esp+8]
        mov eax, edi
        push 16
        pop ecx
        call mcpy
        call save_simple
        mov eax, [ebp+V_LOC]
        mov [esp+24], eax
        call pushk
        lea ebx, [esp+16]
        mov ecx, esp
        call apply_proc
.w:     cmp byte [ebp+V_ST], EXCC
        jne .x
        sub edi, 4
        movzx eax, word [edi+2]          ; s2
        movzx ecx, word [edi]            ; p2
        push eax
        push ecx
        call save_simple
        call pushk
        lea ebx, [esp+8]
        call pushp
        mov byte [ebp+V_ST], RUN
        lea ebx, [esp+16]
        lea ecx, [esp+8]
        call apply_proc
        lea ebx, [esp+8]
        call pushp
        stc
        call restore
        pop eax
        pop edi
        mov ecx, [esp+24]
        mov [ebp+V_LOC], ecx
        push eax
        lea ebx, [esp+4]
        call pushp
        pop eax
        mov [esp+22], ax
        lea ebx, [esp+16]
        mov ecx, esp
        call apply_proc
        jmp .w
.x:     cmp byte [ebp+V_ST], EXC
        jne .e
        call save_simple
        call pushk
        mov ebx, esp
        call pushp
        mov byte [ebp+V_ST], RUN
        lea ebx, [esp+8]
        xor ecx, ecx
        call apply_proc
        stc
        call restore
        mov eax, s_exc
        call puts
        mov ebx, esp
        call print
        mov al, 10
        call putc
        mov byte [ebp+V_ST], STOP
.e:     mov ebx, esp
        call pushp
        add esp, 32
        stc
        jmp restore
pushk:  push PRIM
        pop eax
        push 14
        pop edx
        jmp pusho
h_raise:
        sub cl, 41
        mov [ebp+V_ST], cl
        ret
h_pred: mov eax, [edi]
        and eax, 31
        cmp cl, 93
        jne .1
        mov cl, 70
.1:     bt dword [pmask-55*4+ecx*4], eax
        setc dl
        cmp cl, 64
        jne retb
        cmp byte [edi], REAL
        jne retb
        fld dword [edi+4]
        fld st0
        frndint
        fcomip st0, st1
        fstp st0
        sete dl
        jmp retb
h_mkbv: mov ecx, [edi+4]
        call mkbv
        push eax
        mov al, [edi+12]
        push edi
        mov edi, ebx
        rep stosb
        pop edi
        pop edx
        push MBV
        pop eax
        jmp pusho
h_bvlen:
        mov edx, [edi+4]
        mov edx, [edx]
        xor eax, eax
        jmp pusho
h_bvref:
        call bvaddr
        movzx edx, byte [ebx]
        xor eax, eax
        jmp pusho
h_bvset:
        call bvaddr
        mov al, [edi+20]
        mov [ebx], al
        lea ebx, [edi+16]
        jmp pushp
bvaddr: mov ebx, [edi+4]
        mov ebx, [ebx+4]
        add ebx, [edi+12]
        ret
h_bvcp: mov ecx, [edi+20]
        sub ecx, [edi+12]
        call mkbv
        push eax
        mov eax, [edi+4]
        mov eax, [eax+4]
        add eax, [edi+12]
        call mcpy
        pop edx
        push MBV
        pop eax
        jmp pusho
h_bvcpx:
        call bvaddr
        mov eax, [edi+20]
        mov eax, [eax+4]
        add eax, [edi+28]
        mov ecx, [edi+36]
        sub ecx, [edi+28]
        call mcpy
        jmp pushnone
h_bvap: mov eax, [edi+4]
        mov ecx, [eax]
        mov edx, [edi+12]
        add ecx, [edx]
        call mkbv
        push eax
        mov eax, [edi+4]
        mov ecx, [eax]
        mov eax, [eax+4]
        call mcpy
        add ebx, ecx
        mov eax, [edi+12]
        mov ecx, [eax]
        mov eax, [eax+4]
        call mcpy
        pop edx
        push MBV
        pop eax
        jmp pusho
h_rnd:  cmp byte [edi], TINT              ; floor ceiling truncate round via RC
        je h_id
        sub cl, 80
        jnz .k
        inc ecx
.k:     and cl, 3
        shl ecx, 10
        fnstcw [ebp+CW]
        mov ax, [ebp+CW]
        and ah, 0xF3
        or eax, ecx
        mov [ebp+CW2], ax
        mov ebx, edi
        cmp byte [edi], REAL
        je .f
        mov ax, [ebx+6]                  ; exact n/d, unrounded
        push eax
        fild word [esp]
        mov ax, [ebx+4]
        mov [esp], eax
        fidiv word [esp]
        pop eax
        cmp byte [ebx], RATN
        jne .r
        fchs
.r:     call .rn
        fistp dword [ebp+TMP]
        xor eax, eax
        jmp .o
.f:     fld dword [ebx+4]
        call .rn
        fstp dword [ebp+TMP]
        push REAL
        pop eax
.o:     mov edx, [ebp+TMP]
        jmp pusho
.rn:    fldcw [ebp+CW2]
        frndint
        fldcw [ebp+CW]
        ret
h_num:  mov dl, cl
        mov ebx, edi
        call ratof
        cmp dl, 91
        je .n
        xchg eax, ecx
.n:     xchg eax, edx
        xor eax, eax
        jmp pusho
h_sgn:  mov eax, [edi+4]                 ; zero? positive? negative?
        mov bl, 97
        mov dl, [edi]
        cmp dl, REAL
        jne .i
        add eax, eax
        jz .z
        jc .n
        jmp .p
.i:     cmp dl, TINT
        jne .r
        test eax, eax
        jz .z
        js .n
        jmp .p
.r:     cmp dl, RATN
        je .n
.p:     inc ebx
        jmp .z
.n:     mov bl, 99
.z:     cmp bl, cl
        sete dl
        jmp retb
h_odd:  and cl, 1
        mov eax, [edi+4]
        cmp byte [edi], REAL
        jne .i
        fld dword [edi+4]
        fistp dword [ebp+TMP]
        mov eax, [ebp+TMP]
.i:     and al, 1
        xor al, cl
        xchg eax, edx
        jmp retb

%ifdef GFX
; ---------------------------------------------------------------- graphics
BACK   equ 0x60000                       ; back buffer, presented by wait-frame
KEYS   equ VARS+0x100                    ; 128-byte key state, set-1 scancodes
h_rect: push esi                         ; (fill-rect! x y w h color), clipped
        push edi
        mov esi, 320
        mov eax, [edi+4]
        call clamp
        xchg eax, ecx                    ; ecx = x0
        mov eax, [edi+4]
        add eax, [edi+20]
        call clamp
        sub eax, ecx
        jle .out
        xchg eax, edx                    ; edx = width
        mov esi, 200
        mov eax, [edi+12]
        call clamp
        xchg eax, ebx                    ; ebx = y0
        mov eax, [edi+12]
        add eax, [edi+28]
        call clamp
        xchg eax, esi                    ; esi = y1
        mov al, [edi+36]
.row:   cmp ebx, esi
        jge .out
        push ecx
        imul edi, ebx, 320
        lea edi, [edi+ecx+BACK]
        mov ecx, edx
        rep stosb
        pop ecx
        inc ebx
        jmp .row
.out:   pop edi
        pop esi
        jmp pushnone
clamp:  test eax, eax                    ; clamp eax into [0, esi]
        jns .1
        xor eax, eax
.1:     cmp eax, esi
        jle .2
        mov eax, esi
.2:     ret
h_frame:
        push esi
        push edi
        mov esi, BACK                    ; present
        mov edi, 0xA0000
        mov ecx, 16000
        rep movsd
        call pit
        xchg eax, ebx
.w:     call kbd
        call pit
        cmp eax, ebx
        xchg eax, ebx
        jbe .w                           ; until the counter reloads
        pop edi
        pop esi
        jmp pushnone
h_key:  call kbd
        mov eax, [edi+4]
        and eax, 127
        mov dl, [KEYS+eax]
        jmp retb
pit:    xor eax, eax
        out 0x43, al
        in al, 0x40
        mov ah, al
        in al, 0x40
        xchg al, ah
        ret
kbd:    in al, 0x64
        test al, 1
        jz .r
        in al, 0x60
        cmp al, 0xE0
        je kbd
        movzx edx, al
        and dl, 127
        not al
        shr al, 7
        mov [KEYS+edx], al
        jmp kbd
.r:     ret
%endif

%ifdef TRACE
trhex:  push eax
        shr al, 4
        call .d
        pop eax
.d:     and al, 15
        add al, '0'
        cmp al, '9'
        jbe .o
        add al, 39
.o:     out dx, al
        ret
trnum:  push eax
.s:     mov al, [ebx]
        inc ebx
        test al, al
        jz .n
        out dx, al
        jmp .s
.n:     pop eax
        push 10
        pop ecx
        xor esi, esi
.l:     push edx
        xor edx, edx
        div ecx
        xchg edx, [esp]
        inc esi
        test eax, eax
        jnz .l
.p:     pop eax
        add al, '0'
        out dx, al
        dec esi
        jnz .p
        ret
s_tpc:  db "pc=", 0
s_tsp:  db " sp=", 0
s_tfp:  db " fp=", 0
s_tloc: db " loc=", 0
%endif

%macro PT 2
        dw ((%1) << 13) | ((%2) - HB)
%endmacro
ptab:   PT 0, h_ret
        PT 0, h_pop
        PT 2, h_arith
        PT 2, h_arith
        PT 2, h_arith
        PT 2, h_arith
        PT 1, h_display
        PT 2, h_apply
        PT 1, h_not
        PT 2, h_cmp
        PT 2, h_cmp                     ; 10
        PT 2, h_cmp
        PT 2, h_cmp
        PT 2, h_cmp
        PT 0, h_restore
        PT 0, h_bad
        PT 2, h_idiv
        PT 2, h_idiv
        PT 2, h_map
        PT 2, h_map
        PT 2, h_lref                    ; 20
        PT 0, h_bad
        PT 2, h_cons
        PT 2, h_eq
        PT 2, h_eq
        PT 2, h_eq
        PT 0, h_bad
        PT 0, h_bad
        PT 0, h_bad
        PT 0, h_bad
        PT 0, h_bad                     ; 30
        PT 2, h_cons
        PT 1, h_car
        PT 1, h_car
        PT 0, h_bad
        PT 0, h_bad
        PT 0, h_bad
        PT 1, h_l2s
        PT 0, h_bad
        PT 0, h_bad
        PT 1, h_np                      ; 40
        PT 1, h_np
        PT 0, h_bad
        PT 0, h_bad
        PT 0, h_bad
        PT 2, h_weh
        PT 0, h_raise
        PT 0, h_raise
        PT 0, h_bad
        PT 0, h_bad
        PT 0, h_bad                     ; 50
        PT 0, h_bad
        PT 0, h_bad
        PT 0, h_bad
        PT 0, h_bad
        PT 1, h_pred
        PT 1, h_pred
        PT 1, h_pred
        PT 1, h_pred
        PT 1, h_pred
        PT 1, h_pred                    ; 60
        PT 1, h_pred
        PT 1, h_pred
        PT 1, h_pred
        PT 1, h_pred
        PT 1, h_pred
        PT 1, h_pred
        PT 1, h_pred
        PT 1, h_pred
        PT 1, h_pred
        PT 0, h_bad                     ; 70
        PT 1, h_pred
        PT 2, h_mkbv
        PT 1, h_bvlen
        PT 2, h_bvref
        PT 3, h_bvset
        PT 3, h_bvcp
        PT 5, h_bvcpx
        PT 2, h_bvap
        PT 0, h_bad
        PT 1, h_rnd                     ; 80
        PT 0, h_bad
        PT 1, h_rnd
        PT 1, h_rnd
        PT 1, h_rnd
        PT 1, h_id
        PT 2, h_idiv
        PT 2, h_idiv
        PT 0, h_bad
        PT 2, h_idiv
        PT 2, h_idiv                    ; 90
        PT 1, h_num
        PT 1, h_num
        PT 1, h_pred
        PT 0, h_bad
        PT 0, h_bad
        PT 0, h_bad
        PT 1, h_sgn
        PT 1, h_sgn
        PT 1, h_sgn
        PT 1, h_odd                     ; 100
        PT 1, h_odd
        PT 1, h_square
%ifdef GFX
%rep 16
        PT 0, h_bad                      ; 103..118: strings (not built)
%endrep
        PT 5, h_rect                     ; 119 fill-rect!
        PT 0, h_frame                    ; 120 wait-frame
        PT 1, h_key                      ; 121 key-down?
%endif

htab:   dw op_clo, panic, op_dbl, op_tri, op_prim, op_pext, op_obj, op_ctl
optab:  db XN, YD, YN, XD, XD, YD
        db XN, YD, YN, XD, XD, YD
        db XN, YN, ZR, ZR, XD, YD
        db XN, YD, ZR, ZR, XD, YN
fops:   db 0xC1, 0xE1, 0xC9, 0xF1        ; fadd fsub fmul fdiv st0,st1
cmask:  db 0x0C, 0x01, 0x0A, 0x05, 0x0E  ; = < > <= >= over (eq<<1|gt)
pmask:  dd 1<<LST, 1<<TSTR|1<<MSTR, 1<<CHR, 1<<KW, 1<<SYM, 1<<PROC, 1<<PRIM
        dd 1<<(BOOL&31)
        dd 1|1<<REAL|1<<RATP|1<<RATN     ; number?
        dd 1                             ; integer? (+ integral reals)
        dd 1<<REAL
        dd 1|1<<RATP|1<<RATN             ; rational?
        dd 1|1<<REAL|1<<RATP|1<<RATN, 1|1<<REAL|1<<RATP|1<<RATN, 1|1<<REAL|1<<RATP|1<<RATN
        dd 1                             ; exact-integer? (via 93)
        dd 1<<BVI|1<<MBV
mil:    dd 1000000
ten:    dw 10
c9999:  dq 9.9999995
s_panic: db 10, "panic", 0
s_kw:   db "#:", 0
s_chr:  db "#\", 0
s_prim: db "<primitive:  ", 0
s_clo:  db "<closure: ", 0
s_proc: db "<procedure: ", 0
s_dot:  db " . ", 0
s_true: db "#true", 0
s_false: db "#false", 0
s_u8:   db "#u8(", 0
s_nul:  db "()", 0
s_none: db "<unspecified>", 0
s_exc:  db "Exception occurred with non-continuable object: ", 0
lef:
