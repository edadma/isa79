; boot.s -- from power-on to the first instruction of the user program.
;
; After reset the chip runs in supervisor mode at 0x8000_0000 with interrupts masked, an empty TLB,
; and no stack. Before a user program can run, the kernel has to give the program an address space
; and itself a place to land when the program traps:
;
;   1. a kernel stack (r15) for the boot code itself;
;   2. zeroed memory: the kernel's uninitialised data (.bss) and the user program's;
;   3. the process's page table: a root table whose 1,024 entries all point at a shared leaf of
;      zeros (nothing mapped), then leaf entries for the user's code (read-only), its data and bss
;      (writable) and a two-page stack just below 0x8000_0000 (writable);
;   4. SCRATCH = the kernel stack top, so the first trap has a stack (vectors.s);
;   5. ENTRYHI's address-space ID (ASID) = 1, so the TLB entries refills write belong to this
;      process;
;   6. EPC = the user's entry point and STATUS's "previous" level = user mode with interrupts on;
;      then ERET "returns" into the user program, exactly as a trap handler would.
;
; Memory, physical (the kernel sees physical byte k at virtual 0x8000_0000 + k):
;
;   0x00_0000  vectors.s: reset, refill (0x40), general (0x80)
;              kernel code, read-only data, data
;              kernel .bss, 4 KB aligned:
;                kstack     4 KB   the process's kernel stack, growing down from ...
;                proc_root  4 KB   ... the process's root page table: SCRATCH points here
;                zero_leaf  4 KB   the shared all-zero leaf table ("nothing mapped here")
;                pool      32 KB   pages handed out at boot: leaf tables and the user's stack
;                console    4 KB   the console buffer (console.s)
;   0x10_0000  the user program's code (.utext)          -> virtual 0x0040_0000, read-only
;   0x11_0000  the user program's data and bss (.udata, .ubss) -> virtual 0x0080_0000, writable
;
; kernel.map makes that layout; the linker gives the code below the symbols for it (__utext_start,
; __udata_phys, ...).

        .globl boot, proc_root, cur_root, zero_leaf
        .globl _start                       ; the user program's entry point (kern/user/*.s)

WINDOW          .equ 0x80000000             ; virtual address of physical 0 in the kernel window
PAGE            .equ 4096                   ; bytes in a page
PTE_V           .equ 4                      ; a page table entry's V bit: the mapping is valid
PTE_W           .equ 2                      ; its W bit: the page may be written
USER_ASID       .equ 1                      ; the address-space ID of the one user process
USER_STACK_TOP  .equ 0x80000000             ; the user stack grows down from the top of user space
USER_STACK_PAGES .equ 2                     ; pages of user stack mapped at boot
POOL_PAGES      .equ 8                      ; pages the boot code can hand out
; STATUS for the drop to user mode: three 7-bit levels (old 20:14, previous 13:7, current 6:0),
; each with S (supervisor) = 0x40 and IE (interrupts enabled) = 0x20; mask (23:21) = 0. ERET pops
; the "previous" level into "current", so this is user mode with interrupts on and every level
; unmasked. The current and old levels stay supervisor.
STATUS_TO_USER  .equ (0x40 << 14) | (0x20 << 7) | 0x40

        .text
boot:
; 1. A stack for the boot code: the kernel stack, which grows down from the root table.
        LA   r15, proc_root                 ; r15 = top of the kernel stack

; 2. Clear the kernel's .bss and the user's .bss. (The emulator's memory starts out zero, but real
;    memory does not, and the page tables must start empty.)
        LA   r1, __bss_start                ; r1 = first byte of the kernel's .bss
        LA   r2, __bss_end                  ; r2 = just past its last byte
        CALL zero_range                     ; zero it
        LI   r1, __ubss_start               ; r1 = the user's .bss, as the user sees it
        LI   r3, __udata_start              ; r3 = the start of the user's data region
        SUB  r1, r3                         ; r1 = how far into the data region the .bss starts
        LI   r3, __udata_phys + WINDOW      ; r3 = the data region in physical memory, seen through the kernel window
        ADD  r1, r3                         ; r1 = the user's .bss, where the kernel can reach it
        LI   r2, __ubss_end                 ; r2 = end of the user's .bss ...
        LI   r3, __ubss_start
        SUB  r2, r3                         ; ... minus its start = its size
        ADD  r2, r1                         ; r2 = the end, where the kernel can reach it
        CALL zero_range                     ; zero it

; 3a. Every root entry points at the zero leaf: nothing is mapped yet.
        LA   r1, proc_root                  ; r1 = &root[0]
        LA   r2, zero_leaf                  ; r2 = the zero leaf's address
        LI   r3, 1024                       ; r3 = entries to fill
1:      SW   r2, [r1]+                      ; root[i] = zero leaf; step to root[i+1]
        DBNZ r3, 1b                         ; 1,024 times

; 3b. The user's code: read-only (V without W), so a store into it faults.
        LI   r1, __utext_start              ; first virtual address
        LI   r2, __utext_end                ; just past the last
        LI   r3, __utext_phys               ; where those bytes are in physical memory
        LI   r4, PTE_V                      ; valid, not writable
        CALL map_range

; 3c. The user's data and bss: writable.
        LI   r1, __udata_start
        LI   r2, __ubss_end
        LI   r3, __udata_phys
        LI   r4, PTE_V | PTE_W              ; valid and writable
        CALL map_range

; 3d. The user's stack: USER_STACK_PAGES fresh zeroed pages just below USER_STACK_TOP. The page
;     below them stays unmapped, a guard: running off the stack faults instead of corrupting.
        LI   r9, USER_STACK_TOP - USER_STACK_PAGES * PAGE   ; r9 = the lowest stack page
        LI   r10, USER_STACK_PAGES          ; r10 = pages to map
2:      CALL page_alloc                     ; r7 = a zeroed page, as the kernel addresses it
        MV   r1, r9                         ; r1 = the virtual page
        ADDI r2, r9, PAGE                   ; r2 = just past it
        LI   r3, WINDOW
        SUB  r3, r7, r3                     ; r3 = the page's physical address
        LI   r4, PTE_V | PTE_W              ; valid and writable
        CALL map_range
        ADDI r9, r9, PAGE                   ; the next page up
        DBNZ r10, 2b                        ; until all are mapped

; 4. The kernel stack top for the first trap, and the root table for a TLB miss the kernel takes on
;    a user address (trap.s). They are the same address.
        LA   r1, proc_root                  ; r1 = the root table = the kernel stack top
        SW   r1, [cur_root]                 ; remember it for the kernel's own refills
        MTSR SCRATCH, r1                    ; the general and refill vectors swap this into r15

; 5. This process's address space ID. Refills copy ENTRYHI's ASID into every TLB entry they write,
;    and a lookup matches only entries of the current ASID.
        LI   r1, USER_ASID
        MTSR ENTRYHI, r1

; 6. Drop to user mode: ERET jumps to EPC and pops STATUS, as at the end of any trap.
        LI   r1, _start                     ; the user program's first instruction
        MTSR EPC, r1
        LI   r1, STATUS_TO_USER             ; previous level: user mode, interrupts enabled; mask 0
        MTSR STATUS, r1                     ; (interrupts stay off until ERET: the current level has IE = 0)
        LA   r15, zero_leaf                 ; r15 = 4 KB of zeros
        MOVEM {r1-r14}, [r15]               ; every user register starts at 0
        LI   r15, USER_STACK_TOP            ; the user's stack pointer
        ERET                                ; into user mode at _start

; ---------------------------------------------------------------------------------------------
; zero_range: store zero words from r1 up to (not including) r2. Changes r1.
; ---------------------------------------------------------------------------------------------
zero_range:
        CMP  r1, r2                         ; anything to clear?
        BHS  2f                             ; no
1:      SW   r0, [r1]+                      ; store a zero word and step past it
        CMP  r1, r2                         ; reached the end?
        BLO  1b                             ; no: again (a 3-instruction loop runs from the queue)
2:      RET

; ---------------------------------------------------------------------------------------------
; map_range: map the virtual pages covering r1 up to r2 onto consecutive physical pages from r3,
; with page bits r4 (PTE_V, PTE_W). A root entry that still points at the zero leaf gets a fresh
; leaf table from the pool first. Changes r1-r8.
; ---------------------------------------------------------------------------------------------
map_range:
        SW   r14, -[r15]                    ; save the return address: page_alloc is a call
        ANDI r1, r1, -PAGE                  ; round the start down to a page
        ADDI r2, r2, PAGE - 1
        ANDI r2, r2, -PAGE                  ; round the end up to a page
1:      CMP  r1, r2                         ; past the end?
        BHS  9f                             ; yes: done
        SRLI r5, r1, 22                     ; r5 = root index (address bits 31:22)
        SLLI r5, 2                          ; r5 = its byte offset in the root table
        LA   r6, proc_root
        ADD  r6, r5                         ; r6 = &root[index]
        LW   r7, [r6]                       ; r7 = the leaf table it points at
        LA   r8, zero_leaf
        CMP  r7, r8                         ; the shared zero leaf?
        BNE  2f                             ; no: this 4 MB already has a leaf of its own
        CALL page_alloc                     ; r7 = a fresh zeroed page for the leaf table
        SW   r7, [r6]                       ; root[index] = the new leaf
2:      SRLI r5, r1, 10                     ; r5 = address bits 31:10 ...
        ANDI r5, r5, 0xFFC                  ; ... keep 21:12, times 4: the leaf entry's byte offset
        ADD  r7, r5                         ; r7 = &leaf[index]
        OR   r8, r3, r4                     ; r8 = physical page | V | W: an ENTRYLO-format entry
        SW   r8, [r7]                       ; leaf[index] = the entry
        ADDI r1, r1, PAGE                   ; the next virtual page
        ADDI r3, r3, PAGE                   ; the next physical page
        J    1b
9:      LW   r14, [r15]+                    ; the return address back
        RET

; ---------------------------------------------------------------------------------------------
; page_alloc: r7 = the kernel address of a zeroed 4 KB page from the pool. Changes r8. A real
; kernel keeps a free list; this one only hands out pages at boot, and panics when they run out.
; ---------------------------------------------------------------------------------------------
page_alloc:
        LW   r7, [pool_next]                ; r7 = the next unused page
        LA   r8, pool_end
        CMP  r7, r8                         ; past the end of the pool?
        BHS  1f                             ; yes
        ADDI r8, r7, PAGE                   ; no: the page after it is the next unused one
        SW   r8, [pool_next]
        RET
1:      LA   r1, msg_no_pages               ; out of pages: a kernel bug
        J    panic

        .globl panic

        .rodata
msg_no_pages: .asciz "out of pages at boot"

        .data
cur_root:  .word 0                          ; the current process's root table (for trap.s)
pool_next: .word pool                       ; the pool's next unused page

        .bss
        .align 4096
kstack:    .space PAGE                      ; the kernel stack: grows down from proc_root
proc_root: .space PAGE                      ; the root page table: 1,024 words
zero_leaf: .space PAGE                      ; a leaf table of zeros, shared by every unmapped 4 MB
pool:      .space POOL_PAGES * PAGE         ; pages for leaf tables and the user stack
pool_end:
