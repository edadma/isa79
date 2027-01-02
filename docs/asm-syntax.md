# The 48000 — assembly syntax

The text form of one instruction: what the `isa` library's `format` writes, and what the assembler
reads. The instructions themselves, their encodings and their operands are in [isa.md](isa.md);
this file fixes only how they are spelled.

## Lines

An instruction is a mnemonic, one space, and its operands separated by `, `:

```
ADD r1, r2, r3
LW r5, [r15 + 8]
```

- **Mnemonics** are written in capitals, as `isa.md` writes them: `ADD`, `SLTIU`, `MOVEM`, `BNE`.
- **Registers** are `r0`–`r15`.
- **System registers** are named as in `isa.md` § System registers: `STATUS`, `EPC`, `CAUSE`,
  `BADVADDR`, `SCRATCH`, `ENTRYHI`, `ENTRYLO`, `INDEX`, `RANDOM`, `SID`.
- **Immediates** are signed decimal (`-5`, `65535`), with two exceptions written in hexadecimal with
  `0x` and capital digits: LUI's 21-bit field (`LUI r1, 0x1FFFFF`) and COP's 25 bits
  (`COP 0x1FFFFFF`). The assembler reads either base anywhere a number goes.

## Operands by kind

| Kind | Syntax | Example |
| --- | --- | --- |
| three registers | `op rd, rs, rt` | `SUB r1, r2, r3` |
| two registers (CLZ, SEXTB, SEXTH, ZEXTB, ZEXTH) | `op rd, rs` | `SEXTB r1, r2` |
| register and immediate | `op rd, rs, imm` | `ANDI r1, r2, -4` |
| compare with an immediate | `CMPI rs, imm` | `CMPI r3, 100` |
| shift or rotate by an immediate | `SLLI`/`SRLI`/`SRAI`/`ROLI rd, rs, amount` | `SRAI r1, r2, 31`, `ROLI r1, r1, 5` |
| bit test (BTST) | `BTST rs, rt`: test bit rt of rs | `BTST r5, r4` |
| bit field | `EXTU`/`EXTS`/`INS rd, rs, pos, width` | `EXTU r3, r1, 23, 8`, `INS r1, r3, 23, 9` |
| switch dispatch | `CASE rs, bound`, then bound + 1 `.half` entries | `CASE r4, 8` |
| upper constant, PC-relative constant | `LUI rd, 0xhex`, `ADDPC rd, imm` | `LUI r7, 0x12345`, `ADDPC r2, -1` |
| frames | `LINK rd, imm`, `UNLK rd` | `LINK r13, -24` |
| load, store | `op rd, mem`, `op rv, mem` | `LW r1, [r2 + 8]`, `SW r4, [r1 - 4]` |
| register list | `MOVEM {list}, mem` (load), `MOVEM mem, {list}` (store) | `MOVEM {r9-r13, pc}, [r15]+` |
| branch | `Bcc target` | `BNE .-8` |
| loop | `DBNZ rd, target` | `DBNZ r3, .-2` |
| jump and link | `JAL rd, target`, `JALR rd, mem` | `JAL r14, .+512`, `JALR r0, [r14]` |
| system registers | `MFSR rd, SR`, `MTSR SR, rs`, `XSR rd, SR` | `MTSR STATUS, r3` |
| atomics | `SWAP rd, [rs]`, `CAS rd, rt, [rs]` | `CAS r1, r2, [r3]` |
| no operands | `SYSCALL`, `BREAK`, `ERET`, `WAIT`, `TLBP`, `TLBWI`, `TLBWR` | |
| system call with a number | `SYSCALL #n`, n a constant from 0 to 4095 | `SYSCALL #12`, `SYSCALL #N + 1` |
| coprocessor | `COP 0xhex` (instruction bits 31:7) | `COP 0x1FFFFFF` |

`SYSCALL` is `SYSCALL #0`. The trap number is the only operand written with `#`; any constant
expression may follow it, and a number outside 0–4095 or an address is refused. Every `SYSCALL #n`
has a 16-bit form, so it is 2 bytes unless written `SYSCALL.W`.

ROL, ROR, BSET, BCLR and BCHG are three-register instructions (`BSET r5, r5, r4` sets bit r4 of r5).
A bit field's `pos` is 0–31 and its `width` 1–32, and `pos + width` above 32 is refused. A CASE
`bound` is 0–65535. Each entry of its table is a halfword count from the CASE instruction itself,
written as a label difference: with `sw: CASE r4, 2`, the table is `.half (a0 - sw) / 2, (a1 - sw) /
2, (a2 - sw) / 2`, and the default code follows it.

The branch mnemonics are the sixteen of `isa.md` § Conditions: `BRA BRN BHI BLS BHS BLO BNE BEQ BVC
BVS BPL BMI BGE BLT BGT BLE`.

## Memory operands

| Syntax | Meaning | Used by |
| --- | --- | --- |
| `[rs]` | rs + 0 | offset loads and stores, JALR, SWAP, CAS, MOVEM |
| `[rs + n]`, `[rs - n]` | rs + simm17, n in decimal | offset loads and stores, JALR |
| `[rs + rt]`, `[rs + rt*2]`, `[rs + rt*4]` | rs + rt × size; the scale is the access size | LDX mode 0 |
| `[rs]+` | post-increment | LDX/STX mode 1, MOVEM load with W |
| `-[rs]` | pre-decrement | LDX/STX mode 2, MOVEM store with W |

- **A base of r0 is written `pc`** (`LW r1, [pc + 8]`, `SWAP r1, [pc]`): it names the address of the
  instruction itself. `format` never writes `r0` as a base; the assembler reads `pc` there and
  refuses `r0`.
- **An offset of 0 is written `[rs]`.** The assembler also reads `[rs + 0]`.
- **The index scale must match the access**: no scale for LB and LBU, `*2` for LH and LHU, `*4` for
  LW. Any other scale is an error.

## Targets

A branch, DBNZ or JAL target is written as a byte offset from the address of the instruction itself:
`.+12`, `.-4`, `.+0`. It is always even, twice the encoded halfword count. The assembler also reads a
label in its place and computes the offset.

## Register lists

A MOVEM list is written in braces, registers ascending, with each run of two or more consecutive
registers as a range, and `pc` (mask bit 0) last: `{r1, r9-r13, pc}`, `{r14-r15}`, `{pc}`, and `{}`
for an empty mask. The assembler reads any order and any mix of ranges and single registers, and
refuses a register named twice.

**The destination comes first**, as in every other instruction: a load is `MOVEM {list}, [rs]` or
`MOVEM {list}, [rs]+`, and a store is `MOVEM [rs], {list}` or `MOVEM -[rs], {list}`. So
`MOVEM {r9-r13, pc}, [r15]+` restores registers and returns, and `MOVEM -[r15], {r9-r14}` saves them.

## 16-bit forms

Each form of `isa.md` § 16-bit forms is written as that table writes it, and the assembler reads it
as the 32-bit instruction it expands to:

| Form | Syntax | Same as |
| --- | --- | --- |
| two-register ALU | `MV ADD SUB CMP AND OR XOR ADDC SUBC SLL SRL SRA rd, rs` | `ADD rd, rs, r0` (MV), `SUB r0, rd, rs` (CMP), `op rd, rd, rs` (the rest) |
| bit operation | `BTST BSET BCLR BCHG rd, rs` (bit rs of rd) | `BTST rd, rs` (BTST), `op rd, rd, rs` (the rest) |
| one-register | `JR JALR UNLK SEXTB SEXTH ZEXTB ZEXTH rd` | `JALR r0, [rd]`, `JALR r14, [rd]`, `UNLK rd`, `op rd, rd` |
| immediate | `ADDI rd, imm`, `LI rd, imm`, `CMPI rd, imm` | `ADDI rd, rd, imm`, `ADDI rd, r0, imm`, `CMPI rd, imm` |
| shift | `SLLI SRLI SRAI rd, amount` | `op rd, rd, amount` |
| jump | `J target` | `JAL r0, target` |

The loads, stores, `DBNZ` and `Bcc` forms are written exactly as their expansions are (`LW r1,
[r15 + 252]`, `SB r1, -[r2]`, `BEQ .-2`). Whatever its spelling, the assembler emits the 16-bit
encoding whenever the instruction has one (the library's `compress`), and the 32-bit one otherwise.

## Aliases the assembler reads

`isa.md` § Instruction count lists these; `format` never writes them.

| Alias | Is |
| --- | --- |
| `NOP` | `ADD r0, r0, r0` (16-bit `MV r0, r0`) |
| `CMP rs, rt` | `SUB r0, rs, rt` |
| `TST rs` | `OR r0, rs, r0` |
| `J target` | `JAL r0, target` |
| `CALL target` | `JAL r14, target` |
| `JR rs` | `JALR r0, [rs]` |
| `RET` | `JALR r0, [r14]` |
| `MV rd, rs` | `ADD rd, rs, r0` |
| `LI rd, imm` | `ADDI rd, r0, imm`; a constant outside simm17 is a short sequence (§ Pseudo-instructions) |

## Assembler input

Everything above is the text of one instruction, which `format` writes. The assembler (`k48as`,
`asm/`) reads whole files of them, with labels, directives, expressions and a few
pseudo-instructions, and writes the relocatable object of [object-format.md](object-format.md).

### Lines, comments and labels

- A line is any number of labels, then at most one instruction, directive or constant definition.
  A `;` begins a comment that runs to the end of the line.
- Mnemonics, registers, `pc`, system registers and directive names are read in either case
  (`add r1, r2` is `ADD r1, r2`).
- A label is `name:`. A name begins with a letter or `_` and continues with letters, digits, `_`
  and `.` (`loop.end`). A register name or `pc` cannot be a label or a constant.
- A numeric label is `n:`, and may be defined any number of times; `nb` names the nearest `n:` before
  the reference and `nf` the nearest one after it (`1b`, `1f`).

### Expressions

Wherever an instruction or directive takes a number it takes an expression:

- Numbers in decimal, `0x` hexadecimal or `0b` binary, and character literals (`'a'`, `'\n'`).
- C's operators and precedence: unary `-`, `~`, `+`; then `*`, `/`, `%`; `+`, `-`; `<<`, `>>`; `&`;
  `^`; `|`; and parentheses. Arithmetic is 64-bit; the field a value goes into checks its range.
- `.` is the address of the statement it is in, so `.+12` is twelve bytes past the instruction.
- A label is an address. An address may have a constant added or subtracted, and two addresses in
  the same section subtract to a constant; nothing else can be computed with one.
- `%hi(e)` is bits 31:11 of `e` and `%lo(e)` its bits 10:0: `LUI rd, %hi(x)` then
  `ORI rd, rd, %lo(x)` loads `x`. Of a constant they are constants; of an address they are fields
  the linker fills (`HI21`, `LO11`), which only LUI (`%hi`) and the 17-bit immediates of ORI, ADDI,
  the other immediate ALU instructions, loads and stores (`%lo`, as in `LW r2, [r1 + %lo(x)]`)
  accept.

### Directives

| Directive | Effect |
| --- | --- |
| `.text`, `.rodata`, `.data`, `.bss` | continue the section of that name and kind, opening it the first time |
| `.section name, kind` | the same for any name (`.section .text.boot, text`); the kind is `text`, `rodata`, `data` or `bss` |
| `.globl a, b` (or `.global`) | export the labels or constants named; a name defined nowhere is imported |
| `.byte e, …` | one byte per item, −128…255 |
| `.half e, …` | two bytes per item, −32768…65535 |
| `.word e, …` | four bytes per item, −2³¹…2³² − 1, or an address (`ABS32`) |
| `.ascii "s", …` | the bytes of the strings |
| `.asciz "s", …` | the same, each followed by a NUL |
| `.space n` | `n` zero bytes; in a `bss` section, `n` bytes of room |
| `.align n` | pad to a multiple of `n` bytes, a power of two from 1 to 4096 |
| `name .equ e`, `.equ name, e` | the constant `name`; it may be used before it is defined |

- Before the first section directive the assembler is in `.text`.
- Instructions go only in `text` sections, and only at even offsets. A `bss` section takes
  labels, `.space` and `.align` and nothing else.
- `.align` pads a text section with `NOP` halfwords (after one zero byte if the offset is odd) and
  every other section with zeros. The section's alignment in the object is its largest `.align`.

### Addresses reached from pc

- **`[address]`** is a memory operand for loads, stores and JALR: base `pc`, with the distance from
  the instruction as the offset, so `LW r1, [table + 8]` reads a word 8 bytes into `table`. It reaches
  −65536…65535 bytes; to another section or an undefined symbol it is a `PCREL17` relocation. A number
  alone in brackets (`[5]`) is refused: it has no base.
- **`LA rd, address`** loads an address wherever the code runs: `ADDPC rd, hi` then
  `ADDI rd, rd, lo`, reaching anywhere. In the instruction's own section the assembler finishes both;
  elsewhere they are a `PCHI21`/`PCLO11` pair.

### Pseudo-instructions

Beside the aliases above, which are each one instruction:

| Pseudo-instruction | Is |
| --- | --- |
| `LI rd, constant` | any 32-bit constant (−2³¹…2³² − 1), in the shortest of: `LI` (16-bit, −32…31); `ADDI rd, r0, simm17`; `LUI rd, c >> 11` (low 11 bits clear); `LUI` then a 16-bit `ADDI rd, −32…31`; `ADDI rd, r0, s` then a 16-bit `SLLI rd, k` (a 17-bit `s` shifted); `LUI` then `ORI rd, rd, c & 0x7FF` |
| `LI rd, address` | `LUI rd, %hi(address)` then `ORI rd, rd, %lo(address)`: an absolute address, `HI21`/`LO11` |
| `LA rd, address` | `ADDPC` then `ADDI`, above |

`JR r0` and the one-register `JALR r0` are refused: r0 as a base is `pc`, so either would jump to
itself (the 16-bit forms are illegal for the same reason).

### Choosing the encoding

- **Every instruction takes its 16-bit form when it has one** (`isa.compress`), whatever its
  spelling, and its 32-bit one otherwise. A sequence chooses for each of its instructions.
- **An operand whose value depends on the layout is settled with it.** The assembler lays the file
  out to a fixed point: every instruction starts at its shortest encoding and grows, never shrinks,
  until no length changes. So a branch to a label in its own section is 16 bits exactly when the
  16-bit form reaches — `Bcc` −256…+254 bytes, `J` −4096…+4094, `DBNZ` −128…−2 (backward only) —
  and an instruction whose growth pushes another out of reach makes that one grow too.
- **An instruction with a relocation is 32 bits**, since every relocation patches a 32-bit field. A
  branch to another section or an undefined symbol is the 32-bit form with `B21`.
- **The suffix `.W` forces 32-bit encodings**: `ADD.W r1, r2` is the word `ADD r1, r1, r2`, `BEQ.W
  loop` is a 32-bit branch however near `loop` is, `LI.W r1, 5` is `ADDI r1, r0, 5`, and `NOP.W` is
  `ADD r0, r0, r0`. A pseudo-instruction under `.W` uses no 16-bit form in its sequence.

### Errors

Every error names its file, line and column, says what is wrong and, where an instruction was
misspelled, how it is written (`ADD is written 'ADD rd, rs, rt' or 'ADD rd, rs'`). The assembler
reports every error in a file, one per statement, and writes no object when there is one. An
instruction that encodes but that `docs/isa.md` makes illegal is refused with the reference's
reason (`'DBNZ r0, .-2' is not a legal instruction: DBNZ cannot count in r0`).
