; badbuf.s -- a system call handed a buffer on a page that is not there.
;
; 0x1000_0000 is a user address, so the kernel's range check lets it through, but nothing is mapped
; there. copyin's first load misses in the TLB (in supervisor mode); the kernel's refill finds the
; zero leaf and writes an invalid entry; the load runs again and finds the page not present -- a
; fault the kernel takes on the user's behalf. The process is killed with status 128 + 2.

        .globl _start

SYS_EXIT  .equ 0
SYS_WRITE .equ 3

        .section .utext, text
_start:
        LI   r1, SYS_WRITE                  ; write(1, 0x1000_0000, 4)
        LI   r2, 1
        LI   r3, 0x10000000
        LI   r4, 4
        SYSCALL
        LI   r2, 0                          ; never reached: exit(0)
        LI   r1, SYS_EXIT
        SYSCALL
