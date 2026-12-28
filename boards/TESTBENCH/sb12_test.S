# Test program for sb12_tb.sv
#
# A 64 KB ROM image for segment F000. The testbench has a card in each slot and
# compares the writes to port E0h with a list, so keep the two in step.
#
# The card in slot n has
#   n0000h      64 KB of memory
#   300h + 10h * n      a register that reads back inverted
#   301h + 10h * n      control: bit 0 IRQ level, bit 1 drive the IRQ line, bit 2 pull
#                       I/O CH CK low, bit 3 pull HRQ I/O CH low for a while,
#                       bits 4 and 5 like 0 and 1, for IRQ2 (slot 1 only)
# IRQ is line n + 2. Port 61h bit 5 = 0 turns the I/O CH CK latch on.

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
        mov     bx, 0x20                # INT 8 to INT F
        mov     ax, offset int8
1:      mov     [bx], ax
        mov     word ptr [bx+2], 0xF000
        add     ax, 4                   # each entry at int8 is 4 bytes
        add     bx, 4
        cmp     bx, 0x40
        jne     1b

        mov     al, 0x30                # I/O CH CK latch and parity check off
        out     0x61, al

        # Registers: write all, then read all
        mov     cx, 5
        mov     dx, 0x310
        mov     al, 0x51
2:      out     dx, al
        add     al, 0x13
        add     dx, 0x10
        loop    2b
        mov     cx, 5
        mov     dx, 0x310
        mov     ah, 0xAE                # inverted
3:      in      al, dx
        cmp     al, ah
        jne     bad
        sub     ah, 0x13
        add     dx, 0x10
        loop    3b
        mov     al, 0xA1
        out     0xE0, al

        # Memory: 1 KB on each card, copied from one card to the next
        mov     ax, 0x1000
        mov     es, ax
        xor     di, di
        mov     cx, 0x200
4:      mov     ax, di
        xchg    al, ah
        add     ax, di
        xor     ax, 0x5A3C
        stosw
        loop    4b
        mov     bx, 0x1000
5:      mov     ds, bx
        add     bx, 0x1000
        mov     es, bx
        xor     si, si
        xor     di, di
        mov     cx, 0x200
        rep     movsw
        cmp     bx, 0x5000
        jne     5b
        mov     ax, 0x1000
        mov     ds, ax
        xor     si, si
        xor     di, di
        mov     cx, 0x200
        repe    cmpsw
        jne     bad
        xor     ax, ax
        mov     ds, ax
        mov     al, 0xA2
        out     0xE0, al

        # An address with no card reads FF
        mov     ax, 0x6000
        mov     es, ax
        mov     al, es:[0]
        out     0xE0, al

        # Interrupts, as the BIOS sets up the 8259A. The lines that the cards release
        # are high from the start and must not interrupt.
        mov     al, 0x13
        out     0x20, al
        mov     al, 0x08
        out     0x21, al
        mov     al, 0x09
        out     0x21, al
        mov     al, 0x00
        out     0x21, al
        sti
        mov     cx, 100
6:      loop    6b
        mov     al, 0xA3
        out     0xE0, al

        mov     dx, 0x311               # IRQ2
        mov     al, 0x20
        out     dx, al
        mov     al, 0x30
        out     dx, al
        call    wait_a_bit
        mov     al, 0x00
        out     dx, al
        mov     cx, 5                   # IRQ3 to IRQ7
7:      push    cx
        mov     al, 0x02
        out     dx, al
        mov     al, 0x03
        out     dx, al
        call    wait_a_bit
        mov     al, 0x00
        out     dx, al
        call    wait_a_bit
        add     dx, 0x10
        pop     cx
        loop    7b
        cli

        # I/O CH CK from each card
        mov     al, 0x80
        out     0xA0, al
        mov     cx, 5
        mov     dx, 0x311
8:      mov     al, 0x10
        out     0x61, al
        mov     al, 0x04
        out     dx, al
        push    cx
        call    wait_a_bit
        pop     cx
        add     dx, 0x10
        loop    8b
        mov     al, 0x00
        out     0xA0, al

        # Hold request from each card
        mov     cx, 5
        mov     dx, 0x311
9:      mov     al, 0x08
        out     dx, al
        push    cx
        call    wait_a_bit
        pop     cx
        mov     al, 0x00
        out     dx, al
        add     dx, 0x10
        loop    9b
        mov     al, 0xA4
        out     0xE0, al

        # DMA, 4 bytes each: channel 1 card to RAM at 02000h, channel 2 card to the
        # memory on the card in slot 5, channel 3 from there to a card
        mov     word ptr [0x2002], 0
        mov     al, 0x00
        out     0x0D, al
        out     0x83, al
        mov     al, 0x05
        out     0x81, al
        out     0x82, al
        mov     al, 0x00
        out     0x0C, al
        out     0x02, al                # channel 1: 2000h
        mov     al, 0x20
        out     0x02, al
        # The low and high bytes go out in turn, one channel after the other
        mov     al, 0x00                # channels 2 and 3: 0100h
        out     0x04, al
        mov     al, 0x01
        out     0x04, al
        mov     al, 0x00
        out     0x06, al
        mov     al, 0x01
        out     0x06, al
        mov     al, 0x03                # 4 bytes
        out     0x03, al
        mov     al, 0x00
        out     0x03, al
        mov     al, 0x03
        out     0x05, al
        mov     al, 0x00
        out     0x05, al
        mov     al, 0x03
        out     0x07, al
        mov     al, 0x00
        out     0x07, al
        mov     al, 0x58
        out     0x0B, al
        mov     al, 0x45
        out     0x0B, al
        mov     al, 0x46
        out     0x0B, al
        mov     al, 0x4B
        out     0x0B, al
        mov     al, 0x00
        out     0x08, al
        out     0x0F, al
        mov     al, 0xA5
        out     0xE0, al

        # Channel 1 is last. Then show what the CPU finds in the two memories.
10:     cmp     byte ptr [0x2003], 0
        je      10b
        mov     si, 0x2000
        call    show
        mov     ax, 0x5000
        mov     ds, ax
        mov     si, 0x0100
        call    show
11:     jmp     11b

show:   mov     cx, 4
12:     lodsb
        out     0xE0, al
        loop    12b
        ret

bad:    mov     al, 0xEE
        out     0xE0, al
        hlt

wait_a_bit:
        mov     cx, 40
13:     loop    13b
        ret

nmi:    push    ax                      # release the card, then clear the latch
        mov     al, 0xBB
        out     0xE0, al
        mov     al, 0x00
        out     dx, al
        mov     al, 0x30
        out     0x61, al
        pop     ax
        iret

int8:   mov     bl, 0x08
        jmp     short interrupt
        mov     bl, 0x09
        jmp     short interrupt
        mov     bl, 0x0A
        jmp     short interrupt
        mov     bl, 0x0B
        jmp     short interrupt
        mov     bl, 0x0C
        jmp     short interrupt
        mov     bl, 0x0D
        jmp     short interrupt
        mov     bl, 0x0E
        jmp     short interrupt
        mov     bl, 0x0F
interrupt:
        push    ax
        mov     al, bl
        out     0xE0, al
        mov     al, 0x20
        out     0x20, al
        pop     ax
        iret

        # Reset vector, FFFF0: jmp F000:start
        .org    0xFFF0
        .byte   0xEA
        .word   start, 0xF000

        .org    0x10000
