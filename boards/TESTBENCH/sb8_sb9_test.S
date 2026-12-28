# Test program for sb8_sb9_tb.sv
#
# A 64 KB ROM image for segment F000. The testbench checks every RAM read against
# its own copy, and compares the writes to port E0h with a list, so keep the two in
# step. Port 61h bit 4 = 0 turns the parity check on, port A0h bit 7 = 1 the NMI.
# A write to port E2h makes the testbench damage one bit in a RAM chip.

.code16
.arch i8086, jumps       # expand long conditional jumps, which the 8088 lacks
.intel_syntax noprefix

        .org    0xE000
start:
        cli
        cld
        xor     ax, ax
        mov     ds, ax
        mov     ss, ax
        mov     sp, 0x0400
        mov     word ptr [0x08], offset nmi
        mov     word ptr [0x0A], 0xF000

        mov     al, 0x10                # clear the parity error, then turn it on
        out     0x61, al
        mov     al, 0x00
        out     0x61, al
        mov     al, 0x80
        out     0xA0, al

        # A word every 62 bytes over the 64 KB, each made from its address. Write
        # them all before reading any.
        mov     bx, 0x0400
1:      call    pattern
        mov     [bx], ax
        add     bx, 62
        jnc     1b
        mov     bx, 0x0400
2:      call    pattern
        cmp     ax, [bx]
        jne     bad
        add     bx, 62
        jnc     2b
        mov     al, 0xA1
        out     0xE0, al

        # Each address line alone in banks 1 to 3
        mov     bx, 0x4000
        mov     al, 1
3:      mov     [bx], al
        mov     si, 1
4:      inc     al
        mov     [bx+si], al
        shl     si, 1
        cmp     si, 0x4000
        jne     4b
        inc     al
        add     bx, si
        jnz     3b
        mov     bx, 0x4000
        mov     al, 1
5:      cmp     [bx], al
        jne     bad
        mov     si, 1
6:      inc     al
        cmp     [bx+si], al
        jne     bad
        shl     si, 1
        cmp     si, 0x4000
        jne     6b
        inc     al
        add     bx, si
        jnz     5b
        mov     al, 0xA2
        out     0xE0, al

        # A damaged data bit gives an NMI, until the byte is written again
        mov     byte ptr [0x5678], 0x37
        mov     al, 1
        out     0xE2, al
        mov     al, [0x5678]
        nop
        nop
        nop
        nop
        out     0xE0, al
        mov     byte ptr [0x5678], 0x37
        mov     al, [0x5678]
        nop
        nop
        nop
        nop
        out     0xE0, al

        # A damaged parity bit too
        mov     byte ptr [0xDEF1], 0xC4
        mov     al, 2
        out     0xE2, al
        mov     al, [0xDEF1]
        nop
        nop
        nop
        nop
        out     0xE0, al

        # But not with the check off
        mov     al, 0x10
        out     0x61, al
        mov     al, [0xDEF1]
        nop
        nop
        nop
        nop
        out     0xE0, al
        mov     byte ptr [0xDEF1], 0xC4
        mov     al, 0x00
        out     0x61, al
        mov     al, [0xDEF1]
        nop
        nop
        nop
        nop
        out     0xE0, al

        # Channel 0: refresh. Channels 2 and 3: device to memory and back, 4 bytes
        # at BFFEh
        out     0x0D, al
        mov     al, 0x00
        out     0x81, al
        out     0x82, al
        out     0x83, al
        out     0x0C, al
        mov     al, 0xFF
        out     0x01, al
        out     0x01, al
        mov     al, 0xFE
        out     0x04, al
        mov     al, 0xBF
        out     0x04, al
        mov     al, 0x03
        out     0x05, al
        mov     al, 0x00
        out     0x05, al
        mov     al, 0xFE
        out     0x06, al
        mov     al, 0xBF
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
        mov     al, 0xA3
        out     0xE0, al
7:      jmp     7b

bad:    mov     al, 0xEE
        out     0xE0, al
        hlt

        # AX from BX, different for addresses that differ in one bit
pattern:
        mov     ax, bx
        xchg    al, ah
        add     ax, bx
        xor     ax, 0x5A3C
        ret

nmi:    push    ax
        mov     al, 0xBB
        out     0xE0, al
        mov     al, 0x10
        out     0x61, al
        mov     al, 0x00
        out     0x61, al
        pop     ax
        iret

        # Reset vector, FFFF0: jmp F000:start
        .org    0xFFF0
        .byte   0xEA
        .word   start, 0xF000

        .org    0x10000
