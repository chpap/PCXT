# Test program for sb11_tb.sv
#
# A 64 KB ROM image for segment F000. It reports by writing to ports 80h to 8Fh,
# and the testbench compares those writes with what it expects, so keep the two in
# step. A write to port 88h also makes the testbench set new switches and status
# lines, and one to port 89h tells the keyboard to start sending.

.code16
.arch i8086, jumps
.intel_syntax noprefix

        .org    0xE000
start:
        cli
        xor     ax, ax
        mov     ds, ax
        mov     ss, ax
        mov     sp, 0x0400

        # 80h: port B floats high until the 8255 is programmed, and then reads back
        in      al, 0x61
        out     0x80, al
        mov     al, 0x99
        out     0x63, al
        in      al, 0x61
        out     0x80, al
        mov     al, 0x5A
        out     0x61, al
        in      al, 0x61
        out     0x80, al

        # 81h: port 63h cannot be read
        in      al, 0x63
        out     0x81, al

        # 82h: port A, then port C with PB2 at 1 and at 0, for 32 settings
        mov     cx, 32
1:      mov     al, cl
        out     0x88, al
        mov     al, 0xCC
        out     0x61, al
        in      al, 0x60
        out     0x82, al
        in      al, 0x62
        out     0x82, al
        mov     al, 0xC8
        out     0x61, al
        in      al, 0x62
        out     0x82, al
        loop    1b

        # 83h: the shift register after a clear, and after the program itself has
        # pulled the keyboard clock low, which shifts in the idle data line
        mov     al, 0x48
        out     0x61, al
        in      al, 0x60
        out     0x83, al
        mov     al, 0x08
        out     0x61, al
        call    settle
        mov     al, 0x48
        out     0x61, al
        call    settle
        in      al, 0x60
        out     0x83, al
        mov     al, 0xC8
        out     0x61, al
        mov     al, 0x48
        out     0x61, al

        # 85h: scan codes, from interrupt 9 (IRQ1), which counts them in DL
        mov     word ptr [0x24], offset keyboard
        mov     word ptr [0x26], 0xF000
        xor     dx, dx
        mov     al, 0x13
        out     0x20, al
        mov     al, 0x08
        out     0x21, al
        mov     al, 0x09
        out     0x21, al
        mov     al, 0xFD
        out     0x21, al
        sti
        out     0x89, al
2:      cmp     dl, 8
        jne     2b
        cli

        mov     al, 0xED
        out     0x84, al
3:      jmp     3b

settle: push    cx
        mov     cx, 20
4:      loop    4b
        pop     cx
        ret

keyboard:
        push    ax
        in      al, 0x60
        out     0x85, al
        in      al, 0x61
        mov     ah, al
        or      al, 0x80
        out     0x61, al
        mov     al, ah
        out     0x61, al
        inc     dl
        mov     al, 0x20
        out     0x20, al
        pop     ax
        iret

        # Reset vector, FFFF0: jmp F000:start
        .org    0xFFF0
        .byte   0xEA
        .word   start, 0xF000

        .org    0x10000
