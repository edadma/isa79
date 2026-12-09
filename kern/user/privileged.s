; privileged.s -- a user program that tries to take over the machine.
;
; Writing STATUS would let a program switch itself into supervisor mode, so MTSR (like every
; instruction that touches the system registers or the TLB) raises "privileged instruction"
; (exception 8) in user mode. The kernel kills the program: status 136.

        .globl _start

        .section .utext, text
_start:
        LI   r1, 0x40                       ; STATUS with S = 1: supervisor mode
        MTSR STATUS, r1                     ; privileged instruction
        LI   r2, 0                          ; never reached
        LI   r1, 0
        SYSCALL
