; numbered.s -- system calls that carry their number in the instruction: SYSCALL #n.
;
; The hardware hands the kernel n in BADVADDR, and this kernel takes a nonzero n as the call
; number, ignoring r1. So each numbered call below is made with r1 holding a number the kernel does
; NOT have (99): if the kernel read r1, the answer would be -ENOSYS. The calls come in both lengths,
; 16 bits (the assembler's choice) and 32 bits (SYSCALL.W), and the kernel must resume after each
; one using CAUSE's L bit; a resume 2 bytes too early would run the second half of a 32-bit SYSCALL
; as an instruction, and 2 bytes too late would skip the LI after it. Exits 0 when every answer is
; right, else the number of the first wrong one.

        .globl _start

SYS_EXIT  .equ 0
SYS_WRITE .equ 3
SYS_TICKS .equ 12
ENOSYS    .equ 38

        .section .utext, text
_start:
        LI   r2, 1                          ; write(fd 1,
        LI   r3, msg                        ;       msg,
        LI   r4, msg_end - msg              ;       its length)
        LI   r1, 99                         ; a call number the kernel must not read
        SYSCALL #SYS_WRITE                  ; 16 bits: the number is in the instruction
        LI   r11, 1                         ; check 1: every byte written
        CMPI r1, msg_end - msg
        BNE  fail
        LI   r1, 99                         ; again, a number the kernel must not read
        SYSCALL.W #SYS_TICKS                ; 32 bits: the kernel must step over both halfwords
        LI   r11, 2                         ; check 2: ticks answered (0 or more), not -ENOSYS
        CMPI r1, 0
        BLT  fail
        LI   r1, SYS_TICKS                  ; the r1 way, in 32 bits: SYSCALL.W is SYSCALL #0
        SYSCALL.W
        LI   r11, 3                         ; check 3: ticks answered
        CMPI r1, 0
        BLT  fail
        SYSCALL #4095                       ; the largest number, which this kernel does not have
        LI   r11, 4                         ; check 4: refused
        CMPI r1, -ENOSYS
        BNE  fail
        LI   r11, 0                         ; every answer was right
fail:   MV   r2, r11                        ; exit(the failing check, or 0)
        LI   r1, SYS_EXIT
        SYSCALL

        .section .udata, data
msg:    .ascii "numbered\n"
msg_end:
