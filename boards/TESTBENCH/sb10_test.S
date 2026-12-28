# Test program for sb10_tb.sv
#
# A 64 KB ROM image for segment F000. It reports by writing to ports 80h to 8Fh,
# and the testbench compares those writes with the expected list, so keep the two in
# step. The testbench has a register at port 61h in place of the PPI on sheet 11:
#   bit 0 = TIM 2 GATE SPK, bit 1 = SPKR DATA, bit 3 = MOTOR OFF.

.code16
.intel_syntax noprefix

        .org    0xE000
start:
        cli
        xor     ax, ax
        mov     ds, ax
        mov     ss, ax
        mov     sp, 0x0400
        mov     al, 0x08
        out     0x61, al

        # Interrupt 8 (IRQ0) counts in DL
        mov     word ptr [0x20], offset timer
        mov     word ptr [0x22], 0xF000
        xor     dx, dx

        # 80h: the BIOS test of counter 1. Every bit of the count must go on (FF),
        # and then every bit off (00).
        mov     al, 0x54
        out     0x43, al
        mov     al, 0
        out     0x41, al
        mov     cx, 2000
        xor     bl, bl
1:      mov     al, 0x40
        out     0x43, al
        in      al, 0x41
        or      bl, al
        cmp     bl, 0xFF
        loopne  1b
        mov     al, bl
        out     0x80, al
        mov     al, bl
        out     0x41, al
        mov     cx, 2000
2:      mov     al, 0x40
        out     0x43, al
        in      al, 0x41
        and     bl, al
        loopnz  2b
        mov     al, bl
        out     0x80, al

        # Refresh every 18 timer clocks, as the BIOS sets it
        mov     al, 0x54
        out     0x43, al
        mov     al, 18
        out     0x41, al

        # Counter 2: a square wave of 40 clocks. 81h: its gate is off, so two
        # latched counts are the same.
        mov     al, 0xB6
        out     0x43, al
        mov     al, 40
        out     0x42, al
        mov     al, 0
        out     0x42, al
        call    latch2
        mov     bx, ax
        call    latch2
        sub     ax, bx
        out     0x81, al
        mov     al, ah
        out     0x81, al

        # The testbench watches the outputs while each of these is on:
        # gate; gate and speaker; the same with the motor on; all off
        mov     al, 0x09
        call    hold
        mov     al, 0x0B
        call    hold
        mov     al, 0x03
        call    hold
        mov     al, 0x08
        call    hold

        # 82h: port 43h cannot be read
        in      al, 0x43
        out     0x82, al

        # 83h: counter 0 in mode 3 interrupts, and stops when it is masked
        mov     al, 0x13
        out     0x20, al
        mov     al, 0x08
        out     0x21, al
        mov     al, 0x09
        out     0x21, al
        mov     al, 0xFE
        out     0x21, al
        mov     al, 0x36
        out     0x43, al
        mov     al, 0x2C                # 300
        out     0x40, al
        mov     al, 0x01
        out     0x40, al
        sti
        mov     cx, 0
3:      cmp     dl, 5
        loopne  3b
        cli
        mov     al, dl
        out     0x83, al

        mov     al, 0xED
        out     0x84, al
4:      jmp     4b

        # Counter 2, latched, in AX
latch2: mov     al, 0x80
        out     0x43, al
        in      al, 0x42
        mov     ah, al
        in      al, 0x42
        xchg    al, ah
        ret

hold:   out     0x61, al
        mov     cx, 100
5:      loop    5b
        ret

timer:  push    ax
        inc     dl
        mov     al, dl
        out     0x85, al
        mov     al, 0x20
        out     0x20, al
        pop     ax
        iret

        # Reset vector, FFFF0: jmp F000:start
        .org    0xFFF0
        .byte   0xEA
        .word   start, 0xF000

        .org    0x10000
