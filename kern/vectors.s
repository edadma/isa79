; vectors.s -- the three fixed entry points of the 48000, and the way back to the interrupted program.
;
; The processor knows three addresses in the kernel and nothing else about it:
;
;   0x8000_0000  reset            where the chip starts after power-up
;   0x8000_0040  user TLB refill  a user-mode access found no translation in the TLB
;   0x8000_0080  general          every other exception: system calls, interrupts, faults, and a
;                                 TLB miss taken while the kernel itself was running
;
; These addresses are in the kernel's "unmapped window" (0x8000_0000 - 0x80FF_FFFF), where virtual
; address 0x8000_0000 + k is physical byte k and no TLB lookup happens, so code here can never take
; a TLB miss itself. This file is linked first (section .vectors), so its bytes sit at physical 0.
;
; What the hardware does on an exception (docs/isa.md, "What entry does") is deliberately little:
; it copies the PC into EPC, pushes the three-level STATUS stack one step (the interrupted mode,
; interrupt-enable and condition flags move down a level and the new current level is "supervisor,
; interrupts off"), writes CAUSE (and BADVADDR / ENTRYHI for an address fault), and jumps. It saves
; NO general register and writes nothing to memory. Everything else is the software's job, and that
; job is this file.
;
; ERET is the way back: it pops the STATUS stack (so the interrupted mode, interrupt enable and flags
; come back exactly as they were) and jumps to EPC.

        .globl boot, trap_table     ; defined in boot.s and trap.s
        .section .vectors, text

; ---------------------------------------------------------------------------------------------
; Reset, at 0x8000_0000. The chip starts here in supervisor mode with interrupts masked; the boot
; code (boot.s) is too long to fit in the 64 bytes before the refill vector, so jump to it.
; ---------------------------------------------------------------------------------------------
reset:  J    boot                   ; go to the boot code in boot.s

; ---------------------------------------------------------------------------------------------
; The user TLB refill handler, at 0x8000_0040: the hot path of virtual memory.
;
; The TLB is a 32-entry cache of translations (virtual page -> physical frame). When a user program
; touches a page the TLB does not hold, the chip stops that instruction before it changes anything
; and comes here. The handler looks the page up in the process's page table, writes the entry into
; the TLB, and returns with ERET -- which re-runs the instruction, which now finds its translation.
; The user program never knows it happened.
;
; The page table is two levels (boot.s builds it):
;
;   virtual address:  | root index (31:22) | leaf index (21:12) | offset in page (11:0) |
;
;   root table: 1,024 words, one per 4 MB of address space; each holds the (kernel-window) address
;               of a leaf table
;   leaf table: 1,024 words, one per 4 KB page; each is ready to copy into ENTRYLO: the physical
;               frame address with the V (valid) and W (writable) bits OR-ed in
;
; A root entry with nothing behind it points at a shared leaf of zeros, so the walk never has to
; test anything: it copies a zero entry (V = 0) into the TLB, the retried instruction finds an
; INVALID entry, and that exception goes to the general vector, where the kernel decides what the
; missing page means. That is what keeps this path free of branches.
;
; The rules this handler lives by:
;
; - It may not change anything the user program can see. The interrupted program's registers must
;   all hold their old values at ERET. (Its condition flags are safe without effort: the exception
;   pushed them down the STATUS stack and ERET pops them back.)
; - It has no free register at all on entry. It makes two:
;     * XSR r15, SCRATCH swaps the user's stack pointer with the kernel's. SCRATCH, a system
;       register only the kernel can touch, holds the top of this process's kernel stack while user
;       code runs; and the process's root page table sits directly above that point (boot.s), so the
;       same value is the root table's address. r15 is now the kernel's.
;     * XSR r1, ENTRYLO parks the user's r1 in ENTRYLO, the register TLBWR copies into the TLB.
;       Nothing else needs ENTRYLO now, and the final XSR swaps the user's r1 back out of it and
;       the new TLB entry into it, in one instruction.
;   r2 is saved in the word just below the kernel stack top. Interrupts are off, so nothing else can
;   be using that word.
; - The hardware has already written the faulting page number into ENTRYHI (with the current
;   address-space ID below it), which is exactly the tag TLBWR needs, and is the address to walk.
; ---------------------------------------------------------------------------------------------
        .align 64
refill: XSR  r15, SCRATCH           ; r15 = this process's root table (= its kernel stack top); SCRATCH = the user's r15
        XSR  r1, ENTRYLO            ; park the user's r1 in ENTRYLO; r1 is now free
        SW   r2, [r15 - 4]          ; save the user's r2 just below the kernel stack top; r2 is free
        MFSR r2, ENTRYHI            ; r2 = the faulting page's address (bits 31:12) and the address space ID (bits 5:0)
        SRLI r1, r2, 22             ; r1 = bits 31:22 of the address: which root entry
        LW   r1, [r15 + r1*4]       ; r1 = root[index] = the address of the leaf table covering those 4 MB
        SLLI r2, 10                 ; shift bits 21:12 of the address to the top of r2 (bits 31:22) ...
        SRLI r2, 22                 ; ... and back down to the bottom: r2 = which leaf entry (0-1023)
        LW   r1, [r1 + r2*4]        ; r1 = leaf[index] = the page table entry, already in ENTRYLO's format
        XSR  r1, ENTRYLO            ; ENTRYLO = that entry; r1 = the user's r1 again
        TLBWR                       ; write ENTRYHI (page, ASID) and ENTRYLO (frame, V, W) into the slot RANDOM picks
        LW   r2, [r15 - 4]          ; the user's r2 again
        XSR  r15, SCRATCH           ; the user's r15 again; SCRATCH = the kernel stack top again, ready for the next trap
        ERET                        ; pop STATUS (back to user mode, flags as they were) and re-run the faulting instruction

; ---------------------------------------------------------------------------------------------
; The general exception handler, at 0x8000_0080.
;
; Everything that is not a user TLB miss arrives here, and CAUSE's low 5 bits say why. Unlike the
; refill path, these handlers do real work -- call subroutines, print, copy memory -- so the first
; job is to save every register of the interrupted program on the kernel stack, building a "trap
; frame", and the last job (trap_return) is to put them all back.
;
; Getting a stack. When the trap came from user mode, SCRATCH holds the kernel stack top, and
; XSR r15, SCRATCH both switches to it and keeps the user's r15 (in SCRATCH) for the frame. But a
; trap can also come from the kernel itself: the copyin of a system call touches a user page the
; TLB does not hold, which is a TLB miss in supervisor mode, and it comes here too. Then r15 is
; already the kernel's stack and must not be swapped away. So the kernel keeps SCRATCH = 0 for as
; long as it runs (the MTSR SCRATCH, r0 below), and the swapped-in value tells the two cases apart:
; 0 means "the kernel was running", and the kernel's own stack pointer is then waiting in SCRATCH.
;
; The trap frame, at r15 (and r13) while a handler runs, 64 bytes:
;
;   [frame +  0]  the interrupted r15 (the user's stack pointer, or the kernel's)
;   [frame +  4]  EPC: where to resume
;   [frame +  8]  r1      [frame + 12]  r2   ...   [frame + 60]  r14
;
; STATUS is NOT saved. The hardware's three-level STATUS stack holds the interrupted program's mode
; and flags; a nested TLB miss in copyin pushes one more level and its ERET pops it, so the level
; below is never disturbed. EPC is saved, because the nested exception overwrites EPC.
;
; Each handler is called as a subroutine with r13 = the frame and returns with RET. A system call's
; result goes into the frame's r1 slot; a handler that must resume elsewhere (a system call resumes
; after the SYSCALL) changes the frame's EPC slot.
; ---------------------------------------------------------------------------------------------
        .align 128
general:
        XSR  r15, SCRATCH           ; from user mode: r15 = kernel stack top, SCRATCH = the user's r15. From the kernel: r15 = 0
        CMPI r15, 0                 ; did the trap interrupt the kernel itself?
        BNE  1f                     ; no: r15 is the kernel stack top already
        MFSR r15, SCRATCH           ; yes: the kernel's own stack pointer was swapped into SCRATCH; take it back
1:      MOVEM -[r15], {r1-r14}      ; push r1-r14 of the interrupted program (r1 ends up lowest)
        MFSR r1, SCRATCH            ; r1 = the interrupted r15 (user stack pointer, or the kernel's)
        MFSR r2, EPC                ; r2 = where the interrupted program resumes
        MOVEM -[r15], {r1-r2}       ; push them: the frame is complete, r15 points at it
        MTSR SCRATCH, r0            ; SCRATCH = 0: "the kernel is running", for a trap taken from here on
        MV   r13, r15               ; r13 = the frame, for the handler (r13 is preserved by every subroutine)
        MFSR r1, CAUSE              ; r1 = why we are here
        ANDI r1, r1, 31             ; keep the exception code (bits 4:0)
        LA   r2, trap_table         ; r2 = the table of handlers, one word per code (trap.s)
        LW   r2, [r2 + r1*4]        ; r2 = the handler for this code
        JALR r14, [r2]              ; call it; it returns here
                                    ; fall through: back to the interrupted program

; trap_return: unwind the frame and resume the interrupted program. Every handler that returns at
; all comes back through here.
trap_return:
        MOVEM {r1-r2}, [r15]+       ; r1 = the interrupted r15, r2 = the resume address; pop them
        MTSR EPC, r2                ; ERET will jump there
        MFSR r2, STATUS             ; which mode are we going back to?
        ANDI r2, r2, 0x2000         ; bit 13 = S of the level below the current one: the interrupted mode
        BNE  2f                     ; supervisor: going back into the kernel (a nested trap)
        MTSR SCRATCH, r1            ; user: put the user's r15 in SCRATCH, to be swapped in last
        MOVEM {r1-r14}, [r15]+      ; restore r1-r14; r15 is back at the kernel stack top
        XSR  r15, SCRATCH           ; r15 = the user's stack pointer; SCRATCH = the kernel stack top for the next trap
        ERET                        ; pop STATUS (user mode, interrupts and flags as they were) and jump to EPC
2:      MOVEM {r1-r14}, [r15]+      ; restore r1-r14; r15 is back to the kernel's own stack pointer
        ERET                        ; pop STATUS (still supervisor) and resume the kernel; SCRATCH stays 0
