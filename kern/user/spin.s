; spin.s -- a user program that spins while clock interrupts arrive.
;
; It burns time in a loop and asks the kernel how many clock ticks have gone by, until there have
; been 10, then exits with the count. Each tick interrupts it wherever it is -- usually mid-loop --
; and the kernel counts it and resumes it exactly where it was, so the program cannot tell except
; by asking.

        .globl _start

SYS_EXIT  .equ 0
SYS_TICKS .equ 12
WANTED    .equ 10

        .section .utext, text
_start:
1:      LI   r5, 50                         ; spin 50 times round ...
2:      ADDI r6, 1                          ; ... a loop that only counts
        DBNZ r5, 2b
        LI   r1, SYS_TICKS                  ; r1 = ticks so far
        SYSCALL
        CMPI r1, WANTED                     ; enough?
        BLT  1b                             ; not yet: spin again
        MV   r2, r1                         ; exit(ticks)
        LI   r1, SYS_EXIT
        SYSCALL
