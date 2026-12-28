# Test program for sb4_tb.sv
#
# A 64 KB ROM image for segment F000. It reports by writing to ports 80h-8Fh and
# waits for the testbench by polling port 60h, so keep the two in step.

.code16
.intel_syntax noprefix

.macro  sync step                       # report a step, wait for the go-ahead
        mov     al, \step
        out     0x80, al
1:      in      al, 0x60
        cmp     al, \step
        jne     1b
.endm

start:
        cli
        xor     ax, ax
        mov     ds, ax
        mov     ss, ax
        mov     sp, 0x400
        mov     word ptr [0x08], offset nmi_handler
        mov     word ptr [0x0A], 0xF000

        sync    1                       # NMI source on, still masked by reset
        mov     al, 0x80                # allow NMI: it must come now
        out     0xA0, al
        sync    2
        mov     al, 0x80                # allow NMI again, with no source on
        out     0xA0, al
        sync    3                       # the testbench turns on the next source
        sync    4

        # Work for the wait and DMA checks. 8Fh reports an error, 81h one pass.
        xor     dx, dx
2:      mov     cx, 16
        xor     bx, bx
3:      mov     ax, dx
        add     ax, bx
        mov     [bx+0x500], ax
        lock xchg [0x600], ax
        mov     ax, [0x600]
        cmp     ax, [bx+0x500]
        jne     4f
        add     bx, 2
        loop    3b
        in      al, 0x61
        cmp     al, 0x5C
        jne     4f
        inc     dx
        mov     al, dl
        out     0x81, al
        jmp     2b
4:      out     0x8F, al
        jmp     2b

nmi_handler:                            # 84h, then mask NMI
        push    ax
        mov     al, 0x44
        out     0x84, al
        xor     al, al
        out     0xA0, al
        pop     ax
        iret

        # Reset vector, FFFF0: jmp F000:0000
        .org    0xFFF0
        .byte   0xEA
        .word   start, 0xF000

        .org    0x10000
