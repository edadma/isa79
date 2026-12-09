; syscall.s -- system calls: how a user program asks the kernel to do something for it.
;
; A user program cannot touch devices, the TLB or the kernel's memory; the hardware stops it. What
; it can do is execute SYSCALL, which raises exception 9 and lands in the general vector with every
; register as the program left them. The convention (docs/spec.md, C ABI sketch, and the emulator's
; hosted ABI, docs/abi.md):
;
;   r1 = the call number, r2-r4 = the arguments; the result comes back in r1,
;   a negative result is -errno, and every other register is preserved.
;
; This kernel has three calls; the numbers are the hosted ABI's where it has them:
;
;   0   exit(status)          stop, with this exit status
;   3   write(fd, buf, n)     append n bytes at buf to the console (fd 1 or 2); answers n
;   12  ticks()               answers the number of clock interrupts so far
;
; Every other number answers -ENOSYS.

        .globl syscall_trap, ticks, console_write, halt

FRAME_EPC   .equ 4                          ; the frame's EPC slot
FRAME_R1    .equ 8                          ; the frame's r1 slot: the call number, and the result
FRAME_R2    .equ 12                         ; r2-r4: the arguments
FRAME_R3    .equ 16
FRAME_R4    .equ 20
NCALLS      .equ 13                         ; calls 0-12
WINDOW      .equ 0x80000000                 ; user addresses are below this
EBADF       .equ 9                          ; not an open file descriptor
EFAULT      .equ 14                         ; a bad address
ENOSYS      .equ 38                         ; no such system call

        .text
; ---------------------------------------------------------------------------------------------
; syscall_trap: called from the general vector with r13 = the trap frame. Moves the user's r2-r4
; into r1-r3 (so each call is an ordinary subroutine taking C-style arguments), calls the routine
; the table names, and stores what it answers in the frame's r1 slot, which trap_return loads into
; the user's r1.
;
; EPC names the SYSCALL itself; ERET would run it again, for ever. So the return address is moved
; on by 4, the length of SYSCALL (it has no 16-bit form): the "return to a different instruction"
; that every system call needs.
; ---------------------------------------------------------------------------------------------
syscall_trap:
        SW   r14, -[r15]                    ; save the return address: this routine calls another
        LW   r1, [r13 + FRAME_EPC]          ; r1 = the address of the SYSCALL
        ADDI r1, 4                          ; the instruction after it
        SW   r1, [r13 + FRAME_EPC]          ; is where the program resumes
        LW   r4, [r13 + FRAME_R1]           ; r4 = the call number
        CMPI r4, NCALLS                     ; a number in the table? (unsigned: a negative one is huge)
        BHS  1f                             ; no
        LA   r5, sys_table
        LW   r5, [r5 + r4*4]                ; r5 = the routine for this call
        LW   r1, [r13 + FRAME_R2]           ; its arguments: the user's r2, r3, r4
        LW   r2, [r13 + FRAME_R3]
        LW   r3, [r13 + FRAME_R4]
        JALR r14, [r5]                      ; call it; r1 = its answer
        SW   r1, [r13 + FRAME_R1]           ; the user's r1 = the answer
        LW   r14, [r15]+                    ; the return address back
        RET                                 ; to trap_return, and on to the user program
1:      LI   r1, -ENOSYS                    ; no such call
        SW   r1, [r13 + FRAME_R1]
        LW   r14, [r15]+
        RET

        .rodata
        .align 4
sys_table:
        .word sys_exit                      ;  0 exit
        .word sys_nosys                     ;  1 abort (hosted only)
        .word sys_nosys                     ;  2 read
        .word sys_write                     ;  3 write
        .word sys_nosys, sys_nosys, sys_nosys, sys_nosys  ; 4-7 open, close, lseek, isatty
        .word sys_nosys, sys_nosys, sys_nosys, sys_nosys  ; 8-11 unlink, rename, time, clock
        .word sys_ticks                     ; 12 ticks

        .text
; sys_nosys: a number the hosted ABI has but this kernel does not implement.
sys_nosys:
        LI   r1, -ENOSYS
        RET

; sys_exit(r1 = status): the process is done. With one process, the machine is too.
sys_exit:
        J    halt                           ; halt with r1 = the status (console.s)

; sys_ticks(): r1 = clock interrupts so far.
sys_ticks:
        LW   r1, [ticks]
        RET

; ---------------------------------------------------------------------------------------------
; sys_write(r1 = fd, r2 = user buffer, r3 = n): append n bytes to the console.
;
; The buffer is a USER address, and the kernel must not trust it. A user program could pass a
; kernel address (0x8000_0000 and up) and have the kernel copy its own secrets out; the kernel can
; read there and the hardware would not stop it, so the check is here: the whole buffer must lie
; below 0x8000_0000, without wrapping around. Then copyin does the copy -- and the user pages it
; reads may not be in the TLB, so copyin takes TLB misses in supervisor mode (trap.s, kmiss_trap).
; ---------------------------------------------------------------------------------------------
sys_write:
        SW   r14, -[r15]                    ; save the return address: this routine calls another
        CMPI r1, 1                          ; fd 1 (standard output)?
        BEQ  1f
        CMPI r1, 2                          ; fd 2 (standard error)?
        BEQ  1f
        LI   r1, -EBADF                     ; neither: not an open file
        J    9f
1:      ADD  r4, r2, r3                     ; r4 = just past the buffer
        BLO  8f                             ; C = 1, the addition carried: the buffer wraps around the top (BLO is "branch if C")
        LI   r5, WINDOW
        CMP  r4, r5                         ; does it end beyond the last user address?
        BHI  8f                             ; yes: refuse it
        MV   r1, r2                         ; r1 = user buffer
        MV   r2, r3                         ; r2 = n
        CALL console_write                  ; copy it in; r1 = bytes written
        J    9f
8:      LI   r1, -EFAULT                    ; a bad address
9:      LW   r14, [r15]+                    ; the return address back
        RET
