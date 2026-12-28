# Test program for sb7_tb.sv
#
# A 64 KB ROM image for segment F000, split over the six sockets. The testbench
# checks every ROM read against this image, and compares the writes to port E0h
# with a list, so keep the two in step.

.code16
.intel_syntax noprefix

        # Fill the sockets of XU28 to XU32 with a pattern that has no repeats
        # between addresses one bit apart
        .set    i, 0
        .rept   0xE000
        .byte   (i * 7 + (i >> 8) * 29 + (i >> 13) * 3) & 0xFF
        .set    i, i + 1
        .endr

start:
        cli
        cld
        xor     ax, ax
        mov     ds, ax

        # Every ROM: its first byte, last byte, and each address line alone
        mov     bx, 0x4000
1:      mov     al, cs:[bx]
        mov     al, cs:[bx+0x1FFF]
        mov     si, 1
2:      mov     al, cs:[bx+si]
        shl     si, 1
        cmp     si, 0x2000
        jne     2b
        add     bx, si
        jnz     1b
        mov     al, 0xA1
        out     0xE0, al

        # RAM, on the system data bus
        mov     word ptr [0x1234], 0x5AC3
        mov     ax, [0x1234]
        out     0xE0, al
        mov     al, ah
        out     0xE0, al

        # The 8237A, on the peripheral data bus: write, then read back
        out     0x0D, al
        mov     al, 0x96
        out     0x02, al
        mov     al, 0x3C
        out     0x02, al
        in      al, 0x02
        out     0xE0, al
        in      al, 0x02
        out     0xE0, al

        # Ports with A9 = 1 are on the system data bus, those with A9 = 0 are not
        mov     dx, 0x300
        in      al, dx
        out     0xE0, al
        in      al, 0x60
        out     0xE0, al

        # Channel 0: refresh. Channel 2: device to memory, 4 bytes at 112FEh.
        # Channel 3: memory to device, from ROM at FE000h
        mov     al, 0x05
        out     0x83, al
        mov     al, 0x01
        out     0x81, al
        mov     al, 0x0F
        out     0x82, al
        out     0x0C, al
        mov     al, 0xFF
        out     0x01, al
        out     0x01, al
        mov     al, 0xFE
        out     0x04, al
        mov     al, 0x12
        out     0x04, al
        mov     al, 0x03
        out     0x05, al
        mov     al, 0x00
        out     0x05, al
        out     0x06, al
        mov     al, 0xE0
        out     0x06, al
        mov     al, 0x03
        out     0x07, al
        mov     al, 0x00
        out     0x07, al
        mov     al, 0x58
        out     0x0B, al
        mov     al, 0x46
        out     0x0B, al
        mov     al, 0x4B
        out     0x0B, al
        mov     al, 0x00
        out     0x08, al
        out     0x0F, al
        mov     al, 0xA2
        out     0xE0, al
3:      jmp     3b

        # Reset vector, FFFF0: jmp F000:start
        .org    0xFFF0
        .byte   0xEA
        .word   start, 0xF000

        .org    0x10000
