; readonly.s -- a user program that writes into its own code.
;
; The kernel maps the program's code without the W bit, so the TLB entry for it says "read-only"
; and a store there raises TLB modified (exception 3). A Unix uses the same exception for
; copy-on-write after fork; here the page really is read-only, and the program is killed: status 131.

        .globl _start

        .section .utext, text
_start:
        LI   r1, _start                     ; the address of this very code
        SW   r0, [r1]                       ; write over it: TLB modified
        LI   r2, 0                          ; never reached
        LI   r1, 0
        SYSCALL
