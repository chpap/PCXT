# Test program for sb5_tb.sv
#
# A 64 KB ROM image for segment F000. The code is in the last 8 KB (CS7). It
# reports by writing to I/O ports, and the testbench compares every I/O write with
# the expected list, so keep the two in step.

.code16
.intel_syntax noprefix

        # The first byte of each 8 KB part identifies it
        .irp    part, 0, 1, 2, 3, 4, 5, 6
        .org    \part * 0x2000
        .byte   0xC0 + \part
        .endr

        .org    0xE000
        .byte   0xC7
start:
        cli
        cld
        xor     ax, ax
        mov     ds, ax

        # 80h: the ROM parts that have a socket on the board
        mov     si, 0x4000
1:      mov     al, cs:[si]
        out     0x80, al
        add     si, 0x2000
        jnz     1b

        # A different word at the same offset in each RAM bank, then at an offset
        # that differs in the row and the column. 81h: all of them read back.
        mov     cx, 4
        xor     bx, bx
        mov     ax, 0x1110
2:      mov     [bx+0x1234], ax
        add     ax, 0x2222
        mov     [bx+0x2A95], ax
        add     ax, 0x2222
        add     bx, 0x4000
        loop    2b

        mov     cx, 4
        xor     bx, bx
3:      mov     ax, [bx+0x1234]
        out     0x81, al
        mov     al, ah
        out     0x81, al
        mov     ax, [bx+0x2A95]
        out     0x81, al
        mov     al, ah
        out     0x81, al
        add     bx, 0x4000
        loop    3b

        # Above 64 KB there is no RAM: this must not change address 1234h
        mov     bx, 0x1000
        mov     es, bx
        mov     byte ptr es:[0x1234], 0xFF
        mov     al, [0x1234]
        out     0x82, al

        # The 8259A, through INTR CS: set it up and read its mask back
        mov     al, 0x13
        out     0x20, al
        mov     al, 0x08
        out     0x21, al
        mov     al, 0x09
        out     0x21, al
        mov     al, 0xB5
        out     0x21, al
        in      al, 0x21
        out     0x83, al

        # One write to each of the other devices, and to ports with no device
        out     0x0F, al
        out     0x43, al
        out     0x61, al
        out     0xA0, al
        out     0xC0, al
        mov     dx, 0x3A0
        out     dx, al

        # Reads must not write to the registers
        in      al, 0x80
        in      al, 0xA0
        mov     al, 0xED
        out     0x84, al
4:      jmp     4b

        # Reset vector, FFFF0: jmp F000:start
        .org    0xFFF0
        .byte   0xEA
        .word   start, 0xF000

        .org    0x10000
