# Test program for sb6_tb.sv
#
# A 64 KB ROM image for segment F000. It reports by writing to ports E0h-EFh and
# waits for the testbench by polling port 60h, so keep the two in step.

.code16
.intel_syntax noprefix

.macro  outb port, value
        mov     al, \value
        out     \port, al
.endm

.macro  sync step                       # report a step, wait for the go-ahead
        outb    0xE0, \step
1:      in      al, 0x60
        cmp     al, \step
        jne     1b
.endm

.macro  out16 port, value               # low byte, then high byte
        outb    \port, (\value & 0xFF)
        outb    \port, (\value >> 8)
.endm

.macro  expect16 port, value
        in      al, \port
        mov     ah, al
        in      al, \port
        xchg    al, ah
        cmp     ax, \value
        je      1f
        out     0xEF, al
1:
.endm

start:
        cli
        xor     ax, ax
        mov     ds, ax
        mov     ss, ax
        mov     sp, 0x400

        xor     dx, dx                  # pass counter

        # Page registers: a different value for each
        outb    0x80, 0x0C
        outb    0x81, 0x01              # channel 2
        outb    0x82, 0x02              # channel 3
        outb    0x83, 0x05              # channels 0 and 1

        outb    0x0D, 0                 # master clear
        out16   0x00, 0x0000            # channel 0: refresh, as the BIOS sets it
        out16   0x01, 0xFFFF
        out16   0x02, 0x9ABC            # channel 1: device to memory, 5 bytes
        out16   0x03, 0x0004
        out16   0x04, 0x12FC            # channel 2: device to memory, 8 bytes,
        out16   0x05, 0x0007            #   crosses into address 1300h
        out16   0x06, 0x12FE            # channel 3: memory to device, 4 bytes
        out16   0x07, 0x0003

        # Read back all but the refresh channel
        expect16 0x02, 0x9ABC
        expect16 0x03, 0x0004
        expect16 0x04, 0x12FC
        expect16 0x05, 0x0007
        expect16 0x06, 0x12FE
        expect16 0x07, 0x0003

        outb    0x0B, 0x58              # single, read, autoinitialize, channel 0
        outb    0x0B, 0x45              # single, write, channel 1
        outb    0x0B, 0x46              # single, write, channel 2
        outb    0x0B, 0x4B              # single, read, channel 3
        outb    0x08, 0x00              # command: all defaults
        sync    1

        outb    0x0A, 0x02              # unmask channel 2
        call    work
        sync    2
        in      al, 0x08                # status: channel 2 reached its end
        out     0xE2, al

        outb    0x0A, 0x03              # unmask channel 3
        call    work
        sync    3
        outb    0x0A, 0x01              # unmask channel 1
        call    work
        sync    4
        in      al, 0x08
        out     0xE2, al

        outb    0x0A, 0x00              # unmask channel 0: refresh
2:      call    work
        jmp     2b

# Memory work that DMA must not disturb. EFh reports an error, E1h one pass.
work:
        mov     cx, 16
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
        inc     dx
        out     0xE1, al
        ret
4:      out     0xEF, al
        ret

        # Reset vector, FFFF0: jmp F000:0000
        .org    0xFFF0
        .byte   0xEA
        .word   start, 0xF000

        .org    0x10000
