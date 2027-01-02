# The 48000 — instruction set reference

This is the complete definition of the 48000's instruction set: every bit of every encoding, what each
instruction does to registers, memory and flags, the system registers bit by bit, the exception
codes and their priority, and the state after reset. The reasoning behind the choices is in
[spec.md](spec.md); this file states only what the hardware does.

## Conventions

- `rd`, `rs`, `rt` are 4-bit register fields naming r0–r15. Reading r0 gives 0 and writing r0 does
  nothing, except where a field is a **base**: a load, store, SWAP, CAS, MOVEM or JALR whose base
  field names r0 uses the address of the instruction itself (written `pc` below).
- `simmN` is an N-bit two's-complement field, sign-extended to 32 bits. Every immediate in a 32-bit
  instruction is sign-extended; there are no zero-extended immediates. `uimmN` (16-bit forms only)
  is unsigned.
- Offsets in branches and jumps count halfwords and are relative to the address of the branch or
  jump itself.
- `addr` is the address of the current instruction; `len` is its length in bytes (2 or 4).
- **Fields marked 0 must be zero.** An instruction with a nonzero bit in such a field, or with an
  unassigned opcode or function code, raises *illegal instruction*. Nothing is "ignored", so every
  unused encoding stays free for later and no program can come to depend on a don't-care bit.
- Flags are N (negative), Z (zero), C (carry/borrow) and V (overflow), held in STATUS. "N Z" in the
  flag column means N and Z are set from the 32-bit result and C, V are unchanged; "—" means no flag
  changes.

## Instruction length

Instructions are fetched one halfword at a time. Bits 1:0 of the first halfword give the length.

| Bits 1:0 | Length | Called |
| --- | --- | --- |
| 00 | 16 bits | quadrant 0 |
| 01 | 16 bits | quadrant 1 |
| 10 | 16 bits | quadrant 2 |
| 11 | 32 bits | — |

Instructions are 2-byte aligned. A 32-bit instruction is stored low halfword first (little-endian),
so bits 15:0 are the first halfword fetched.

## 32-bit formats

Every 32-bit format puts the major opcode in bits 6:2, `rd` in 10:7 and `rs` in 14:11, so the
register file can be read before the format is known.

```
         31                     19 18  15 14  11 10   7 6     2 1 0
R        |        func (13)       |  rt  |  rs  |  rd  | major | 11|
I        |           simm17              |  rs  |  rd  | major | 11|
S        |           simm17              |  rs  |  rv  | major | 11|   rv = value stored
M        |L|     mask (16)              |  rs  |000 W| major | 11|   bits 30:15 = mask
B        |           off21 (halfwords)          | c/r  | major | 11|   c/r = condition or register
U        |           imm21                      |  rd  | major | 11|
J        |           off21 (halfwords)          |  rd  | major | 11|
```

In B, U and J the 21-bit field is bits 31:11 and takes over the `rs` field.

### Major opcodes (bits 6:2)

| Major | Mnemonic | Format | | Major | Mnemonic | Format |
| --- | --- | --- | --- | --- | --- | --- |
| 0 | OP (register ALU, multiply, divide) | R | | 16 | LW | I |
| 1 | ADDI | I | | 17 | LDX (indexed and auto-modify loads) | R |
| 2 | SLTI | I | | 18 | SB | S |
| 3 | SLTIU | I | | 19 | SH | S |
| 4 | ANDI | I | | 20 | SW | S |
| 5 | ORI | I | | 21 | STX (auto-modify stores) | R |
| 6 | XORI | I | | 22 | MOVEM | M |
| 7 | CMPI | I | | 23 | Bcc | B |
| 8 | SHI (shift by immediate) | I | | 24 | DBNZ | B |
| 9 | LUI | U | | 25 | JAL | J |
| 10 | ADDPC | U | | 26 | JALR | I |
| 11 | LINK | I | | 27 | SYS (traps, atomics, privileged) | R |
| 12 | LB | I | | 28 | COP (coprocessor) | — |
| 13 | LBU | I | | 29 | CASE | I |
| 14 | LH | I | | 30 | BF (EXTU, EXTS, INS) | I |
| 15 | LHU | I | | 31 | reserved: illegal instruction | — |

Major 31 with bits 1:0 = 11 makes the halfword 0xFFFF illegal, and the 16-bit halfword 0x0000 is
illegal too (see quadrant 0), so a jump into erased EPROM or zeroed memory traps at once.

### OP functions (major 0, R format)

`func` bits 31:24 must be 0; bits 23:19 select the operation.

| func | Mnemonic | Operation | Flags |
| --- | --- | --- | --- |
| 0 | ADD rd, rs, rt | rd ← rs + rt | N Z C V |
| 1 | ADDC rd, rs, rt | rd ← rs + rt + C | N C V; Z cleared if the result is nonzero, else unchanged |
| 2 | SUB rd, rs, rt | rd ← rs − rt | N Z C V |
| 3 | SUBC rd, rs, rt | rd ← rs − rt − C | N C V; Z cleared if the result is nonzero, else unchanged |
| 4 | AND rd, rs, rt | rd ← rs & rt | N Z |
| 5 | OR rd, rs, rt | rd ← rs \| rt | N Z |
| 6 | XOR rd, rs, rt | rd ← rs ^ rt | N Z |
| 7 | SLL rd, rs, rt | rd ← rs << rt[4:0] | N Z C V |
| 8 | SRL rd, rs, rt | rd ← rs >> rt[4:0], zeros in | N Z C V |
| 9 | SRA rd, rs, rt | rd ← rs >> rt[4:0], sign in | N Z C V |
| 10 | SLT rd, rs, rt | rd ← (rs < rt, signed) ? 1 : 0 | N Z |
| 11 | SLTU rd, rs, rt | rd ← (rs < rt, unsigned) ? 1 : 0 | N Z |
| 12 | CLZ rd, rs | rd ← number of leading zero bits in rs (32 if rs = 0); rt = 0 | N Z |
| 13 | ROL rd, rs, rt | rd ← rs rotated left by rt[4:0] | N Z C V |
| 14 | ROR rd, rs, rt | rd ← rs rotated right by rt[4:0] | N Z C V |
| 16 | MUL rd, rs, rt | rd ← low 32 bits of rs × rt | N Z |
| 17 | MULH rd, rs, rt | rd ← high 32 bits of rs × rt, signed | N Z |
| 18 | MULHU rd, rs, rt | rd ← high 32 bits of rs × rt, unsigned | N Z |
| 20 | DIV rd, rs, rt | rd ← rs ÷ rt, signed, rounded toward zero | N Z V |
| 21 | DIVU rd, rs, rt | rd ← rs ÷ rt, unsigned | N Z |
| 22 | REM rd, rs, rt | rd ← rs − (rs ÷ rt) × rt, signed; takes the sign of rs | N Z |
| 23 | REMU rd, rs, rt | rd ← rs mod rt, unsigned | N Z |
| 24 | SEXTB rd, rs | rd ← rs[7:0] sign-extended; rt = 0 | N Z |
| 25 | SEXTH rd, rs | rd ← rs[15:0] sign-extended; rt = 0 | N Z |
| 26 | ZEXTB rd, rs | rd ← rs[7:0] zero-extended; rt = 0 | N Z |
| 27 | ZEXTH rd, rs | rd ← rs[15:0] zero-extended; rt = 0 | N Z |
| 28 | BTST rs, rt | test bit rt[4:0] of rs; rd = 0 | Z |
| 29 | BSET rd, rs, rt | rd ← rs \| (1 << rt[4:0]) | Z |
| 30 | BCLR rd, rs, rt | rd ← rs & ~(1 << rt[4:0]) | Z |
| 31 | BCHG rd, rs, rt | rd ← rs ^ (1 << rt[4:0]) | Z |

15 and 19 are illegal.

- **Carry and borrow.** ADD and ADDC set C to the carry out of bit 31. SUB, SUBC and every compare set
  C to the *borrow*: C = 1 when rs < rt unsigned (for SUBC, when rs < rt + C). This is the 68000's
  convention, and it makes the condition codes below mean the same as the 68000's. V is set when the
  signed result does not fit in 32 bits.
- **ADDC and SUBC leave Z sticky**, as the 68000's ADDX and SUBX do: set Z = 1 before a multi-word
  operation, and afterwards Z says whether the whole multi-word result is zero.
- **Shifts** use the low 5 bits of rt. C is the last bit shifted out, or 0 for a shift of 0. V is
  always cleared.
- **Rotates** use the low 5 bits of rt too, so a count of 32 or more rotates by the count mod 32,
  and a count of 0 (or 32, 64, …) leaves rs unchanged in rd. C is the last bit rotated out, which is
  the result's bit 0 for ROL and its bit 31 for ROR; a rotate by 0 clears C, as a shift by 0 does.
  V is always cleared. A rotate by an immediate is ROLI (§ Immediate ALU); a right rotate by n is
  ROLI by (32 − n) mod 32, with ROLI's C.
- **Bit operations** (BTST, BSET, BCLR, BCHG) take the bit number from the low 5 bits of rt, so
  the number is taken mod 32. Each sets **Z = 1 when the bit's old value, in rs, was 0** and leaves
  N, C and V unchanged, as the 68000's do; BSET, BCLR and BCHG then write the changed word to rd.
  BTST writes no register, and its rd field must be 0. `BTST r5, r4 ; BNE` branches when bit r4 of
  r5 is set.
- **Divide by zero** (rt = 0) in DIV, DIVU, REM or REMU raises *divide by zero* before rd is written.
  **DIV of 0x8000_0000 by −1** gives 0x8000_0000 and sets V; REM of the same gives 0. No other
  divide sets V.
- **Paired results.** A REM or REMU directly after a DIV or DIVU with the same `rs` and `rt`
  (and signedness), with neither register written by the DIV, takes the leftover remainder in one
  cycle; a MULH or MULHU directly after a MUL with the same `rs` and `rt` does the same with the high
  half. Any other sequence computes in full. The results are identical either way; only the time
  differs.
- **Narrow types.** Arithmetic is 32-bit only; C's `char` and `short` are widened by the extending
  loads and narrowed by the narrow stores. SEXTB, SEXTH, ZEXTB and ZEXTH (the 68000's EXT, the VAX's
  MOVZBL) cover the rest: a cast, or a narrow variable kept in a register that must wrap.
- **Compare** is not a separate instruction: `CMP rs, rt` is SUB with rd = r0, and `TST rs` is
  `OR r0, rs, r0`.

### Immediate ALU (majors 1–8, I format)

| Major | Mnemonic | Operation | Flags |
| --- | --- | --- | --- |
| 1 | ADDI rd, rs, simm17 | rd ← rs + simm17 | N Z C V |
| 2 | SLTI rd, rs, simm17 | rd ← (rs < simm17, signed) ? 1 : 0 | N Z |
| 3 | SLTIU rd, rs, simm17 | rd ← (rs < simm17, unsigned, after sign extension) ? 1 : 0 | N Z |
| 4 | ANDI rd, rs, simm17 | rd ← rs & simm17 | N Z |
| 5 | ORI rd, rs, simm17 | rd ← rs \| simm17 | N Z |
| 6 | XORI rd, rs, simm17 | rd ← rs ^ simm17 | N Z |
| 7 | CMPI rs, simm17 | flags of rs − simm17; rd = 0 | N Z C V |
| 8 | SHI rd, rs, kind, shamt | see below | N Z C V |

SHI's 17-bit field: bits 19:15 = shift amount, bits 21:20 = kind (0 SLLI, 1 SRLI, 2 SRAI,
3 ROLI), bits 31:22 = 0. Flags as for the register shifts and rotates: ROLI rd, rs, n is ROL by n
(0–31), with ROL's C and V.

Because every immediate is sign-extended, `ANDI rd, rs, -4` aligns down and `ORI rd, rs, 0xFFFF`
still works (65,535 fits in 17 signed bits).

### Constants and addresses (majors 9, 10, U format)

| Major | Mnemonic | Operation | Flags |
| --- | --- | --- | --- |
| 9 | LUI rd, imm21 | rd ← imm21 << 11 | — |
| 10 | ADDPC rd, imm21 | rd ← addr + (imm21 << 11) | — |

A 32-bit constant is `LUI rd, c >> 11` then `ORI rd, rd, c & 0x7FF`. A PC-relative address beyond
±64 KB is ADDPC then a load, store or ADDI with the remaining low bits.

### Bit fields (major 30, I format)

A field is `width` bits (1–32) starting at bit `pos` (0–31), counted from bit 0.

```
         31   27 26 25 24    20 19   15 14  11 10   7 6     2 1 0
         |  0  |  op |  w − 1 |  pos  |  rs  |  rd  | 11110 | 11|
```

| op | Mnemonic | Operation | Flags |
| --- | --- | --- | --- |
| 0 | EXTU rd, rs, pos, width | rd ← rs[pos + width − 1 : pos], zero-extended | N Z |
| 1 | EXTS rd, rs, pos, width | rd ← rs[pos + width − 1 : pos], sign-extended from its top bit | N Z |
| 2 | INS rd, rs, pos, width | rd[pos + width − 1 : pos] ← rs[width − 1 : 0]; rd's other bits unchanged | N Z |
| 3 | illegal | | |

- **A field must lie inside the word.** pos + width > 32 raises *illegal instruction*, as a nonzero
  must-be-zero field does: it is a property of the encoding, so the assembler refuses it and no
  program can depend on a wrap. Bits 31:27 must be 0.
- **INS reads rd as well as rs.** rs is the source of the field's value (its low `width` bits); rd
  is the word the field is written into, and it receives the merged result. `INS rd, r0, pos,
  width` clears a field, and N and Z describe the whole new rd.
- EXTU of width 32 at pos 0 is a move; EXTS of width 1 gives 0 or −1. With rd = r0, EXTU sets N and
  Z from the field and writes nothing, so `EXTU r0, rs, n, 1` tests bit n (Z = 1 when it is 0).

### Loads and stores

| Major | Mnemonic | Format | Operation | Flags |
| --- | --- | --- | --- | --- |
| 12 | LB rd, [rs + simm17] | I | rd ← sign-extended byte | N Z |
| 13 | LBU rd, [rs + simm17] | I | rd ← zero-extended byte | N Z |
| 14 | LH rd, [rs + simm17] | I | rd ← sign-extended halfword | N Z |
| 15 | LHU rd, [rs + simm17] | I | rd ← zero-extended halfword | N Z |
| 16 | LW rd, [rs + simm17] | I | rd ← word | N Z |
| 18 | SB rv, [rs + simm17] | S | byte ← rv[7:0] | — |
| 19 | SH rv, [rs + simm17] | S | halfword ← rv[15:0] | — |
| 20 | SW rv, [rs + simm17] | S | word ← rv | — |

**LDX (major 17, R format)** — `func` bits 31:24 = 0, bits 23:22 = mode, bits 21:19 = width.

| Width | 0 LB | 1 LBU | 2 LH | 3 LHU | 4 LW | 5–7 illegal |
| --- | --- | --- | --- | --- | --- | --- |

| Mode | Syntax | Address | Base afterwards |
| --- | --- | --- | --- |
| 0 | `LW rd, [rs + rt*4]` | rs + rt × size | unchanged |
| 1 | `LW rd, [rs]+` | rs | rs + size; rt must be 0 |
| 2 | `LW rd, -[rs]` | rs − size | rs − size; rt must be 0 |
| 3 | illegal | | |

**STX (major 21, R format)** — the same layout. Widths 0 (SB), 2 (SH) and 4 (SW) only; modes 1
(`SW rv, [rs]+`) and 2 (`SW rv, -[rs]`) only. The value stored is in the rd field. There is no
indexed store.

Rules for every load and store:

- **Alignment.** A halfword address must be even and a word address a multiple of 4, or the access
  raises *misaligned* and nothing changes.
- **Flags.** Loads set N and Z from the value written to rd, after extension, even when rd = r0, so
  `LW r0, [rs]` tests a word in memory. Stores change no flags.
- **Base r0 means pc** in the offset and indexed forms. The auto-modify forms with base r0 are
  illegal: the PC cannot be written back.
- **A fault changes nothing.** The base register is updated only when the access completes, so
  the instruction restarts cleanly after a page fault.
- **Load into its own base** (`LW r5, [r5]+`): r5 receives the loaded value and the increment is
  lost, as on the 68000.
- **Store of its own base** (`SW r5, -[r5]`): the value stored is r5 as it was before the
  instruction.

### Register lists: MOVEM (major 22, M format)

Bit 31 (L) is 1 for a load, 0 for a store. Mask bit *i* (instruction bit 15 + *i*) selects
register r*i*; bit 0, the r0 slot, selects **PC** instead. Bit 7 (W) asks for base writeback;
bits 10:8 must be 0.

| L | W | Order and addresses | Base afterwards |
| --- | --- | --- | --- |
| 0 | 0 | Lowest register at [rs], ascending by 4 | unchanged |
| 0 | 1 | Pre-decrement: highest register at [rs − 4], descending | rs − 4n |
| 1 | 0 | Lowest register from [rs], ascending by 4 | unchanged |
| 1 | 1 | Post-increment: lowest register from [rs], ascending | rs + 4n |

*n* is the number of mask bits set. With PC in a load list, PC is loaded last (from the highest
address) and execution continues there, so `MOVEM {r9-r13, pc}, [r15]+` restores registers and
returns in one instruction. Flags are unchanged.

- PC in a store list is illegal. A load with W whose list includes the base register is illegal.
  Base r0 (pc) with W is illegal.
- An empty mask transfers nothing and leaves the base unchanged; it makes no access, so it cannot
  fault.
- A store with W whose list includes the base stores the base's value from before the instruction.
- The base must be word-aligned; *misaligned* names the first word the instruction would move
  (for a pre-decrementing store, rs − 4). A fault partway through leaves the base unchanged, so the
  instruction restarts from the beginning; registers already loaded are loaded again.
- A PC word with bit 0 set raises *misaligned* on the MOVEM, as a JALR to an odd target does:
  BADVADDR holds the loaded value and no register changes.
- MOVEM is not interrupted. At most 16 words move (the 16 mask bits), so with the instruction's own
  fetch it holds off an interrupt for at most 34 bus cycles (17 µs at 8 MHz).

### Frames: LINK and UNLK

| Instruction | Encoding | Operation |
| --- | --- | --- |
| LINK rd, simm17 | major 11, I format, rs = 0 | [r15 − 4] ← rd; r15 ← r15 − 4; rd ← r15; r15 ← r15 + simm17 |
| UNLK rd | SYS function 18, rs = rt = 0 | r15 ← rd; rd ← [r15]; r15 ← r15 + 4 |

rd = r0 or r15 is illegal for both. Flags are unchanged. The frame size is negative (`LINK r13, -24`).
A fault on the push or pop changes no register.

### Branches, loops and jumps

| Instruction | Encoding | Operation | Flags |
| --- | --- | --- | --- |
| Bcc off21 | major 23, B format, c = condition | if cond: PC ← addr + 2 × off21 | — |
| DBNZ rd, off21 | major 24, B format, r = rd | rd ← rd − 1; if rd ≠ 0: PC ← addr + 2 × off21 | — |
| JAL rd, off21 | major 25, J format | rd ← addr + len; PC ← addr + 2 × off21 | — |
| JALR rd, [rs + simm17] | major 26, I format | target ← rs + simm17 (pc if rs = r0); rd ← addr + len; PC ← target | — |

- DBNZ with rd = r0 is illegal. A count of 0 wraps to 0xFFFF_FFFF and loops 2³² times.
- A JALR target with bit 0 set raises *misaligned* on the JALR itself: EPC names the JALR,
  BADVADDR holds the target, and rd is not written. Branch and JAL targets cannot be odd.
- `J label` is JAL r0; `JR rs` is JALR r0, [rs + 0]; `RET` is JR r14; `CALL label` is JAL r14.
- Branches are not delayed.

**Conditions** (the 68000's numbering):

| c | Mnemonic | Taken when | | c | Mnemonic | Taken when |
| --- | --- | --- | --- | --- | --- | --- |
| 0 | BRA | always | | 8 | BVC | V = 0 |
| 1 | BRN | never | | 9 | BVS | V = 1 |
| 2 | BHI | unsigned >: C = 0 and Z = 0 | | 10 | BPL | N = 0 |
| 3 | BLS | unsigned ≤: C = 1 or Z = 1 | | 11 | BMI | N = 1 |
| 4 | BHS | unsigned ≥: C = 0 | | 12 | BGE | signed ≥: N = V |
| 5 | BLO | unsigned <: C = 1 | | 13 | BLT | signed <: N ≠ V |
| 6 | BNE | Z = 0 | | 14 | BGT | signed >: Z = 0 and N = V |
| 7 | BEQ | Z = 1 | | 15 | BLE | signed ≤: Z = 1 or N ≠ V |

### Switch dispatch: CASE (major 29, I format)

| Instruction | Encoding | Operation | Flags |
| --- | --- | --- | --- |
| CASE rs, bound | major 29, I format, simm17 = bound, rd = 0 | if rs ≤ bound (unsigned): PC ← addr + 2 × sext(half[addr + 4 + 2 × rs]); else PC ← addr + 4 + 2 × (bound + 1) | — |

A table of bound + 1 halfwords follows the instruction directly, at addr + 4; entry i is the target
for selector i.

- **The compare is unsigned**, as the VAX's CASEL's is: a negative selector is a large unsigned
  number and goes out of range. Subtract the lowest case first (`ADDI rs, rs, −low`) and one CASE
  handles any dense range.
- **An entry is a signed 16-bit count of halfwords relative to the CASE instruction's own address**,
  the convention of every branch and jump (§ Conventions): a target within −65,536…+65,534 bytes of
  the CASE. An entry of 0 is the CASE itself, which is legal and loops.
- **Out of range falls through past the table**, to addr + 4 + 2 × (bound + 1): the default code is
  written directly after the table, with no branch.
- **bound must be 0–65,535**: simm17's sign bit (bit 31) must be 0, so a negative bound raises
  *illegal instruction*, as does a nonzero rd field. rs = r0 selects entry 0 always.
- **No alignment is needed.** Instructions are halfword-aligned, so the table and every entry are
  too.
- **The entry is read as a data load**, one halfword bus cycle, through the TLB with a load's
  checks: protection, TLB miss, TLB invalid and bus error, in that order, with BADVADDR the entry's
  address. CASE changes nothing before its read completes, so a fault restarts it exactly. An
  out-of-range CASE reads nothing and cannot fault after decode.
- CASE always transfers control, in range or not, so it discards the instruction queue
  (§ Instruction queue). It leaves the flags alone.

### SYS functions (major 27, R format)

`func` bits 31:24 must be 0; bits 23:19 select the operation. Unused register fields must be 0.

| func | Mnemonic | Fields used | Operation | Flags | Privileged |
| --- | --- | --- | --- | --- | --- |
| 0 | SYSCALL #n | rt:rs:rd = n | BADVADDR ← n; raise *system call* | — | no |
| 1 | BREAK | — | raise *breakpoint* | — | no |
| 2 | ERET | — | pop the STATUS stack; PC ← EPC | restored | yes |
| 3 | WAIT | — | stop issuing until an interrupt is pending | — | yes |
| 4 | MFSR rd, sr | rd, rt = sr | rd ← system register | — | yes |
| 5 | MTSR sr, rs | rs, rt = sr | system register ← rs | — | yes |
| 6 | XSR rd, sr | rd, rt = sr | exchange rd and the system register | — | yes |
| 7 | TLBP | — | search the TLB for ENTRYHI; set INDEX | — | yes |
| 8 | TLBWI | — | TLB[INDEX] ← ENTRYHI, ENTRYLO | — | yes |
| 9 | TLBWR | — | TLB[RANDOM] ← ENTRYHI, ENTRYLO | — | yes |
| 16 | SWAP rd, [rs] | rd, rs | atomically: t ← [rs]; [rs] ← rd; rd ← t | — | no |
| 17 | CAS rd, rt, [rs] | rd, rs, rt | atomically: t ← [rs]; if t = rd then [rs] ← rt; rd ← t | Z = stored | no |
| 18 | UNLK rd | rd | see Frames | — | no |

All others are illegal.

- **Privileged** functions raise *privileged instruction* in user mode.
- **SYSCALL #n** carries a 12-bit trap number, 0–4095, in its three register fields: bits 18:7
  are n, so rd = n[3:0], rs = n[7:4] and rt = n[11:8]. Plain `SYSCALL` is `SYSCALL #0`. On the
  trap, BADVADDR receives n zero-extended, so a handler reads the number with one MFSR and never
  reads the instruction back from memory. Every n has a 16-bit form (quadrant 2, op5 24–31). The
  68000's `TRAP #n` and its line-A traps did the same job in 1979.
- **SYSCALL and BREAK** leave EPC naming themselves and set CAUSE's L bit when they are 32 bits
  long; the handler adds 2, plus 2 more when L is set, before ERET to continue after them. BREAK
  has no 16-bit form, so its L is always 1.
- **ERET** in user mode is privileged. ERET to an address the restored mode cannot reach faults on
  the fetch at that address.
- **MTSR and XSR** to a read-only register write nothing and are not illegal; XSR still gives rd
  the register's value. An unassigned register number is illegal. MTSR or XSR to STATUS sets the
  flags from the written value's bits 3:0. Both discard the instruction queue, so a change of mode, ASID or
  interrupt mask is in force from the next instruction.
- **WAIT** ends when an interrupt above the mask is pending, whether or not IE is set. If IE is set
  the interrupt is taken with EPC naming the instruction after WAIT; if not, execution continues
  after WAIT.
- **SWAP and CAS** use a word at an aligned address, held in one locked read-modify-write bus
  sequence (the LOCK pin stays asserted across it, as the 8086's LOCK does; the 68000's TAS held
  AS instead). CAS writes only when it succeeds, and sets Z
  to 1 when it stored, 0 when not; N, C and V are unchanged. Base r0 means pc. In CAS, rd = r0 is
  illegal (the comparison value would be lost). Both are translated as writes before the read
  starts, so a page with W = 0 raises *TLB modified* (and any fault sets CAUSE's W) even for a CAS
  that would not have stored.

### Coprocessor (major 28)

Every major-28 instruction raises *coprocessor* with EPC naming it. This is the 68000's line F: a
floating-point emulator decodes the instruction in software today, and a later coprocessor chip can
answer the same encodings. Bits 31:7 are free for that coprocessor to define. COP is not
privileged: it raises *coprocessor* in either mode, as line F did in the 68000's user state, so a
user program's floating point reaches the emulator.

## 16-bit forms

Every 16-bit instruction expands to exactly one 32-bit instruction, given in the last column, and
behaves as that instruction does in every respect, flags included. `len` is 2. So a form whose
expansion is illegal is illegal itself: `DBNZ r0`, the auto-modify forms with base r0, and `UNLK`
with r0 or r15.

```
          15 14  11 10   7 6     2 1 0
          | x|  s  |  d  |  op5  | q |
```

Most forms keep a register in `d` (bits 10:7) and a second in `s` (bits 14:11). Immediates fill
`x`, `s` and sometimes the low bits of `op5`, so a 6-bit immediate is written `{op5[0], x, s}`:
bit 5 from op5's low bit, bit 4 from bit 15, bits 3:0 from bits 14:11.

### Quadrant 0 (bits 1:0 = 00): word loads and stores

```
          15 14  11 10   7 6     2 1 0
          | L|  rs |  rd | uimm5 |00 |      L: 0 = LW, 1 = SW
```

| Form | Expands to |
| --- | --- |
| LW rd, [rs + uimm5×4] | LW rd, [rs + uimm5×4] (0–124) |
| SW rd, [rs + uimm5×4] | SW rd, [rs + uimm5×4] |

The whole quadrant serves the commonest instructions in C: a struct field or a local reached through
a pointer. **0x0000** (LW r0, [pc + 0]) is illegal.

### Quadrant 1 (bits 1:0 = 01): ALU, stack, loops

| op5 | x = 0 | x = 1 | Fields | Expands to |
| --- | --- | --- | --- | --- |
| 0 | MV rd, rs | ADD rd, rs | d, s | ADD rd, rs, r0 / ADD rd, rd, rs |
| 1 | SUB rd, rs | CMP rd, rs | d, s | SUB rd, rd, rs / SUB r0, rd, rs |
| 2 | AND rd, rs | OR rd, rs | d, s | AND / OR rd, rd, rs |
| 3 | XOR rd, rs | ADDC rd, rs | d, s | XOR / ADDC rd, rd, rs |
| 4 | SUBC rd, rs | SLL rd, rs | d, s | SUBC / SLL rd, rd, rs |
| 5 | SRL rd, rs | SRA rd, rs | d, s | SRL / SRA rd, rd, rs |
| 6 | one-register group, below | illegal | d, s = sub-op | |
| 7 | reserved | | | |
| 8–9 | ADDI rd, simm6 | | d, imm {op5[0], x, s} | ADDI rd, rd, simm6 |
| 10–11 | LI rd, simm6 | | d, imm | ADDI rd, r0, simm6 |
| 12–13 | CMPI rd, simm6 | | d, imm | CMPI rd, simm6 |
| 14 | SLLI rd, uimm5 | | d, uimm5 {x, s} | SHI rd, rd, SLLI, uimm5 |
| 15 | SRLI rd, uimm5 | | d, uimm5 | SHI rd, rd, SRLI, uimm5 |
| 16 | SRAI rd, uimm5 | | d, uimm5 | SHI rd, rd, SRAI, uimm5 |
| 17 | reserved | | | |
| 18–19 | LW rd, [r15 + uimm6×4] | | d, uimm6 {op5[0], x, s} | LW rd, [r15 + uimm6×4] (0–252) |
| 20–21 | SW rd, [r15 + uimm6×4] | | d, uimm6 | SW rd, [r15 + uimm6×4] |
| 22–23 | DBNZ rd, back | | d, uimm6 | DBNZ rd, −(uimm6 + 1) (2–128 bytes back) |
| 24 | LW rd, [rs]+ | LW rd, -[rs] | d, s | LDX LW, mode 1 / 2 |
| 25 | SW rd, [rs]+ | SW rd, -[rs] | d, s | STX SW, mode 1 / 2 |
| 26 | LBU rd, [rs]+ | LBU rd, -[rs] | d, s | LDX LBU, mode 1 / 2 |
| 27 | SB rd, [rs]+ | SB rd, -[rs] | d, s | STX SB, mode 1 / 2 |
| 28 | BTST rd, rs | BSET rd, rs | d, s | BTST rd, rs (rd in the rs field, rs in rt) / BSET rd, rd, rs |
| 29 | BCLR rd, rs | BCHG rd, rs | d, s | BCLR / BCHG rd, rd, rs |
| 30–31 | reserved | | | |

In the bit operations `d` holds the word and `s` the bit number: `BSET r5, r4` sets bit r4 of r5.

The one-register group (op5 = 6, x = 0), with the register in `d` and the sub-op in `s`:

| s | Form | Expands to |
| --- | --- | --- |
| 0 | JR rd | JALR r0, [rd + 0] |
| 1 | JALR rd | JALR r14, [rd + 0] |
| 2 | UNLK rd | UNLK rd |
| 3 | SEXTB rd | SEXTB rd, rd |
| 4 | SEXTH rd | SEXTH rd, rd |
| 5 | ZEXTB rd | ZEXTB rd, rd |
| 6 | ZEXTH rd | ZEXTH rd, rd |
| 7–15 | reserved | |

JR r0 and JALR r0 (which would jump to themselves) are illegal.

### Quadrant 2 (bits 1:0 = 10): branches, jumps, bytes

| op5 | Form | Fields | Expands to |
| --- | --- | --- | --- |
| 0–7 | Bcc simm8 | d = condition; simm8 {op5[2:0], x, s} | Bcc simm8 (−256 to +254 bytes) |
| 8–15 | J simm12 | simm12 {op5[2:0], d, x, s} | JAL r0, simm12 (±4 KB) |
| 16–19 | LBU rd, [rs + uimm3] | d, s, uimm3 {op5[1:0], x} | LBU rd, [rs + uimm3] |
| 20–23 | SB rd, [rs + uimm3] | d, s, uimm3 | SB rd, [rs + uimm3] |
| 24–31 | SYSCALL #n | n {op5[2:0], x, s, d} | SYSCALL #n (0–4095) |

`SYSCALL #n` takes all eight slots, and its fields sit where the 32-bit SYSCALL keeps them: bits
15:7 of the halfword are bits 15:7 of the word (x is rt's low bit), and op5[2:0] becomes bits
18:16. Every halfword of quadrant 2 is therefore legal.

### Forms with the same expansion

Four groups of forms expand to the same 32-bit instruction as another form. Both encodings are
legal and behave identically; an assembler emits the first named, and a disassembler may show
either.

| Canonical form | Same expansion | Expansion |
| --- | --- | --- |
| `MV rd, rd` (op5 0, x = 0) | `ADD rd, r0` (op5 0, x = 1) | `ADD rd, rd, r0` |
| `SUB r0, rs` (op5 1, x = 0) | `CMP r0, rs` (op5 1, x = 1) | `SUB r0, r0, rs` |
| `ADDI r0, simm6` (op5 8–9) | `LI r0, simm6` (op5 10–11) | `ADDI r0, r0, simm6` |
| quadrant 0 `LW`/`SW rd, [r15 + 0–124]` | quadrant 1 `LW`/`SW rd, [r15 + 0–124]` (op5 18–21, uimm6 < 32) | `LW`/`SW rd, [r15 + uimm×4]` |

### Space used

Of the 96 op5 slots in the three quadrants (512 encodings each), 92 are assigned and 4 are
reserved, all in quadrant 1 (op5 7, 17, 30 and 31): 2,048 encodings kept for forms a larger corpus may earn, such as
LH/SH short forms or a wider byte offset. Word loads and stores got their 5-bit offset (0–124 bytes) by taking all of
quadrant 0, which settles the last encoding question round 2 left open.

## System registers

| sr | Name | Access | Holds |
| --- | --- | --- | --- |
| 0 | STATUS | read/write | Flags, mode and enable stack, interrupt mask |
| 1 | EPC | read/write | Address of the instruction to resume |
| 2 | CAUSE | read-only | Why the last exception happened |
| 3 | BADVADDR | read-only | Faulting virtual address, or a system call's number |
| 4 | SCRATCH | read/write | Kernel stack pointer, swapped with r15 by XSR |
| 5 | ENTRYHI | read/write | VPN and the current ASID |
| 6 | ENTRYLO | read/write | PFN and the page bits |
| 7 | INDEX | read/write | TLB slot for TLBWI; result of TLBP |
| 8 | RANDOM | read-only | TLB slot for TLBWR |
| 9 | SID | read-only | Chip identification |

10–15 are illegal.

### STATUS

```
 31        24 23 21 20         14 13          7 6            0
|     0      | IPL |  old level  | prev level  | current level|
```

Each 7-bit level holds:

| Bit (in level) | Name | Meaning |
| --- | --- | --- |
| 0 | C | Carry / borrow |
| 1 | V | Overflow |
| 2 | Z | Zero |
| 3 | N | Negative |
| 4 | T | Trace |
| 5 | IE | Interrupts enabled |
| 6 | S | Supervisor mode |

Bits 23:21 are the interrupt mask, 0–7. Bits 31:24 read as 0 and ignore writes.

The current level's flags occupy bits 3:0 in the 68000's CCR order. An exception pushes the stack:
old ← previous, previous ← current, then the current level gets S = 1, IE = 0, T = 0 and keeps its
flags. ERET pops it: current ← previous, previous ← old, old unchanged. Three levels let the kernel
take a TLB miss on a user address (in `copyin`, say) before an exception handler has saved STATUS,
with the interrupted flags kept at each level.

### CAUSE

```
 31          11  10  9   8  7   5 4     0
|      0       | L | F | W | lvl | code  |
```

| Field | Meaning |
| --- | --- |
| code | Exception code, below |
| lvl | Interrupt level, for code 0 |
| W | The faulting access was a write |
| F | The fault was on an instruction fetch |
| L | The SYSCALL or BREAK that raised a code 9 or 10 is 32 bits long (0: 16 bits); 0 for every other code |

L lets a system call or breakpoint handler step over the instruction without decoding it: the
resume address is EPC + 2 + 2 × L. Bits 31:11 read as 0, and F and W are 0 for codes 9 and 10,
so `CAUSE >> 9` is 2 × L there.

### ENTRYHI, ENTRYLO, INDEX, RANDOM, SID

```
ENTRYHI   | VPN (31:12) |      0 (11:6)       | ASID (5:0) |
ENTRYLO   | 0 (31:24) | PFN (23:12) | 0 (11:3) | V | W | G |    V = bit 2, W = bit 1, G = bit 0
INDEX     | P (31) |             0 (30:5)          | slot (4:0) |
RANDOM    |                 0 (31:5)                 | slot (4:0) |
SID       |          0 (31:16)         | 0x48 (15:8) | revision (7:0) |
```

- **ENTRYHI's ASID is the current address space**: every translated access matches against it. On a
  TLB miss, invalid or modified fault, hardware writes the faulting page number into ENTRYHI's VPN
  (leaving the ASID), so the refill handler need not shift BADVADDR.
- **ENTRYLO's PFN sits where it sits in a physical address**, so ENTRYLO is the frame's address with
  the page bits OR-ed in. Bits 11:3 and 31:24 must be written as 0, or the TLB write raises
  *illegal instruction*.
- **TLBP** sets INDEX to the matching slot with P = 0, or sets P = 1 and leaves the slot field as
  it was when nothing matches.
- **Bits that read as 0**: ENTRYHI's 11:6 and INDEX's 30:5 read as 0 and ignore writes, as
  STATUS's 31:24 do. EPC's bit 0 reads as 0 too, so ERET always resumes at an even address.
- **RANDOM** counts down by one every instruction, from 31 to 0 and round again.
- Two TLB entries that match the same address give an unpredictable translation (they never damage
  the chip). Software must not write a duplicate; TLBP before TLBWR is the usual guard.

## Exceptions

### Codes

| Code | Name | Raised by | BADVADDR |
| --- | --- | --- | --- |
| 0 | Interrupt | A level above the mask with IE set, or a rise to level 7 | — |
| 1 | TLB miss | No entry matches a translated address | written |
| 2 | TLB invalid | The matching entry has V = 0 | written |
| 3 | TLB modified | A write to a matching entry with W = 0 | written |
| 4 | Misaligned | A misaligned data access, or a JALR to an odd address | written |
| 5 | Protection | User access to 0x8000_0000 and above; any access to 0x8100_0000 and above | written |
| 6 | Bus error | The bus error pin during the access | written |
| 7 | Illegal instruction | An unassigned encoding, a nonzero must-be-zero field, a bit field past bit 31, or a negative CASE bound | — |
| 8 | Privileged instruction | A privileged instruction in user mode | — |
| 9 | System call | SYSCALL #n | n, zero-extended |
| 10 | Breakpoint | BREAK | — |
| 11 | Divide by zero | DIV, DIVU, REM, REMU with rt = 0 | — |
| 12 | Trace | Completing an instruction that began with T = 1 | — |
| 13 | Coprocessor | Major opcode 28 | — |

14–31 are reserved.

### Vectors

| Physical | Virtual | Taken for |
| --- | --- | --- |
| 0x00_0000 | 0x8000_0000 | Reset |
| 0x00_0040 | 0x8000_0040 | TLB miss (code 1) from user mode |
| 0x00_0080 | 0x8000_0080 | Every other exception, including a TLB miss in supervisor mode |

The refill path has 64 bytes before the general vector; `kern/vectors.s`'s handler is 14
instructions in 52 of them.

### What entry does

1. EPC ← the address of the faulting instruction; for an interrupt, the address of the next
   instruction to run; for trace, the address of the instruction after the traced one.
2. Push the STATUS stack (S = 1, IE = 0, T = 0).
3. Write CAUSE, and BADVADDR and ENTRYHI's VPN where the table says.
4. Discard the instruction queue and fetch from the vector.

No register except EPC, STATUS, CAUSE, BADVADDR and ENTRYHI changes, and nothing is written to
memory. An instruction that faults has changed nothing: not rd, not its base register, not the
flags, not memory (a store's write never starts once its translation has failed).

### Priority

At most one exception is taken at a time. When several are possible, the first of these wins:

1. **Reset.**
2. **Interrupts**, sampled between instructions. A long multiply or divide is abandoned and EPC
   names it; it reruns in full after the handler. MOVEM, SWAP and CAS are not interrupted.
3. **Trace** of the instruction just completed (before an interrupt that arrived during it is
   taken, so the debugger sees every instruction).
4. **Fetch faults of the next instruction**, in order: protection, TLB miss, TLB invalid, bus
   error. A fault on a prefetched halfword is recorded in the queue and raised only if that
   halfword is issued, so a prefetch past the end of a page, or one discarded by a branch, never
   faults (as on the 68000).
5. **Decode**: illegal instruction, coprocessor, privileged instruction, system call, breakpoint.
6. **Execute**: misaligned JALR target, divide by zero.
7. **Data access**, in order: misaligned, protection, TLB miss, TLB invalid, TLB modified, bus
   error. In MOVEM the first word to fault is the one reported. CASE's table read is a data access.

Level 7 is edge-triggered and ignores IE and the mask. Because EPC is a single register, an NMI that
arrives before a handler has saved EPC makes that handler's exception unresumable; level 7 is for
power failure and debugger halts, where that is acceptable.

## Instruction queue

The queue holds up to 12 halfwords fetched ahead and keeps those already issued.

- A taken Bcc or DBNZ to a lower address still held in the queue restarts from the queue without
  fetching (loop mode).
- J, JAL, JALR, CASE, ERET, every exception, MTSR, XSR and every other taken branch discard the
  queue and fetch from the target.
- A store into an address the queue already holds is not seen by the queue. Code written by the
  program is guaranteed to run as written only after one of the discarding events above; a jump to
  freshly written code always qualifies.

## Reset

The RESET pin (with HALT, as on the 68000) puts the chip in this state:

| State | Value |
| --- | --- |
| PC | 0x8000_0000 (physical 0) |
| STATUS | All three levels S = 1, IE = 0, T = 0, flags 0; mask 7 |
| TLB | Every V bit cleared |
| RANDOM | 31 |
| Instruction queue | Empty |
| Paired-result valid bit | Clear |
| r1–r15, EPC, CAUSE, BADVADDR, SCRATCH, ENTRYHI, ENTRYLO, INDEX | Undefined |

Reset code at physical 0 must set r15 and SCRATCH, fill the TLB as needed, and lower the mask
before enabling interrupts.

## Instruction count

74 instructions in the 32-bit set, Bcc counted once: 23 register ALU (with CLZ, the four
extensions, ROL, ROR and the four bit operations BTST, BSET, BCLR, BCHG), 11 immediate ALU
(SLLI, SRLI, SRAI and ROLI share major 8), LUI, ADDPC, 3 bit-field (EXTU, EXTS, INS), 5 loads,
3 stores, MOVEM, LINK, UNLK, Bcc, DBNZ, CASE, JAL, JALR, 7 multiply/divide, SYSCALL, BREAK, SWAP, CAS, and 8 privileged (ERET, WAIT, MFSR, MTSR,
XSR, TLBP, TLBWI, TLBWR). CMP is SUB with rd = r0. Assembler aliases: MV, LI, CMP, TST, NOP (`ADD r0, r0, r0`; 16-bit `MV r0, r0` = 0x0001), J, JR,
CALL, RET.
