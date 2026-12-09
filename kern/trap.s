; trap.s -- what the general exception handler does for each exception code.
;
; vectors.s saves the interrupted program's registers in a trap frame, reads CAUSE, and calls the
; handler this file's trap_table names for the code, with r13 = the frame. Each handler here is an
; ordinary subroutine: it may use r1-r12 and r14 freely (the frame holds the interrupted program's
; values), must leave r13 and r15 as it found them, and returns with RET into trap_return.
;
; The codes (docs/isa.md, "Codes"):
;
;   0  interrupt            -> irq_trap: count a clock tick
;   1  TLB miss             -> kmiss_trap: only the kernel's own misses come here (a user-mode miss
;                              goes to the refill vector), i.e. copyin touching a user page
;   9  system call          -> syscall_trap (syscall.s)
;   everything else         -> fault_trap: report it, and kill the process
;
; The frame (vectors.s): [r13 + 0] interrupted r15, [r13 + 4] EPC, [r13 + 8] r1 ... [r13 + 60] r14.

        .globl trap_table, cur_root, ticks, syscall_trap
        .globl puts, puthex, putc, halt, panic

CLOCK_LEVEL     .equ 5                      ; the interrupt level the clock is wired to
FRAME_EPC       .equ 4                      ; the frame's EPC slot
WINDOW          .equ 0x80000000             ; the first kernel address; everything below is user space
ST_PREV_S       .equ 0x2000                 ; STATUS bit 13: S of the interrupted level

        .rodata
        .align 4
; The handler for each of the 32 exception codes. 14-31 are reserved: the chip never raises them.
trap_table:
        .word irq_trap                      ;  0 interrupt
        .word kmiss_trap                    ;  1 TLB miss (in supervisor mode)
        .word fault_trap                    ;  2 TLB invalid: page not present
        .word fault_trap                    ;  3 TLB modified: write to a read-only page
        .word fault_trap                    ;  4 misaligned access
        .word fault_trap                    ;  5 protection: user access to the kernel's addresses
        .word fault_trap                    ;  6 bus error
        .word fault_trap                    ;  7 illegal instruction
        .word fault_trap                    ;  8 privileged instruction in user mode
        .word syscall_trap                  ;  9 SYSCALL
        .word fault_trap                    ; 10 BREAK
        .word fault_trap                    ; 11 divide by zero
        .word fault_trap                    ; 12 trace
        .word fault_trap                    ; 13 coprocessor
        .word fault_trap, fault_trap, fault_trap, fault_trap, fault_trap, fault_trap  ; 14-19
        .word fault_trap, fault_trap, fault_trap, fault_trap, fault_trap, fault_trap  ; 20-25
        .word fault_trap, fault_trap, fault_trap, fault_trap, fault_trap, fault_trap  ; 26-31

        .text
; ---------------------------------------------------------------------------------------------
; irq_trap: an interrupt. The chip has seven interrupt levels; CAUSE bits 7:5 say which one this
; is. The clock is on level 5 and only counts ticks; any other level is counted as stray. Taking
; the interrupt already acknowledged it (the device dropped its line), so there is nothing to tell
; the device. A real Unix would also do its time-slice and callout bookkeeping here.
; ---------------------------------------------------------------------------------------------
irq_trap:
        MFSR r1, CAUSE                      ; r1 = why we are here
        SRLI r1, 5                          ; move the interrupt level down to bits 2:0 ...
        ANDI r1, r1, 7                      ; ... and keep only it
        CMPI r1, CLOCK_LEVEL                ; the clock?
        BNE  1f                             ; no
        LW   r1, [ticks]                    ; ticks = ticks + 1
        ADDI r1, 1
        SW   r1, [ticks]
        RET                                 ; back to trap_return
1:      LW   r1, [stray]                    ; stray = stray + 1
        ADDI r1, 1
        SW   r1, [stray]
        RET

; ---------------------------------------------------------------------------------------------
; kmiss_trap: a TLB miss while the KERNEL was running. The kernel's own code and data are in the
; unmapped window and never miss, so this is the kernel touching a user address -- copyin reading a
; system call's buffer from a page the TLB does not hold right now. The refill is the same walk the
; refill vector does, but here every register is already saved, so it can use any it likes. The
; ERET at the end (in trap_return) pops one level of the STATUS stack and resumes copyin's load;
; the level below it -- the user program that made the system call -- is untouched.
; ---------------------------------------------------------------------------------------------
kmiss_trap:
        LW   r2, [cur_root]                 ; r2 = the current process's root table
        MFSR r1, ENTRYHI                    ; r1 = the faulting page (31:12) and the ASID (5:0)
        SRLI r3, r1, 22                     ; r3 = the root index
        LW   r2, [r2 + r3*4]                ; r2 = the leaf table for those 4 MB
        SLLI r1, 10                         ; address bits 21:12 to the top (bits 31:22) ...
        SRLI r1, 22                         ; ... and down: r1 = the leaf index
        LW   r1, [r2 + r1*4]                ; r1 = the page table entry
        MTSR ENTRYLO, r1                    ; the entry to write
        TLBWR                               ; into a random TLB slot, tagged with ENTRYHI
        RET                                 ; back to trap_return, which re-runs copyin's load

; ---------------------------------------------------------------------------------------------
; fault_trap: any other exception. A fault in a user program kills it: the kernel prints what
; happened on the console and stops with status 128 + the exception code (a shell would see
; "killed by signal"). A fault the kernel takes on a USER address (a bad buffer handed to a system
; call, on a page that is not there) is the user's fault too and kills it the same way. Any other
; fault in the kernel is a kernel bug: panic.
;
; Uses r9 = the code, r10 = BADVADDR, r11 = 1 when the kernel was running; r9-r11 survive the
; console routines.
; ---------------------------------------------------------------------------------------------
fault_trap:
        MFSR r9, CAUSE                      ; r9 = the exception code ...
        ANDI r9, r9, 31                     ; ... bits 4:0 of CAUSE
        MFSR r10, BADVADDR                  ; r10 = the faulting address, for the codes that have one
        MFSR r11, STATUS                    ; which mode was interrupted?
        ANDI r11, r11, ST_PREV_S            ; S of the level below the current one
        BEQ  1f                             ; 0: user mode -- kill the process
        LI   r11, 1                         ; r11 = 1: the kernel was running
        CMPI r9, 1                          ; an address fault (codes 1-6)?
        BLO  9f                             ; no: a kernel bug
        CMPI r9, 6
        BHI  9f
        LI   r1, WINDOW
        CMP  r10, r1                        ; on a user address?
        BHS  9f                             ; no: the kernel faulted on its own address -- a bug
1:      LA   r1, msg_killed                 ; "killed: "
        CALL puts
        LA   r1, exc_names                  ; the name of the exception
        LW   r1, [r1 + r9*4]
        CALL puts
        LA   r1, msg_at_pc                  ; " at pc 0x"
        CALL puts
        LW   r1, [r13 + FRAME_EPC]          ; the address of the faulting instruction
        CALL puthex
        CMPI r9, 1                          ; codes 1-6 have a faulting address
        BLO  2f
        CMPI r9, 6
        BHI  2f
        LA   r1, msg_address                ; ", address 0x"
        CALL puts
        MV   r1, r10                        ; the address
        CALL puthex
2:      TST  r11                            ; in a system call?
        BEQ  3f
        LA   r1, msg_in_syscall             ; " in a system call"
        CALL puts
3:      LI   r1, '\n'
        CALL putc
        ADDI r1, r9, 128                    ; exit status 128 + the code
        J    halt                           ; the process is gone, and with it this machine's only work
9:      LA   r1, msg_kernel_fault           ; a fault in the kernel itself
        J    panic

        .rodata
msg_killed:       .asciz "killed: "
msg_at_pc:        .asciz " at pc 0x"
msg_address:      .asciz ", address 0x"
msg_in_syscall:   .asciz " in a system call"
msg_kernel_fault: .asciz "the kernel faulted"

; The name of each exception code, for the console.
        .align 4
exc_names:
        .word n_interrupt, n_miss, n_invalid, n_modified, n_misaligned, n_protection, n_bus
        .word n_illegal, n_privileged, n_syscall, n_break, n_divide, n_trace, n_cop
        .word n_reserved, n_reserved, n_reserved, n_reserved, n_reserved, n_reserved
        .word n_reserved, n_reserved, n_reserved, n_reserved, n_reserved, n_reserved
        .word n_reserved, n_reserved, n_reserved, n_reserved, n_reserved, n_reserved
n_interrupt:  .asciz "interrupt"
n_miss:       .asciz "TLB miss"
n_invalid:    .asciz "page not present"
n_modified:   .asciz "write to a read-only page"
n_misaligned: .asciz "misaligned access"
n_protection: .asciz "access to kernel space"
n_bus:        .asciz "bus error"
n_illegal:    .asciz "illegal instruction"
n_privileged: .asciz "privileged instruction"
n_syscall:    .asciz "system call"
n_break:      .asciz "breakpoint"
n_divide:     .asciz "divide by zero"
n_trace:      .asciz "trace"
n_cop:        .asciz "coprocessor instruction"
n_reserved:   .asciz "reserved exception"

        .data
ticks:  .word 0                             ; clock interrupts taken since boot
stray:  .word 0                             ; interrupts on any other level
