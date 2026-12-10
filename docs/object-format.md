# The 48K — object files, archives and relocation

The assembler writes relocatable objects (`.k48o`); the archiver bundles them into libraries
(`.k48a`); the linker combines objects and archive members into a memory image. All multi-byte
fields are little-endian, as the machine is.

## Pipeline

```
foo.s --k48as--> foo.k48o ---------------------+
                                               +--k48ld--> prog.bin + prog.map + prog.sym
bar.s --k48as--> bar.k48o --k48ar--> libc.k48a -+
```

The `obj` library (`obj/`, module `sh.sysl.isa79.obj`) holds the model of both files, their
writers and readers, and `relocate`, the arithmetic of § Linking. The tools are § Tools.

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
  Addresses wrap at 32 bits, so the assembler takes an addend from −2³¹ to 2³² − 1, `.word`'s range,
  and stores one of 2³¹ or more as that value less 2³² (`x + 0x8000_0000` is `x − 0x8000_0000`).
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

The linker (`ld/`, module `sh.sysl.isa79.ld`; the command `k48ld`) combines objects and archive
members into one flat memory image:

1. Load every object named on the command line, in the order named, wherever it sits among the
   archives.
2. Sweep the archives in command-line order: each gives up every member that defines a symbol some
   loaded object or member imports and nothing yet defines, until none of its members does. Repeat
   the sweep over all the archives until one adds no member. So a member needed only by another
   member is pulled, from whichever archive holds it, and archives may be named in any order; where
   two archives define a symbol, the first named that is swept when the symbol is wanted gives it.
   A member is read only when it is pulled.
3. Any import still undefined, a global defined twice (absolute ones included), and a global an
   object defines that the linker or the map also defines are errors. An undefined symbol is named
   at every relocation that uses it (`main.k48o: .text+0x00000002: undefined symbol 'puts' (B21)`),
   or with its object alone when none does. Locals of one name in two objects do not clash.
4. Place sections by the memory map (below). Input order is the objects as named, then the members
   in the order they were pulled; with `--entry SYM` the section defining SYM goes first in its
   placement.
5. Define the linker symbols, build the image, apply every relocation in it, and write the outputs.

Every error a step finds is reported, not just the first; a link that fails to resolve is not
placed, and one that fails to place is not relocated. Nothing is written when there is an error.

What the linker computes for each relocation (`obj.relocate`):

1. S is the symbol's address: an absolute symbol's value; a defined symbol's section address plus
   its value; an import's address from the object or archive member that defines it, or the value
   the linker or the map gives it.
2. P is the patched section's run address plus the relocation's offset.
3. The word at P is read, the type's bits replaced with its value (§ Relocation types), and written
   back. A `PCREL17` or `B21` value that does not fit, or an odd `B21` distance, is a link error
   naming the object, the section and offset of the word, the symbol, the type and the distance
   (`main.k48o: .text+0x00000000: 'target': PCREL17: the target is 65536 bytes away, and a 17-bit
   offset reaches −65536…65535`). A relocation against a local place names its section's symbol.

### Memory map

A small text file, `-T map`. One directive per line, words separated by blanks, `;` to the end of a
line a comment, numbers decimal or `0x` hex, `_` allowed between digits:

| Directive | Meaning |
| --- | --- |
| `region NAME START SIZE` | SIZE bytes from START, inside the 32-bit space, overlapping no other region; stored where it runs |
| `region NAME START SIZE phys PADDR` | the same, its byte START + k stored at physical PADDR + k, below 16 MB |
| `place SECTION REGION` | SECTION runs and is stored in REGION, after what is already there |
| `place SECTION REGION load LR` | runs in REGION, stored in LR (a `bss` section stores nothing) |
| `place SECTION at ADDRESS` | runs from ADDRESS, stored at the physical address the region holding it gives, or at ADDRESS outside every region |
| `symbol NAME = VALUE` | an absolute global symbol |

A region is declared before a `place` names it, a section is placed once, and a map symbol may not
be a linker symbol's name. An input section goes to the `place` naming it, or else to the one naming
its kind's section (`.text`, `.rodata`, `.data`, `.bss`); one that has neither is an error.
Placements are made in the map's order: each starts at its region's next free byte, aligned to the
largest alignment among its input sections, and each input section within it at its own alignment.
A region overflowing (naming the region and the bytes over), two placements whose run ranges or
stored bytes meet, and stored bytes at or above physical 0x0100_0000 are errors.

Addresses are the ones the program runs at; a region's `phys` says where its bytes sit in physical
memory, which is where the image puts them. **The hosted map**, the default, is `k48emu`'s hosted
layout (`abi.md` § Hosted mode), where virtual is physical:

```
region ram    0x00001000 0x00FFF000
place  .text   ram
place  .rodata ram
place  .data   ram
place  .bss    ram
symbol __stack_top = 0x01000000
```

`--base ADDR` moves its region to start at ADDR (for `k48emu --base ADDR`), running to the top of
memory. **The bare map** (`--bare`) links a kernel to run in the supervisor's unmapped window, whose
address 0x8000_0000 + k is physical k, so the image is loaded at physical 0 and reset starts it at
its first byte (`abi.md` § Bare mode):

```
region kernel 0x80000000 0x00FF0000 phys 0x00000000
place  .vectors kernel
place  .text    kernel
place  .rodata  kernel
place  .data    kernel
place  .bss     kernel
symbol __stack_top = 0x80FF0000
```

The region and the stack stop at physical 0xFF_0000, where bare mode's device page begins
([machine.md](machine.md) § Memory map).

`.vectors`, when an input has one (`.section .vectors, text`), holds the reset, refill and general
entry points at 0x8000_0000, 0x8000_0040 and 0x8000_0080 (`.align 64`, `.align 128` between them).
A kernel with a user program writes a map of its own: a second region at the user's addresses with a
`phys` of its own, the user's sections placed there, and the physical address a symbol the kernel
puts in the TLB.

### Linker-defined symbols

| Symbol | Value |
| --- | --- |
| `__S_start`, `__S_end` | the run bounds of every output section `.S` the map places (`__text_start`, `__bss_end`, `__text.boot_start`) |
| `__data_load` | where `.data` is stored, as the program addresses it (equal to `__data_start` when loaded in place); only when `.data` is placed |
| `_end`, `__heap_start` | the end of `.bss` when the map places it, else of the last placement |
| `__stack_top` | from the map; the initial SP |

With no input section in a placement, its start and end meet where it would have gone. The map may
not define a name of the form `__X_start` or `__X_end`, nor `_end`, `__heap_start` or `__data_load`.

### Outputs

| File | Contents |
| --- | --- |
| `prog.bin` | the memory image: the stored bytes from the lowest stored physical address (or `--base`) to the highest, gaps zero |
| `prog.map` | the image's base and size, the entry, each region's use, each output section with its input sections, each member pulled from each archive and why |
| `prog.sym` | `address name` per line, for disassembly and debugging |

**`bss` is not in the image**: it is described for the loader, by the map's `.bss` line and
`__bss_start`/`__bss_end`. A `bss` section stores nothing, so the image ends with the last section
that does (a `bss` section between two stored ones is zeros in the image like any gap). `k48emu`
starts with memory zeroed, so a program it runs finds its `bss` zero; a loader that does not must
clear `__bss_start` to `__bss_end`.

`k48ld [-T map | --bare] [-o prog.bin] [--base ADDR] [--entry SYM] input…` writes `prog.map` and
`prog.sym` beside the image (the `-o` name with `.bin` replaced, or added; `-o` defaults to
`a.bin`). An input beginning `K48A` is an archive, any other an object. With a map (`-T` or
`--bare`), `--base ADDR` makes the image begin at physical ADDR, zeros before the first stored byte,
and is an error when bytes are stored below it. **`--entry SYM`** puts SYM's section first in its
placement and requires SYM to be the image's first byte, which is where `k48emu` starts it, hosted
or bare; it is an error when SYM is not a global place there. Without it no symbol is required, and
the program starts at whatever its first byte is.

In `prog.map` every address and size is `0x` and eight hex digits:

```
image 0x00001000 size 0x00000027
entry 0x00001000 _start
region ram 0x00001000 size 0x00FFF000 used 0x00000027
section .text 0x00001000 size 0x0000001A in ram stored 0x00001000
  0x00001000 size 0x0000001A hello.k48o(.text)
section .rodata 0x0000101A size 0x0000000D in ram stored 0x0000101A
  0x0000101A size 0x0000000D hello.k48o(.rodata)
section .data 0x00001027 size 0x00000000 in ram
section .bss 0x00001027 size 0x00000000 in ram
pulled libc.k48a(puts.k48o) for puts, used by hello.k48o
```

A section's line gives its run address and size, its region (or `at`), `load REGION ADDRESS` when it
is stored elsewhere, and `stored PADDR` for the physical address of its stored bytes, followed by
`size` and their count when that is not the section's size. `prog.sym` is sorted by address then
name, eight hex digits and the name; it lists every symbol in a section — globals and locals, but
not the section symbols or numeric labels (`.Ln_k`) — and the linker's and the map's symbols, but
not an object's absolute symbols, which are numbers rather than places.

## The load format (`.k48l`)

The **48K Load Record Format** is the 48K's own text format for loading a bare image, written by
`k48ld --bare --load` and read by `k48emu` and `k48display`. It is not S-records or Intel hex and
borrows nothing from them. A file is lines of ASCII with no spaces, each ending LF (a reader also
accepts CR LF); hex digits are written uppercase and read in either case. Every record is

    % type address count data checksum

with no separators: `%`, a type letter, the address (6 hex digits, a 24-bit **physical** address),
the count (2 or 4 digits by type), the data, and the checksum (4 digits).

| Type | Address | Count | Data |
| --- | --- | --- | --- |
| `H` header | `000000` | 2 digits: the data halfwords | the output file's base name in ASCII (directory and `.bin` removed, bytes outside printable ASCII written `?`), two characters to a halfword with the first in the low byte, padded with `00` when odd |
| `D` data | even | 2 digits, `01` to `10` hex: the halfwords, at most 16 | that many halfwords of 4 digits, the halfword at that address (the byte at a+1 high, the byte at a low: what an `SH` of it stores); consecutive halfwords go at consecutive addresses |
| `Z` zero fill | even | 4 digits, `0001` to `FFFF`: the halfwords | none; that many halfwords of zero from the address |
| `E` end | the physical entry address | 4 digits: the number of records before it (H, D and Z) | none; it is the last record |

**Checksum.** The 16-bit sum, mod 65536, of the type letter's ASCII code, the address's high 8 bits,
the address's low 16 bits, the count, every data halfword and the checksum itself is 0: the checksum
is the two's complement of the sum of the rest.

**Physical addresses.** The kernel window maps virtual `0x8000_0000 + x` to physical `x`
(`spec.md`, manual Appendix B; the vectors are at physical 0). Records are written only for a
`--bare` link, at physical = virtual - `0x8000_0000`; `--load` with any other link is an error,
because a hosted image has no fixed physical address. `E` holds the physical address of the `--entry`
symbol (which the linker requires to be the image's first byte) and 0, the reset vector, when there
is none. A reader loads every record, resets the machine and starts it at `0x8000_0000 + E`.

**Writer.** The image is split into `D` records of 16 halfwords (the last may be shorter), except
that any run of 16 or more zero halfwords becomes `Z` records instead (at most `FFFF` halfwords
each); a run of 15 or fewer stays in a `D`. Every byte of the image is covered exactly once, and an
image of odd length is padded with a zero byte to the halfword. The file is `prog.k48l`, written
beside `prog.bin` (the `-o` name with `.bin` replaced, or `.k48l` added).

**Reader.** `k48emu` and `k48display` take a file whose first line starts `%H` as records, whatever
its name, and refuse it with `line N: …` for a bad checksum, a bad character, an odd `D` or `Z`
address (or entry), a count out of range or not fitting the line, an `H` that is not first, a record
running past the end of memory, a missing or non-final `E`, or an `E` whose count is not the number
of records before it. A record file carries its own addresses, so `--base` is refused.

**A worked record.** `%D000010 02 1234 ABCD 41A9` (spaces added here only) is a `D` at physical
`0x10` holding the halfwords `0x1234` and `0xABCD`, so the bytes `34 12 CD AB` at `0x10` to `0x13`.
The sum is `0x44` (`D`) + `0x00` (address bits 23-16) + `0x0010` + `0x0002` (count) + `0x1234` +
`0xABCD` = `0xBE57`, and `0x10000 - 0xBE57` = `0x41A9`.

**An example.** Linked with `k48ld --bare --load --entry reset -o count.bin count.k48o`, this source
(addresses are physical; `LI` of a 32-bit value is a `LUI` and an `ORI`)

```
        .globl reset
        .section .vectors, text
00 reset:  J    start
        .text
04 start:  LI   r15, __stack_top        ; LUI at 04, ORI at 08
0C         LW   r1, [count]
10 again:  ADDI r1, r1, -1
12         CMPI r1, 0
14         BNE  again
16         WAIT
        .rodata
1A title:  .ascii "48K load records"
        .data
        .align 4                        ; 2A and 2B are zero padding
2C count:  .word 1000
30 table:  .space 64                    ; to 70
```

gives `count.k48l`:

```
%H000000036F636E7500742169
%D000000101067000007A780FF7F97000000C30010F8A500B1F31E006F00183834204B6F6C314F
%D00002007646172206365726F7364000003E8DBF4
%Z00002E0021FF57
%E0000000004FFB7
```

The name `count` is odd, so its last halfword `0074` is padded; the first 23 halfwords make a `D` of
16 and a `D` of 7; the high half of `count` and the table are 33 zero halfwords (`0x21`) from
`0x2E`, a `Z`; and `E` counts H, D, D, Z (4) with entry 0.

## Tools

| Tool | Job |
| --- | --- |
| `k48as` | assemble `.s` to `.k48o` (`asm-syntax.md`) |
| `k48ar` | create, list and extract `.k48a` |
| `k48ld` | link to `.bin` + `.map` + `.sym` (§ Linking), and with `--bare --load` `.k48l` load records (§ The load format) |
| `k48objdump` | print an object's sections, symbols and relocations and disassemble its text; an archive's index and members; a linked image disassembled |

Each is a library member of the workspace (`ar/`, `ld/`, `objdump/`) with its command in `bin/`.

### `k48ar`

`k48ar c|t|x lib.k48a [file…]`. **`c`** writes a new archive of the files named, in that order,
replacing any file of that name; each is stored under its name without the directory, and two
files of one name, or a file that is not an object, are refused. **`t`** prints each member's name
and size in bytes, one per line. **`x`** writes every member, or only the ones named, into the
current directory under its stored name; a name no member has is an error.

### `k48objdump`

`k48objdump file.k48o|lib.k48a…` prints, for an object, its counts; its sections (number, name,
kind, alignment, size); its symbols (number, section or `*und*` or `*abs*`, value, binding, name);
its relocations (`section+offset`, type, symbol and addend); each `text` section disassembled with
`isa.format`; and every other section with contents as hex and characters. For an archive it prints
the index, the members, and then each member as an object under `lib.k48a(m.k48o)`. Every number is
eight hex digits.

```
disassembly of .text
_start:
  00000000  18A9      LI r1, 3
  00000004  000001AB  ADDPC r3, 0  ; PCHI21 .rodata+0
```

An instruction shows its encoding as the machine fetches it: a 32-bit one as its word, eight
digits, a 16-bit one as its halfword, four, so the two lengths are told apart. A label stands on a
line of its own before the instruction at its offset, and a relocation of the instruction follows
it after `;`. A halfword that is no instruction is written `.half`, a 32-bit word that is none
`.word`, and an odd byte at the end `.byte`.

`k48objdump --image prog.bin --syms prog.sym [--base ADDR]` disassembles a linked image whole, each
symbol of the symbol file a label at its address. ADDR is the run address of the image's first byte:
0x0000_1000 by default, as `k48emu` loads a hosted image; 0x8000_0000 for an image linked by the
bare map.
