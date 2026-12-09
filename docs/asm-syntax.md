# The 48K — assembly syntax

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
| shift by an immediate | `SLLI`/`SRLI`/`SRAI rd, rs, amount` | `SRAI r1, r2, 31` |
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
| coprocessor | `COP 0xhex` (instruction bits 31:7) | `COP 0x1FFFFFF` |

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
| `LI rd, imm` | `ADDI rd, r0, imm` |
