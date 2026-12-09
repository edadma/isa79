# The 48K — a 1979-buildable CPU for C and Unix (draft spec)

The instruction set itself, bit by bit, is in [isa.md](isa.md).

## Premise and the 1979 rule

The 48K is the CPU an unknown designer could have built in 1979, on the Motorola 68000's own process and transistor budget, if they had known everything we know now about ISAs for C and Unix. The goal is the true minimum ISA a C-based, paged, protected OS needs, and a measure of how far under the 68000 it lands.

Every hardware feature must pass two tests:

1. **Precedent:** the circuit had run in some machine by 1979 — mainframe, minicomputer or microprocessor.
2. **Budget:** the whole chip stays at or under the 68000's \~68,000 transistor sites, counted the same way for both.

Ideas are free: load/store design, precise exceptions, the Popek–Goldberg rules, compressed encodings and modern compiler technique may all be used. Circuits must be proven. Anything added later passes the same two tests, and the 1979 precedents section records each feature's precedent.

## Governing principle: fetch bandwidth

The 48K is bound by its bus: every halfword fetched costs a 500 ns cycle, and there is no cache. Halfwords fetched and bus cycles per task are therefore the measure every user-level ISA choice answers to, not instruction simplicity.

Modern RISC answers (RISC-V, MIPS) were tuned for cached machines with cheap fetch, so none is adopted by default. The user-level choices in the programmer's model, encoding and instruction set below are **provisional**: each is settled by compiling real C both ways and counting halfwords and bus cycles.

### Kept regardless of the bus

Precise exceptions, the Popek–Goldberg rules, the software-refilled TLB, the fault on unimplemented address bits, and supervisor/user modes. These are about correctness, not fetch.

### Adopted from the period

- **Post-increment and pre-decrement addressing**, as in the PDP-11 (1970) and 68000: `LW rd, [rs]+` and `SW rd, -[rs]`. They save an instruction per access in loops, pushes and pops. The base register is written only when the instruction completes, so a fault leaves it unchanged and the restart is exact.
- **One atomic SWAP** (register–memory exchange with a locked read-modify-write bus cycle), as the 360's TS (1964), the 8086's XCHG (1978) and the 68000's TAS did.
- **Condition flags** (PDP-11, 68000), measured: 64-bit add 5 → 2 instructions, compare with a constant 3 → 2.
- **MOVEM**, a register-list load/store (68000; the 360's LM/STM), measured: calls 21% and trap paths 25% fewer bus cycles. It restarts from the beginning after a fault.
- **DBNZ**, decrement and branch if not zero (the PDP-11's SOB, the 68000's DBcc), measured: counted loops 12–17% fewer bus cycles.
- **LINK/UNLK**, the 68000's frame setup and teardown: about 2 halfwords saved per call in functions that need a frame pointer. SP and rd change only after the push completes, so a fault restarts it cleanly.

### Candidates under measurement

| Idea | Period source | Status |
| --- | --- | --- |
| ALU operation with a memory operand | 68000, PDP-11 | Rejected (round 2): it applies in 4 of 10 routines, always as a compare, and saves 3% |
| 16-bit encoding as the base, 32-bit as the escape | PDP-11 (16-bit words) | Kept (round 2): 32-bit-only encoding costs 52% more bus cycles |
| 8 registers in 16-bit forms, 16 in 32-bit forms | PDP-11's 8 registers | Rejected (round 2): its 3% gain comes from wider fields, and it loses 15% on call-heavy code |

Each must also fit the transistor budget and keep exceptions precise; a multi-register instruction, for instance, must be restartable from the start.

## Constraints

The chip is held to the 68000's 1979 conditions; only knowledge is modern.

| Constraint | Value | Why it binds |
| --- | --- | --- |
| Process | \~3.5 µm NMOS (depletion load), single metal | The 68000's HMOS; no CMOS |
| Budget | ≤ \~68,000 transistor sites | The 68000's quoted count, counted the same way |
| Package | 64-pin DIP | Largest common package then |
| Clock | 8 MHz | The 68000's launch speed |
| Power | \~1.5 W | Ceramic NMOS limit |
| External bus | 16-bit data, 24-bit physical address | 64 pins cannot carry 32 + 32 |
| Memory | DRAM, \~375 ns cycle, no cache; systems of 64–256 KB | Fetch bandwidth and code density rule |
| Floating point | None on chip | Off-chip or software |

**Lifted:** RISC load/store design, precise exceptions, virtualization rules, software-managed TLB refill, 16/32-bit compressed encodings, and a modern compiler (the ISA need not suit a 1979 PCC-class compiler).

## Measurements: hand-compiled kernels

First round, eight C kernels compiled by hand: flags, load/store multiple and decrement-and-branch each pay for themselves and are adopted; the rest tie. A second round of ten routines from libc, a Unix kernel and a float library settles the encoding questions and the memory-operand ALU (below).

The measure is bus cycles: halfwords fetched plus data cycles (a 32-bit word is 2 cycles on the 16-bit bus). Prefetch discarded by taken branches is ignored for all variants alike.

| Kernel (unit) | Draft (no flags) | + flags | + flags, MOVEM, DBNZ | 68000 |
| --- | --- | --- | --- | --- |
| `strlen` (per char) | 3 | 3 | 3 | 3 |
| Word copy (per word) | 8 | 8 | **7** | 7 |
| Sum an `int` array (per element) | 6 | 6 | **5** | 5 |
| Linked-list search (per node) | 9 | 9 | 9 | 10 |
| Non-leaf call, 4 saved registers (per call) | 33 | 33 | **26** | 27 |
| `long long` add (per add) | 5 | **2** | 2 | 2 |
| `if (x < 10)` (per test) | 3 | **2** | 2 | 3 |
| Trap entry and exit, all registers (per trap) | 106 | 106 | **80** | 71 |

### What the numbers say

- **Flags:** win 60% on multi-word arithmetic and a third on compares with constants; tie elsewhere. Multi-word arithmetic is the heart of software floating point and `long long`, so flags are adopted. They live in STATUS and are saved and restored with the mode bits on exceptions, so they add no trap-path instructions.
- **MOVEM** (load/store a register list; a pop may include PC): cuts calls by 21% and trap paths by 25%, because one fetch replaces one per register. Adopted; it restarts from the beginning after a fault, and the base register changes only at completion.
- **DBNZ rd, label** (decrement and branch if not zero, 16-bit): 12–17% on counted loops. Adopted.
- **LINK/UNLK:** adopted on the 68000's precedent. It saves about 2 halfwords per call where a frame pointer is needed (VLAs, alloca, frame-walking debuggers); other functions address locals from SP and skip it.
- **ADDQ/MOVEQ:** already covered by the 16-bit ADDI and LI with 6-bit constants; flags add a 16-bit `CMP rd, #simm6`.
- **ALU with a memory operand:** would cut the sum loop to 4 and the list search to 8, but makes those instructions multi-cycle. Round 2 measured how often it applies (below).
- **The 68000** wins only trap entry, where its hardware pushes cost no fetches. The draft beats it on the list search because the 68000's address registers do not set flags.

* The listings

  ```text
  strlen loop      draft/flags: LBU r3,[r1]+ ; BNEZ/BNE loop          2 hw + 1 data
                   68000:       TST.B (A0)+ ; BNE.S loop                2 w + 1 data
  word copy        draft/flags: LW r4,[r2]+ ; SW r4,[r1]+ ; ADDI r3,-1 ; BNEZ   4 hw + 4
                   + DBNZ:      LW ; SW ; DBNZ r3,loop                  3 hw + 4
                   68000:       MOVE.L (A0)+,(A1)+ ; DBRA D0,loop       3 w + 4
  sum array        draft/flags: LW r4,[r2]+ ; ADD r1,r4 ; ADDI r3,-1 ; BNEZ     4 hw + 2
                   + DBNZ:      LW ; ADD ; DBNZ                         3 hw + 2
                   68000:       ADD.L (A0)+,D1 ; DBRA D0,loop           3 w + 2
  list search      draft:       LW r3,[r1+4] ; BEQ r3,r2,out (32) ; LW r1,[r1] ; BNEZ r1   5 hw + 4
                   flags:       LW r3,[r1+4] ; CMP r3,r2 ; BEQ ; LW r1,[r1] ; BNE         5 hw + 4
                   68000:       CMP.L 4(A0),D1 (2) ; BEQ.S ; MOVE.L (A0),D0 ; MOVEA.L D0,A0 ; BNE   6 w + 4
  call (4 saved)   draft:       JAL (2) ; 5x SW -[sp] ; 5x LW [sp]+ ; JR lr          13 hw + 20
                   + MOVEM:     JAL (2) ; MOVEM push (2) ; MOVEM pop incl. PC (2)   6 hw + 20
                   68000:       BSR.W (2) ; MOVEM.L (2) ; MOVEM.L (2) ; RTS         7 w + 20
  long long add    draft:       ADD r1,r3 ; SLTU r5,r1,r3 (32) ; ADD r2,r4 ; ADD r2,r5   5 hw
                   flags:       ADD r1,r3 ; ADDC r2,r4                  2 hw
  if (x < 10)      draft:       LI r5,10 ; BLT r1,r5,L (32)             3 hw
                   flags:       CMP r1,#10 ; BLT L                      2 hw
                   68000:       MOVEQ #10,D1 ; CMP.L D1,D0 ; BLT.S      3 w
  trap path        draft:       XSR ; 15x SW ; MFSR+SW EPC ; LW+MTSR EPC ; 15x LW ; XSR ; ERET   42 hw + 64
                   + MOVEM:     XSR ; MOVEM ; MFSR+SW ; LW+MTSR ; MOVEM ; XSR ; ERET            16 hw + 64
                   68000:       hardware push SR+PC ; MOVEM.L ; MOVEM.L ; RTE                   5 w + 66
  ```

### Second round: ten routines from libc, a kernel and a float library

Ten routines, compiled by hand the way a 1979 compiler would: no loop reversal, no division by reciprocal multiplication, and a reload after any store through a char pointer. Each is counted four ways:

- **Current:** the encoding as specified.
- **32-bit only:** every instruction 32 bits.
- **8-register short forms:** 16-bit forms that name only r1–r8 and spend the freed bits on wider fields: 3-operand shifts and add/subtract, simm8 immediates, uimm5 offsets, 1 KB of stack reach. r5–r8 are callee-saved so call-heavy code can stay short.
- **68000:** arguments passed on the stack, as its compilers did.

Same measure as round 1: bus cycles.

| Routine (unit) | Current | 32-bit only | 8-register short forms | 68000 |
| --- | --- | --- | --- | --- |
| strcmp (per char) | 7 | 12 | 7 | 6 |
| puts through the putc macro (per char) | 19 | 28 | 19 | 19 |
| utoa, unsigned to decimal (per digit, before divide time) | 9 | 11 | 8 | ≈16 |
| Kernel wakeup: proc-table scan (per proc) | 9 | 14 | 8 | 9 |
| Kernel buffer-cache hash lookup (per node) | 9 | 14 | 9 | 11 |
| K&R malloc free-list walk (per block) | 12 | 20 | 12 | 12 |
| qsort partition with comparator call (per element) | 20 | 32 | 23 | 36 |
| float add, same signs, truncating (per call) | 40 | 66 | 37 | ≈88 |
| switch, 64 dense cases (per dispatch) | 12 | 18 | 11 | 9 |
| Global counter++ (per increment) | 9 | 10 | 9 | 7 |
| **Total** | **146** | **225** | **143** | **≈213** |

Two 68000 figures are estimates. utoa compiles a 32-bit by 16-bit division to two `DIVU.W`s plus shuffling. Float add includes shift time: the 68000 has no barrel shifter, and a 23-bit shift takes 54 clocks. Divide time is extra on both machines. The 48K's iterative divide takes about 34 clocks, about 8.5 bus cycles. The 68000's `DIVU.W` takes up to 140.

#### What the numbers say

- **16-bit-first: confirmed.** With every instruction 32 bits, the corpus takes 54% more bus cycles, from 11% more on the counter to 65% more on float add. Every hot loop runs on 16-bit instructions. Keep the current scheme.
- **8 registers in 16-bit forms: no.** They win 2% overall, and all of it comes from the wider fields, not from naming fewer registers:
  - struct offsets past 28 bytes (the proc scan's stride; word offsets up to 124 are now 16-bit in the current scheme too);
  - constants from 32 to 127 (`'0'`, a 64-byte stride, a switch bound);
  - 3-operand shifts in float code.

  They lose 15% on qsort: five values live across the comparator call, and only four short-form registers are callee-saved. Sixteen uniform registers also keep the fix for the 68000's data/address register split. Still open: whether the encoding space can give word loads and stores a 5-bit offset, which would recover most of the gain.
- **ALU with a memory operand: no.** It applies in 4 of the 10 routines (strcmp, the proc scan, the buffer lookup, malloc), once per iteration, and each time as a compare against a loaded value. It saves one halfword there, 3% overall, and would make CMP the one instruction that both loads and computes. Loads already set N and Z, which covers the commonest test. Memory-destination updates (putc's `--cnt`, a global `counter++`) appear twice, get the same verdict, and would save a fetch each.
- **Arguments in registers are the biggest win.** The qsort loop costs 20 bus cycles per element against the 68000's 36. The 68000 pushes both arguments, its callee reloads them from the stack, and `JSR`/`RTS` move the return address through memory.
- **The barrel shifter pays.** Float add costs 40 bus cycles against about 88. The 68000 shifts one bit per two clocks, and unpacking two IEEE floats and repacking the result takes three 23-bit shifts.
- **Where the 68000 still wins:**
  - switch dispatch (9 against 12), through PC-plus-index addressing and 16-bit table entries;
  - a global `counter++` (7 against 9), with an add to memory;
  - strcmp (6 against 7), with a compare against memory.

  Adopted from this: scaled-index loads, `LW rd, [rs + rt×4]`. The VAX-11/780's index mode, scaled by operand size, and the 360's RX index register are the precedents. A 1979 compiler does not strength-reduce most array accesses, and each such access saves its shift and add. Switch dispatch gains only one cycle (11 against the 68000's 9); the 68000 keeps its edge through 16-bit table entries. Loads only, because an indexed store would read three registers. The scale is a 3-way multiplexer on the address path, about 0.3k sites.
- **Divide.** utoa needs both `v % 10` and `v / 10`, so the 48K runs two full divides per digit, about 17 bus-cycle times. When DIVU ends, the unit's shift register already holds the remainder, and the 68000's DIVU returned both. Adopted: a REM directly after a DIV of the same operands takes the leftover remainder, and MULH after MUL takes the high half (see Instruction set). This halves utoa's divide time.

#### Round 2 listings

```text
strcmp (per char)
  48K:   L: LBU r4,[r2]+ ; LBU r3,[r1]+ ; BEQ end ; CMP r3,r4 ; BEQ L                 5 hw + 2
  68000: L: MOVE.B (A0)+,D0 ; BEQ.S end ; CMP.B (A1)+,D0 ; BEQ.S L                   4 w + 2
puts through putc (per char; cnt at 0, ptr at 4)
  48K:   L: LW r4,[r2] ; ADDI r4,-1 ; SW r4,[r2] ; BLT flush ; LW r5,[r2+4]
            SB r3,[r5]+ ; SW r5,[r2+4] ; LBU r3,[r1]+ ; BNE L                       9 hw + 10
  68000: L: SUBQ.L #1,(A1) ; BMI flush ; MOVEA.L 4(A1),A2 (2) ; MOVE.B D0,(A2)+
            MOVE.L A2,4(A1) (2) ; MOVE.B (A0)+,D0 ; BNE.S L                         9 w + 10
utoa (per digit; r5 = 10)
  48K:   L: REMU r4,r1,r5 (32) ; ADDI r4,48 (32) ; SB r4,-[r2] ; DIVU r1,r1,r5 (32) ; BNE L
                                                                                    8 hw + 1, + 2 divides
  8-reg: ADDI r4,48 fits simm8                                                      7 hw + 1
  68000: two DIVU.W with SWAP/MOVE.W shuffles ; ADDI.B #'0' ; MOVE.B -(A0) ; TST ; BNE
                                                                                   ~15 w + 1, + 2 divides
wakeup scan (per proc; sizeof(proc) = 64, p_wchan at 36)
  48K:   L: LW r4,[r2+36] ; CMP r4,r1 ; BEQ found ; ADDI r2,64 (32) ; CMP r2,r3 ; BLO L
                                                                                    7 hw + 2
  8-reg: the LW and the ADDI are 16-bit                                             6 hw + 2
  68000: L: CMP.L 36(A0),D0 (2) ; BEQ.S ; LEA 64(A0),A0 (2) ; CMPA.L A1,A0 ; BCS.S L   7 w + 2
buffer hash lookup (per node, block number differs; b_blkno at 32, chain at 4)
  48K:   L: LW r4,[r1+32] ; CMP r4,r2 ; BNE next ; ... next: LW r1,[r1+4] ; BNE L   5 hw + 4
  68000: L: CMP.L 32(A0),D0 (2) ; BNE.S ; ... MOVE.L 4(A0),D1 (2) ; MOVEA.L D1,A0 ; BNE.S L
                                                                                    7 w + 4
malloc free-list walk (per block)
  48K:   L: LW r5,[r3+4] ; CMP r5,r1 ; BHS found ; CMP r3,r4 ; BEQ more ; MV r2,r3 ; LW r3,[r3] ; J L
                                                                                    8 hw + 4
  68000: L: CMP.L 4(A0),D0 (2) ; BLS.S ; CMPA.L A2,A0 ; BEQ.S ; MOVEA.L A0,A1 ; MOVEA.L (A0),A0 ; BRA.S L
                                                                                    8 w + 4
qsort partition, comparator returns *(int*)a - *(int*)b (per element, no swap)
  48K:   L: LW r1,[r9] ; LW r2,[r13] ; JALR r11 ; CMPI r1,0 ; BGE skip ; ...
         skip: ADDI r9,4 ; CMP r9,r10 ; BLS L                                       8 hw + 4
         cmp: LW r1,[r1] ; LW r2,[r2] ; SUB r1,r2 ; JR r14                          4 hw + 4
  8-reg: five values live across the call, four low callee-saved: one stack reload  +1 hw + 2
  68000: L: MOVE.L (A5),-(SP) ; MOVE.L (A2),-(SP) ; JSR (A4) ; ADDQ.L #8,SP ; TST.L D0 ; BGE.S
         ... ADDQ.L #4,A2 ; CMPA.L D7,A2 ; BLS.S L                                  9 w + 10
         cmp: MOVEA.L 4(SP),A0 (2) ; MOVEA.L 8(SP),A1 (2) ; MOVE.L (A0),D0 ; SUB.L (A1),D0 ; RTS
                                                                                    7 w + 10
float add, same signs, truncating (per call, carry path)
  48K:   2x unpack exponent (MV, SRLI, ANDI 32) ; mantissa mask (LUI + ORI) ;
         2x mantissa (MV, AND, OR hidden bit from LUI) ; MV+SUB ; CMPI ; BGT ; SRL ; ADD ;
         LUI+AND+BEQ carry test ; SRLI ; ADDI ; LUI+AND sign ; SLLI ; OR ; AND ; OR ; JR
                                                                                    33 instructions, 40 hw
  8-reg: 3-operand shifts and SUB drop three MVs                                    37 hw
  68000: same steps; LSR.L/LSL.L by 23 take 54 clocks each; ANDI.L and MOVE.L # take 3 words
                                                                                    47 w + 6, ~35 more in shift time
switch, 64 dense cases (per dispatch)
  48K:   ADDI r1,-32 ; CMPI r1,63 (32) ; BHI dflt ; SLLI r1,2 ; ADDPC r5,tab (32) ;
         ADD r5,r1 ; LW r5,[r5] ; JR r5                                             10 hw + 2
  68000: SUBI.W #32,D0 (2) ; CMPI.W #63,D0 (2) ; BHI.S ; ADD.W D0,D0 ;
         MOVE.W tab(PC,D0.W),D0 (2) ; JMP tab(PC,D0.W) (2)                          8 w + 1
global counter++
  48K:   LW r1,[pc+x] (32) ; ADDI r1,1 ; SW r1,[pc+x] (32)                          5 hw + 4
  68000: ADDQ.L #1,x.L (3)                                                          3 w + 4
```

### Round 3: loop mode

With loop mode (see Pipeline), a loop of up to 12 halfwords stops fetching instructions after its first pass, so the bus carries only data. Its time is then set by its data accesses and by the execute stage. The model charges:

- each data access its bus cycles;
- every other instruction half a bus cycle (2 clocks, the 68000's own microcycle);
- nothing for overlap between the two, which overstates the time.

The loops are compiled as before, except that a loop closes with a Bcc (always) rather than J.

| Loop (per iteration) | Halfwords | Without loop mode | With loop mode | 68000 |
| --- | --- | --- | --- | --- |
| strlen | 2 | 3 | 1.5 | 3 |
| Word copy | 3 | 7 | 4.5 | 7 |
| Sum an int array | 3 | 5 | 3 | 5 |
| Linked-list search | 5 | 9 | 5.5 | 10 |
| strcmp | 5 | 7 | 3.5 | 6 |
| Kernel wakeup scan | 7 | 9 | 4.5 | 9 |
| malloc free-list walk | 8 | 12 | 7 | 12 |
| puts through putc | 9 | 19 | 11.5 | 19 |
| Kernel buffer-cache hash lookup | 9 | 9 | 5.5 | 11 |

With loop mode, these loops run 1.6 to 2 times as fast as on the 68000. Loops that call functions or are longer than 12 halfwords gain nothing.

## Programmer's model

The 48K has 16 interchangeable 32-bit registers, a separate PC, four condition flags, and two privilege modes.

| Item | Definition |
| --- | --- |
| General registers | r0–r15, 32 bits; **r0 always reads 0**, writes are discarded |
| Conventional roles (ABI, not hardware) | r14 = link register, r15 = stack pointer |
| PC | 32 bits, not a general register; instructions are 2-byte aligned. A load, store or JALR whose base field names r0 addresses relative to the PC |
| Condition flags | N, Z, C, V in STATUS. ALU operations and loads set N and Z; add, subtract, compare and shift set C and V; stores, branches and MOVEM leave them alone |
| Modes | User and supervisor; one bit in STATUS |
| Data types | 8-, 16-, 32-bit integers; signed and unsigned by instruction |
| Byte order | Little-endian |
| Alignment | Halfwords on 2, words on 4; a misaligned access faults |
| Address space | 32-bit virtual; 24-bit physical (16 MB) |

**Why flags.** Measured, they cut a 64-bit add from 5 instructions to 2 and a compare with a constant from 3 to 2, and tie everywhere else; multi-word arithmetic is the core of software floating point. Because loads set N and Z, a loop over a string or list needs no separate test. Flags live in STATUS and are saved with the mode bits on every exception, so they add no hidden state and no trap-path cost.

**Why r0 = 0.** It removes whole instructions: move is `ADD rd, rs, r0`, and a store of zero needs no register. As the base of a load, store or JALR, r0 means the PC instead, which gives one-instruction PC-relative access at no opcode cost. It costs one of 16 registers.

**Why little-endian.** On a 16-bit bus the low half of a word arrives first, and a pointer to a word is also a valid pointer to its low byte, which suits C casts. The PDP-11 and VAX made the same choice.

## Instruction encoding

Instructions are 16 or 32 bits, fetched a halfword at a time; bits 1:0 of the first halfword say which. With one 16-bit bus cycle per halfword, density is speed: every common operation gets a 16-bit form.

| Bits 1:0 | Length |
| --- | --- |
| 00, 01, 10 | 16-bit instruction (three quadrants of 14 bits each) |
| 11 | 32-bit instruction |

### 32-bit formats

All share bits 1:0 = 11, a 5-bit major opcode in bits 6:2, rd in bits 10:7 and rs in bits 14:11, so decode can read registers before it knows the format.

| Format | Bits 31:15 | Used by |
| --- | --- | --- |
| R | rt (18:15), function (31:19) | Register–register ALU, multiply/divide, indexed loads, system |
| I | signed 17-bit immediate | ALU with immediate, loads, JALR |
| S | signed 17-bit offset; rd field holds the value to store | Stores |
| M | 16-bit register mask (30:15), load/store and direction bits | MOVEM, with rs as the base |
| B | 21-bit offset in halfwords (±2 MB) in bits 31:11; condition in the rd field | Bcc |
| U | 21-bit immediate in bits 31:11 (takes over the rs field) | LUI, ADDPC |
| J | 21-bit offset in halfwords (±2 MB) in bits 31:11; rd = link | JAL |

Any 32-bit constant takes two instructions: `LUI rd, hi21` then `ORI rd, rd, lo11`. Every 32-bit immediate is sign-extended, so `ANDI rd, rs, -4` aligns down.

**PC-relative access.** In loads, stores and JALR, a base field of r0 means the address of the instruction itself. `LW rd, [pc+simm17]` reads or writes anything within ±64 KB in one 32-bit instruction: globals, constants and `switch` tables in a 1979-sized program, with no register reserved for them as the Mac's A5 was. Farther data takes ADDPC and a load or store. Unlike the 68000, which allowed PC-relative reads only, writes are allowed too.

Every bit of every encoding, flag rule, edge case, system register layout, exception priority and the reset state is defined in [isa.md](isa.md).

### 16-bit forms

The 16-bit set was chosen by measuring hand-compiled C (rounds 1 and 2). Word loads and stores fill a whole quadrant, which buys them a 5-bit offset; SYSCALL #n takes 8 slots, and 6 of the 96 stay reserved for forms a larger corpus may earn.

| Form | Instructions | Fields |
| --- | --- | --- |
| Two-register | MV, ADD, ADDC, SUB, SUBC, AND, OR, XOR, SLL, SRL, SRA, CMP, JR, JALR, UNLK | rd, rs (rd is also a source) |
| Small immediate | ADDI rd, simm6; LI rd, simm6; CMPI rd, simm6; SLLI/SRLI/SRAI rd, uimm5 | rd, 6-bit immediate |
| Stack | LW/SW rd, \[r15 + uimm6×4\] (0–252) | rd, 6-bit offset |
| Short memory | LW/SW rd, \[rs + uimm5×4\] (0–124); LBU/SB rd, \[rs + uimm3\] | rd, rs, 5- or 3-bit offset |
| Auto-modify memory | LW/SW/LBU/SB rd, \[rs\]+ and -\[rs\] | rd, rs |
| Conditional branch | Bcc simm8×2 (±256 B) | 4-bit condition, 8-bit offset |
| Loop | DBNZ rd, label (up to 128 B back) | rd, 6-bit offset |
| Jump | J simm12×2 (±4 KB) | 12-bit offset |
| Trap | SYSCALL #n (0–4095) | 12-bit trap number |

LINK is 32-bit (I format: rd and a 17-bit frame size).

Every 16-bit instruction is an exact short form of a 32-bit one, so the decoder expands it rather than executing a second instruction set. The 360's 2/4/6-byte formats are the 1964 precedent for mixed lengths.

## Instruction set

The 32-bit instruction set has 63 instructions (Bcc counted once; CMP is SUB with rd = r0), each justified by something C or the OS cannot do without, or by a measured saving in bus cycles.

| Group | Instructions | Needed for |
| --- | --- | --- |
| Register ALU | ADD, ADDC, SUB, SUBC, AND, OR, XOR, SLL, SRL, SRA, SLT, SLTU, CMP, CLZ, SEXTB, SEXTH, ZEXTB, ZEXTH | Arithmetic is 32-bit only: extending loads widen `char` and `short`, narrow stores cut them back, and the four extensions (with 16-bit forms) handle casts and narrow variables kept in registers, as the 68000's EXT did; C's integer operators; ADDC/SUBC for multi-word arithmetic; SLT/SLTU give comparisons as values; CMP is SUB into r0, so it sets flags only; CLZ (count leading zeros) normalizes in float code and scans bitmaps |
| Immediate ALU | ADDI, ANDI, ORI, XORI, SLTI, SLTIU, SLLI, SRLI, SRAI, CMPI | Constants in expressions without a spare register |
| Constants and addresses | LUI, ADDPC | 32-bit constants; PC-relative addresses beyond ±64 KB (nearer data uses a load or store with base r0, meaning PC) |
| Loads | LB, LBU, LH, LHU, LW, with offset, post-increment, pre-decrement and scaled-index \[rs + rt×size\] forms | char/short/int with C's sign and zero extension; `*p++`, pops |
| Stores | SB, SH, SW, with offset, post-increment and pre-decrement forms. There is no indexed store: it would read three registers | Same widths; pushes |
| Register lists | MOVEM | Saving and restoring registers in calls and traps; a load list that includes PC is a return |
| Frames | LINK rd, #-size; UNLK rd | LINK pushes rd, copies SP into rd and subtracts the frame size from SP; UNLK undoes it. Frame-pointer functions: VLAs, alloca, frame-walking debuggers |
| Branches | Bcc: EQ, NE, LT, GE, LE, GT, LO, HS, LS, HI, MI, PL, VS, VC, always | if/while/for with signed and unsigned compares |
| Loops | DBNZ | Counted loops: decrement and branch if not zero |
| Jumps | JAL, JALR | Calls, returns, function pointers, switch tables |
| Multiply/divide | MUL, MULH, MULHU, DIV, DIVU, REM, REMU | C's `*`, `/`, `%`; 64-bit multiply |
| Traps and atomics | SYSCALL #n, BREAK, SWAP, CAS | System calls (n, 0–4095, arrives in BADVADDR; plain SYSCALL is #0, with the call number in r1); debugger breakpoints; locks (SWAP, an atomic register–memory exchange); lock-free structures (CAS rd, rt, \[rs\]: if memory equals rd, store rt; rd receives the old value and Z says whether it stored). Both use a locked read-modify-write bus cycle |
| Privileged | ERET, MFSR, MTSR, XSR, TLBP, TLBWI, TLBWR, WAIT | Return from exception; system registers; TLB; idle until interrupt |

**Multiply and divide** run in a hardwired iterative unit. Multiply retires 2 bits per cycle with modified Booth recoding, about 18 cycles; divide retires 1 bit per cycle, about 34. The 68000 takes \~70 for a 16×16 MULU. An interrupt abandons the operation and restarts it afterwards, so no hidden partial state exists and exceptions stay precise. **Paired results:** a REM or REMU that directly follows a DIV or DIVU with the same source registers takes the remainder the divide left in the unit, in one cycle. A MULH or MULHU directly after a MUL takes the high half the same way. Any other order runs the full operation, so the pairing is a speed-up the compiler arranges, not a rule software must follow. Two 4-bit comparators and a valid bit, cleared by any exception or write to either source, cost about 0.1k sites.

**Not included:**

- No block moves, no memory-to-memory operations, no indirect addressing. Each would be a long instruction that holds off interrupts or complicates restart.
- No floating point. It would be an external coprocessor or software.
- No ALU operations with a memory operand. Round 2 found them in 4 of 10 routines, always as a compare, worth 3% in all; they would break the load/store rule that keeps every instruction to one data access.

## Exceptions, interrupts and system registers

Every exception is precise: the instructions before it have completed, the faulting one and all after it have not, and EPC names the instruction to restart. This is what the 68000 lacked and what demand paging requires.

### Entry and return

1. Hardware copies PC to EPC, pushes the mode, interrupt-enable and flag bits one step down a three-level stack in STATUS, enters supervisor mode with interrupts off, writes CAUSE (and BADVADDR for address faults), and jumps to the vector.
2. The handler's first instruction is `XSR r15, SCRATCH`: it swaps the user stack pointer with the kernel stack pointer held in SCRATCH, so the handler gets a stack without needing a spare register.
3. ERET restores mode, interrupt enable and flags from the stack in STATUS and jumps to EPC.

Nothing is saved to memory by hardware, so entry costs a few cycles and no bus traffic.

### Vectors

| Vector (physical) | Cause |
| --- | --- |
| 0x000000 | Reset (supervisor, interrupts off) |
| 0x000040 | TLB miss from user mode (the fast refill path) |
| 0x000080 | Everything else; CAUSE says which |

### Causes

Interrupt (level 1–7, recorded in CAUSE), TLB miss, TLB invalid, write to a read-only page, misaligned access, protection (user touching supervisor space, or any unimplemented address), bus error, illegal instruction, privileged instruction, SYSCALL, BREAK, divide by zero, trace, coprocessor. CAUSE also says whether the access was a write, whether it was an instruction fetch, and whether a SYSCALL or BREAK was 32 bits long (so its handler can step over it); the codes and their priority are in [isa.md](isa.md).

### Interrupts

Three pins, IPL0–IPL2, carry a level from 0 (none) to 7, as on the 68000. STATUS holds a 3-bit mask. A level above the mask interrupts when interrupts are enabled; level 7 ignores both the mask and the enable and serves as NMI. CAUSE records the level. Hardware does not change the mask on entry, so a handler that allows nesting saves STATUS, raises the mask to its own level and re-enables interrupts, which is Unix's spl discipline. Telling apart devices that share a level is the job of an external controller such as the 8259 (1976). WAIT stops issuing instructions until an interrupt arrives.

### System registers

| Register | Holds |
| --- | --- |
| STATUS | A three-level stack (current, previous, old) of flags N Z C V, trace T, interrupt enable and mode; 3-bit interrupt mask |
| EPC | Address of the instruction to restart |
| CAUSE | Exception code |
| BADVADDR | Faulting virtual address |
| SCRATCH | Kernel stack pointer (swapped by XSR) |
| ENTRYHI, ENTRYLO | TLB entry being written or probed |
| INDEX | TLB slot for TLBWI; result of TLBP |
| RANDOM | Free-running slot counter for TLBWR |

Every instruction that reads or writes these, plus ERET, WAIT and the TLB instructions, traps in user mode. No user-mode instruction can tell it is running under a virtual machine monitor, which meets the Popek–Goldberg conditions; the 68000's unprivileged `MOVE from SR` did not.

## MMU: a software-refilled TLB

Address translation is a 32-entry fully associative TLB with 4 KB pages and 6-bit address-space IDs. The OS refills it from a trap; there is no hardware page-table walker. That supports a demand-paged, copy-on-write Unix of the kind 3BSD ran on the VAX in late 1979.

### Address map

| Virtual range | Mode | Translation |
| --- | --- | --- |
| 0x0000\_0000 – 0x7FFF\_FFFF | User and supervisor | Through the TLB |
| 0x8000\_0000 – 0x80FF\_FFFF | Supervisor only | None: physical = low 24 bits |
| 0x8100\_0000 – 0xFFFF\_FFFF | — | Always faults |

The kernel, the vectors and the page tables live in the untranslated window, so the refill handler can never miss. The always-faulting range keeps bits the chip does not implement from being silently ignored, which is what broke software on the 68000 when Macs moved to 32-bit addresses.

### A TLB entry

| Part | Bits | Meaning |
| --- | --- | --- |
| VPN | 20 | Virtual page number (matched) |
| ASID | 6 | Address space (matched unless G) |
| PFN | 12 | Physical frame (4,096 frames × 4 KB = 16 MB) |
| V | 1 | Valid |
| W | 1 | Writable; a write with W clear faults, which is how the OS tracks dirty pages and copy-on-write |
| G | 1 | Global: matches every ASID |

Reference bits are not kept in hardware. The OS simulates them by invalidating entries and watching for faults, as 3BSD did on the VAX, which had none.

### Refill

A user TLB miss goes to its own vector. The handler reads the faulting page from ENTRYHI (hardware writes it there, beside the ASID), walks a two-level table (1,024-entry root, 1,024-entry leaves, both in the untranslated window), writes the entry with TLBWR and returns: 14 instructions, 34 bus cycles and about 17 µs at 8 MHz, as measured in the emulator ([timing.md](timing.md) § Kernel paths, measured). TLBWR picks the slot from the RANDOM counter, so hardware needs no replacement logic.

### Cost and alternatives

| Option | \~Sites | What the OS gets |
| --- | --- | --- |
| **32-entry TLB (chosen)** | 10–13k | Demand paging, copy-on-write fork, shared text |
| Segment registers (PDP-11 style) | 5–7k | Protection and shared text; swapping, not paging |
| Base and bounds | 2–3k | Protection; whole-process swapping (V6/V7-class Unix) |

Base and bounds is the true minimum for a protected Unix; the TLB is the minimum for a paged one. 32 entries cover 128 KB at once: the text, data and stack of a typical 1979 process. The kernel runs untranslated and uses none of them. A 16-entry TLB would save about 4–5k sites and roughly double the refill traps.

## Bus, pins, pipeline and ALU

The chip uses the 68000's bus shape — 16-bit data, 24-bit physical address, 4-clock bus cycles — so the two run from the same memory and the comparison is fair.

### Pins

| Signals | Pins |
| --- | --- |
| Data D0–D15 | 16 |
| Address A1–A23 | 23 |
| Byte strobes UDS, LDS | 2 |
| AS, R/W, DTACK | 3 |
| Bus error | 1 |
| Clock, reset, halt | 3 |
| Interrupt level IPL0–IPL2 | 3 |
| Status: user/supervisor, instruction/data | 2 |
| Bus request, bus grant | 2 |
| Power and ground | 4 |
| **Total** | **59 of 64** |

### Pipeline

Three stages, hardwired: fetch; decode and register read; execute and memory. The execute stage takes 2 clocks for a simple instruction, the 68000's own microcycle. A 12-halfword instruction queue keeps fetch ahead of branches and 32-bit instructions, and keeps the halfwords it has already issued.

**Loop mode:** a taken backward Bcc or DBNZ whose target is still in the queue restarts from the queue without fetching, so a loop of up to 12 halfwords leaves the bus free for data. The CDC 6600's instruction stack did the same in 1964. J, JR, JAL, JALR, SYSCALL, ERET, MTSR, XSR, every exception, and any other taken branch discard the queue. Code that rewrites the instructions of a running loop sees the old ones until the loop exits.

Branches are not delayed. Reset starts at virtual 0x8000\_0000 (physical 0) in supervisor mode.

The bus is the bottleneck: one halfword per 500 ns cycle at 8 MHz. A mix of mostly 16-bit instructions should give roughly 1.2–1.6 million instructions per second against the 68000's \~0.7–1, and short loops run faster again in loop mode, at the speed of their data accesses. These are estimates to be measured on the emulator.

### ALU width: 32 bits

The ALU is a full 32 bits. The 68000 already carried 48 bits of adder — a 16-bit data ALU and two 16-bit address units — so one 32-bit ALU is less adder than Motorola built, not more. A Manchester-carry 32-bit ALU is roughly 2k sites.

A 16-bit ALU running each 32-bit operation in two passes would also work and is invisible to software: ALU width is an implementation choice, as the Z80's 4-bit ALU showed. It would save about 1k sites and cost little speed, since the bus is slower than the ALU either way. It is rejected because it needs a carry latch and two-pass sequencing in the control logic, and it would make address calculation for every load and store two cycles.

## C ABI sketch

int, long and pointers are 32 bits; arguments go in registers, and the hardware knows none of these conventions.

| Registers | Role | Saved by |
| --- | --- | --- |
| r0 | Zero | — |
| r1–r4 | Arguments; r1 (and r2) return the result | Caller |
| r5–r8 | Temporaries | Caller |
| r9–r13 | Saved; r13 is the frame pointer (set up by LINK) when one is needed | Callee |
| r14 | Return address (JAL writes it) | Caller |
| r15 | Stack pointer, 4-byte aligned, grows down | Callee |

| C type | Size |
| --- | --- |
| char | 1 (unsigned) |
| short | 2 |
| int, long, pointers | 4 |
| long long | 8, in register pairs |
| float, double | 4, 8 (software) |

Arguments past the fourth, and variadic arguments, go on the stack. Structs over 8 bytes return through a hidden pointer. A system call is `SYSCALL` with the call number in r1 and arguments in r2–r4; the result comes back in r1.

## Transistor budget

The estimate is 41–59k transistor sites, 60–87% of the 68000's \~68k; the middle of the range, about 50k, is a quarter smaller. These are hand estimates for NMOS depletion-load logic; the real figure comes from synthesising RTL with Yosys and counting sites from the netlist, then counting the 68000 the same way.

| Block | \~Sites (thousands) | Basis |
| --- | --- | --- |
| Control and decode (hardwired PLA) | 6–10 | \~250 product terms; no microcode ROM |
| TLB, 32 entries | 10–13 | 832 associative cells, 480 data cells, match and drivers |
| Register file, 15 × 32 bits | 4–6 | Two read ports, one write port |
| Bus interface and pads | 3–4 | 59 pins, byte lanes, 16/32-bit assembly |
| ALU, 32 bits | 2.5–3.5 | Manchester carry chain, logic functions, SLT, CLZ, index scaling |
| PC, incrementer, branch adder | 2–3 | Separate adder so branches don't wait for the ALU |
| Prefetch queue and 16-bit expansion | 3.5–5.5 | 12 halfwords with loop-mode replay; 16→32-bit expansion PLA |
| Pipeline latches and bypass | 2–4 | Two stage boundaries, one forwarding path |
| System registers | 2–3 | 9 registers, mostly 32 bits |
| Barrel shifter | 1.5–2 | 32 × 32 pass-transistor array |
| Multiply/divide unit | 2–3 | 64-bit shift register, Booth recoding for 2 bits per cycle, cycle counter, paired-result check |
| Flags and MOVEM sequencer | \~1.5 | 4 flags and saved copy; 16-bit mask, priority encoder; CAS sequencing; DBNZ reuses the ALU and branch adder |
| **Total** | **41–59** | **68000: \~68** |

The saving comes mostly from the 68000's microcode and nanocode ROMs and its complex addressing logic, which a hardwired load/store design does not need. Part of it is spent on the items below; the rest is margin against the hand estimates.

### What the headroom buys

Each item passes the 1979 rule and makes the chip faster or the OS's job easier. Together they cost about 8–10k sites, already counted in the table above.

| Addition | Gain | \~Sites | Precedent |
| --- | --- | --- | --- |
| Loop mode: a 12-halfword queue that replays short loops | Loops run on data cycles alone: 1.6–2× the 68000 on measured loops (round 3) | +1.5–2.5k | CDC 6600 instruction stack (1964) |
| 32-entry TLB instead of 16 | 128 KB reach; about half the refill traps | +4–5k | VAX-11/780 translation buffer (1977) |
| Multiply at 2 bits per cycle | MUL and MULH in \~18 cycles instead of \~34 | +1k | Booth recoding (MacSorley, 1961); IBM 360/91 |
| CLZ, count leading zeros | Float normalization and bitmap scans in one instruction | +0.3k | PDP-10 JFFO (1966); CDC 6600 normalize |
| CAS, compare and swap | Lock-free lists and counters on multiprocessors | +0.3k | IBM System/370 CS (1970) |
| Seven interrupt levels on three pins | Unix's spl levels map onto hardware | +0.3k, 1 pin | PDP-11 BR4–BR7 (1970); 68000 |
| Indexed loads; paired MUL/DIV results | Array access; one divide for both / and % (round 2) | +0.4k | VAX-11/780; System/360 D; 68000 DIVU |

**Considered and left out:**

- An on-chip instruction cache: 256 bytes is about 14k sites, past the 68000 with everything else, and loop mode gets most of its benefit for loops. The 68020 added one in 1984, with 190k transistors.
- A multiplexed 32-bit bus: it would break the 68000 bus shape that keeps the comparison fair.
- Banked supervisor registers: they save about 2 bus cycles on a trap.
- An FPU: far over budget.

## 1979 precedents

Every circuit in the 48K had run in a machine by 1979; what is new is only the combination. Dates and machines are from memory and approximate until checked against sources.

| Feature | Precedent |
| --- | --- |
| Hardwired control, no microcode | CDC 6600 (1964); MOS 6502 (1975) |
| Pipelined fetch/decode/execute | IBM Stretch (1961); CDC 6600 |
| Load/store architecture | CDC 6600 |
| Register that always reads zero; PC-relative loads and stores | CDC 6600's B0; PDP-11 PC-relative mode (reads and writes); 68000 d16(PC) |
| Condition flags N Z C V | DEC PDP-11 (1970); Motorola 68000 |
| 16 general registers | IBM System/360 (1964) |
| Mixed instruction lengths | IBM System/360 (2/4/6 bytes); CDC 6600 (15/30 bits) |
| Post-increment and pre-decrement addressing | DEC PDP-11; Motorola 68000 |
| Sign and zero extension in a register | Motorola 68000 EXT; DEC VAX-11/780 CVTBL, MOVZBL |
| Scaled-index loads | DEC VAX-11/780 (1977) index mode; IBM System/360 RX index register (1964) |
| Register-list load and store (MOVEM) | IBM System/360 LM/STM; Motorola 68000 MOVEM |
| Frame setup and teardown (LINK/UNLK) | Motorola 68000 |
| Decrement and branch (DBNZ) | PDP-11 SOB; Motorola 68000 DBcc |
| Little-endian byte order | DEC PDP-11 |
| 32 bits of adder on one chip | Motorola 68000 (1979): 48 bits across three 16-bit units |
| Barrel shifter | Mainframe shift units, e.g. CDC 6600 |
| Iterative multiply/divide hardware | PDP-11 EIS (1972); Intel 8086 (1978). Quotient and remainder from one divide: IBM System/360 D, Motorola 68000 DIVU |
| Prefetch queue | IBM Stretch; Intel 8086 |
| User/supervisor modes, privileged instructions | IBM System/360 |
| Trace bit for single-stepping | DEC PDP-11; Motorola 68000 |
| Trap on coprocessor opcodes | Motorola 68000 line-F |
| A trap number in the instruction (SYSCALL #n), with a 16-bit form | Motorola 68000 `TRAP #n` and line-A (1979) |
| Precise, restartable page faults | IBM System/360 Model 67 (1967); VAX-11/780 (1977) |
| Associative TLB | System/360 Model 67 (8 entries); VAX-11/780 (128 entries) |
| TLB entries tagged by address space | IBM System/370 Model 168 (1972) |
| Atomic swap with a locked bus cycle | System/360 TS; Intel 8086 XCHG; Motorola 68000 TAS |
| Halt until interrupt (WAIT) | Motorola 6800's WAI (1974) |
| Register exchange (XSR) | Intel 8080's XCHG (1974) |
| 16-bit data, 24-bit address, 4-clock bus | Motorola 68000 |
| Loop mode (replaying loops from the instruction queue) | CDC 6600 instruction stack (1964) |
| Multiply at 2 bits per cycle | Modified Booth recoding (MacSorley, 1961); IBM System/360 Model 91 |
| Count leading zeros | DEC PDP-10 JFFO (1966); CDC 6600 normalize |
| Compare and swap | IBM System/370 CS (1970) |
| Seven interrupt priority levels | DEC PDP-11 BR4–BR7 (1970); Motorola 68000 IPL pins (1979) |

**Ideas, not circuits** (allowed by the rule): refilling the TLB from a trap instead of hardware, hiding reference bits in software (3BSD did it on the VAX in 1979), the Popek–Goldberg conditions (1974), and choosing the 16-bit instruction set by measurement.

## What C and a real OS need

Every need of a C compiler and a demand-paged, multi-user Unix is met by a named mechanism, and the fetch-bandwidth measurements may change how, but not whether. Four rows were added in this pass: trace, coprocessor trap, finer fault causes, and the prefetch rule.

### C

| Need | Met by |
| --- | --- |
| char/short/int/long with signed and unsigned semantics | Sign- and zero-extending loads; signed and unsigned compares |
| `long long` | ADDC/SUBC with the carry flag, MULH/MULHU, register pairs |
| `*`, `/`, `%` | MUL, DIV, DIVU, REM, REMU |
| Pointers, arrays, `p++`, `*--sp` | Base + offset, post-increment, pre-decrement; scaled-index loads for a\[i\] |
| Function pointers, `switch` tables | JALR |
| Position-independent code and data | One-instruction PC-relative loads and stores (base r0) within ±64 KB; ADDPC beyond |
| `setjmp`/`longjmp`, signals | All user state is in visible registers; nothing hidden to save |
| Floating point | Software now; coprocessor opcodes trap so an FPU chip can be added later |
| Threads and locks | SWAP, CAS |

### Operating system

| Need | Met by |
| --- | --- |
| Protection between processes and kernel | User/supervisor modes; every sensitive instruction privileged |
| Demand paging, copy-on-write `fork`, shared text | Software-refilled TLB with W and G bits; precise, restartable faults |
| Fault details for the pager | BADVADDR; CAUSE separates misses on fetch/load from misses on store, and writes to read-only pages |
| Fast context switch | 6-bit ASIDs (no TLB flush); XSR swaps stacks on entry |
| Kernel access to user memory (`copyin`/`copyout`) | User space stays mapped in supervisor mode under the current ASID |
| System calls | SYSCALL, ERET |
| Clock tick, devices | Seven priority levels on three pins for the spl discipline; memory-mapped I/O in the untranslated window |
| Idle | WAIT |
| Null-pointer and stack-overflow traps | Unmapped page 0 and guard pages |
| Debugger: breakpoints | BREAK |
| Debugger: single-step (`ptrace`) | **Trace bit T in STATUS:** a trace exception after each user instruction (PDP-11, 68000) |
| FPU emulation and a later FPU chip | **Coprocessor opcodes:** one major opcode traps "coprocessor unusable" unless an FPU answers (the 68000's line-F, 1979) |
| Program loading and self-modifying code | **Prefetch rule:** a taken jump, SYSCALL or ERET discards the prefetch queue, so code written before a jump to it always runs as written |
| Running a virtual machine monitor | Popek–Goldberg-clean privileged set |
| Multiprocessor and DMA safety | SWAP and CAS with a locked bus cycle; bus request and grant pins |

**Left out on purpose:** hardware timers (an external chip, as with the 68000), execute-only or no-execute pages (unknown in 1979), integer-overflow traps (C does not use them) and hardware watchpoints.

## Open questions

- [ ] **Toolchain:** whether the assembler, emulator, C compiler and OS follow Bitty8's pattern.
