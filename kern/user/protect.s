; protect.s -- a user program that reads the kernel's memory.
;
; Addresses from 0x8000_0000 up belong to the kernel; in user mode any access there is a protection
; fault (exception 5) before the TLB is even consulted. The kernel kills the program: status 133.

        .globl _start

        .section .utext, text
_start:
        LI   r1, 0x80001000                 ; an address inside the kernel
        LW   r2, [r1]                       ; read it: protection fault
        LI   r2, 0                          ; never reached
        LI   r1, 0
        SYSCALL
