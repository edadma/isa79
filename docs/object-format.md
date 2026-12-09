# The 48K — object files, archives and relocation

The assembler writes relocatable objects (`.k48o`); the archiver bundles them into libraries
(`.k48a`); the linker combines objects and archive members into a memory image. All multi-byte
fields are little-endian, as the machine is.

## Pipeline

```
foo.s --k48as--> foo.k48o --+
                            +--linker--> image
libc.k48a ------------------+
```

The `obj` library (`obj/`, module `sh.sysl.isa79.obj`) holds the model of both files, their
writers and readers, and `relocate`, the arithmetic of § Linking.

## Assembler conventions the format depends on

| Feature | Syntax (`asm-syntax.md` § Assembler input) |
| --- | --- |
| Sections | `.text`, `.rodata`, `.data`, `.bss`, `.section name, kind` |
| Export / import | `.globl name`; a name used and defined nowhere is an import |
| Data | `.byte`, `.half`, `.word`, `.ascii`, `.asciz`, `.space n`, `.align n` |
| Constants | `name .equ expr` or `.equ name, expr` |
| Address fields | `%hi(expr)` for LUI, `%lo(expr)` for ORI, ADDI, loads and stores |
| Addresses from pc | `LA rd, expr`; `[expr]` as the memory operand of a load, store or JALR |

An operand that names a place in another section, a place whose final address is wanted, or an
undefined symbol becomes a relocation; everything else is finished by the assembler.

## Object file (`.k48o`)

| Part | Layout |
| --- | --- |
| Header | magic `K48O`; u8 version `1`; u16 section count; u32 symbol count; u32 relocation count; u32 string-table size (19 bytes) |
| Sections | per section: u32 name (string offset); u8 kind; u8 alignment (log₂ of bytes); u32 size; then `size` bytes of contents (none for `bss`) |
| Symbols | per symbol: u32 name; u16 section index (`0xFFFF` undefined, `0xFFFE` absolute); u8 binding (0 local, 1 global); u32 value (offset within the section, or the number for an absolute symbol) |
| Relocations | per relocation: u16 section index; u8 type; u32 offset of the patched word; u32 symbol index; i32 addend |
| String table | NUL-terminated names, each distinct name once |

Section kinds: 0 `text`, 1 `rodata`, 2 `data`, 3 `bss`.

- Section and symbol indices are 0-based. An object holds at most 65534 sections, since `0xFFFE`
  and `0xFFFF` are the absolute and undefined markers.
- A section's alignment is 2⁰ to 2¹² bytes: the largest `.align` in it, and at least 2 for a text
  section, whose instructions are at even addresses.
- **The first symbols are one per section**, local, named as the section is, with value 0. A
  relocation against a place in this object names its section's symbol and carries the place's
  offset in its addend, so no label needs to be global to be reached from another section.
- Every label is in the symbol table, local unless `.globl` names it. A numeric label `n:` is stored
  under `.Ln_k`, its k-th definition counting from 0 — a name no label can be written as.
- An undefined symbol is global: it is an import. `.globl` of a name nothing defines makes one too.
- An exported `.equ` of a constant is an absolute global; one of a place (`entry .equ start + 2`) is
  a global defined at that place. A constant that is not exported is not in the table.
- A field a relocation patches holds zeros in the file; the addend lives only in the relocation.
- A reader refuses: a wrong magic or version, a count not matched by bytes, a kind or type it does
  not know, an alignment above 2¹², an index that points at nothing, a local undefined symbol, a
  relocation in a `bss` section or whose word is not inside its section, a name that is not a
  NUL-terminated string inside the table, and bytes after the table.

### Relocation types

S = the symbol's final address, A = the addend, P = the final address of the patched word. Every
type patches the 4 bytes at its offset, read as a little-endian word; the bits it does not write
are kept. Addresses wrap at 32 bits.

| Type | Value | Writes | Used by |
| --- | --- | --- | --- |
| 1 `ABS32` | S + A | the whole word | `.word sym` |
| 2 `HI21` | (S + A) >> 11 | bits 31:11 (U format's imm21) | `LUI rd, %hi(sym)`; `LI rd, sym` |
| 3 `LO11` | (S + A) & 0x7FF | bits 31:15 (simm17), 0…2047 | `ORI rd, rs, %lo(sym)`, ADDI, loads, stores; `LI rd, sym` |
| 4 `PCHI21` | (S + A − P) >> 11, arithmetic | bits 31:11 | the ADDPC of `LA rd, sym` |
| 5 `PCLO11` | (S + A − P) & 0x7FF | bits 31:15, 0…2047 | the ADDI of `LA rd, sym` |
| 6 `PCREL17` | S + A − P; must fit −65536…65535 | bits 31:15 (simm17) | `LW rd, [sym]` and every load, store and JALR with base pc |
| 7 `B21` | (S + A − P) / 2; must be even and fit −2²⁰…2²⁰ − 1 | bits 31:11 (off21) | `Bcc`, `DBNZ`, `JAL`, `J`, `CALL` to a symbol outside the section |

- **`HI21` and `LO11` pair without a carry**: LO11 is 0…2047 and is ORed (or added, positive) after
  LUI, so the high part is S + A's own bits 31:11.
- **`PCHI21` and `PCLO11` pair through their addends.** Both measure from the ADDPC: the ADDI of
  `LA` is 4 bytes after its ADDPC, so the assembler writes its PCLO11 addend 4 greater than the
  PCHI21's, and S + A − P comes out the same for both. ADDPC adds (S + A − P) with its low 11
  bits cleared, and the ADDI adds them back, 0…2047.
- **There are no 16-bit relocation types.** The assembler never emits a 16-bit form whose field a
  linker would fill: a branch to a symbol in another section or to an undefined symbol is always the
  32-bit form with `B21`, and a branch in its own section is finished by the assembler. Likewise
  every instruction with a relocation is 32 bits.

## Archive (`.k48a`)

| Part | Layout |
| --- | --- |
| Header | magic `K48A`; u8 version `1`; u32 member count; u32 index entry count (13 bytes) |
| Index | per global symbol: u32 name (string offset); u32 member number |
| Members | per member: u32 name; u32 size; then `size` bytes (a whole `.k48o`) |
| String table | NUL-terminated names, running to the end of the file |

- The index lists every global symbol a member defines (absolute ones included, imports not), in
  member order and, within a member, in symbol-table order. Member numbers are 0-based.
- A member is stored under its file name without the directory. Building an archive reads every
  member as an object, so a file that is not one is refused, naming it; reading an archive does not
  read its members, which a linker reads only when it pulls them in.

## Linking

What a linker must compute for each relocation, given where it put every section and every
imported symbol (`obj.relocate`):

1. S is the symbol's address: an absolute symbol's value; a defined symbol's section address plus
   its value; an import's address from the object or archive member that defines it.
2. P is the patched section's address plus the relocation's offset.
3. The word at P is read, the type's bits replaced with its value (§ Relocation types), and written
   back. A `PCREL17` or `B21` value that does not fit, or an odd `B21` distance, is a link error
   naming the type and the distance.
