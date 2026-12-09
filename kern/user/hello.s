; hello.s -- a user program that makes system calls.
;
; It writes "hello, world" to the console from a buffer on a page it has never touched, so the
; kernel's copyin takes a TLB miss in supervisor mode while handling the write. It checks that the
; call answered the byte count and left its other registers and its condition flags alone, asks
; for the clock three times (the simplest round trip into the kernel and back), and exits with 7.
; Any check that fails exits with its own status instead.

        .globl _start

SYS_EXIT  .equ 0
SYS_WRITE .equ 3
SYS_TICKS .equ 12

        .section .utext, text
_start:
        LI   r10, 1234                      ; a value the kernel must not change
        LI   r2, 1                          ; write(fd 1,
        LI   r3, msg                        ;       msg,
        LI   r4, msg_end - msg              ;       its length)
        LI   r1, SYS_WRITE
        LI   r9, -1
        TST  r9                             ; N = 1: a flag the system call must not disturb
        SYSCALL
        BPL  bad_flags                      ; N must still be 1
        CMPI r1, msg_end - msg              ; every byte written?
        BNE  bad_count
        CMPI r10, 1234                      ; r10 untouched?
        BNE  bad_regs
        LI   r1, SYS_TICKS                  ; three round trips that do almost nothing
        SYSCALL
        LI   r1, SYS_TICKS
        SYSCALL
        LI   r1, SYS_TICKS
        SYSCALL
        LI   r2, 7                          ; exit(7)
        LI   r1, SYS_EXIT
        SYSCALL
bad_flags:
        LI   r2, 1                          ; exit(1): the flags changed
        LI   r1, SYS_EXIT
        SYSCALL
bad_count:
        LI   r2, 2                          ; exit(2): the wrong count
        LI   r1, SYS_EXIT
        SYSCALL
bad_regs:
        LI   r2, 3                          ; exit(3): a register changed
        LI   r1, SYS_EXIT
        SYSCALL

        .section .udata, data
msg:    .ascii "hello, world\n"
msg_end:
