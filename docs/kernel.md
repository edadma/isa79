# The 48000 — a kernel's trap layer, walked through

`kern/` holds the lowest layer of a Unix-style kernel for the 48000, in assembly: what happens from
power-on until a user program runs, and every way control comes back into the kernel — a TLB miss,
a system call, an interrupt, a fault. This page explains it for a C programmer who has not written
a kernel or used this machine. The code itself is commented line by line; read the two together.

The point of the code is to measure what [spec.md](spec.md) claims about traps. The measured costs
are at the end, and in [timing.md](timing.md) § Kernel paths, measured.

## The files

| File | What it is |
| --- | --- |
| `kern/vectors.s` | The three entry points the chip knows (reset, user TLB refill, general exception) and the way back to the interrupted program (`trap_return`) |
| `kern/boot.s` | From reset to the first user instruction: clear memory, build the page table, drop to user mode |
| `kern/trap.s` | What the general handler does for each exception code: count a clock tick, refill a kernel TLB miss, kill a faulting program |
| `kern/syscall.s` | The system calls: `exit`, `write`, `ticks` |
| `kern/console.s` | The console buffer, `copyin`, printing, and halting the machine |
| `kern/kernel.map` | The memory map the linker places everything by |
| `kern/user/*.s` | Ten user programs, each driving one path |

The kernel and one user program are linked into one image: `k48ld -T kern/kernel.map` with the five
kernel objects and one user object. `k48emu --bare` runs it from reset. The `kcheck` member does the
same in-process for each user program (`kcheck/sh/sysl/isa79/kcheck/kernel.sysl`).

## Two kinds of code, two kinds of address

The 48000 runs code in one of two modes. **User mode** is for programs: they may not touch the
hardware's control registers, the TLB, or any address from 0x8000_0000 up. **Supervisor mode** is
for the kernel, which may do all of that. The only ways from user mode into the kernel are
exceptions: the program asks (SYSCALL), the hardware objects (a fault), or a device interrupts.

Addresses below 0x8000_0000 are **virtual**: each 4 KB page of them is translated to a physical
4 KB frame by the **TLB**, a 32-entry table in the chip. The TLB is only a cache; the full list of
translations is the **page table**, an ordinary data structure in memory that the kernel keeps. When
the TLB has no entry for a page, the chip raises an exception and the kernel copies the entry in
from the page table. Nothing in the hardware reads the page table: its format is the kernel's choice.

Addresses from 0x8000_0000 to 0x80FF_FFFF are the **kernel window**: virtual 0x8000_0000 + k is
physical byte k, with no TLB involved, and only supervisor mode may use them. The kernel's code, data
and page tables live there, so the kernel itself never takes a TLB miss — except when it reaches
into a user program's memory on purpose (`copyin`, below).

## Memory

```
 physical                                   virtual (kernel)        virtual (user)
 0x00_0000 +---------------------------+    0x8000_0000
           | reset vector       (0x00) |
           | refill vector      (0x40) |
           | general vector     (0x80) |
           | kernel code, rodata, data |
 0x00_1000 +---------------------------+    0x8000_1000
           | kstack     (4 KB)         |    kernel stack, grows down
 0x00_2000 +---------------------------+    0x8000_2000  <- SCRATCH while user code runs
           | proc_root  (4 KB)         |    root page table
 0x00_3000 +---------------------------+
           | zero_leaf  (4 KB)         |    leaf table of zeros
 0x00_4000 +---------------------------+
           | pool       (32 KB)        |    leaf tables, and the user     ----> 0x7FFF_E000
           |                           |    stack's two frames, mapped          |  stack  |
           |                           |    writable                            0x8000_0000
 0x00_C000 +---------------------------+
           | console    (4 KB)         |
           +---------------------------+
           .                           .
 0x10_0000 +---------------------------+                            0x0040_0000
           | user code (.utext)        |    mapped read-only  ----> |  code   |
 0x11_0000 +---------------------------+                            0x0080_0000
           | user data, bss            |    mapped writable   ----> |  data   |
           +---------------------------+                            |  bss    |
```

The exact kernel addresses depend on the size of the code; the order and the 4 KB alignment are
fixed by `boot.s`'s `.bss`. The user's sections are placed at their virtual addresses and stored at
the physical ones by `kernel.map`'s regions; the linker gives the kernel the physical addresses as
the symbols `__utext_phys` and `__udata_phys`.

## The page table

Two levels, as spec.md § Refill says. A 32-bit virtual address splits into three fields:

```
 31          22 21          12 11            0
| root index   | leaf index   | byte in page  |
```

- The **root table** is 1,024 words, one per 4 MB of address space. Each holds the address (in the
  kernel window) of a **leaf table**.
- A **leaf table** is 1,024 words, one per 4 KB page. Each holds exactly what the TLB's ENTRYLO
  register takes: the frame's physical address with the page bits OR-ed into the low bits — V
  (bit 2, the mapping is valid) and W (bit 1, the page may be written). An entry of 0 means "no
  page here".

So the translation of `va` is `leaf = root[va >> 22]; entry = leaf[(va >> 12) & 1023]`, and the
entry goes into the TLB as it is.

**Every root entry points at a leaf.** Where nothing is mapped, it points at `zero_leaf`, one shared
leaf of zeros. The refill handler therefore never has to ask "is there a leaf here?": it always
finds an entry, and for an unmapped page that entry is 0. Writing a 0 entry into the TLB is harmless
— its V bit is clear — and the retried instruction then raises a different exception, *TLB invalid*,
which goes to the general handler where the kernel decides what a missing page means. A test and a
branch saved on every refill.

The kernel keeps one more thing next to the page table: the **root table sits directly above the
kernel stack**, so one address — the kernel stack top — is also the root table's address. That is
what lets the refill handler find the table with no load at all (below).

## Boot

The chip starts at 0x8000_0000 in supervisor mode, interrupts masked, the TLB empty, every general
register undefined. `vectors.s` jumps to `boot` in `boot.s`, which:

1. **Points r15 at the kernel stack.** The boot code calls subroutines, which need a stack.
2. **Clears the kernel's `.bss` and the user's.** The page tables must start empty, and a C
   program expects its uninitialised globals to be 0. (The emulator's memory starts out zero; real
   memory does not.)
3. **Builds the page table.** Every root entry is set to `zero_leaf`. Then `map_range` maps the
   user's code read-only (V), its data and bss writable (V | W), and two fresh pages as its stack just
   below 0x8000_0000 (V | W). For each page, `map_range` finds the root entry; if it still points at
   `zero_leaf`, it takes a page from the pool for a new leaf table and points the root entry at it;
   then it writes the leaf entry. The page under the stack is left unmapped as a guard, so a runaway
   stack faults instead of overwriting something.
4. **Sets SCRATCH to the kernel stack top.** SCRATCH is a system register user code cannot touch;
   the trap handlers swap it into r15 to get a stack (below). It also remembers the root table in
   `cur_root`, for the kernel's own refills.
5. **Sets ENTRYHI's ASID to 1.** Every TLB entry carries the 6-bit address-space ID of the process
   it belongs to, and a lookup only matches entries of the current ASID — so a kernel with several
   processes can switch between them without emptying the TLB.
6. **Drops to user mode.** There is no "jump to user mode" instruction; there is only ERET, "return
   from exception", which pops the STATUS stack and jumps to EPC. So boot builds the state a trap
   would have left: EPC = the user's `_start`, and STATUS's *previous* level = user mode with
   interrupts enabled. It zeroes r1–r14, points r15 at the user stack, and executes ERET.

## What the hardware does on an exception

Very little, on purpose (isa.md § What entry does): it copies the PC into **EPC**, pushes the
**STATUS stack**, writes **CAUSE** (why) and, for an address fault, **BADVADDR** (where) and
ENTRYHI's page number, and jumps to a vector. It saves no general register and writes nothing to
memory.

The STATUS stack is three 7-bit levels — *current*, *previous*, *old* — each holding the mode
(S), the interrupt enable (IE), the trace bit and the condition flags N Z C V. An exception moves
previous to old and current to previous, and makes current "supervisor, interrupts off" (keeping the
flags). ERET does the reverse. So the interrupted program's mode, interrupt enable and flags come
back exactly as they were without the handler saving them, and a handler may use the flags freely.

Three levels, rather than two, are for one case: the kernel handling a system call reaches into user
memory, misses in the TLB, and takes a second exception before it has saved anything. The stack
then holds *user → kernel → kernel*, the nested handler's ERET pops only the top, and the user's
level is still there for the system call's own ERET.

## The refill path (vector 0x40)

A user-mode access whose page has no TLB entry stops before changing anything and comes here. The
job: look the page up, write the TLB, return, and let the instruction run again. It is the hottest
path in the system, and the rule is strict — **nothing the user program can see may change**.

The difficulty is that the handler starts with no free register: all sixteen belong to the user
program. It makes two:

- `XSR r15, SCRATCH` swaps r15 with SCRATCH. r15 is now the kernel stack top — which is the root
  table's address — and the user's r15 is safe in SCRATCH.
- `XSR r1, ENTRYLO` parks the user's r1 in ENTRYLO, the register TLBWR copies into the TLB. Nothing
  else needs ENTRYLO now, and at the end a second `XSR r1, ENTRYLO` does two jobs at once: the page
  table entry goes into ENTRYLO and the user's r1 comes back out.

r2 is stored in the word just below the kernel stack top; interrupts are off, so nothing else can be
using it. Then:

1. Read ENTRYHI: the hardware has put the faulting page's address there, above the ASID — the exact
   tag TLBWR needs.
2. `root[va >> 22]` (one indexed load from r15) gives the leaf table.
3. Two shifts take bits 21:12 of the address; `leaf[that]` (one indexed load) gives the entry.
4. Swap the entry into ENTRYLO; TLBWR writes ENTRYHI and ENTRYLO into the TLB slot the RANDOM
   counter names (a free-running counter, so the hardware needs no replacement logic).
5. Restore r2, swap r15 back (SCRATCH is the kernel stack top again, ready for the next trap), ERET.

**14 instructions.** They fit in 52 of the 64 bytes between the refill vector and the general one.

## The general path (vector 0x80)

Everything else comes here, and CAUSE says why. These handlers do real work — call subroutines,
print, copy memory — so the general vector saves every register first.

**Getting a stack.** From user mode, `XSR r15, SCRATCH` switches to the kernel stack as in the refill
path. But the kernel can trap too (the copyin miss), and then r15 is already the kernel's stack and
must not be swapped away. The kernel tells the two apart with a convention: **while the kernel runs,
SCRATCH holds 0**. So after the XSR, r15 = 0 means "the kernel was running", and the kernel's own
stack pointer is now in SCRATCH, so it takes it back.

**The trap frame.** It pushes r1–r14, then the interrupted r15 (from SCRATCH) and EPC, with two
MOVEMs — 16 words — and sets SCRATCH to 0. The frame, 64 bytes:

```
frame + 0    the interrupted r15
frame + 4    EPC: where to resume
frame + 8    r1
frame + 12   r2
   ...
frame + 60   r14
```

STATUS is not in the frame: the STATUS stack keeps it. EPC is, because a nested exception overwrites
EPC.

**Dispatch.** CAUSE's low five bits index `trap_table`, and the handler is called like a C function
with r13 pointing at the frame. It may change any register but r13 and r15; to change what the
interrupted program sees, it writes the frame.

**trap_return** pops EPC and the saved r15, and asks STATUS which mode it is going back to. To user
mode: put the user's r15 in SCRATCH, pop r1–r14, `XSR r15, SCRATCH` (user r15 back, kernel stack top
into SCRATCH), ERET. To the kernel (a nested trap): pop r1–r14 and ERET; SCRATCH stays 0.

### A system call

The user program puts the call number in r1 and arguments in r2–r4 and executes SYSCALL
(`kern/user/hello.s`). Or it names the call in the instruction, `SYSCALL #n`, and leaves r1 alone
(`kern/user/numbered.s`): the hardware writes n into BADVADDR, and this kernel takes a nonzero n as
the call number. Plain SYSCALL is `SYSCALL #0`, which means "the number is in r1", so exit (call 0)
is always made the r1 way. `syscall_trap`:

1. Moves the frame's EPC past the SYSCALL. EPC names the SYSCALL itself; resuming there would make the
   call again, for ever. SYSCALL is 2 bytes or 4 (the assembler emits the 16-bit form unless told
   `SYSCALL.W`), and CAUSE's L bit says which, so the new EPC is EPC + 2 + 2 × L: `CAUSE >> 9` is
   2 × L for a system call, and one ADD and one ADDI finish it.
2. Takes the call number from BADVADDR, or from the frame's r1 slot when BADVADDR is 0. CAUSE and
   BADVADDR are still this exception's: nothing has trapped since the general vector.
3. Checks the number against the table (an unsigned compare, so a negative number is refused too) and
   answers −ENOSYS for one it does not know.
4. Loads the user's r2–r4 from the frame into r1–r3 and calls the routine, C-style.
5. Stores the routine's answer in the frame's r1 slot, which trap_return loads into the user's r1.
   Every other register comes back as it was, and so do the flags (the program checks both).

`write(fd, buf, n)` must not trust `buf`: the kernel can read its own memory, so a program passing
0x8000_0000 would have the kernel copy out its secrets. `sys_write` refuses any buffer that does not
lie wholly below 0x8000_0000, wrap-around included, with −EFAULT (`kern/user/badcall.s`), then calls
`console_write`, which calls `copyin`.

### copyin, and a TLB miss in the kernel

`copyin` is a three-instruction loop of byte loads from the user's buffer and byte stores into the
kernel's. The user's pages are still mapped while the kernel runs, under the current ASID, so a plain
load reads them. But the page may not be in the TLB — in `hello.s` the message is on a page the
program never touched — and then the load raises a TLB miss **in supervisor mode**. That goes to the
general vector, not the refill vector:

1. The general vector finds SCRATCH = 0, so it stays on the kernel stack and pushes a second frame
   below the system call's.
2. `kmiss_trap` does the same two-level walk as the refill handler (the root table from `cur_root`)
   and TLBWR.
3. trap_return sees the interrupted mode was supervisor, pops the frame and ERETs into the load,
   which runs again and finds its page.

At step 1 the STATUS stack holds *kernel (current) → kernel (the system call) → user*. The system
call never saved STATUS; it did not have to.

If the buffer's page is not mapped at all, the refill writes the zero entry, the load runs again and
raises *TLB invalid* — in the kernel, on a user address. That is the program's bad pointer, so the
kernel kills the program, saying "in a system call" (`kern/user/badbuf.s`).

### An interrupt

A device raises one of seven levels; with interrupts enabled and the level above STATUS's mask, the
chip takes it between two instructions, EPC naming the next one. Taking it acknowledges it. The clock
is on level 5: `irq_trap` reads the level from CAUSE, adds one to `ticks`, and returns. Nothing else
changes, so the program resumes as if nothing happened (`kern/user/spin.s` spins until the `ticks`
call says ten have gone by). The kernel runs with interrupts off throughout, so an interrupt that
arrives during a system call waits until the ERET back to user mode.

### A fault

Any other exception is the program's error. `fault_trap` prints what happened on the console —
the exception's name, the faulting instruction's address, and the faulting address where there is
one — and halts the machine with status 128 + the code, as a Unix shell reports a process killed by
a signal:

| Program | What it does | Exception | Status |
| --- | --- | --- | --- |
| `protect.s` | reads 0x8000_1000 | 5 protection: user access to kernel space | 133 |
| `readonly.s` | stores into its own code | 3 TLB modified: write to a page without W | 131 |
| `absent.s` | reads 0x1000_0000 | 1 refills the zero entry, then 2 TLB invalid: page not present | 130 |
| `privileged.s` | writes STATUS | 8 privileged instruction | 136 |
| `badbuf.s` | hands `write` a buffer at 0x1000_0000 | 2 TLB invalid, in the kernel, on a user address | 130 |

A fault the kernel takes on its own addresses is a kernel bug: it panics, with status 255.

There is one process, so killing it, like `exit`, halts the machine: mask every interrupt and WAIT.
With nothing able to end the WAIT, the emulator stops and reports r1's low byte as the exit status.

## The console

The emulator's bare mode has no output device ([abi.md](abi.md) § Bare mode), so the console is a
4 KB buffer in kernel memory and its length; `kcheck` reads it out of the machine's memory after the
run. On a board, `putc` would store the byte into a UART's data register in the kernel window
instead.

## What each path costs

Measured by `kcheck` on the emulator's counters, from the first instruction at the vector through
the ERET, with the 2 clocks of entry ([timing.md](timing.md) explains the counters):

| Path | Instructions | Bus cycles | Clocks | µs at 8 MHz |
| --- | --- | --- | --- | --- |
| User TLB refill | 14 | 34 | 138 | 17.25 |
| System call that does nothing, round trip | 49 | 162 | 650 | 81.25 |
| The same, numbered (`SYSCALL #12`) | 48 | 159 | 638 | 79.75 |
| Clock interrupt | 33 | 126 | 506 | 63.25 |
| TLB miss in the kernel (copyin) | 33 | 130 | 522 | 65.25 |

What the numbers say:

- **The refill meets the spec**: 14 instructions and about 17 µs, against "about 14 instructions,
  roughly 15–20 µs". The XSR-into-ENTRYLO trick is what keeps it there; without a second free
  register the handler would save and restore another word.
- **Hardware entry is as cheap as the spec says** (2 clocks, no bus traffic), but a handler that calls
  ordinary code must save what that code might change. Saving and restoring sixteen words is 64 of a
  null system call's 162 bus cycles. A kernel could save only the registers the C ABI lets a callee
  change (r1–r8, r14) on the system call and interrupt paths, and the rest only on a context switch.
- **A TLB miss in the kernel costs nearly four refills**, because the chip sends it to the general
  vector, where it pays for the full save. A `write` of a buffer spanning several untouched pages pays
  it once per page.
