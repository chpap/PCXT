# Test program for sb3_tb.sv
#
# A 64 KB ROM image for segment F000. It reports its progress by writing to
# ports 80h-85h and 3A5Ch, and the testbench compares every I/O write with the expected
# list, so keep the two in step.

.code16
.intel_syntax noprefix

start:
        cli
        xor     ax, ax
        mov     ds, ax
        mov     ss, ax
        mov     sp, 0x400

        # Interrupt vectors: type 8 is IRQ0, type 2 is NMI
        mov     word ptr [0x20], offset irq0_handler
        mov     word ptr [0x22], 0xF000
        mov     word ptr [0x08], offset nmi_handler
        mov     word ptr [0x0A], 0xF000

        # 8259A as the BIOS sets it: edge triggered, single, vectors from 8,
        # buffered mode, 8086 mode. Then unmask IRQ0 only.
        mov     al, 0x13
        out     0x20, al
        mov     al, 0x08
        out     0x21, al
        mov     al, 0x09
        out     0x21, al
        mov     al, 0xFE
        out     0x21, al

        # 80h: the mask read back from the 8259A
        in      al, 0x21
        out     0x80, al

        # 81h, twice: both bytes of a word written to and read from RAM
        mov     ax, 0xA55A
        mov     [0x501], ax
        mov     bx, [0x501]
        mov     al, bh
        out     0x81, al
        mov     al, bl
        out     0x81, al

        # 82h: a byte read from an I/O port on the D bus. The testbench raises
        # IRQ0 when it sees this write, and NMI after IRQ0 is done.
        in      al, 0x61
        out     0x82, al

        xor     cx, cx
        sti
1:      cmp     cx, 2
        jne     1b
        cli

        # 83h: both interrupts returned here
        mov     al, 0x77
        out     0x83, al

        # Port 3A5Ch and address 5A3C7h: patterns that show swapped address lines
        mov     dx, 0x3A5C
        out     dx, al
        mov     bx, 0x5A00
        mov     es, bx
        mov     es:[0x03C7], al

        lock xchg [0x510], ax

        # Keep reading and writing for the wait and DMA checks
2:      mov     [0x512], al
        jmp     2b

irq0_handler:                           # 84h, then end of interrupt
        inc     cx
        mov     al, 0x33
        out     0x84, al
        mov     al, 0x20
        out     0x20, al
        iret

nmi_handler:                            # 85h
        inc     cx
        mov     al, 0x44
        out     0x85, al
        iret

        # Reset vector, FFFF0: jmp F000:0000
        .org    0xFFF0
        .byte   0xEA
        .word   start, 0xF000

        .org    0x10000
