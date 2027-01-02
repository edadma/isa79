# The 48000 — the emulator's timing model

The emulator exists to measure the claim that the 48000 beats the 68000 on the same 16-bit bus. This
file states exactly what it counts, so that the numbers can be argued with. The counters are
`emu`'s `Stats`; `k48emu --stats` prints them at exit.

## Bus cycles: the design's measure

**Bus cycles = instruction halfwords fetched + data cycles**, the measure of
[spec.md](spec.md) § Measurements, unchanged:

- **Fetch.** Every instruction halfword issued that does not come from the queue is one bus cycle.
  A 16-bit instruction is one, a 32-bit instruction two. Prefetch beyond what is issued is not
  modelled, so prefetch a taken branch discards costs nothing, "ignored for all variants alike" as
  the spec counts it. A halfword issued from the queue in loop mode (below) is counted as
  **replayed**, not as a bus cycle.
- **Data.** A byte or halfword access is one bus cycle, a word two (the bus is 16 bits wide).
  MOVEM moves 2 per word; LINK and UNLK 2; SWAP 4 (a word read and a word written in one locked
  sequence); CAS 2, plus 2 when it stores; CASE 1 (its table entry) in range and none out of range.
- **Faults.** An access that faults never reaches the bus and is not counted. A MOVEM that faults
  partway counts the words before the faulting one, which did move.
- **Not charged.** In hosted mode the emulator's own work — serving a SYSCALL and refilling a user
  TLB miss — costs nothing; the SYSCALL instruction's own fetch is counted. `refills` and `calls`
  count them separately.

## The queue and loop mode

The model of [isa.md](isa.md) § Instruction queue and spec.md § Pipeline:

- The queue holds the **last 12 halfwords issued from consecutive addresses**, with their values
  as fetched. Issuing a halfword at the address just past them appends it (the oldest drops out
  beyond 12); issuing any other halfword that is not held starts the queue afresh with it.
- **A taken Bcc or DBNZ to a lower address that the queue holds restarts from the queue**: the
  halfwords it holds are issued again from it (`replayed`), and the first halfword past them is
  fetched. A loop of up to 12 halfwords, closing branch included, therefore fetches nothing after
  its first pass. Each such branch counts one `restart`.
- J, JAL, JALR, CASE (in range or not), ERET, MTSR, XSR, a MOVEM that loads PC, every exception and interrupt, a hosted
  SYSCALL, and every other taken branch **discard** the queue.
- A store into an address the queue holds changes memory but not the queue: a running loop keeps
  executing its old instructions until the queue is discarded.
- `k48emu --no-loop` (`Machine.loop_mode = false`) turns loop mode off, so a backward branch
  always discards: the "without loop mode" column of spec.md § Round 3.

The real queue also holds halfwords fetched *ahead*, which would take slots from a loop's own
halfwords; the model gives all 12 to halfwords already issued, so its "fits in 12" is the best
case the spec's round 3 assumes.

## Clocks: an estimate

Each instruction is charged

> **clocks = max(4 × F, E) + 4 × D**

where **F** is the halfwords it fetched over the bus (0 to 2; 0 when replayed), **D** its data bus
cycles, and **E** its execute time:

| Instruction | E (clocks) |
| --- | --- |
| Every instruction with no memory access (ALU, shifts, rotates, bit fields, bit operations, branches, jumps, system) | 2 — the 68000's microcycle (spec.md § Pipeline): ROL, ROR and ROLI are a shift's pass through the barrel shifter; EXTU, EXTS and INS one pass through it with the field mask and merge; BTST, BSET, BCLR and BCHG one ALU pass with the decoded bit |
| CASE | 2, the compare, plus its table read in 4 × D: 12 clocks in range (2 fetches, 1 data cycle) and 8 out of range (2 fetches) |
| Loads, stores, LINK, UNLK, MOVEM, SWAP, CAS | 0 — their execute stage is the data access, already in 4 × D |
| MUL, MULH, MULHU | 18 (spec.md: 2 bits per cycle with Booth recoding) |
| DIV, DIVU, REM, REMU | 34 (spec.md: 1 bit per cycle, "about 8.5 bus cycles") |
| MULH/MULHU directly after a MUL of the same rs and rt; REM/REMU directly after a DIV/DIVU of the same signedness, rs and rt, the DIV having written neither | 2 — the paired result is ready, and its one cycle fits in the microcycle |
| An exception or interrupt entry | 2, with no bus cycles (see below) |

So the rotates, bit-field instructions and 32-bit bit operations take 8 clocks (2 fetches), the
16-bit BTST, BSET, BCLR and BCHG 4 (1 fetch), and any of them 2 when replayed in loop mode. CASE
is never replayed: it discards the queue.

A bus cycle is 4 clocks (the 68000's bus shape, 500 ns at 8 MHz). The reading behind the formula:

- **Fetch overlaps execute.** The 2-clock execute of a simple instruction runs while the next
  halfword is fetched, so with fetching it costs nothing extra: a straight-line run of simple
  instructions costs exactly 4 × its bus cycles, the spec's measure.
- **In loop mode only the execute is left.** A replayed simple instruction costs its 2 clocks and
  a replayed load or store its data cycles. That is spec.md § Round 3's model term for term ("each
  data access its bus cycles; every other instruction half a bus cycle; nothing for overlap").
- **A long multiply or divide hides its own fetch but nothing else.** The unit is not overlapped
  with later instructions.
- **A faulting instruction is charged what reached the bus, and no execute.** It never completes,
  so it costs 4 × F for the halfwords it fetched plus 4 × D for the data cycles that finished before
  the fault (none for a single access; the earlier words of a MOVEM), and E is 0. A divide by zero
  is detected before the divider starts, so it does not cost the 34. Entry then adds its 2.
- **Exception entry is 2 clocks and no bus cycles.** Entry only moves registers inside the chip:
  the status stack shifts, EPC and CAUSE (and BADVADDR and ENTRYHI's VPN, for the codes that write them) are loaded, and the PC takes the vector. It
  reads no vector table and pushes nothing to memory; the handler's own saves are its instructions.
- **An interrupt is taken between instructions**, before the next one is fetched, so it charges no
  instruction at all: just the 2 clocks of entry. A trace exception follows the traced instruction,
  which is charged in full, and adds 2.

What the estimate leaves out, each of which would make the real chip slower or faster:

- no pipeline refill bubble after a taken branch, a jump or an exception beyond the fetches;
- no contention between a data access and a prefetch running ahead;
- no overlap of a data access with a later instruction's execute;
- WAIT steps cost nothing (`waits` counts them), except that in bare mode, when an enabled device
  could end the WAIT, the clock runs on to that device's next event — the next vertical blank or
  timer expiry ([machine.md](machine.md) § In the emulator) — since that is idle time on the
  machine's own clock.
- the video's fetches cost the CPU nothing: they are interleaved with its bus cycles
  ([machine.md](machine.md) § Bus sharing), and a device register access is one bus cycle per
  halfword, like memory.

## The spec's loops, measured

`tests_timing.sysl` builds each loop from spec.md with `isa.encode` (each instruction in 16 bits
where a form exists, as an assembler picks), runs it at two lengths, and takes the difference per
iteration. Bus cycles are per iteration; "loop-mode time" is clocks ÷ 4 with loop mode on.

| Loop (per iteration) | Halfwords | Bus cycles, no loop mode (spec / measured) | Loop-mode time (spec / measured) | Bus cycles in loop mode |
| --- | --- | --- | --- | --- |
| strlen | 2 | 3 / 3 | 1.5 / 1.5 | 1 |
| Word copy | 3 | 7 / 7 | 4.5 / 4.5 | 4 |
| Sum an int array | 3 | 5 / 5 | 3 / 3 | 2 |
| Linked-list search | 5 | 9 / 9 | 5.5 / 5.5 | 4 |
| strcmp | 5 | 7 / 7 | 3.5 / 3.5 | 2 |
| Kernel wakeup scan | 7 | 9 / 9 | 4.5 / 4.5 | 2 |

Every measured figure matches the spec. The wakeup scan's `LW r4,[r2+36]` is 16 bits: quadrant 0's
5-bit word offset reaches 0–124 bytes.

## Kernel paths, measured

The trap layer under `kern/` (walked through in [kernel.md](kernel.md)) run bare by the `kcheck`
member, which steps the machine and charges each exception from the first instruction at its vector
through its ERET, plus the 2 clocks of entry. Microseconds are clocks ÷ 8 at 8 MHz.
`tests_paths.sysl` holds each figure, so a change that slows a path turns a test red.

| Path | Instructions | Bus cycles (fetch + data) | Clocks | µs at 8 MHz |
| --- | --- | --- | --- | --- |
| User TLB refill (vector 0x40) | 14 | 34 (26 + 8) | 138 | 17.25 |
| System call round trip, a call that does nothing (`ticks`) | 49 | 162 | 650 | 81.25 |
| The same, numbered: `SYSCALL #12` | 48 | 159 | 638 | 79.75 |
| Clock interrupt, entry to exit | 33 | 126 | 506 | 63.25 |
| TLB miss in supervisor mode (copyin), nested in a system call | 33 | 130 | 522 | 65.25 |
| `write` of 13 bytes, its nested miss included | 155 | 374 | 1,524 | 190.5 |

- **The refill is the spec's "about 14 instructions" exactly**, and the same for every miss, on a
  fetch or a data access: 12 of its instructions are 32-bit (7 are system instructions, which have no
  16-bit forms; 4 are loads and stores — a negative offset, an indexed load — and 1 a shift into
  another register, which 16 bits cannot hold) and 4 of them move data — one word saved and restored, the root entry and the leaf entry. The faulting
  instruction's own fetch is not in the figure; it is fetched again after the ERET.
- **The general vector's fixed cost is 24 instructions and 66 data cycles**: 15 instructions to get a
  stack, push r1–r14, the interrupted r15 and EPC, and dispatch on CAUSE; 9 to pop them and return.
  The pushes and pops are 64 of the 66 data cycles: hardware entry costs 2 clocks and no bus traffic,
  as the spec says, but a handler that calls ordinary code pays about 260 clocks to save and restore
  what it might touch. An interrupt adds 9 instructions to count the tick; a null system call adds 25
  (step EPC past the SYSCALL by the length CAUSE's L bit gives, take the call number from BADVADDR or
  r1, check and dispatch it, move the arguments, store the answer). A numbered call skips the load
  of r1 and takes the branch around it, one instruction and 3 bus cycles fewer. The SYSCALL
  instruction's own fetch comes on top of the round trip: 1 cycle for the 16-bit form the assembler
  emits, 2 for `SYSCALL.W`, so the user's side saves the 4 clocks of a halfword on every call.
- **A supervisor-mode TLB miss costs 3.8 times a user one** (522 against 138 clocks) because the
  hardware sends it to the general vector, where the walk (10 instructions) pays the full save and
  restore. copyin pays it once per user page the TLB does not hold.
