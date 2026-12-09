# The 48K

A 32-bit CPU for C and Unix that could have been built in 1979: the Motorola 68000's process,
transistor budget (~68k sites), 64-pin package and 16-bit bus, with only the ideas of the following
decades allowed in. Every hardware feature has a precedent in a machine shipped by 1979.

- [docs/spec.md](docs/spec.md) — the design: why each choice was made, the hand-compiled
  measurements against the 68000, the transistor budget and the 1979 precedents.
- [docs/isa.md](docs/isa.md) — the instruction set reference: encodings, operations, flags, system
  registers, exceptions and reset.

Headline: 16 × 32-bit registers, 16/32-bit instructions with every common operation in 16 bits,
precise exceptions, a software-refilled 32-entry TLB for demand-paged Unix, and a loop mode that
runs short loops 1.6–2× as fast as the 68000 on the same memory, in an estimated 41–59k transistor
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
- `ld/` — the linker, `k48ld [-T map | --bare] [-o prog.bin] [--base ADDR] [--entry SYM] input…`:
  objects and archive members to a flat image placed by a memory map (hosted at `k48emu`'s base by
  default, the kernel layout with `--bare`), with `prog.map` and `prog.sym` beside it.
- `ar/` — the archiver, `k48ar c|t|x lib.k48a [file…]`.
- `objdump/` — `k48objdump file.k48o|lib.k48a…`, and `k48objdump --image prog.bin --syms prog.sym`
  for a linked image.
- `kern/` — a kernel's trap layer in assembly (boot, the user TLB refill, the general exception
  handler, system calls, a clock interrupt, faults) with user programs that drive each path, walked
  through in [docs/kernel.md](docs/kernel.md); `kcheck/` runs each on the emulator and holds every
  path to its measured cost ([docs/timing.md](docs/timing.md) § Kernel paths, measured).

```
sysl test .
sysl build .
asm/k48as hello.s
ld/k48ld -o hello.bin --entry _start hello.k48o
emu/k48emu hello.bin --stats
```

`sysl build .` writes `asm/k48as`, `emu/k48emu`, `ld/k48ld`, `ar/k48ar` and
`objdump/k48objdump`.
