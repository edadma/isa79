; bars.s -- the Bitty ST's video, shown off: sixteen colour bars at 320 x 200, then a checkerboard in
; monochrome at 640 x 400 (docs/machine.md).
;
; Bare, from reset: no kernel. The general vector takes the vertical-blank interrupt (level 4),
; acknowledges it and counts frames in `frames`; the program waits on that count with WAIT, which
; costs a frame's clocks of idle time, as on the machine.
;
;   frames  1 - 29   the colour bars, mode 0, from screen A at physical 0x1_0000
;   frames 31 -      the checkerboard, mode 2, from screen B at physical 0x2_0000
;
; Build and run (from the repository root, after `sysl build .`):
;
;   asm/k48as demo/bars.s -o bars.k48o
;   ld/k48ld --bare -o bars.bin bars.k48o
;   emu/k48emu bars.bin --bare --snapshot-at 10:bars.png --snapshot-at 40:checks.png
;   display/k48display bars.bin

DEV     .equ 0x80FF0000         ; the device page, in the kernel window
VBASE   .equ 0x000              ; the screen base: VBASE_LO, and VBASE_HI above it
VMODE   .equ 0x004
VCTRL   .equ 0x006
VSTAT   .equ 0x008
SCREEN_A .equ 0x10000           ; physical
SCREEN_B .equ 0x20000
WINDOW  .equ 0x80000000         ; physical p is virtual WINDOW + p
SWITCH  .equ 30                 ; the frame the checkerboard is shown from

        .section .vectors, text
reset:  J    start

        .align 128
; The general vector: only the vertical blank is enabled, so every exception here is one. r1 and r2
; are saved in memory, since there is no stack; the flags come back with ERET.
general:
        SW   r1, [save]
        SW   r2, [save + 4]
        LI   r1, DEV
        LI   r2, 1
        SH   r2, [r1 + VSTAT]   ; acknowledge: the line drops
        LW   r2, [frames]
        ADDI r2, r2, 1
        SW   r2, [frames]
        LW   r1, [save]
        LW   r2, [save + 4]
        ERET

        .text
start:
        LI   r10, DEV
        LI   r1, SCREEN_A
        SW   r1, [r10 + VBASE]  ; one word sets both halves; latched at the next vertical blank
        SH   r0, [r10 + VMODE]  ; mode 0: 320 x 200, 4 bits a pixel

; Sixteen bars of 20 pixels, 10 bytes each: colour c fills its bytes with c in both nibbles, so a
; halfword of the bar is c * 0x1111 and a bar is five halfword stores.
        LI   r2, WINDOW + SCREEN_A
        LI   r3, 200            ; lines
        LI   r6, 0x1111
1:      LI   r4, 0              ; colour
2:      MUL  r5, r4, r6
        LI   r7, 5
3:      SH   r5, [r2]+
        DBNZ r7, 3b
        ADDI r4, r4, 1
        CMPI r4, 16
        BNE  2b
        DBNZ r3, 1b

; Interrupts on: the vertical blank enabled at the device, mask 0 and IE in STATUS (all three
; levels supervisor).
        LI   r1, 1
        SH   r1, [r10 + VCTRL]
        LI   r1, 0x40 | 0x20 | 0x40 << 7 | 0x40 << 14
        MTSR STATUS, r1

4:      WAIT
        LW   r1, [frames]
        CMPI r1, SWITCH
        BLO  4b

; The checkerboard: 8 x 8 squares, a byte a square's width. A line is 40 halfwords of 0xFF00 (the
; first byte clear: white, then black, as pixel x is bit x mod 8 and the leftmost pixels are the low
; byte) or of 0x00FF, swapping every 8 lines.
        LI   r2, WINDOW + SCREEN_B
        LI   r3, 400            ; lines
        LI   r5, 0xFF00
        LI   r8, 8              ; lines left in this band
5:      LI   r7, 40
6:      SH   r5, [r2]+
        DBNZ r7, 6b
        DBNZ r8, 7f
        XORI r5, r5, 0xFFFF     ; the next band starts with the other colour
        LI   r8, 8
7:      DBNZ r3, 5b

; Show it: the base takes effect at the next vertical blank, and the mode is changed just after it,
; so no frame shows screen B in mode 0 or screen A in mode 2.
        LI   r1, SCREEN_B
        SW   r1, [r10 + VBASE]
        WAIT
        LI   r1, 2
        SH   r1, [r10 + VMODE]  ; mode 2: 640 x 400, 1 bit a pixel, 71 Hz

8:      WAIT
        BRA  8b

        .data
        .align 4
frames: .word 0
save:   .word 0, 0
