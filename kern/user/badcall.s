; badcall.s -- system calls the kernel must refuse without harm.
;
; Each call below is wrong in one way, and the kernel must answer the matching -errno instead of
; doing it: a file descriptor that is not open, a buffer in the kernel's address space (the kernel
; could read it, so it must check), a buffer that runs off the end of user space, and call numbers
; that do not exist. Exits 0 when every answer is right, else the number of the first wrong one.

        .globl _start

SYS_EXIT  .equ 0
SYS_WRITE .equ 3
EBADF     .equ 9
EFAULT    .equ 14
ENOSYS    .equ 38

        .section .utext, text
_start:
        LI   r1, SYS_WRITE                  ; write(5, msg, 1): fd 5 is not open
        LI   r2, 5
        LI   r3, msg
        LI   r4, 1
        SYSCALL
        LI   r11, 1                         ; check 1
        CMPI r1, -EBADF
        BNE  fail
        LI   r1, SYS_WRITE                  ; write(1, 0x8000_0000, 4): the kernel's memory
        LI   r2, 1
        LI   r3, 0x80000000
        LI   r4, 4
        SYSCALL
        LI   r11, 2                         ; check 2
        CMPI r1, -EFAULT
        BNE  fail
        LI   r1, SYS_WRITE                  ; write(1, 0x7FFF_FFF0, 32): runs past the top of user space
        LI   r2, 1
        LI   r3, 0x7FFFFFF0
        LI   r4, 32
        SYSCALL
        LI   r11, 3                         ; check 3
        CMPI r1, -EFAULT
        BNE  fail
        LI   r1, SYS_WRITE                  ; write(1, 0xFFFF_FFF0, 32): wraps around address 0
        LI   r2, 1
        LI   r3, 0xFFFFFFF0
        LI   r4, 32
        SYSCALL
        LI   r11, 4                         ; check 4
        CMPI r1, -EFAULT
        BNE  fail
        LI   r1, 99                         ; call 99: no such call
        SYSCALL
        LI   r11, 5                         ; check 5
        CMPI r1, -ENOSYS
        BNE  fail
        LI   r1, -1                         ; call -1: no such call either
        SYSCALL
        LI   r11, 6                         ; check 6
        CMPI r1, -ENOSYS
        BNE  fail
        LI   r11, 0                         ; every answer was right
fail:   MV   r2, r11                        ; exit(the failing check, or 0)
        LI   r1, SYS_EXIT
        SYSCALL

        .section .udata, data
msg:    .ascii "x"
