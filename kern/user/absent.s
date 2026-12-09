; absent.s -- a user program that reads a page that is not there.
;
; Nothing is mapped at 0x1000_0000. The first load misses in the TLB; the refill handler walks the
; page table, lands in the shared zero leaf, and writes the zero entry (V = 0) into the TLB without
; looking at it. The load runs again, finds an entry with V = 0, and raises TLB invalid
; (exception 2) through the general vector, where the kernel sees a page that is not present. A
; paging kernel would read the page in from disk here; this one kills the program: status 130.

        .globl _start

        .section .utext, text
_start:
        LI   r1, 0x10000000                 ; an address nothing is mapped at
        LW   r2, [r1]                       ; read it: TLB miss, then TLB invalid
        LI   r2, 0                          ; never reached
        LI   r1, 0
        SYSCALL
