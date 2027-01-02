# Bitty ST — a desktop machine around the 48000

**The Bitty ST**, from The Bitty Computer Co., is a desktop computer built around the 48000: the CPU
on the same 16-bit bus at the same 8 MHz, the same 32,000-byte bitmapped screen in the same three
resolutions, a 16-entry palette of 512 colours, a vertical-blank interrupt, a keyboard and a mouse.
Its capabilities are modelled
on a desktop machine of 1985 built around the 68000, so that a graphics routine written for the 48000
can be timed against the same routine on that 68000 machine, on the same memory and the same
screen. Everything below is what the emulator (`emu`, `k48emu --bare`) implements and what its
tests hold it to.

## Memory map

| Physical | Kernel virtual | What |
| --- | --- | --- |
| 0x00_0000 – 0xFE_FFFF | 0x8000_0000 – 0x80FE_FFFF | RAM, 16 MB less 64 KB |
| 0xFF_0000 – 0xFF_FFFF | 0x80FF_0000 – 0x80FF_FFFF | the device page |

The device page is reached through the supervisor's unmapped window like the rest of physical
memory ([isa.md](isa.md) § Exceptions: a user access to 0x8000_0000 and above is a protection
fault, so only the kernel touches devices). A kernel may also map device registers into a user
process through the TLB; the device page answers a physical address however it was reached.

The device page exists in **bare mode** (`k48emu --bare`, `Machine.reset`). **Hosted mode**
(`docs/abi.md` § Hosted mode) has no devices: its program owns all 16 MB, as before.

### How the device page answers

- **Registers are 16 bits wide and halfword-aligned**, read with LH or LHU and written with SH.
  LH sign-extends as it does from memory, so LHU is the usual read.
- **LW and SW are two halfword accesses**, the lower address first and in the low half of the
  word (the 48000 is little-endian), exactly as a word crosses the 16-bit bus to memory. Both
  halfwords must be assigned registers, or the whole access is a bus error and neither happens.
  Register pairs that make one 32-bit value (the screen base, the frame counter) are placed so that
  one LW or SW moves them.
- **MOVEM** moves each word the same way.
- **LB, LBU and SB are bus errors**: the device bus decodes halfwords only.
- **SWAP and CAS are bus errors**: no device takes a locked read-modify-write.
- **An instruction fetch from the device page is a bus error.**
- **Any address the tables below do not assign is a bus error** (exception 6, BADVADDR the
  virtual address, [isa.md](isa.md) § Priority item 7: after protection and the TLB's faults).
- **A write to a read-only register is ignored**; a register's unused bits read as 0 and ignore
  writes.
- **A device access costs what a memory access costs**: one bus cycle per halfword, four clocks
  each ([timing.md](timing.md)). There are no wait states.

### The registers

Offsets are from the device page: physical 0xFF_0000, kernel virtual 0x80FF_0000.

| Offset | Name | Access | Bits |
| --- | --- | --- | --- |
| 0x000 | VBASE_LO | read/write | 15:8 = screen base bits 15:8; 7:0 read 0 |
| 0x002 | VBASE_HI | read/write | 7:0 = screen base bits 23:16 |
| 0x004 | VMODE | read/write | 1:0 = mode (0, 1, 2; a write of 3 leaves the mode as it was); 2 = 50 Hz |
| 0x006 | VCTRL | read/write | 0 = vertical-blank interrupt enable |
| 0x008 | VSTAT | read; write 1 to clear | 0 = vertical blank pending |
| 0x00C | VFRAME_LO | read-only | frames since reset, bits 15:0 |
| 0x00E | VFRAME_HI | read-only | frames since reset, bits 31:16 |
| 0x040 + 2n | PALETTE n (n = 0–15) | read/write | 10:8 = red, 6:4 = green, 2:0 = blue |
| 0x100 | TPERIOD | read/write | the timer's period in units of 64 clocks (8 µs); 0 stops it |
| 0x102 | TCTRL | read/write | 0 = timer interrupt enable |
| 0x104 | TSTAT | read; write 1 to clear | 0 = timer expired |
| 0x200 | ISTAT | read; write 1 to clear bits 1–2 | 0 = a key event is waiting; 1 = a key event was lost; 2 = the mouse moved or a button changed |
| 0x202 | ICTRL | read/write | 0 = key interrupt enable; 1 = mouse interrupt enable |
| 0x204 | KEY | read-only; a read removes the event | 15 = an event was there; 8 = released (0 = pressed); 7:0 = key code |
| 0x206 | MBUTTONS | read-only | 0 = left, 1 = right, 2 = middle, each 1 while held |
| 0x208 | MDX | read-only; a read clears it | signed horizontal motion since the last read, right positive |
| 0x20A | MDY | read-only; a read clears it | signed vertical motion since the last read, down positive |

At reset: the screen base is 0, mode 0 at 60 Hz, every interrupt enable clear, nothing pending,
the frame counter 0, the timer stopped, the key queue empty, the mouse still with no button held,
and the palette:

| n | 0 | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 | 10 | 11 | 12 | 13 | 14 | 15 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| RGB | 777 | 000 | 700 | 070 | 007 | 770 | 077 | 707 | 555 | 333 | 733 | 373 | 337 | 773 | 377 | 737 |

White and black come first so that the monochrome mode, which shows entries 0 and 1, starts as
black on white.

## Video

### Modes

| VMODE 1:0 | Pixels | Bits per pixel | Colours | Bytes per line | Refresh |
| --- | --- | --- | --- | --- | --- |
| 0 | 320 × 200 | 4 | 16 | 160 | 60 Hz, or 50 Hz with bit 2 |
| 1 | 640 × 200 | 2 | 4 | 160 | 60 Hz, or 50 Hz with bit 2 |
| 2 | 640 × 400 | 1 | 2 | 80 | 71 Hz (bit 2 ignored) |

Each mode's screen is **32,000 bytes** from the screen base, lines top to bottom with no gap
between them. A pixel of value v shows palette entry v in every mode, so mode 1 uses entries 0–3
and mode 2 entries 0 and 1.

A palette entry is 9-bit RGB, three bits a channel: 512 colours. Each channel's level 0–7 is shown
at 8 bits by repeating its bits (`v << 5 | v << 2 | v >> 1`), so 0 is 0 and 7 is 255.

### The screen base

The screen may start at any **256-byte-aligned** physical address; VBASE_LO's low byte is always 0.
A single `SW` of the 24-bit address to VBASE_LO sets both halves. The base is **latched at each
vertical blank**: what the registers hold takes effect for the next frame, so a program can draw a
second screen and flip to it with one store and no tearing. A screen running past the end of RAM
into the device page shows zeros there.

### Pixel layout: packed, leftmost pixel in the low bits

The Bitty ST stores pixels **packed** ("chunky"): each pixel's bits together, as many pixels to a
byte as fit (2, 4 or 8), and **the leftmost pixel of each byte in its least significant bits**:

| Mode | Byte at base + y × bytes-per-line + x ÷ (pixels per byte) | Pixel x is |
| --- | --- | --- |
| 0 (4 bpp) | x ÷ 2 | bits 3:0 when x is even, 7:4 when odd |
| 1 (2 bpp) | x ÷ 4 | bits 2(x mod 4)+1 : 2(x mod 4) |
| 2 (1 bpp) | x ÷ 8 | bit x mod 8 |

**Why packed and not planar.** The 1985 machine interleaved bitplanes: in its 16-colour mode each
group of 16 pixels was four 16-bit words, one bit of each pixel in each word. Planes suit a
68000 drawing one colour across all three modes with the same word-wide code, a hardware blitter
working a plane at a time, and text drawn as one plane of ones and zeros; but they make every
software pixel a read-modify-write of four words, an 8-pixel move four shifts and four masks, and
any colour arithmetic a gather and scatter of bits. Packed pixels make a pixel one read-modify-write
of one byte, a horizontal run a run of stores, and a sprite a copy — what a CPU with fast word
moves and no blitter wants. The cost is that monochrome code and colour code differ, and that
a one-colour glyph must be expanded to 2 or 4 bits a pixel; a table of 16 or 256 entries does that.
Both layouts move the same 32,000 bytes a frame, so the bus comparison is unchanged.

**Why the leftmost pixel in the low bits.** The 48000 is little-endian: in a word loaded from the
screen the byte at the lowest address is bits 7:0. With the leftmost pixel in each byte's low bits,
the pixels of a halfword or word are in screen order from bit 0 upward — pixel x + k of an aligned
4-bpp word is bits 4k + 3 : 4k — so a word is a little array of pixels, a shift right by 4 moves
every pixel one place left, and a blit at a pixel offset is a funnel shift of two neighbouring
words with no byte swapping. With the leftmost pixel in the high bits, the convention of the
big-endian 68000 and of most file formats, a little-endian word would hold its pixels in the order
1 0 3 2 5 4 7 6 and every sub-byte shift would need the bytes swizzled first. The Acorn Archimedes
(1987, a little-endian ARM) chose the same way for the same reason. The price is that a hex dump of
screen memory reads each byte's pixels right to left, and 1-bpp font data is stored bit-reversed
from the usual tables.

### Vertical blank

Each frame ends with a vertical blank. At it, the frame counter advances, the screen base is
latched for the next frame, and VSTAT bit 0 is set; with VCTRL bit 0 set, the vertical-blank
interrupt line, **level 4**, is asserted until a write of 1 to VSTAT bit 0 clears it.

Frame time is counted in the CPU's clocks at 8 MHz (the emulator's `Stats.clocks`,
[timing.md](timing.md)):

| Refresh | Clocks per frame | Frame rate at 8 MHz |
| --- | --- | --- |
| 60 Hz (modes 0, 1) | 133,333 | 60.0002 Hz |
| 50 Hz (modes 0, 1, VMODE bit 2) | 160,000 | 50 Hz |
| 71 Hz (mode 2) | 112,676 | 71.0001 Hz |

Frame 1 ends at clock 133,333 after reset in the reset mode; each frame's length is the one its
mode gave at the vertical blank that began it, so a mode change takes effect on frame timing from the
next frame. The vertical blank is noticed between instructions, so an interrupt is taken at the
first instruction boundary at or after the clock its frame ends on.

### Bus sharing

The video fetches its 32,000 bytes a frame from the same RAM the CPU uses. On the 1985 machine
the memory controller interleaved them: each 4-clock bus cycle of the 68000 leaves the bus idle for
half its time, and the video's reads went in those halves, so the CPU lost nothing to the display.
The Bitty ST does the same and **the emulator charges the CPU nothing for video**: the 48000's bus cycle
is the 68000's 4-clock shape, so the same interleave serves it. (The 1984 Macintosh, by contrast,
took video and sound cycles out of the CPU's share and ran its 68000 noticeably slower than its clock
rate.) A routine's clock count is therefore the same with the screen on as off.

## Timer

A programmable interval timer on **level 5**, the level `kern/`'s clock interrupt uses
([kernel.md](kernel.md) § An interrupt). Writing TPERIOD with n > 0 starts it: it expires every
64 × n clocks from that write (n = 625 is 200 Hz), setting TSTAT bit 0 each time; with TCTRL bit 0
set, the level-5 line is asserted until a write of 1 to TSTAT bit 0 clears it. Writing 0 stops it.

## Keyboard and mouse

Both interrupt on **level 6**, the line is asserted while ICTRL bit 0 is set and a key event is
waiting, or ICTRL bit 1 is set and ISTAT bit 2 is.

**Keys.** Each press and release is one event in a 32-entry queue: the key code and whether it was
pressed or released (a held key that the host repeats is not repeated here; software repeats). A
read of KEY removes the oldest event and answers it with bit 15 set; with the queue empty it reads
0. An event arriving at a full queue is dropped and sets ISTAT bit 1.

The key codes are the PC/XT's "set 1" scan codes for the keys the two machines share — the 1985
machine's keyboard used the same codes for its main block:

| Keys | Codes |
| --- | --- |
| Esc, 1–9, 0, −, =, Backspace | 0x01, 0x02–0x0A, 0x0B, 0x0C, 0x0D, 0x0E |
| Tab, Q W E R T Y U I O P, [, ], Return | 0x0F, 0x10–0x19, 0x1A, 0x1B, 0x1C |
| Control, A S D F G H J K L, ;, ', \` | 0x1D, 0x1E–0x26, 0x27, 0x28, 0x29 |
| Left Shift, \\, Z X C V B N M, comma, period, /, Right Shift | 0x2A, 0x2B, 0x2C–0x32, 0x33, 0x34, 0x35, 0x36 |
| Alternate, Space, Caps Lock, F1–F10 | 0x38, 0x39, 0x3A, 0x3B–0x44 |
| Home, Up, Left, Right, Down, Insert, Delete | 0x47, 0x48, 0x4B, 0x4D, 0x50, 0x52, 0x53 |

**Mouse.** MDX and MDY count motion since each was last read, saturating at ±32,767; MBUTTONS
holds the buttons now. Motion or a button change sets ISTAT bit 2.

## In the emulator

- `emu`'s `Machine` maps the device page after `reset` (bare) and not after `start` (hosted);
  `Machine.io` says which. Its `screen()` renders the current screen as RGB at the mode's own
  resolution, and `key`, `mouse_move` and `mouse_button` feed input in.
- **A WAIT is idle time**: in WAIT with no interrupt pending, when an enabled device could end it,
  the clock runs on to the device's next event (the next vertical blank or timer expiry) rather than
  standing still, so a program that waits for the frame interrupt takes a frame's clocks, as on the
  machine. A WAIT that nothing can end halts the emulator, as before ([abi.md](abi.md) § Bare mode).
- `k48emu --bare prog.bin --snapshot-at FRAME:file.png` writes the screen as a PNG at the vertical
  blank that ends frame FRAME (the picture the next frame shows, from the base just latched), and
  ends the run after the last one asked for, with status 0.
- `k48display prog.bin` (`display/`) runs the machine in a window: the 640 × 400 screen area shows
  mode 0 at 2 × 2, mode 1 at 1 × 2 and mode 2 at 1 × 1, in real time at 8 MHz (`--fast` runs as fast
  as the host can), with the host's keyboard and mouse feeding the devices.
