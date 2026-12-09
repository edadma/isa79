; console.s -- the kernel's console, copying from user memory, and stopping the machine.
;
; The console. The emulator's bare mode has no output device: nothing a bare kernel stores or loads
; reaches the host's terminal (docs/abi.md, "Bare mode"). So the console is a 4 KB buffer in kernel
; memory, `console`, with its length in `console_len`; whoever runs the machine reads it out of
; memory afterwards (the kcheck tests do). On a real board, putc would write the byte to a UART's
; data register instead -- one store into the unmapped window, where the device's registers sit.
;
; Stopping. With one process, "the process exited" means "the machine has nothing more to do".
; halt masks every interrupt and executes WAIT. With no interrupt able to end the WAIT the
; emulator stops and reports r1's low byte as the exit status -- the way a bare program says how it
; ended.

        .globl console, console_len, console_write, copyin
        .globl putc, puts, puthex, halt, panic

CONSOLE_SIZE .equ 4096                      ; bytes the console holds; later writes are dropped
MASK_ALL     .equ 7 << 21                   ; STATUS bits 23:21: interrupt mask 7, every level masked

        .text
; ---------------------------------------------------------------------------------------------
; console_write(r1 = user buffer, r2 = n): copy n bytes from user memory onto the console, fewer
; if it is nearly full. r1 = the number of bytes written. The caller (sys_write) has checked that
; the buffer lies in user space. Changes r1-r7.
; ---------------------------------------------------------------------------------------------
console_write:
        SW   r14, -[r15]                    ; save the return address: this routine calls copyin
        LW   r5, [console_len]              ; r5 = bytes already on the console
        LI   r6, CONSOLE_SIZE
        SUB  r6, r5                         ; r6 = room left
        CMP  r2, r6                         ; more than fits?
        BLS  1f                             ; no
        MV   r2, r6                         ; yes: write only what fits
1:      MV   r6, r2                         ; r6 = n, kept for the answer
        MV   r3, r2                         ; copyin(r1 = destination, r2 = user source, r3 = n)
        MV   r2, r1                         ; r2 = the user buffer
        LA   r1, console
        ADD  r1, r5                         ; r1 = the first free byte of the console
        CALL copyin                         ; copy (may take TLB misses on the user buffer)
        ADD  r5, r6                         ; the console grew by n
        SW   r5, [console_len]
        MV   r1, r6                         ; answer n
        LW   r14, [r15]+                    ; the return address back
        RET

; ---------------------------------------------------------------------------------------------
; copyin(r1 = kernel destination, r2 = user source, r3 = n): copy n bytes from a user address.
; Changes r1-r4.
;
; This is where the kernel touches user memory. The user's pages stay mapped while the kernel runs
; (the TLB matches them under the current ASID in supervisor mode too), so an ordinary load reads
; them. If the TLB does not hold the page, the load raises a TLB miss -- in supervisor mode, so it
; goes to the general vector, not the refill vector (vectors.s): kmiss_trap refills the entry and
; ERET runs this LBU again. The load changed nothing when it faulted (not even r2's increment), so
; running it again is exactly right. That nested exception arrives while the system call's own
; handler has NOT saved STATUS: the three-level STATUS stack holds user -> kernel -> kernel, and
; the nested ERET pops only the top level.
; ---------------------------------------------------------------------------------------------
copyin:
        CMPI r3, 0                          ; nothing to copy?
        BEQ  2f                             ; (DBNZ with 0 would loop 2^32 times)
1:      LBU  r4, [r2]+                      ; a byte from user memory; step the source
        SB   r4, [r1]+                      ; into the kernel's buffer; step the destination
        DBNZ r3, 1b                         ; n times (the loop runs from the instruction queue)
2:      RET

; ---------------------------------------------------------------------------------------------
; putc(r1 = a byte): append it to the console, or drop it when the console is full. Changes r5, r6.
; ---------------------------------------------------------------------------------------------
putc:
        LW   r5, [console_len]              ; r5 = bytes on the console
        LI   r6, CONSOLE_SIZE
        CMP  r5, r6                         ; full?
        BHS  1f                             ; yes: drop the byte
        LA   r6, console
        ADD  r6, r5                         ; r6 = the first free byte
        SB   r1, [r6]                       ; store the byte there
        ADDI r5, 1                          ; one more byte on the console
        SW   r5, [console_len]
1:      RET

; ---------------------------------------------------------------------------------------------
; puts(r1 = kernel address of a NUL-terminated string): put each byte. Changes r1, r2, r5, r6.
; ---------------------------------------------------------------------------------------------
puts:
        SW   r14, -[r15]                    ; save the return address: this routine calls putc
        MV   r2, r1                         ; r2 = the next byte's address
1:      LBU  r1, [r2]+                      ; r1 = the byte; step past it (sets Z when it is 0)
        BEQ  2f                             ; the NUL: done
        CALL putc
        J    1b
2:      LW   r14, [r15]+                    ; the return address back
        RET

; ---------------------------------------------------------------------------------------------
; puthex(r1 = a word): put it as 8 hex digits. Changes r1-r6.
; ---------------------------------------------------------------------------------------------
puthex:
        SW   r14, -[r15]                    ; save the return address: this routine calls putc
        MV   r2, r1                         ; r2 = the digits still to print, highest first
        LI   r3, 8                          ; r3 = digits to go
1:      SRLI r1, r2, 28                     ; r1 = the top 4 bits
        LA   r4, hex_digits
        ADD  r4, r1                         ; r4 = the character for them
        LBU  r1, [r4]
        CALL putc
        SLLI r2, 4                          ; the next 4 bits to the top
        DBNZ r3, 1b                         ; 8 times
        LW   r14, [r15]+                    ; the return address back
        RET

; ---------------------------------------------------------------------------------------------
; halt(r1 = exit status): stop the machine for good. Never returns.
; ---------------------------------------------------------------------------------------------
halt:
        MFSR r3, STATUS
        LI   r2, MASK_ALL
        OR   r3, r2                         ; mask every interrupt level ...
        MTSR STATUS, r3                     ; ... so none can end the WAIT
1:      WAIT                                ; the emulator stops here and reports r1's low byte
        J    1b                             ; (a level-7 NMI ignores the mask: wait again)

; ---------------------------------------------------------------------------------------------
; panic(r1 = message): the kernel found itself in a state it cannot continue from. Print
; "panic: <message>" and halt with status 255.
; ---------------------------------------------------------------------------------------------
panic:
        MV   r9, r1                         ; keep the message
        LA   r1, msg_panic                  ; "panic: "
        CALL puts
        MV   r1, r9                         ; the message
        CALL puts
        LI   r1, '\n'
        CALL putc
        LI   r1, 255
        J    halt

        .rodata
hex_digits: .ascii "0123456789ABCDEF"
msg_panic:  .asciz "panic: "

        .data
        .align 4
console_len: .word 0                        ; bytes on the console

        .bss
        .align 4
console: .space CONSOLE_SIZE                ; the console's bytes
