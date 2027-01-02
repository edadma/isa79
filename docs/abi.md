# The 48000 — the emulator's ABI

What a program run by `k48emu` (the `emu` library) can rely on: the hosted environment, the system
calls the emulator serves, the sandbox its files live in, and the command line. The register
conventions are spec.md § C ABI sketch: a system call is `SYSCALL` with the call number in r1 and
its arguments in r2–r4, and the result comes back in r1.

## Hosted mode

The default. The image is loaded at `--base` (default 0x0000_1000) and runs in **user mode**, with
no kernel:

- **Start state.** PC is the base; r15 is 0x0100_0000, the top of memory, and every other register
  0; STATUS's current level is user mode with IE, T and the flags clear; ENTRYHI's ASID is 0.
- **Memory** is the identity mapping of physical memory: virtual address *a* is physical *a*, from
  0x0000_1000 to 0x00FF_FFFF. **A user TLB miss is refilled by the emulator**, written into the slot
  RANDOM names exactly as a refill handler's TLBWR would (valid, writable, not global, the current
  ASID); RANDOM then counts on by one, as the handler's own instructions would have moved it. The
  refill is not charged to the program's bus cycles (`docs/timing.md`). **Page 0 is never mapped**,
  so a null pointer faults, and nor is anything at or above 0x0100_0000.
- **SYSCALL is served by the emulator** (below), which resumes after it, 2 or 4 bytes on as the
  SYSCALL is 16 or 32 bits. Every register but r1 and the flags are left as they were.
- **Any other exception stops the run**: an unmapped page, protection, misaligned, illegal or
  privileged instruction, BREAK, divide by zero, coprocessor. `k48emu` names it, the instruction's
  address and, for a memory fault, the address, and exits 3. **A numbered `SYSCALL #n`, n ≠ 0,**
  stops the run the same way, `k48emu` naming n: the hosted calls are `SYSCALL` (`#0`) with the
  number in r1, and the numbers in the instruction are left to a kernel's own use (`docs/kernel.md`
  § System calls).

## System calls

| r1 | Name | r2, r3, r4 | r1 answers |
| --- | --- | --- | --- |
| 0 | exit | status | does not return |
| 1 | abort | — | does not return |
| 2 | read | fd, buffer, n | bytes read, 0 at end of file |
| 3 | write | fd, buffer, n | bytes written |
| 4 | open | path, flags, mode | the new fd |
| 5 | close | fd | 0 |
| 6 | lseek | fd, offset (signed), whence | the new position |
| 7 | isatty | fd | 1; −ENOTTY for an open fd that is not a terminal |
| 8 | unlink | path | 0 |
| 9 | rename | old path, new path | 0 |
| 10 | time | address of 8 bytes | 0; the calendar time is written there |
| 11 | clock | address of 8 bytes | 0; the clocks since the run began are written there |

**r1 answers the result, ≥ 0, or −errno.** Any other number in r1 is not a system call: the
emulator stops and reports it, PC on the SYSCALL.

- **exit** ends the program with the whole 32-bit status (a process's exit status on the host is
  its low byte). **abort** ends it abnormally: `k48emu` says so on stderr and exits 134, the host's
  status for `SIGABRT`.
- **Buffers** must lie in program memory (0x0000_1000 to 0x00FF_FFFF), or the call answers EFAULT;
  a count of 0 checks no buffer. A transfer moves at most 0x7FFF_FFFF bytes, so a count is never
  mistaken for an error.
- **File descriptors** 0, 1 and 2 are open from the start onto the host's stdin, stdout and stderr;
  0 is read-only, 1 and 2 write-only. At most **8** descriptors are open at once (0–7); `open`
  answers the lowest free one, and EMFILE when there is none. Any of the three may be closed, and
  its number is then free for `open`.
- **read** and **write** move up to n bytes; a shorter count is not an error. Reading or writing an
  fd that is not open, or not open for that direction, is EBADF. A read of the console answers
  what one read of the host's stdin gave.
- **open** takes the address of a NUL-terminated path, the flags below, and `mode`, the permission
  bits (`mode & 0o777`) a file it creates is born with, narrowed by the host's umask. A directory
  is refused with EISDIR.
- **lseek** moves an open file's position to `offset` from the start (`SEEK_SET`), the current
  position (`SEEK_CUR`) or the end (`SEEK_END`), and answers it. A position below 0 or above
  0x7FFF_FFFF is EINVAL and moves nothing; any other whence is EINVAL; a console fd is ESPIPE.
- **isatty** answers about the console fds as the host's own are; a file is never one.
- **unlink** removes a name, never a directory (EISDIR). **rename** moves a name, replacing what
  the new name held, as the host's `rename` does.
- **time** writes the host's calendar time, a signed 64-bit count of seconds since 1970-01-01
  00:00:00 UTC, little-endian; **clock** writes the estimated clocks (`docs/timing.md`) since the
  run began, unsigned 64-bit, the SYSCALL's own fetch included. An address outside program memory
  is EFAULT.

| Flag (open) | Value |
| --- | --- |
| `O_RDONLY`, `O_WRONLY`, `O_RDWR` | 0, 1, 2 (the access mode, bits 0–1; 3 is EINVAL) |
| `O_CREAT` | 0x0004: create the file where it is missing |
| `O_TRUNC` | 0x0008: empty it (needs write access; with `O_RDONLY` it is EINVAL) |
| `O_APPEND` | 0x0010: every write goes to the end of the file |
| `O_EXCL` | 0x0020: with `O_CREAT`, EEXIST where anything is there, a link included (alone, EINVAL) |

Any other bit is EINVAL. `SEEK_SET`, `SEEK_CUR` and `SEEK_END` are 0, 1 and 2.

| errno | Value | errno | Value |
| --- | --- | --- | --- |
| `EPERM` | 1 | `EINVAL` | 22 |
| `ENOENT` | 2 | `EMFILE` | 24 |
| `EIO` | 5 | `ENOTTY` | 25 |
| `EBADF` | 9 | `ENOSPC` | 28 |
| `EACCES` | 13 | `ESPIPE` | 29 |
| `EFAULT` | 14 | `ENAMETOOLONG` | 36 |
| `EEXIST` | 17 | `ENOTEMPTY` | 39 |
| `ENOTDIR` | 20 | | |
| `EISDIR` | 21 | | |

They are the traditional Unix numbers (Version 7's) and, past those, Linux's. A host failure none
of them names is EIO.

### The sandbox

A program reaches host files only beneath one directory, `k48emu --root <dir>` (the `emu`
library's `set_root`). Without one, `open`, `unlink` and `rename` answer EACCES. A path is refused
with:

| Path | errno |
| --- | --- |
| outside program memory | EFAULT |
| no NUL within its first 128 bytes (a path is at most 127 bytes) | ENAMETOOLONG |
| empty | ENOENT |
| not UTF-8 | EINVAL |
| absolute (starting with `/`) | EACCES |
| a `..` that climbs above the root, counted on the path's own components | EACCES |
| leading through a symbolic link, at any component, to a real location outside the root | EACCES |
| ending in a link to nothing (where it would lead cannot be checked); `O_CREAT \| O_EXCL` answers EEXIST | EACCES |
| the root itself, for `unlink` and `rename` | EACCES |

`.` and empty components are dropped and `..` takes away the component before it, then the
directory the path names is resolved on the host, links and all, and must still lie beneath the
root; `open` resolves the last component too, since it opens what a link names, while `unlink`,
`rename` and an `O_CREAT | O_EXCL` open act on the name itself.

## Bare mode

`k48emu --bare` loads the image at physical `--base` (default 0) and starts from reset
([isa.md](isa.md) § Reset): supervisor mode at 0x8000_0000, which is physical 0. Nothing is
hosted: SYSCALL, TLB misses and every other exception go to the vectors. Where the reference
leaves reset state undefined, the emulator's choice is:

- registers, EPC, CAUSE, BADVADDR, SCRATCH, ENTRYHI, ENTRYLO and INDEX are 0;
- every TLB entry is invalid and holds a distinct VPN in the unmapped window (0x8000_0000 +
  4 KB × slot), which no translation looks up, so every user access misses until software writes
  the TLB;
- SID's revision is 1 (SID reads 0x4801);
- no physical address asserts the bus error pin (the `emu` library's `berr_lo`/`berr_hi` set a
  range that does, for tests).

**The devices are the Bitty ST's** ([machine.md](machine.md)): the top 64 KB of physical memory,
0xFF_0000–0xFF_FFFF, is the device page — video, palette, vertical blank, timer, keyboard and
mouse — and RAM is the 16 MB below it. **There is no text output device.** Nothing a bare program
stores reaches the host's stdout or stderr, so a bare kernel keeps its console in its own memory,
and whoever runs the machine in-process reads it from there (`kern/console.s`, read by `kcheck`).
`--snapshot-at FRAME:FILE` (repeatable; bare mode only) writes the screen as a PNG at the vertical
blank ending frame FRAME, and ends the run with status 0 once the last is written.

**A WAIT that no interrupt can end** — none pending above the mask, no NMI latched, none scheduled,
and no enabled device above the mask — halts the machine, and `k48emu` exits with r1's low byte.
So a kernel or exception test reports its result by halting. A WAIT that an enabled device could
end runs the clock on to that device's next event ([machine.md](machine.md) § In the emulator).

**`--irq LEVEL@STEP`** (repeatable; bare mode only) raises interrupt level 1–7 at the given step,
counting each instruction, exception entry and step spent in WAIT as one. Taking the interrupt
acknowledges it, as a 68000 autovector acknowledge cycle does: its line drops. Level 7 is
edge-triggered.

## The command

```
k48emu prog.bin [--base 0xNNNNNNNN] [--root DIR] [--bare] [--irq LEVEL@STEP] [--trace] [--stats]
                [--no-loop] [--max-steps N] [--snapshot-at FRAME:FILE.png]
```

- `--trace` prints each instruction issued on stderr, its address and its text as `isa.format`
  writes it.
- `--stats` prints the counters of `docs/timing.md` on stderr at exit.
- `--no-loop` turns loop mode off, to measure what it saves.
- `--max-steps N` stops the run after N steps.

Exit status: the program's (its `exit` status's low byte, or r1's low byte when a bare machine
halts); 2 for a bad command line or image; 3 for a run that stopped any other way (a hosted fault,
an unknown call, the step limit); 134 for `abort`.
