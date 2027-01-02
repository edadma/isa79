# The 48000 — a 1979-buildable CPU for C and Unix (draft spec)

The instruction set itself, bit by bit, is in [isa.md](isa.md).

## Premise and the 1979 rule

The 48000 is the CPU an unknown designer could have built in 1979, on the Motorola 68000's own process and transistor budget, if they had known everything we know now about ISAs for C and Unix. The goal is the true minimum ISA a C-based, paged, protected OS needs, and a measure of how far under the 68000 it lands.

Every hardware feature must pass two tests:

1. **Precedent:** the circuit had run in some machine by 1979 — mainframe, minicomputer or microprocessor.
2. **Budget:** the whole chip stays at or under the 68000's \~68,000 transistor sites, counted the same way for both.

Ideas are free: load/store design, precise exceptions, the Popek–Goldberg rules, compressed encodings and modern compiler technique may all be used. Circuits must be proven. Anything added later passes the same two tests, and the 1979 precedents section records each feature's precedent.

## Governing principle: fetch bandwidth

The 48000 is bound by its bus: every halfword fetched costs a 500 ns cycle, and there is no cache. Halfwords fetched and bus cycles per task are therefore the measure every user-level ISA choice answers to, not instruction simplicity.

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
- **CASE rs, bound**, the VAX-11/780's CASEL (1977): an unsigned bounds check and a jump through the table of 16-bit offsets that follows it, falling through past the table when out of range. A dense switch dispatches in 3 halfwords and 16 clocks instead of 10 and 44 (round 4).
- **Bit fields, EXTU/EXTS/INS rd, rs, pos, width**, the PDP-10's LDB and DPB (1966): they take pte_set from 82 bytes to 50 and 36% of its time off (round 4).
- **Rotates, ROL/ROR by a register and ROLI by an immediate**, the CDC 6600's circular shift (1964), the PDP-11's and the 68000's: a hash loop 27% faster (round 4). 32-bit forms only.
- **BTST/BSET/BCLR/BCHG with the bit number in a register**, the 68000's, with 16-bit forms: bitmap allocation and freeing 14 bytes and 60 clocks shorter (round 4).

Together the last four take 13% fewer bytes and 12% fewer clocks on round 4's eleven functions, for about 1.2k sites.

### Candidates under measurement

| Idea | Period source | Status |
| --- | --- | --- |
| ALU operation with a memory operand | 68000, PDP-11 | Rejected (round 2): it applies in 4 of 10 routines, always as a compare, and saves 3% |
| 16-bit encoding as the base, 32-bit as the escape | PDP-11 (16-bit words) | Kept (round 2): 32-bit-only encoding costs 52% more bus cycles |
| 8 registers in 16-bit forms, 16 in 32-bit forms | PDP-11's 8 registers | Rejected (round 2): its 3% gain comes from wider fields, and it loses 15% on call-heavy code |
| SETcc | 68000 Scc | Rejected (round 4): SLT and SLTU already do its work; it saves 4 bytes in eleven functions |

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

Two 68000 figures are estimates. utoa compiles a 32-bit by 16-bit division to two `DIVU.W`s plus shuffling. Float add includes shift time: the 68000 has no barrel shifter, and a 23-bit shift takes 54 clocks. Divide time is extra on both machines. The 48000's iterative divide takes about 34 clocks, about 8.5 bus cycles. The 68000's `DIVU.W` takes up to 140.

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
- **Divide.** utoa needs both `v % 10` and `v / 10`, so the 48000 runs two full divides per digit, about 17 bus-cycle times. When DIVU ends, the unit's shift register already holds the remainder, and the 68000's DIVU returned both. Adopted: a REM directly after a DIV of the same operands takes the leftover remainder, and MULH after MUL takes the high half (see Instruction set). This halves utoa's divide time.

#### Round 2 listings

```text
strcmp (per char)
  48000: L: LBU r4,[r2]+ ; LBU r3,[r1]+ ; BEQ end ; CMP r3,r4 ; BEQ L                 5 hw + 2
  68000: L: MOVE.B (A0)+,D0 ; BEQ.S end ; CMP.B (A1)+,D0 ; BEQ.S L                   4 w + 2
puts through putc (per char; cnt at 0, ptr at 4)
  48000: L: LW r4,[r2] ; ADDI r4,-1 ; SW r4,[r2] ; BLT flush ; LW r5,[r2+4]
            SB r3,[r5]+ ; SW r5,[r2+4] ; LBU r3,[r1]+ ; BNE L                       9 hw + 10
  68000: L: SUBQ.L #1,(A1) ; BMI flush ; MOVEA.L 4(A1),A2 (2) ; MOVE.B D0,(A2)+
            MOVE.L A2,4(A1) (2) ; MOVE.B (A0)+,D0 ; BNE.S L                         9 w + 10
utoa (per digit; r5 = 10)
  48000: L: REMU r4,r1,r5 (32) ; ADDI r4,48 (32) ; SB r4,-[r2] ; DIVU r1,r1,r5 (32) ; BNE L
                                                                                    8 hw + 1, + 2 divides
  8-reg: ADDI r4,48 fits simm8                                                      7 hw + 1
  68000: two DIVU.W with SWAP/MOVE.W shuffles ; ADDI.B #'0' ; MOVE.B -(A0) ; TST ; BNE
                                                                                   ~15 w + 1, + 2 divides
wakeup scan (per proc; sizeof(proc) = 64, p_wchan at 36)
  48000: L: LW r4,[r2+36] ; CMP r4,r1 ; BEQ found ; ADDI r2,64 (32) ; CMP r2,r3 ; BLO L
                                                                                    7 hw + 2
  8-reg: the LW and the ADDI are 16-bit                                             6 hw + 2
  68000: L: CMP.L 36(A0),D0 (2) ; BEQ.S ; LEA 64(A0),A0 (2) ; CMPA.L A1,A0 ; BCS.S L   7 w + 2
buffer hash lookup (per node, block number differs; b_blkno at 32, chain at 4)
  48000: L: LW r4,[r1+32] ; CMP r4,r2 ; BNE next ; ... next: LW r1,[r1+4] ; BNE L   5 hw + 4
  68000: L: CMP.L 32(A0),D0 (2) ; BNE.S ; ... MOVE.L 4(A0),D1 (2) ; MOVEA.L D1,A0 ; BNE.S L
                                                                                    7 w + 4
malloc free-list walk (per block)
  48000: L: LW r5,[r3+4] ; CMP r5,r1 ; BHS found ; CMP r3,r4 ; BEQ more ; MV r2,r3 ; LW r3,[r3] ; J L
                                                                                    8 hw + 4
  68000: L: CMP.L 4(A0),D0 (2) ; BLS.S ; CMPA.L A2,A0 ; BEQ.S ; MOVEA.L A0,A1 ; MOVEA.L (A0),A0 ; BRA.S L
                                                                                    8 w + 4
qsort partition, comparator returns *(int*)a - *(int*)b (per element, no swap)
  48000: L: LW r1,[r9] ; LW r2,[r13] ; JALR r11 ; CMPI r1,0 ; BGE skip ; ...
         skip: ADDI r9,4 ; CMP r9,r10 ; BLS L                                       8 hw + 4
         cmp: LW r1,[r1] ; LW r2,[r2] ; SUB r1,r2 ; JR r14                          4 hw + 4
  8-reg: five values live across the call, four low callee-saved: one stack reload  +1 hw + 2
  68000: L: MOVE.L (A5),-(SP) ; MOVE.L (A2),-(SP) ; JSR (A4) ; ADDQ.L #8,SP ; TST.L D0 ; BGE.S
         ... ADDQ.L #4,A2 ; CMPA.L D7,A2 ; BLS.S L                                  9 w + 10
         cmp: MOVEA.L 4(SP),A0 (2) ; MOVEA.L 8(SP),A1 (2) ; MOVE.L (A0),D0 ; SUB.L (A1),D0 ; RTS
                                                                                    7 w + 10
float add, same signs, truncating (per call, carry path)
  48000: 2x unpack exponent (MV, SRLI, ANDI 32) ; mantissa mask (LUI + ORI) ;
         2x mantissa (MV, AND, OR hidden bit from LUI) ; MV+SUB ; CMPI ; BGT ; SRL ; ADD ;
         LUI+AND+BEQ carry test ; SRLI ; ADDI ; LUI+AND sign ; SLLI ; OR ; AND ; OR ; JR
                                                                                    33 instructions, 40 hw
  8-reg: 3-operand shifts and SUB drop three MVs                                    37 hw
  68000: same steps; LSR.L/LSL.L by 23 take 54 clocks each; ANDI.L and MOVE.L # take 3 words
                                                                                    47 w + 6, ~35 more in shift time
switch, 64 dense cases (per dispatch)
  48000: ADDI r1,-32 ; CMPI r1,63 (32) ; BHI dflt ; SLLI r1,2 ; ADDPC r5,tab (32) ;
         ADD r5,r1 ; LW r5,[r5] ; JR r5                                             10 hw + 2
  68000: SUBI.W #32,D0 (2) ; CMPI.W #63,D0 (2) ; BHI.S ; ADD.W D0,D0 ;
         MOVE.W tab(PC,D0.W),D0 (2) ; JMP tab(PC,D0.W) (2)                          8 w + 1
global counter++
  48000: LW r1,[pc+x] (32) ; ADDI r1,1 ; SW r1,[pc+x] (32)                          5 hw + 4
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

### Round 4: what the 68000 has

Five instructions the 68000 or its contemporaries had and the 48000 lacks, measured on eleven whole C functions rather than inner loops, so that the same corpus also answers the larger question: which of the two chips is denser, and which is faster at the same clock.

| Candidate | Period source |
| --- | --- |
| `CASE rs, #bound`: bounds check, then a jump through a table of 16-bit offsets that follows the instruction | VAX-11/780 CASEL (1977) |
| Bit fields: `EXTU`/`EXTS rd, rs, pos, width` (extract) and `INS rd, rs, pos, width` (insert) | PDP-10 LDB/DPB (1966) |
| `SETcc rd`: rd ← 1 if the condition holds, else 0 | 68000 Scc |
| Rotates: `ROL`/`ROR` by a register, `ROLI` by an immediate | CDC 6600 circular shift (1964), PDP-11, 68000 |
| `BTST`/`BSET`/`BCLR`/`BCHG rd, rs`: test or change the bit of rd numbered by rs | 68000 |

The rules are round 2's: no loop reversal, no division by reciprocal multiplication. Both chips get the same compiler, which:

- selects instructions as a modern one does, recognising what a peephole sees: a rotate written as two shifts and an OR, an insert written as a mask and an OR, the 68000's `x >> 31` as ADD/SUBX/NEG and its shifts by 16 or more through SWAP;
- keeps a struct's word in a register across consecutive bit-field assignments, but never merges two fields into one operation;
- passes the 48000's arguments in r1–r4 (§ C ABI sketch). On the 68000 it pushes them, calls with BSR.W, has the caller pop them, and treats D0–D1/A0–A1 as scratch, as its compilers did.

Two measures:

- **Bytes:** the function plus one call site, in which the caller's values start in callee-saved registers. The 48000 moves each into r1–r4; the 68000 pushes each with `MOVE.L` and pops them with ADDQ or LEA.
- **Clocks:** one call with the stated input, call site included, at 4 clocks per bus cycle on both chips. The 48000's figures come from [timing.md](timing.md)'s model. **Every current-48000 figure was run** on `k48as`/`k48ld`/`k48emu --stats`, with a driver's own instructions subtracted. The hash and pte_set candidate versions were run with stand-ins of the same length. The other candidate figures are the run figures with the replaced instructions' clocks exchanged. The 68000's figures come from Motorola's instruction and effective-address timing tables, fetches included. ≈ marks a total that uses `ANDI.L #,Dn` (16 clocks, given as 14 in some tables) or `MOVE.L Dn,d(An,Xn)` (18).

```c
char *strcpy(char *d, const char *s)
{ char *r = d; while ((*d++ = *s++) != 0) ; return r; }

struct node { struct node *next; int key; };
void insert(struct node **pp, struct node *n)            /* keep the list sorted */
{ while (*pp && (*pp)->key < n->key) pp = &(*pp)->next; n->next = *pp; *pp = n; }

struct tree { struct tree *left, *right; int val; };
int count(struct tree *t)
{ if (t == 0) return 0; return 1 + count(t->left) + count(t->right); }

struct vm { int *pc, *sp, *vars; };
enum { HALT, PUSH, LOAD, STORE, ADD, SUB, LT, EQ, JZ, JMP };
int step(struct vm *m)                                    /* one instruction of a stack machine */
{
    int *pc = m->pc, *sp = m->sp;
    switch (*pc++) {
    case PUSH:  *--sp = *pc++; break;
    case LOAD:  *--sp = m->vars[*pc++]; break;
    case STORE: m->vars[*pc++] = *sp++; break;
    case ADD:   sp[1] += sp[0]; sp++; break;
    case SUB:   sp[1] -= sp[0]; sp++; break;
    case LT:    sp[1] = sp[1] < sp[0]; sp++; break;
    case EQ:    sp[1] = sp[1] == sp[0]; sp++; break;
    case JZ:    if (*sp++ == 0) pc += *pc; else pc++; break;
    case JMP:   pc += *pc; break;
    default:    return 0;
    }
    m->pc = pc; m->sp = sp; return 1;
}

struct pte { unsigned pfn:20, prot:3, valid:1, mod:1, ref:1, :6; };
int pte_set(struct pte *p, unsigned pfn, unsigned prot)  /* 1 if the old page needs writing back */
{
    int dirty = p->valid && p->mod;
    p->pfn = pfn; p->prot = prot; p->valid = 1; p->mod = 0; p->ref = 0;
    return dirty;
}

struct fu { int sign, exp; unsigned mant; };
void funpack(unsigned f, struct fu *u)                    /* IEEE single, normal numbers */
{ u->sign = f >> 31; u->exp = (int)((f >> 23) & 0xff) - 127; u->mant = (f & 0x7fffff) | 0x800000; }
unsigned fpack(struct fu *u)
{ return (u->sign << 31) | ((u->exp + 127) << 23) | (u->mant & 0x7fffff); }

unsigned hash(const char *s)
{ unsigned h = 0; int c; while ((c = *s++) != 0) h = ((h << 5) | (h >> 27)) ^ c; return h; }

int balloc(unsigned *map, int nwords)                     /* find a clear bit, set it, return its number */
{
    int i, b;
    for (i = 0; i < nwords; i++)
        if (map[i] != ~0u) {
            for (b = 0; map[i] & (1u << b); b++) ;
            map[i] |= 1u << b;
            return i * 32 + b;
        }
    return -1;
}
void bfree(unsigned *map, int n) { map[n >> 5] &= ~(1u << (n & 31)); }

int before(int a, int b, int c, int d) { return a == b && c < d; }
```

The bit fields are allocated from bit 0 on the 48000 (pfn 0–19, prot 20–22, valid 23, mod 24, ref 25) and from bit 31 on the 68000, as its compilers did. Neither choice favours either chip.

Bytes, function plus one call site. "All five" adds every candidate, with 16-bit forms for SETcc and ROLI. "Adopted" adds the four recommended below.

| Function (input) | Current 48000 | 48000 + all five | 48000 + adopted | 68000 |
| --- | --- | --- | --- | --- |
| strcpy (12 characters) | 18 | 18 | 18 | 26 |
| insert (key 25 into 10, 20, 30, 40) | 30 | 30 | 30 | 48 |
| count (a full tree of 7 nodes) | 40 | 40 | 40 | 50 |
| step (9 steps: one pass of `while (i < 10) i = i + 1;`) | 162 | 146 | 148 | 184 |
| pte_set (valid, unmodified) | 82 | 48 | 48 | 90 |
| funpack (−π) | 40 | 38 | 38 | 64 |
| fpack (−π) | 30 | 26 | 26 | 52 |
| hash ("nextword") | 28 | 22 | 24 | 28 |
| balloc (word 0 full, word 1 = 0x7F) | 64 | 56 | 56 | 74 |
| bfree (bit 39) | 32 | 26 | 26 | 36 |
| before (true) | 26 | 24 | 26 | 46 |
| **Total** | **552** | **474** | **480** | **698** |

Clocks, same inputs:

| Function | Current 48000 | 48000 + all five | 48000 + adopted | 68000 |
| --- | --- | --- | --- | --- |
| strcpy | 164 | 164 | 164 | 386 |
| insert | 148 | 148 | 148 | 342 |
| count | 1,004 | 1,004 | 1,004 | 1,858 |
| step (9 calls) | 1,480 | 1,228 | 1,228 | 2,748 |
| pte_set | 168 | 104 | 104 | ≈332 |
| funpack | 104 | 100 | 100 | ≈244 |
| fpack | 84 | 76 | 76 | ≈210 |
| hash | 184 | 130 | 134 | 456 |
| balloc | 232 | 184 | 184 | ≈528 |
| bfree | 80 | 68 | 68 | 178 |
| before | 44 | 48 | 44 | 180 |
| **Total** | **3,692** | **3,254** | **3,254** | **≈7,462** |

Each candidate alone, against the current 48000 over the whole corpus:

| Candidate | Encoding | Clocks | \~Sites | Applies in | Gain alone | Verdict |
| --- | --- | --- | --- | --- | --- | --- |
| `CASE rs, #bound` | Major 29, I format: rs the selector, simm17 the bound (≥ 0), rd = 0. The `.half` table follows; out of range falls through past it | 12 in range (2 fetches, 1 data cycle), 8 out | 0.4k | step | 14 bytes, 252 clocks | **Adopt** |
| `EXTU`, `EXTS`, `INS` | Major 30, I format: pos in bits 19:15, width − 1 in 24:20, operation in 26:25 | 8 (one ALU pass) | 0.5k | pte_set, funpack, fpack | 38 bytes, 72 clocks | **Adopt** |
| `ROLI`; `ROL`, `ROR` | SHI kind 3 (a right rotate by n is ROLI by 32 − n); OP functions 13, 14 | As the shifts | 0.1k | hash | 4 bytes, 50 clocks (16-bit ROLI: 6, 54) | **Adopt**, 32-bit forms only |
| `BTST`, `BSET`, `BCLR`, `BCHG` | OP functions 28–31; 16-bit forms in quadrant 1, op5 28 (x: BTST, BSET) and op5 29 (BCLR, BCHG) | As ALU | 0.2k | balloc, bfree, pte_set | 24 bytes, 80 clocks (32-bit only: 12, 52) | **Adopt**, with 16-bit forms |
| `SETcc rd` | 16-bit quadrant 1 op5 7 (d = rd, s = condition); OP function 19 | 4 | 0.1k | step, before | 4 bytes, −4 clocks | **Reject** |

#### What the numbers say

- **CASE: adopt.** A dense switch's dispatch goes from 10 halfwords and 44 clocks to 3 halfwords and 16: an ADDI removes the lowest case, then CASE. The bounds test's branch goes too, because the default code follows the table. The interpreter's step loses 14 bytes and 17% of its time. The 68000's best dispatch is 9 words and 58 clocks, so switch dispatch, the last place round 2 left the 68000 ahead, now runs 3.6 times as fast on the 48000. In this corpus CASE pays only in the function written to show it, but every dense switch is such a function: lexers, printf, interpreters, a kernel's ioctl. It costs about 0.4k sites. The compare is CMPI's, the table address comes from the indexed load's scaled adder, and the loaded halfword feeds the branch adder. (Round 2's dispatch listing let ADDPC reach the table alone. ADDPC adds a multiple of 2 KB, so the real sequence needs an ADDI as well; the 10 halfwords here include it.)
- **Bit fields: adopt.** They cut pte_set from 82 to 50 bytes and 36% of its time, and take 1–2 halfwords out of funpack and fpack. `INS rd, r0, pos, 1` clears a bit and `EXTU` of a 1-bit field tests one, so the 68000's BTST and BCLR by immediate bit number come with them. Here the 48000 passes the 68000, which has no bit-field instructions; they arrived with the 68020 in 1984. With BSET, pte_set takes 48 bytes and 104 clocks against the 68000's 90 and 332. The barrel shifter's 32 × 32 array already rotates, and its fill mask is a thermometer code of the shift. Bit fields add a second mask for the width and a merge with rd, about 0.5k sites.
- **Rotates: adopt the 32-bit forms.** They pay only in hash, the function written to show them: 2 halfwords, and 50 clocks (27%) over an eight-letter name. They cost about 0.1k sites, because the shifter is already a rotator and the bit-field unit needs the rotate path anyway, and the encodings (SHI kind 3, OP 13–14) were free. A 16-bit ROLI would save one more halfword per rotate. One function does not earn a quadrant-1 slot.
- **Bit operations by register number: adopt, with 16-bit forms.** balloc and bfree lose 14 bytes and 60 clocks. balloc's inner test loop replays in 6 clocks per bit instead of 10. On top of INS they add little to bit-field code: a constant bit is set by LI and BSET, a halfword shorter than LUI and OR. The 16-bit forms double the gain over 32-bit-only forms and take 1,024 of the 3,072 reserved encodings. A kernel keeps many sets as bitmaps (signal masks, free maps, run queues), and `x |= 1 << n` is common C. Cost: about 0.2k sites, a 5-to-32 decoder on the ALU's second input. BTST sets Z when the bit is 0, as the 68000's does; the other three set Z from the bit's old value.
- **SETcc: reject.** SLT, SLTU and SLTIU already give 0 or 1 for ordered compares, so SETcc gains a halfword only on `==` and `!=`. It saves 4 bytes in the corpus: in the interpreter's EQ arm, and in a branch-free `before` that then runs 4 clocks slower than the branching one. The 68000's Scc writes 0 or −1 and needs a clear and a NEG.B to make C's 1, so the 68000 gains nothing from it either.
- **Density.** The current 48000 is 21% smaller than the 68000 (552 bytes against 698), and 31% smaller with the four adopted (480). It is smaller or equal in every function. The two closest cases are the ones where the 68000 has what the 48000 lacks. In hash, its function body is 20 bytes against 22 because of ROL; the call site makes the totals equal. pte_set comes within 8 bytes thanks to BSET and BCLR by immediate. The widest gaps (funpack, fpack, insert, `before`) come from two sources. Every 68000 function reloads its arguments from the stack with 4-byte instructions. And a 32-bit constant costs it a 6-byte `ANDI.L #`, where the 48000 uses two shifts.
- **Speed at the same clock.** The current 48000 takes 3,692 clocks against the 68000's ≈7,462, 2.0 times as fast. With the four adopted it takes 3,254, 2.3 times as fast. The ratio runs from 1.9 (count and step, where both chips spend their time on calls and memory) to 4.1 (`before`, which is mostly the 68000's four argument pushes). In between, the 48000 gains from loops in loop mode (strcpy, hash, balloc) and from its barrel shifter (funpack, fpack and pte_set, where the 68000 shifts one bit per 2 clocks).
- **The 48000 figure is optimistic about taken branches.** Its model charges no refill bubble after a taken jump or branch outside loop mode (timing.md), while the 68000's tables include its refill. The corpus has 100 such transfers. Charging each a full bus cycle gives 4,092 and 3,654 clocks: 1.8 and 2.0 times as fast as the 68000.

**Verdict.** Without the candidates the 48000 already beats the 68000 on both counts: about a fifth smaller and twice as fast at the same clock. The 68000's real advantages were switch dispatch and bit manipulation. CASE takes switch dispatch from it, bit fields go past it in bit manipulation, and rotates and register-numbered bit operations draw level with it. Together the four cost about 1.2k sites, which would make the estimate 42–60k, still under the 68000's \~68k. With them the 48000 is about 30% smaller and over twice as fast on this corpus. SETcc is left out because SLT already does its work.

* The listings

  ```text
  Current 48000 (16-bit unless marked 32)
  strcpy   MV r3,r1 ; 1: LBU r4,[r2]+ ; SB r4,[r3]+ ; BNE 1b ; JR r14                              5 hw
  insert   LW r4,[r2+4] ; 1: LW r3,[r1] ; BEQ 2f ; LW r5,[r3+4] ; CMP r5,r4 ; BGE 2f ; MV r1,r3 ; BRA 1b
           2: SW r3,[r2] ; SW r2,[r1] ; JR r14                                                    11 hw
  count    CMPI r1,0 ; BEQ 1f ; MOVEM -[r15],{r9-r10,r14} (32) ; MV r9,r1 ; LW r1,[r1] ; CALL count (32)
           MV r10,r1 ; LW r1,[r9+4] ; CALL count (32) ; ADD r1,r10 ; ADDI r1,1
           MOVEM {r9-r10,pc},[r15]+ (32) ; 1: JR r14                                              17 hw
  step     LW r2,[r1] ; LW r3,[r1+4] ; LW r4,[r2]+ ; ADDI r4,-1 ; CMPI r4,8 ; BHI halt
           1: ADDPC r5,0 (32) ; ADDI r5,tab-1b ; LH r6,[r5+r4*2] (32) ; ADD r5,r6 ; JR r5 ; tab: 9 x .half
           push:  LW r6,[r2]+ ; SW r6,-[r3] ; BRA done
           load:  LW r6,[r2]+ ; LW r7,[r1+8] ; LW r6,[r7+r6*4] (32) ; SW r6,-[r3] ; BRA done
           store: LW r6,[r2]+ ; LW r7,[r1+8] ; SLLI r6,2 ; ADD r7,r6 ; LW r6,[r3]+ ; SW r6,[r7] ; BRA done
           add:   LW r6,[r3]+ ; LW r7,[r3] ; ADD r7,r6 ; SW r7,[r3] ; BRA done            (sub: SUB)
           lt:    LW r6,[r3]+ ; LW r7,[r3] ; SLT r7,r7,r6 (32) ; SW r7,[r3] ; BRA done
           eq:    LW r6,[r3]+ ; LW r7,[r3] ; SUB r7,r6 ; SLTIU r7,r7,1 (32) ; SW r7,[r3] ; BRA done
           jz:    LW r6,[r3]+ ; BNE 2f ; LW r6,[r2] ; SLLI r6,2 ; ADD r2,r6 ; BRA done ; 2: ADDI r2,4 ; BRA done
           jmp:   LW r6,[r2] ; SLLI r6,2 ; ADD r2,r6
           done:  SW r2,[r1] ; SW r3,[r1+4] ; LI r1,1 ; JR r14 ; halt: LI r1,0 ; JR r14   69 hw + 18-byte table
  pte_set  LW r4,[r1] ; LI r6,0 ; MV r5,r4 ; SLLI r5,7 ; BPL 1f ; SLLI r5,1 ; BPL 1f ; LI r6,1   (mod, then valid, to bit 31)
           1: SRLI r4,20 ; SLLI r4,20 ; MV r5,r2 ; SLLI r5,12 ; SRLI r5,12 ; OR r4,r5             (pfn)
           ANDI r5,r3,7 (32) ; SLLI r5,20 ; LUI r7,0xE00 (32) ; OR r4,r7 ; XOR r4,r7 ; OR r4,r5    (prot)
           LUI r7,0x1000 (32) ; OR r4,r7                                                           (valid = 1)
           LUI r7,0x2000 (32) ; OR r4,r7 ; XOR r4,r7 ; the same with 0x4000                        (mod = 0, ref = 0)
           SW r4,[r1] ; MV r1,r6 ; JR r14                                                         36 hw
  funpack  MV r3,r1 ; SRLI r3,31 ; SW r3,[r2] ; MV r3,r1 ; SLLI r3,1 ; SRLI r3,24 ; ADDI r3,r3,-127 (32)
           SW r3,[r2+4] ; SLLI r1,9 ; SRLI r1,9 ; LUI r3,0x1000 (32) ; OR r1,r3 ; SW r1,[r2+8] ; JR r14   16 hw
  fpack    LW r2,[r1] ; SLLI r2,31 ; LW r3,[r1+4] ; ADDI r3,r3,127 (32) ; SLLI r3,23 ; OR r2,r3
           LW r1,[r1+8] ; SLLI r1,9 ; SRLI r1,9 ; OR r1,r2 ; JR r14                               12 hw
  hash     MV r2,r1 ; LI r1,0 ; BRA 2f ; 1: MV r4,r1 ; SLLI r1,5 ; SRLI r4,27 ; OR r1,r4 ; XOR r1,r3
           2: LBU r3,[r2]+ ; BNE 1b ; JR r14                                                      11 hw
  balloc   LI r3,0 ; BRA 2f ; 1: LW r5,[r1+r3*4] (32) ; CMPI r5,-1 ; BNE 3f ; ADDI r3,1
           2: CMP r3,r2 ; BLT 1b ; LI r1,-1 ; JR r14
           3: LI r4,0 ; BRA 5f ; 4: ADDI r4,1 ; 5: LI r6,1 ; SLL r6,r4 ; AND r6,r5 ; BNE 4b
           LI r6,1 ; SLL r6,r4 ; OR r5,r6 ; SLLI r3,2 ; ADD r1,r3 ; SW r5,[r1]
           SLLI r3,3 ; ADD r3,r4 ; MV r1,r3 ; JR r14                                              28 hw
  bfree    MV r3,r2 ; SRAI r3,5 ; LW r4,[r1+r3*4] (32) ; LI r5,1 ; SLL r5,r2 ; OR r4,r5 ; XOR r4,r5
           SLLI r3,2 ; ADD r1,r3 ; SW r4,[r1] ; JR r14                                            12 hw
  before   CMP r1,r2 ; BNE 1f ; SLT r1,r3,r4 (32) ; JR r14 ; 1: LI r1,0 ; JR r14                 7 hw
  call     MV r1,r9 ; ... one MV per argument ; CALL f (32)

  48000 with the candidates (only what changes)
  step     ... LW r4,[r2]+ ; ADDI r4,-1 ; CASE r4,8 (32) ; tab: 9 x .half ; halt: LI r1,0 ; JR r14
                                                                        dispatch 6 hw instead of 13
           eq: ... CMP r7,r6 ; SEQ r7 ... (SETcc: 1 hw fewer; lt's CMP + SLT ties SLT r7,r7,r6)
  pte_set  LW r4,[r1] ; EXTU r6,r4,24,1 (32) ; BEQ 1f ; EXTU r6,r4,23,1 (32)     (a 1-bit field is the boolean)
           1: INS r4,r2,0,20 (32) ; INS r4,r3,20,3 (32) ; LI r7,23 ; BSET r4,r7
           INS r4,r0,24,1 (32) ; INS r4,r0,25,1 (32) ; SW r4,[r1] ; MV r1,r6 ; JR r14             19 hw
  funpack  EXTU r3,r1,23,8 (32) in place of MV r3,r1 ; SLLI r3,1 ; SRLI r3,24                    15 hw
  fpack    LW r2,[r1] ; SLLI r2,31 ; LW r3,[r1+4] ; ADDI r3,r3,127 (32) ; LW r1,[r1+8]
           INS r1,r3,23,9 (32) ; OR r1,r2 ; JR r14                                                10 hw
  hash     1: ROLI r1,r1,5 (32) ; XOR r1,r3 in place of MV ; SLLI ; SRLI ; OR ; XOR                9 hw
  balloc   5: BTST r5,r4 ; BNE 4b ... BSET r5,r4  in place of LI ; SLL ; AND and LI ; SLL ; OR    24 hw
  bfree    BCLR r4,r2 in place of LI r5,1 ; SLL r5,r2 ; OR r4,r5 ; XOR r4,r5                       9 hw
  before   CMP r1,r2 ; SEQ r1 ; CMP r3,r4 ; SLT r5 ; AND r1,r5 ; JR r14  (SETcc, branch-free)    6 hw

  68000 (bytes per function, call site excluded)
  strcpy   MOVEA.L 4(SP),A0 ; MOVEA.L 8(SP),A1 ; MOVE.L A0,D0 ; 1: MOVE.B (A1)+,(A0)+ ; BNE.S 1b ; RTS    16
  insert   MOVEA.L 4(SP),A0 ; MOVEA.L 8(SP),A1 ; MOVE.L 4(A1),D1 ; 1: MOVE.L (A0),D0 ; BEQ.S 2f
           MOVEA.L D0,A1 ; CMP.L 4(A1),D1 ; BLE.S 2f ; MOVEA.L A1,A0 ; BRA.S 1b
           2: MOVEA.L 8(SP),A1 ; MOVE.L (A0),(A1) ; MOVE.L A1,(A0) ; RTS                           38
  count    MOVE.L 4(SP),D0 ; BEQ.S 1f ; MOVEM.L D7/A5,-(SP) ; MOVEA.L D0,A5 ; MOVE.L (A5),-(SP)
           BSR.W _count ; ADDQ.L #4,SP ; MOVE.L D0,D7 ; MOVE.L 4(A5),-(SP) ; BSR.W _count ; ADDQ.L #4,SP
           ADD.L D7,D0 ; ADDQ.L #1,D0 ; MOVEM.L (SP)+,D7/A5 ; 1: RTS                                42
  step     MOVEM.L A2-A3,-(SP) ; MOVEA.L 12(SP),A1 ; MOVEA.L (A1),A0 ; MOVEA.L 4(A1),A2 ; MOVE.L (A0)+,D0
           SUBQ.L #1,D0 ; MOVEQ #8,D1 ; CMP.L D1,D0 ; BHI.S halt ; ADD.W D0,D0
           MOVE.W tab(PC,D0.W),D0 ; JMP tab(PC,D0.W) ; tab: 9 x .W
           push:  MOVE.L (A0)+,-(A2) ; BRA.S done
           load:  MOVE.L (A0)+,D0 ; ADD.L D0,D0 ; ADD.L D0,D0 ; MOVEA.L 8(A1),A3
                  MOVE.L 0(A3,D0.L),-(A2) ; BRA.S done             (store: MOVE.L (A2)+,0(A3,D0.L))
           add:   MOVE.L (A2)+,D0 ; ADD.L D0,(A2) ; BRA.S done                                  (sub: SUB.L)
           lt:    MOVE.L (A2)+,D0 ; MOVEQ #0,D1 ; CMP.L (A2),D0 ; SGT D1 ; NEG.B D1 ; MOVE.L D1,(A2) ; BRA.S done
                                                                                                 (eq: SEQ)
           jz:    TST.L (A2)+ ; BNE.S 1f ; MOVE.L (A0),D0 ; ADD.L D0,D0 ; ADD.L D0,D0 ; ADDA.L D0,A0
                  BRA.S done ; 1: ADDQ.L #4,A0 ; BRA.S done
           jmp:   MOVE.L (A0),D0 ; ADD.L D0,D0 ; ADD.L D0,D0 ; ADDA.L D0,A0
           done:  MOVE.L A0,(A1) ; MOVE.L A2,4(A1) ; MOVEQ #1,D0 ; MOVEM.L (SP)+,A2-A3 ; RTS
           halt:  MOVEQ #0,D0 ; MOVEM.L (SP)+,A2-A3 ; RTS                                      158 + 18-byte table
  pte_set  MOVEA.L 4(SP),A0 ; MOVE.L (A0),D0 ; MOVEQ #0,D1 ; BTST #7,D0 ; BEQ.S 1f ; BTST #8,D0 ; BEQ.S 1f
           MOVEQ #1,D1 ; 1: MOVEA.L D1,A1
           ANDI.L #$FFF,D0 ; MOVE.L 8(SP),D1 ; LSL.L #8,D1 ; LSL.L #4,D1 ; OR.L D1,D0            (pfn, bits 31-12)
           ANDI.W #$F1FF,D0 ; MOVE.L 12(SP),D1 ; ANDI.W #7,D1 ; LSL.W #8,D1 ; ADD.W D1,D1 ; OR.W D1,D0   (prot)
           BSET #8,D0 ; BCLR #7,D0 ; BCLR #6,D0 ; MOVE.L D0,(A0) ; MOVE.L A1,D0 ; RTS             76
  funpack  MOVE.L 4(SP),D0 ; MOVEA.L 8(SP),A0 ; MOVE.L D0,D1 ; ADD.L D1,D1 ; SUBX.L D1,D1 ; NEG.L D1
           MOVE.L D1,(A0) ; MOVE.L D0,D1 ; SWAP D1 ; LSR.W #7,D1 ; ANDI.W #$FF,D1 ; SUBI.W #127,D1
           EXT.L D1 ; MOVE.L D1,4(A0) ; ANDI.L #$7FFFFF,D0 ; BSET #23,D0 ; MOVE.L D0,8(A0) ; RTS     54
  fpack    MOVEA.L 4(SP),A0 ; MOVE.L (A0),D0 ; ROR.L #1,D0 ; ANDI.L #$80000000,D0 ; MOVE.L 4(A0),D1
           ADDI.W #127,D1 ; SWAP D1 ; CLR.W D1 ; LSL.L #7,D1 ; OR.L D1,D0 ; MOVE.L 8(A0),D1
           ANDI.L #$7FFFFF,D1 ; OR.L D1,D0 ; RTS                                                    44
  hash     MOVEA.L 4(SP),A0 ; MOVEQ #0,D0 ; MOVEQ #0,D1 ; BRA.S 2f ; 1: ROL.L #5,D0 ; EOR.L D1,D0
           2: MOVE.B (A0)+,D1 ; BNE.S 1b ; RTS                                                      20
  balloc   MOVEA.L 4(SP),A0 ; MOVE.L 8(SP),D1 ; MOVEQ #0,D0 ; BRA.S 2f
           1: MOVEA.L D0,A1 ; ADDA.L A1,A1 ; ADDA.L A1,A1 ; CMPI.L #-1,0(A0,A1.L) ; BNE.S 3f ; ADDQ.L #1,D0
           2: CMP.L D1,D0 ; BLT.S 1b ; MOVEQ #-1,D0 ; RTS
           3: MOVE.L 0(A0,A1.L),D1 ; MOVEQ #0,D0 ; BRA.S 5f ; 4: ADDQ.L #1,D0 ; 5: BTST D0,D1 ; BNE.S 4b
           BSET D0,D1 ; MOVE.L D1,0(A0,A1.L) ; MOVE.L A1,D1 ; LSL.L #3,D1 ; ADD.L D1,D0 ; RTS        64
  bfree    MOVEA.L 4(SP),A0 ; MOVE.L 8(SP),D0 ; MOVE.L D0,D1 ; ASR.L #5,D1 ; ADD.L D1,D1 ; ADD.L D1,D1
           ADDA.L D1,A0 ; MOVE.L (A0),D1 ; BCLR D0,D1 ; MOVE.L D1,(A0) ; RTS                       26
  before   MOVE.L 4(SP),D0 ; CMP.L 8(SP),D0 ; BNE.S 1f ; MOVE.L 12(SP),D1 ; MOVEQ #0,D0
           CMP.L 16(SP),D1 ; SLT D0 ; NEG.B D0 ; RTS ; 1: MOVEQ #0,D0 ; RTS                        30
  call     MOVE.L Dn,-(SP) per argument ; BSR.W _f ; ADDQ.L #4n,SP (LEA 4n(SP),SP past 8 bytes)
  ```

## Programmer's model

The 48000 has 16 interchangeable 32-bit registers, a separate PC, four condition flags, and two privilege modes.

| Item | Definition |
| --- | --- |
| General registers | r0–r15, 32 bits; **r0 always reads 0**, writes are discarded |
| Conventional roles (ABI, not hardware) | r14 = link register, r15 = stack pointer |
| PC | 32 bits, not a general register; instructions are 2-byte aligned. A load, store or JALR whose base field names r0 addresses relative to the PC |
| Condition flags | N, Z, C, V in STATUS. ALU operations and loads set N and Z; add, subtract, compare, shift and rotate set C and V; the bit operations (BTST, BSET, BCLR, BCHG) set Z alone, from the bit's old value; stores, branches, CASE and MOVEM leave them alone |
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
| I | signed 17-bit immediate | ALU with immediate, loads, JALR, CASE (the bound), bit fields (pos, width − 1 and operation) |
| S | signed 17-bit offset; rd field holds the value to store | Stores |
| M | 16-bit register mask (30:15), load/store and direction bits | MOVEM, with rs as the base |
| B | 21-bit offset in halfwords (±2 MB) in bits 31:11; condition in the rd field | Bcc |
| U | 21-bit immediate in bits 31:11 (takes over the rs field) | LUI, ADDPC |
| J | 21-bit offset in halfwords (±2 MB) in bits 31:11; rd = link | JAL |

Any 32-bit constant takes two instructions: `LUI rd, hi21` then `ORI rd, rd, lo11`. Every 32-bit immediate is sign-extended, so `ANDI rd, rs, -4` aligns down.

**PC-relative access.** In loads, stores and JALR, a base field of r0 means the address of the instruction itself. `LW rd, [pc+simm17]` reads or writes anything within ±64 KB in one 32-bit instruction: globals, constants and `switch` tables in a 1979-sized program, with no register reserved for them as the Mac's A5 was. Farther data takes ADDPC and a load or store. Unlike the 68000, which allowed PC-relative reads only, writes are allowed too.

Every bit of every encoding, flag rule, edge case, system register layout, exception priority and the reset state is defined in [isa.md](isa.md).

### 16-bit forms

The 16-bit set was chosen by measuring hand-compiled C (rounds 1 and 2). Word loads and stores fill a whole quadrant, which buys them a 5-bit offset; SYSCALL #n takes 8 slots, the four bit operations 2, and 4 of the 96 stay reserved for forms a larger corpus may earn.

| Form | Instructions | Fields |
| --- | --- | --- |
| Two-register | MV, ADD, ADDC, SUB, SUBC, AND, OR, XOR, SLL, SRL, SRA, CMP, BTST, BSET, BCLR, BCHG, JR, JALR, UNLK | rd, rs (rd is also a source) |
| Small immediate | ADDI rd, simm6; LI rd, simm6; CMPI rd, simm6; SLLI/SRLI/SRAI rd, uimm5 | rd, 6-bit immediate |
| Stack | LW/SW rd, \[r15 + uimm6×4\] (0–252) | rd, 6-bit offset |
| Short memory | LW/SW rd, \[rs + uimm5×4\] (0–124); LBU/SB rd, \[rs + uimm3\] | rd, rs, 5- or 3-bit offset |
| Auto-modify memory | LW/SW/LBU/SB rd, \[rs\]+ and -\[rs\] | rd, rs |
| Conditional branch | Bcc simm8×2 (±256 B) | 4-bit condition, 8-bit offset |
| Loop | DBNZ rd, label (up to 128 B back) | rd, 6-bit offset |
| Jump | J simm12×2 (±4 KB) | 12-bit offset |
| Trap | SYSCALL #n (0–4095) | 12-bit trap number |

LINK is 32-bit (I format: rd and a 17-bit frame size), and so are CASE, the bit fields and the rotates: round 4 found one halfword per use for a 16-bit ROLI, in one function.

Every 16-bit instruction is an exact short form of a 32-bit one, so the decoder expands it rather than executing a second instruction set. The 360's 2/4/6-byte formats are the 1964 precedent for mixed lengths.

## Instruction set

The 32-bit instruction set has 74 instructions (Bcc counted once; CMP is SUB with rd = r0), each justified by something C or the OS cannot do without, or by a measured saving in bus cycles.

| Group | Instructions | Needed for |
| --- | --- | --- |
| Register ALU | ADD, ADDC, SUB, SUBC, AND, OR, XOR, SLL, SRL, SRA, SLT, SLTU, CMP, CLZ, SEXTB, SEXTH, ZEXTB, ZEXTH | Arithmetic is 32-bit only: extending loads widen `char` and `short`, narrow stores cut them back, and the four extensions (with 16-bit forms) handle casts and narrow variables kept in registers, as the 68000's EXT did; C's integer operators; ADDC/SUBC for multi-word arithmetic; SLT/SLTU give comparisons as values; CMP is SUB into r0, so it sets flags only; CLZ (count leading zeros) normalizes in float code and scans bitmaps |
| Rotates | ROL, ROR | Hashes and checksums; C's `(x << n) \| (x >> (32 − n))` as one instruction |
| Bit operations | BTST, BSET, BCLR, BCHG (bit number in a register, taken mod 32; 16-bit forms) | `x & (1 << n)`, `x \|= 1 << n`, `x &= ~(1 << n)`, `x ^= 1 << n`: bitmaps, signal masks, free maps. Z gives the bit's old value, as on the 68000 |
| Immediate ALU | ADDI, ANDI, ORI, XORI, SLTI, SLTIU, SLLI, SRLI, SRAI, ROLI, CMPI | Constants in expressions without a spare register |
| Bit fields | EXTU, EXTS, INS rd, rs, pos, width | C bit fields, page-table entries and float unpacking: extract zero- or sign-extended, insert into rd. A field past bit 31 is illegal |
| Constants and addresses | LUI, ADDPC | 32-bit constants; PC-relative addresses beyond ±64 KB (nearer data uses a load or store with base r0, meaning PC) |
| Loads | LB, LBU, LH, LHU, LW, with offset, post-increment, pre-decrement and scaled-index \[rs + rt×size\] forms | char/short/int with C's sign and zero extension; `*p++`, pops |
| Stores | SB, SH, SW, with offset, post-increment and pre-decrement forms. There is no indexed store: it would read three registers | Same widths; pushes |
| Register lists | MOVEM | Saving and restoring registers in calls and traps; a load list that includes PC is a return |
| Frames | LINK rd, #-size; UNLK rd | LINK pushes rd, copies SP into rd and subtracts the frame size from SP; UNLK undoes it. Frame-pointer functions: VLAs, alloca, frame-walking debuggers |
| Branches | Bcc: EQ, NE, LT, GE, LE, GT, LO, HS, LS, HI, MI, PL, VS, VC, always | if/while/for with signed and unsigned compares |
| Loops | DBNZ | Counted loops: decrement and branch if not zero |
| Switch dispatch | CASE rs, bound | A dense `switch`: an unsigned bounds check and a jump through the table of 16-bit halfword offsets that follows the instruction; out of range falls through past the table to the default code |
| Jumps | JAL, JALR | Calls, returns, function pointers, switch tables |
| Multiply/divide | MUL, MULH, MULHU, DIV, DIVU, REM, REMU | C's `*`, `/`, `%`; 64-bit multiply |
| Traps and atomics | SYSCALL #n, BREAK, SWAP, CAS | System calls (n, 0–4095, arrives in BADVADDR; plain SYSCALL is #0, with the call number in r1); debugger breakpoints; locks (SWAP, an atomic register–memory exchange); lock-free structures (CAS rd, rt, \[rs\]: if memory equals rd, store rt; rd receives the old value and Z says whether it stored). Both use a locked read-modify-write bus cycle |
| Privileged | ERET, MFSR, MTSR, XSR, TLBP, TLBWI, TLBWR, WAIT | Return from exception; system registers; TLB; idle until interrupt |

**Multiply and divide** run in a hardwired iterative unit. Multiply retires 2 bits per cycle with modified Booth recoding, about 18 cycles; divide retires 1 bit per cycle, about 34. The 68000 takes \~70 for a 16×16 MULU. An interrupt abandons the operation and restarts it afterwards, so no hidden partial state exists and exceptions stay precise. **Paired results:** a REM or REMU that directly follows a DIV or DIVU with the same source registers takes the remainder the divide left in the unit, in one cycle. A MULH or MULHU directly after a MUL takes the high half the same way. Any other order runs the full operation, so the pairing is a speed-up the compiler arranges, not a rule software must follow. Two 4-bit comparators and a valid bit, cleared by any exception or write to either source, cost about 0.1k sites.

**Not included:**

- No block moves, no memory-to-memory operations, no indirect addressing. Each would be a long instruction that holds off interrupts or complicates restart.
- No floating point. It would be an external coprocessor or software.
- No SETcc (the 68000's Scc). SLT, SLTU and SLTIU already give C's 0 or 1 for ordered compares; round 4 found it saving 4 bytes in eleven functions.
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
| Bus request, bus grant, bus grant acknowledge | 3 |
| Locked sequence LOCK, word transfer WORD | 2 |
| Power and ground | 4 |
| Reserved for a coprocessor interface, not connected | 2 |
| **Total** | **64 of 64** |

### Pin assignments

The pinout follows the 68000's own wherever a signal is shared, pin for pin, so a 68000 board layout and its glue logic carry over. The 68000's 6800-peripheral pins (E, VMA, VPA) and FC0 are gone; their places hold LOCK, WORD and the two reserved pins. Pin 1 is top left, and numbering runs counter-clockwise, down the left side to pin 32 and up the right side to pin 64.

An active-low signal is asserted at the low level; R/W is high for a read. Every pin marked three-state floats while another master holds the bus.

| Pin | Name | Direction | Active | Function |
| --- | --- | --- | --- | --- |
| 1 | D4 | bidirectional, three-state | — | Data bit 4 |
| 2 | D3 | bidirectional, three-state | — | Data bit 3 |
| 3 | D2 | bidirectional, three-state | — | Data bit 2 |
| 4 | D1 | bidirectional, three-state | — | Data bit 1 |
| 5 | D0 | bidirectional, three-state | — | Data bit 0 |
| 6 | AS | out, three-state | low | Address strobe: the address and status pins are valid |
| 7 | UDS | out, three-state | low | Upper data strobe: D15–D8, the byte at the odd address |
| 8 | LDS | out, three-state | low | Lower data strobe: D7–D0, the byte at the even address |
| 9 | R/W | out, three-state | high = read | Direction of the transfer |
| 10 | DTACK | in | low | Data transfer acknowledge: the cycle may end |
| 11 | BG | out | low | Bus grant: the chip will release the bus when AS negates |
| 12 | BGACK | in | low | Bus grant acknowledge: another master holds the bus |
| 13 | BR | in | low | Bus request from another master |
| 14 | VCC | power | — | +5 V |
| 15 | CLK | in | — | Clock, 8 MHz, TTL level |
| 16 | GND | ground | — | Ground |
| 17 | HALT | in | low | Stop at the end of the current bus cycle; with RESET, reset |
| 18 | RESET | in | low | With HALT, reset the chip |
| 19 | LOCK | out, three-state | low | A SWAP or CAS sequence is in progress |
| 20 | NC | — | — | Reserved for a coprocessor interface; not connected |
| 21 | NC | — | — | Reserved for a coprocessor interface; not connected |
| 22 | BERR | in | low | Bus error: end the cycle and raise exception 6 |
| 23 | IPL2 | in | low | Interrupt level, bit 2 |
| 24 | IPL1 | in | low | Interrupt level, bit 1 |
| 25 | IPL0 | in | low | Interrupt level, bit 0 |
| 26 | SUP | out, three-state | high | The access is made in supervisor mode |
| 27 | PRG | out, three-state | high | The access is an instruction fetch |
| 28 | WORD | out, three-state | low | This halfword is half of a word access |
| 29 | A1 | out, three-state | — | Address bit 1 |
| 30 | A2 | out, three-state | — | Address bit 2 |
| 31 | A3 | out, three-state | — | Address bit 3 |
| 32 | A4 | out, three-state | — | Address bit 4 |
| 33 | A5 | out, three-state | — | Address bit 5 |
| 34 | A6 | out, three-state | — | Address bit 6 |
| 35 | A7 | out, three-state | — | Address bit 7 |
| 36 | A8 | out, three-state | — | Address bit 8 |
| 37 | A9 | out, three-state | — | Address bit 9 |
| 38 | A10 | out, three-state | — | Address bit 10 |
| 39 | A11 | out, three-state | — | Address bit 11 |
| 40 | A12 | out, three-state | — | Address bit 12 |
| 41 | A13 | out, three-state | — | Address bit 13 |
| 42 | A14 | out, three-state | — | Address bit 14 |
| 43 | A15 | out, three-state | — | Address bit 15 |
| 44 | A16 | out, three-state | — | Address bit 16 |
| 45 | A17 | out, three-state | — | Address bit 17 |
| 46 | A18 | out, three-state | — | Address bit 18 |
| 47 | A19 | out, three-state | — | Address bit 19 |
| 48 | A20 | out, three-state | — | Address bit 20 |
| 49 | VCC | power | — | +5 V |
| 50 | A21 | out, three-state | — | Address bit 21 |
| 51 | A22 | out, three-state | — | Address bit 22 |
| 52 | A23 | out, three-state | — | Address bit 23 |
| 53 | GND | ground | — | Ground |
| 54 | D15 | bidirectional, three-state | — | Data bit 15 |
| 55 | D14 | bidirectional, three-state | — | Data bit 14 |
| 56 | D13 | bidirectional, three-state | — | Data bit 13 |
| 57 | D12 | bidirectional, three-state | — | Data bit 12 |
| 58 | D11 | bidirectional, three-state | — | Data bit 11 |
| 59 | D10 | bidirectional, three-state | — | Data bit 10 |
| 60 | D9 | bidirectional, three-state | — | Data bit 9 |
| 61 | D8 | bidirectional, three-state | — | Data bit 8 |
| 62 | D7 | bidirectional, three-state | — | Data bit 7 |
| 63 | D6 | bidirectional, three-state | — | Data bit 6 |
| 64 | D5 | bidirectional, three-state | — | Data bit 5 |

**Count:** data 16 + address 23 + strobes 2 + AS, R/W, DTACK 3 + BERR 1 + CLK, RESET, HALT 3 + IPL 3 + SUP, PRG 2 + BR, BG, BGACK 3 + LOCK, WORD 2 + power and ground 4 + reserved 2 = **64**.

#### Signal groups

**Address: A23–A1 with byte strobes UDS and LDS.** The bus moves a halfword, so A0 never leaves the chip: it becomes the choice of strobe. A halfword or word access asserts both strobes; a byte access asserts LDS for an even address and UDS for an odd one. The mapping is the 68000's turned round, because the 48000 is little-endian: the byte at the lower address travels on D7–D0. A word is two halfword cycles, the lower address first, as [machine.md](machine.md) § How the device page answers says. A23–A1 with strobes saves a pin over A23–A0 plus a byte/word line, and lets a memory board decode bank enables straight from the strobes. *Precedent: Motorola 68000 A23–A1, UDS, LDS; Intel 8086 BHE and A0 (1978).*

**Data: D15–D0.** Bidirectional and three-state. A byte write drives the byte on both halves, so a memory needs no steering; only the strobe tells which half is written. A byte read takes the byte from the strobed half. *Precedent: 68000.*

**Asynchronous bus control: AS, R/W, DTACK.** The chip starts a cycle and waits for DTACK, so a slow device stretches the cycle by whole clocks and a fast one costs nothing extra. An asynchronous bus suits a machine whose memory, devices and video come from one board designer's choices, and it lets the same chip run with faster memory later. *Precedent: 68000; DEC Unibus MSYN/SSYN (1970).*

**Interrupt request: IPL2–IPL0.** An encoded level, 0 none and 7 the highest, inverted on the pins as on the 68000. The chip samples the pins each clock and accepts a level once two samples in a row agree. A level above STATUS's mask with IE set is taken between instructions; a change to level 7 from any lower level is taken whatever the mask and IE ([isa.md](isa.md) § Priority). There is **no interrupt-acknowledge cycle**: the level goes into CAUSE and every interrupt enters at one vector, so the 68000's acknowledge cycle, function code 7 and autovector pin have no work to do. A device drops its request when its handler writes the device's status register, as every Bitty ST device does. A board with several devices on one level encodes them with a priority encoder, as 68000 boards did. *Precedent: 68000 IPL pins; PDP-11 BR4–BR7 levels; the polled IRQ of the Motorola 6800 (1974) and MOS 6502 (1975).*

**Bus arbitration: BR, BG, BGACK.** Another master (a disk controller's DMA, a second processor) asserts BR; the chip answers with BG, once any locked sequence has ended; the master waits for AS to negate, asserts BGACK and drives the bus; the chip floats every three-state pin until BGACK negates. The three-wire form lets a chain of requesters share one grant without a race. The Bitty ST's video needs none of it, since it takes the idle half of each bus cycle ([machine.md](machine.md) § Bus sharing); a floppy or hard-disk controller that moves blocks by DMA does. *Precedent: 68000 BR/BG/BGACK; Unibus NPR/NPG (1970).*

**System control: RESET, HALT, BERR.** All three are inputs. RESET and HALT asserted together reset the chip ([isa.md](isa.md) § Reset); the board holds them for the power-up time the data sheet names. HALT alone stops the chip at the end of the current bus cycle, or of a locked sequence, with the bus idle and still driven; a front panel uses it to step bus cycles. BERR in place of DTACK ends the cycle and raises *bus error* (exception 6). The 68000 also drove RESET and HALT as outputs, for its RESET instruction and its double-fault halt; the 48000 has neither, so the pins are inputs only, and the 68000's BERR-with-HALT retry is dropped because a precise bus-error exception already lets the kernel retry. *Precedent: 68000.*

**Status: SUP and PRG.** SUP is the current S bit and PRG marks an instruction fetch; both are valid with the address. External logic can keep user programs out of a region (SUP), and the device page refuses an instruction fetch (PRG), as [machine.md](machine.md) § How the device page answers requires. They carry the 68000's FC2 and FC1 meanings; FC0 is redundant with PRG and is dropped, and there is no acknowledge cycle to encode. Addresses on the pins are already physical, so nothing outside the chip needs to know about translation. *Precedent: 68000 FC2–FC0; Zilog Z8000 N/S (1979).*

**LOCK, a 48000 addition.** LOCK is asserted from the address of the first transfer of a SWAP or CAS to the end of the last; each transfer inside is an ordinary bus cycle. The 68000's TAS kept AS asserted instead, which works for one byte at one address, but a 48000 word is two halfwords at two addresses, and an AS held across a changing address would ask every memory board to latch A1 differently. With LOCK, memory boards need nothing special. The chip does not grant the bus while LOCK is asserted, so no other master can enter the sequence. LOCK is valid with the first address, so a decoder can refuse the whole sequence with BERR before any transfer, as the device page must ([machine.md](machine.md) § How the device page answers: SWAP and CAS are bus errors), and a dual-ported memory can lock out its other port. *Precedent: Intel 8086 LOCK (1978); the 68000's TAS for a locked read-modify-write.*

**WORD, a 48000 addition.** WORD is asserted on both halfword cycles of a data word access (LW, SW, each MOVEM word, SWAP, CAS); instruction fetches and halfword and byte accesses leave it negated. A decoder needs it because [machine.md](machine.md) says a word access to the device page whose second halfword is unassigned is a bus error with neither half done: on the first cycle, WORD and the address together name the pair, so the decoder can refuse before writing anything. *Precedent: Zilog Z8000 B/W status output (1979); 68000 UDS/LDS as a size signal.*

**Clock: CLK.** One TTL-level input at 8 MHz; the chip makes its own internal phases. *Precedent: 68000.*

**Power: VCC and GND, two of each**, placed as on the 68000.

**Reserved: pins 20 and 21, for a coprocessor interface.** A later coprocessor chip is expected to answer the major-28 COP instructions that now trap ([isa.md](isa.md) § Coprocessor), as the 68000's line-F trap left room for one; these two pins are kept for its handshake with the CPU. On this part they are not connected, and a board leaves them open.

#### Bus cycles

Every transfer is one halfword (or one byte) and takes 4 clocks, 500 ns at 8 MHz, when DTACK arrives in time, as [timing.md](timing.md) counts. The cycle follows the 68000's state sequence; the edges and nanoseconds are the data sheet's, not this spec's.

- **Read.** In the first clock the chip drives A23–A1, SUP, PRG, WORD and R/W high. It then asserts AS and the strobes for the halves it wants. It samples DTACK in the third clock; if DTACK is asserted it latches D15–D0 and, in the fourth clock, negates AS and the strobes, and the device stops driving the data bus.
- **Write.** The same, with R/W low, except that the chip drives the data after AS and asserts the strobes only once the data is stable, so a memory may write on the strobe's edge. AS and the strobes negate in the fourth clock and the data is held past them.
- **Wait states.** If DTACK is not asserted when sampled, the chip adds whole clocks until it is. A cycle is never shorter than 4 clocks. BERR asserted instead of DTACK ends the cycle.

The board designer chooses the memory timing, when DTACK is asserted, and how the idle part of each cycle is used. The Bitty ST asserts DTACK in time for every RAM and device access, so it has no wait states, and its memory controller fits the video's reads into the half of each cycle the CPU leaves idle ([machine.md](machine.md) § Bus sharing).

**A locked sequence** (SWAP, CAS) is up to four halfword transfers on an aligned word: read the low half, read the high half, write the low half, write the high half. Each is an ordinary read or write cycle with its own AS, strobes and DTACK, and WORD is asserted on all of them. LOCK is asserted with the first cycle's address and negated when the last cycle ends. A CAS that fails ends after the two reads. While LOCK is asserted the chip does not assert BG, so no other master can take the bus inside the sequence, and HALT waits for its end. A BERR ends the sequence at once.

### Pipeline

Three stages, hardwired: fetch; decode and register read; execute and memory. The execute stage takes 2 clocks for a simple instruction, the 68000's own microcycle. A 12-halfword instruction queue keeps fetch ahead of branches and 32-bit instructions, and keeps the halfwords it has already issued.

**Loop mode:** a taken backward Bcc or DBNZ whose target is still in the queue restarts from the queue without fetching, so a loop of up to 12 halfwords leaves the bus free for data. The CDC 6600's instruction stack did the same in 1964. J, JR, JAL, JALR, CASE, SYSCALL, ERET, MTSR, XSR, every exception, and any other taken branch discard the queue. Code that rewrites the instructions of a running loop sees the old ones until the loop exits.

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

## Block diagram

The blocks of the transistor budget below, arranged by the pipeline stage that uses them:

```
                         ┌──────────────────────────── 48000 ───────────────────────────┐
  A23–A1 (23) ◄──────────┤  BUS INTERFACE ◄──── TLB: 32 entries, ASID tags ◄──────────┐ │
  D15–D0 (16) ◄─────────►┤  byte lanes,         (virtual → physical, 4 KB pages)      │ │
  AS UDS LDS R/W DTACK ──┤  16/32-bit assembly                                        │ │
  BR BG BGACK ───────────┤                                                   address  │ │
  LOCK SUP PRG WORD ─────┤  ▲ ┌                                                       │ │
  coprocessor (2) ───────┤  │ │                                                       │ │
                         │  │ │   ▼                                                   │ │
  FETCH                  │  │ │   PREFETCH QUEUE ─► 16→32-bit ─► DECODE PLA           │ │
                         │  │ │   12 halfwords,     expansion    hardwired control,   │ │
                         │  │ │   loop-mode replay               ~250 terms,          │ │
                         │  │ │   ▲                              no microcode         │ │
                         │  │ │   PC, incrementer,                    │               │ │
                         │  │ │   branch adder, ◄── flags, exceptions │               │ │
                         │  │ │   CASE table dispatch                 ▼               │ │
  DECODE/READ            │  │ └── load data ──────────► REGISTER FILE 15 × 32         │ │
                         │  └──────── store data ───── 2 read ports, 1 write port     │ │
                         │                             ◄► MFSR/MTSR                   │ │
                         │                              │       │               ▲     │ │
                         │                              ▼       ▼        bypass │     │ │
  EXECUTE/MEMORY         │                          ALU 32 │ BARREL SHIFTER │ MUL/DIV │ │
                         │        ALU: Manchester carry, SLT, CLZ, address add, ──────┘ │
                         │             bit test/set/clear                               │
                         │        SHIFTER: rotate, bit-field extract/insert             │
                         │        MUL/DIV: Booth, 2 bits/cycle                          │
                         │                                                              │
                         │        FLAGS + MOVEM sequencer ◄── ALU SYSTEM REGISTERS      │
                         │        (NZCV, CAS sequencing)          STATUS CAUSE EPC      │
                         │        flags ──► PC (branch decisions) BADVADDR ENTRYHI/LO   │
                         │                                                              │
  IPL2–IPL0 ─────────────┤        EXCEPTION CONTROL ◄► SYSTEM REGISTERS, ──► PC         │
  BERR HALT RESET ───────┤        priority, IPL compare, vectoring                      │
                         └──────────────────────────────────────────────────────────────┘
```

## Transistor budget

The estimate is 42–60k transistor sites, 62–88% of the 68000's \~68k; the middle of the range, about 51k, is a quarter smaller. These are hand estimates for NMOS depletion-load logic; the real figure comes from synthesising RTL with Yosys and counting sites from the netlist, then counting the 68000 the same way.

| Block | \~Sites (thousands) | Basis |
| --- | --- | --- |
| Control and decode (hardwired PLA) | 6–10 | \~250 product terms; no microcode ROM |
| TLB, 32 entries | 10–13 | 832 associative cells, 480 data cells, match and drivers |
| Register file, 15 × 32 bits | 4–6 | Two read ports, one write port |
| Bus interface and pads | 3–4 | 58 signal pins, byte lanes, 16/32-bit assembly |
| ALU, 32 bits | 2.7–3.7 | Manchester carry chain, logic functions, SLT, CLZ, index scaling; a 5-to-32 decoder on the second input for the bit operations |
| PC, incrementer, branch adder | 2.4–3.4 | Separate adder so branches don't wait for the ALU; CASE's bounds compare and table-entry path into the branch adder |
| Prefetch queue and 16-bit expansion | 3.5–5.5 | 12 halfwords with loop-mode replay; 16→32-bit expansion PLA |
| Pipeline latches and bypass | 2–4 | Two stage boundaries, one forwarding path |
| System registers | 2–3 | 9 registers, mostly 32 bits |
| Barrel shifter | 2.1–2.6 | 32 × 32 pass-transistor array, rotating; a width mask and merge with rd for the bit fields |
| Multiply/divide unit | 2–3 | 64-bit shift register, Booth recoding for 2 bits per cycle, cycle counter, paired-result check |
| Flags and MOVEM sequencer | \~1.5 | 4 flags and saved copy; 16-bit mask, priority encoder; CAS sequencing; DBNZ reuses the ALU and branch adder |
| **Total** | **42–60** | **68000: \~68** |

The saving comes mostly from the 68000's microcode and nanocode ROMs and its complex addressing logic, which a hardwired load/store design does not need. Part of it is spent on the items below; the rest is margin against the hand estimates.

### What the headroom buys

Each item passes the 1979 rule and makes the chip faster or the OS's job easier. Together they cost about 9–11k sites, already counted in the table above.

| Addition | Gain | \~Sites | Precedent |
| --- | --- | --- | --- |
| Loop mode: a 12-halfword queue that replays short loops | Loops run on data cycles alone: 1.6–2× the 68000 on measured loops (round 3) | +1.5–2.5k | CDC 6600 instruction stack (1964) |
| 32-entry TLB instead of 16 | 128 KB reach; about half the refill traps | +4–5k | VAX-11/780 translation buffer (1977) |
| Multiply at 2 bits per cycle | MUL and MULH in \~18 cycles instead of \~34 | +1k | Booth recoding (MacSorley, 1961); IBM 360/91 |
| CLZ, count leading zeros | Float normalization and bitmap scans in one instruction | +0.3k | PDP-10 JFFO (1966); CDC 6600 normalize |
| CAS, compare and swap | Lock-free lists and counters on multiprocessors | +0.3k | IBM System/370 CS (1970) |
| Seven interrupt levels on three pins | Unix's spl levels map onto hardware | +0.3k, 1 pin | PDP-11 BR4–BR7 (1970); 68000 |
| Indexed loads; paired MUL/DIV results | Array access; one divide for both / and % (round 2) | +0.4k | VAX-11/780; System/360 D; 68000 DIVU |
| CASE, bit fields, rotates, bit operations by register number | 13% fewer bytes and 12% fewer clocks on eleven C functions (round 4) | +1.2k | VAX-11/780 CASEL (1977); PDP-10 LDB/DPB (1966); CDC 6600 circular shift; 68000 BTST/BSET/BCLR/BCHG |

**Considered and left out:**

- An on-chip instruction cache: 256 bytes is about 14k sites, past the 68000 with everything else, and loop mode gets most of its benefit for loops. The 68020 added one in 1984, with 190k transistors.
- A multiplexed 32-bit bus: it would break the 68000 bus shape that keeps the comparison fair.
- Banked supervisor registers: they save about 2 bus cycles on a trap.
- An FPU: far over budget.

## 1979 precedents

Every circuit in the 48000 had run in a machine by 1979; what is new is only the combination. Dates and machines are from memory and approximate until checked against sources.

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
| Asynchronous bus with byte strobes, three-wire arbitration, encoded interrupt levels | Motorola 68000; DEC Unibus (1970) |
| Locked-sequence output pin (LOCK) | Intel 8086 LOCK (1978) |
| Transfer-size status pin (WORD) | Zilog Z8000 B/W (1979) |
| Loop mode (replaying loops from the instruction queue) | CDC 6600 instruction stack (1964) |
| Multiply at 2 bits per cycle | Modified Booth recoding (MacSorley, 1961); IBM System/360 Model 91 |
| Count leading zeros | DEC PDP-10 JFFO (1966); CDC 6600 normalize |
| Bounded jump through an inline offset table (CASE) | DEC VAX-11/780 CASEB/CASEW/CASEL (1977) |
| Bit-field extract and insert (EXTU, EXTS, INS) | DEC PDP-10 LDB/DPB with byte pointers (1966) |
| Rotate by a register or an immediate | CDC 6600 circular shift (1964); DEC PDP-11 ROL/ROR; Motorola 68000 ROL/ROR; a barrel shifter's wrap-around path |
| Bit test, set, clear and change by a register-held bit number | Motorola 68000 BTST/BSET/BCLR/BCHG Dn |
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
| Function pointers, `switch` tables | JALR; CASE for a dense `switch` |
| Bit fields, rotates, single bits (`x \|= 1 << n`) | EXTU, EXTS, INS; ROL, ROR, ROLI; BTST, BSET, BCLR, BCHG |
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
- [ ] **16-bit ROLI and SETcc** (quadrant 1, op5 17 and 7): each saved at most a halfword per use in round 4, in one or two functions. A corpus heavier in hashing or in boolean-valued expressions could earn them.
