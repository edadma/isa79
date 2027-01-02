# The 48000

A 32-bit CPU for C and Unix that could have been built in 1979: the Motorola 68000's process,
transistor budget (~68k sites), 64-pin package and 16-bit bus, with only the ideas of the following
decades allowed in. Every hardware feature has a precedent in a machine shipped by 1979.

- [docs/spec.md](docs/spec.md) — the design: why each choice was made, the hand-compiled
  measurements against the 68000, the transistor budget and the 1979 precedents.
- [docs/isa.md](docs/isa.md) — the instruction set reference: encodings, operations, flags, system
  registers, exceptions and reset.
- **[The programmer's reference manual (PDF)](https://github.com/edadma/isa79/releases/latest/download/48k-manual.pdf)**
  — the latest revision, set as a 1979 data book; every revision is a
  [release](https://github.com/edadma/isa79/releases).

Headline: 16 × 32-bit registers, 16/32-bit instructions with every common operation in 16 bits,
precise exceptions, a software-refilled 32-entry TLB for demand-paged Unix, and a loop mode that
runs short loops 1.6–2× as fast as the 68000 on the same memory, in an estimated 42–60k transistor
sites.

## Building

The toolchain is written in [sysl](https://sysl.sh) (0.18.1 or later) as a workspace; `isa/` is its
first member, the instruction set as data (`decode`, `encode`, `expand`, `compress`, `format`). The
assembly syntax is in [docs/asm-syntax.md](docs/asm-syntax.md). `emu/` is the emulator, which
counts the bus cycles, loop-mode replays and estimated clocks the design is measured by
([docs/timing.md](docs/timing.md)); its command `k48emu` runs an image hosted, with the system
calls of [docs/abi.md](docs/abi.md), or bare from reset (`--bare`), and `--stats` prints the
counters.

- `obj/` — the `.k48o` object and `.k48a` archive, read and written, and the relocation arithmetic
  ([docs/object-format.md](docs/object-format.md)).
- `asm/` — the assembler, `k48as in.s [-o out.k48o]`: picks 16-bit forms itself and relaxes branches.
- `ld/` — the linker, `k48ld [-T map | --bare [--load]] [-o prog.bin] [--base ADDR] [--entry SYM] input…`:
  objects and archive members to a flat image placed by a memory map (hosted at `k48emu`'s base by
  default, the kernel layout with `--bare`), with `prog.map` and `prog.sym` beside it, and with
  `--bare --load` the image in the Bitty load format, `prog.k48l`, which `k48emu` and
  `k48display` load by content ([docs/object-format.md](docs/object-format.md) § The load format).
- `ar/` — the archiver, `k48ar c|t|x lib.k48a [file…]`.
- `objdump/` — `k48objdump file.k48o|lib.k48a…`, and `k48objdump --image prog.bin --syms prog.sym`
  for a linked image.
- `kern/` — a kernel's trap layer in assembly (boot, the user TLB refill, the general exception
  handler, system calls, a clock interrupt, faults) with user programs that drive each path, walked
  through in [docs/kernel.md](docs/kernel.md); `kcheck/` runs each on the emulator and holds every
  path to its measured cost ([docs/timing.md](docs/timing.md) § Kernel paths, measured).
- [docs/machine.md](docs/machine.md) — **the Bitty ST**, a desktop machine around the 48000 with the
  capabilities of a 1985 68000 desktop: a 32,000-byte screen at 320 × 200 × 16 colours, 640 × 200 × 4
  or 640 × 400 mono, a 512-colour palette, a vertical-blank interrupt, a timer, a keyboard and a
  mouse, all on a device page at physical 0xFF_0000. `k48emu --bare` runs it, and
  `--snapshot-at FRAME:file.png` writes its screen as a PNG.
- `display/` — `k48display prog.bin|prog.k48l [--fast] [--zoom N]`: the machine in a window (SDL3), in real
  time at 8 MHz, with the host's keyboard and mouse.
- `demo/` — `bars.s`, colour bars and then a monochrome checkerboard; `mcheck/` runs it and test
  programs for the vertical blank, keyboard and mouse on the emulator and checks their screens and
  timing.

```
sysl test .
sysl build .
asm/k48as hello.s
ld/k48ld -o hello.bin --entry _start hello.k48o
emu/k48emu hello.bin --stats
```

The demo, as a snapshot and in a window:

```
asm/k48as demo/bars.s -o bars.k48o
ld/k48ld --bare -o bars.bin bars.k48o
emu/k48emu bars.bin --bare --snapshot-at 10:bars.png --snapshot-at 40:checks.png
display/k48display bars.bin
```

`sysl build .` writes `asm/k48as`, `emu/k48emu`, `ld/k48ld`, `ar/k48ar`, `objdump/k48objdump`,
`mangen/k48mangen` and `display/k48display` (which needs SDL3: `brew install sdl3`).

### The programmer's manual (sample)

`manual/manual.texish` is a sample of *The 48000 32-Bit Microprocessor Programmer's Reference
Manual*, set as a 1979 manual would have been: cover, title and notice pages, preface, contents,
eight sections with a page for every instruction, Appendices A to E (opcode maps, exception
vectors, pin assignments, a quick reference card, and the Bitty load format with its ASCII table),
an index and a colophon. Its instruction formats and examples are not typed in: `mangen/`
(`k48mangen out.texish`) reads them off the `isa` library's encoder into `manual/formats.texish`,
which the manual includes. It is typeset with [texish](https://github.com/texish/texish) 0.0.10 or
later (`brew install edadma/tap/texish`):

```
sysl run -p mangen --bin k48mangen . -- manual/formats.texish
cd manual
texish manual.texish
```

`manual.pdf` is written beside it; `texish -t png -r hd manual.texish` writes one PNG per page.
