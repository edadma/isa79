; pages.s -- a user program that touches many pages, to drive the TLB refill path.
;
; The TLB holds 32 translations. This program writes one word into each of 64 pages of its .bss,
; then reads them all back: the first pass misses on every page, and the second misses again on
; each page whose entry the random replacement has thrown out since. Every miss goes through the
; refill vector and nothing else. Exits 0 when every word read back is the one written, else 1.

        .globl _start

SYS_EXIT .equ 0
NPAGES   .equ 64
PAGE     .equ 4096

        .section .utext, text
_start:
        LI   r2, pages                      ; r2 = the first page
        LI   r3, NPAGES                     ; r3 = pages to go
1:      SW   r3, [r2]                       ; write the countdown into the page's first word
        ADDI r2, r2, PAGE                   ; the next page
        DBNZ r3, 1b
        LI   r2, pages                      ; again, reading
        LI   r3, NPAGES
        LI   r4, 0                          ; r4 = 0 while every word matches
2:      LW   r5, [r2]                       ; the word written into this page
        CMP  r5, r3                         ; the right one?
        BEQ  3f
        LI   r4, 1                          ; no
3:      ADDI r2, r2, PAGE
        DBNZ r3, 2b
        MV   r2, r4                         ; exit(0 or 1)
        LI   r1, SYS_EXIT
        SYSCALL

        .section .ubss, bss
        .align 4096
pages:  .space NPAGES * PAGE
