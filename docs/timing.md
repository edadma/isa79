# The 48K — the emulator's timing model

The emulator exists to measure the claim that the 48K beats the 68000 on the same 16-bit bus. This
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
  sequence); CAS 2, plus 2 when it stores.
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
- J, JAL, JALR, ERET, MTSR, XSR, a MOVEM that loads PC, every exception and interrupt, a hosted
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
| Every instruction with no memory access (ALU, shifts, branches, jumps, system) | 2 — the 68000's microcycle (spec.md § Pipeline) |
| Loads, stores, LINK, UNLK, MOVEM, SWAP, CAS | 0 — their execute stage is the data access, already in 4 × D |
| MUL, MULH, MULHU | 18 (spec.md: 2 bits per cycle with Booth recoding) |
| DIV, DIVU, REM, REMU | 34 (spec.md: 1 bit per cycle, "about 8.5 bus cycles") |
| MULH/MULHU directly after a MUL of the same rs and rt; REM/REMU directly after a DIV/DIVU of the same signedness, rs and rt, the DIV having written neither | 2 — the paired result is ready, and its one cycle fits in the microcycle |
| An exception or interrupt entry | 2, added to whatever the faulting instruction was charged |

A bus cycle is 4 clocks (the 68000's bus shape, 500 ns at 8 MHz). The reading behind the formula:

- **Fetch overlaps execute.** The 2-clock execute of a simple instruction runs while the next
  halfword is fetched, so with fetching it costs nothing extra: a straight-line run of simple
  instructions costs exactly 4 × its bus cycles, the spec's measure.
- **In loop mode only the execute is left.** A replayed simple instruction costs its 2 clocks and
  a replayed load or store its data cycles. That is spec.md § Round 3's model term for term ("each
  data access its bus cycles; every other instruction half a bus cycle; nothing for overlap").
- **A long multiply or divide hides its own fetch but nothing else.** The unit is not overlapped
  with later instructions.

What the estimate leaves out, each of which would make the real chip slower or faster:

- no pipeline refill bubble after a taken branch, a jump or an exception beyond the fetches;
- no contention between a data access and a prefetch running ahead;
- no overlap of a data access with a later instruction's execute;
- WAIT steps cost nothing (`waits` counts them).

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
| Kernel wakeup scan | 8 → **7** | 10 / **9** | 4.5 / 4.5 | 2 |

The wakeup scan is the one difference, and the measurement is right: round 2's listing marks
`LW r4,[r2+36]` as 32 bits, but quadrant 0's 5-bit word offset (0–124 bytes) holds 36, so the load
is 16 bits and the loop 7 halfwords. The same applies to the buffer-cache lookup's
`LW r4,[r1+32]`.
