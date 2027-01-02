# Writers' guide to the 48000 Programmer's Reference Manual

The manual is one document in many files. `manual.texish` holds the type and frame macros, the cover,
title, notice, preface, contents and colophon, and `\input`s one file per part, in order:
`section1.texish` to `section8.texish`, then `appendixa.texish`, `appendixb.texish`,
`appendixc.texish`, `appendixd.texish`, `appendixe.texish`. **You write one of those files and touch no other.** The page numbers on the
contents page are the director's to reconcile; report the number of pages your part runs to instead.

## Building

Render from this directory with `texish manual.texish`. The manual needs texish 0.0.10 or
later, the engine of github.com/texish/texish (`brew install edadma/tap/texish`). Commands, options and
definitions are written as in LaTeX, which texish takes since 0.0.5; the names before that are errors.

`formats.texish` is generated and git-ignored. Regenerate it from the repo root with
`sysl run -p mangen --bin k48mangen . -- manual/formats.texish`, under marshal. Look at your pages
(`pdftocairo -png`) before reporting.

## Releasing the manual

Each revision of the manual is a GitHub release of `edadma/isa79`, lettered A, B, C… as a 1979
data book was revised. The README links to
`releases/latest/download/48k-manual.pdf`, so the asset is always named exactly `48k-manual.pdf`.

1. Set the next letter in `\newcommand{\revision}` at the top of the title page in `manual.texish`. It is
   printed on the title page, the notice page's edition line and document number, and the colophon.
2. Regenerate `formats.texish`, render, and look at the pages. The render must print no warnings.
3. Land on dev, then tag `rev-<letter>` (lower case) on that commit and push the tag.
4. `gh release create rev-<letter> --repo edadma/isa79 --title "48000 Programmer's Reference Manual,
   Revision <LETTER>" --notes-file <notes>`, then upload the rendered PDF named `48k-manual.pdf`. The
   notes say what changed since the previous revision.

## The voice

The text is a microprocessor manual of 1979, in the manner of the 68000, Z8000 and 8086 manuals:
third person, present tense, plain and exact. "The processor takes the exception." Never "you", never
"we", never "let's", never a joke, never a promise. A sentence states what the processor does or what
a value is. Define a term where it first appears. Write numbers as decimal unless marked; a
hexadecimal number is written with the prefix 0x. Register names are lower case (r0, r15); mnemonics
are capitals (ADD, LW). Every mnemonic, assembler alias and piece of assembly is set in `\tt{...}`, in
running text and in tables alike (`\tt{ADD}`, `\tt{MV rd, rs}`, `\tt{LW r1, [r2 + 4]}`, `\tt{[rs]+}`);
in a mixed table cell only the code goes in `\tt`, and the notes around it stay roman. Not in
`\tt`: headings, openers, captions, contents entries, the title banner of an instruction page, the
flag letters N Z V C, and a register name standing alone in prose (r0 is roman unless it is inside
assembly). Judge by meaning: the instruction OR is `\tt{OR}`, the conjunction "or" is not. Bits are numbered from 0 and a field is written high bit first, as bits 10:7.

Paragraphs are numbered decimally with `\para{6.2}{The Translation Lookaside Buffer}`, which sets
"6.2 THE TRANSLATION LOOKASIDE BUFFER". Figures and tables are captioned with
`\caption{Figure}{6-1}{Address Map}` or `\caption{Table}{6-1}{A TLB Entry}`, numbered within the
section, and referred to in the text as "Figure 6-1" and "paragraph 6.2".

**A reference to a figure, table, section or appendix is written by label, never by number.** Put
`\label{name}` straight after the `\caption{...}` or `\opener{...}` it names, on the same line, and
write `Figure \ref{fig:addrmap}`, `Table \ref{tab:excodes}`, `Section \ref{sec:instructions}`,
`Appendix \ref{app:pins}` in the text; the wording around the number stays the writer's. Names are
`fig:`, `tab:`, `sec:` (Sections 1 to 8) and `app:` (Appendices A to D) followed by lower-case
letters; grep `\\label{` for the ones in use. A misspelt name prints "??".

**Every paragraph carries a label too**, `\para{6.2}{The Translation Lookaside Buffer}\label{para:tlb}`,
named `para:` plus lower-case letters, and is referred to as `paragraph \ref{para:tlb}`; a number
is never typed. A new `\para` gets its label in the same edit. The label goes straight after the
`\para{...}{...}` on the same line, except where the paragraph opens with vertical material (a
`\smallskip`, a list): there it goes after that material, because a label left in the heading's
empty line sets a blank line before the list. No page may print "??" (check with `pdftotext` and
grep).

## Sources of fact

The only sources are `docs/isa.md`, `docs/spec.md`, `docs/timing.md`, `docs/abi.md`,
`docs/asm-syntax.md` and `docs/kernel.md`. Nothing is invented: no opcode, cycle count, field width
or behaviour that those documents do not state. When they are silent or contradict each other, **stop
and report** the question and the places you looked; do not fill the gap.

Nothing from after 1979 appears in the text: no Bitty ST, no sysl, no 2026, no later processor. The
colophon in `manual.texish` is the one exception, and it is not yours.

Assembler syntax is written exactly as `docs/asm-syntax.md` writes it: operand order, register
names, the 0x prefix, directives. Set assembly in `\tt{...}` or in an instruction page's `\form`.

## The macros

In `manual.texish`:

- `\section{n}{Name}` names the section for the running head and folio and restarts page numbering at
  1; the folio is `n-page`. Appendices use a letter for `n` (`\section{A}{Opcode Map}` gives A-1).
  It also puts the part's edge index tab on every one of its pages (the index tab key page after the
  contents shows them all); a section file draws no tab itself.
- `\opener{n}{Name}` draws the section opener, "SECTION n" and the name between rules. It always
  prints the word SECTION, also for an appendix.
- `\para{n.m}{Title}`, `\caption{kind}{n}{Title}`, `\tt{text}` (typewriter), `\italic{text}`,
  `\larrow{}`. `\para`, `\caption` and the openers make their number the one a following `\label`
  binds, and file an entry into texish's contents lists (`toc`, `lof`, `lot`) with the page it lands
  on. A caption whose title is longer than its line in the List of Tables or Illustrations gives the
  short form first: `\caption[Address Map]{Figure}{6-1}{Address Map (not to scale)}`. The Contents, List
  of Illustrations and List of Tables are generated from those entries by `\contentslist` (formats
  `tocline` and `figline` in `manual.texish`); never type an entry. The page printed is the folio
  from `\thepage`: roman in the front matter, `n-page` once `\section` has run. The contents list
  breaks its page before the section named by `tocbreakat`.
- `\note{text}` sets a short aside: NOTE centred in bold sans between two rules, the text indented
  beneath. Use it for a fact the reader could miss that harms nothing: a side effect, a restart rule,
  an operation that changes nothing. `\caution{text}` is the same box headed CAUTION, for what loses
  data, gives an unpredictable result or keeps running the wrong code: a rule software must keep.
  Both are one unbreakable box, so keep the text to a few lines; they work in running text and
  inside an instruction page's `\description`. Convert a sentence the sources already state; never add
  a fact for a box, and use few (about a dozen in the manual).
- Table footnotes, as the 1979 manuals set them: `\tabmark{a}` is the raised marker, written in the
  cell (`Z\tabmark{a}`). A table with notes is `\notedtable{\fontsize...\halign{...}}{\tablenote{a}{text}}`
  in place of `\centerline{\vbox{...}}`: the macro measures the table and sets the notes, in 7 pt with
  the marker hung at the left, in a box of the table's width under its bottom rule, the two centred.
  Write the letters yourself, starting at a in every table, so they restart per table. The `\caption`
  follows as usual. Use a footnote for a qualification that several cells share or that would clutter a cell (Tables 4-2, 7-3,
  7-6); never invent one for a fact the cell can say.
- `\sansbold{pt}`, `\sansreg{pt}`, `\sansblack{pt}` select the heading face at a size.
- `\vfill\clearpage` ends a page. `\section` turns the running head off on the section's first page and
  on for every later page, so an opener page's text may run on to the next page; never set
  `headline` yourself and never shorten text to keep it on one page.

Figures, as Section 2 builds them (read `section2.texish` for working examples):

- `\picture[width=\hsize, height=N]{ ... }` opens a drawing; inside, `\rect{x y w h}`, `\line{x1 y1 x2 y2}`,
  `\at[anchor=left]{x y}{{text}}`, `\dash{3 2}`, `\linetype{solid}` and `\for`. A coordinate that is
  computed is written in parentheses, `\at[anchor=left]{(rx + 8, y / 2)}{...}`; a macro parameter that is
  computed with is declared as a value, `\newcommand{\sidelabel}[y: value, label, note]{...}`.
- `\regrow{n}{label}{note}` is one 32-bit register box with its label (Figure 2-1); `\bitends{y}` writes
  the bit numbers 31 and 0 above a box; `\sidelabel{y}{label}{note}` a label at the right;
  `\statussplit{k}` and `\statusname{k}{text}` divide and name a register at bit k.
- `\bitformat{width}{cells}` draws a bit diagram from `\bitfield{hi}{lo}{name}` and `\bitfixed{bit}{value}`,
  high bit first. `\set cw {n}` sets the cell width; redefine `\fieldlabel` to restyle names.
- A ruled table is `\halign{\ruled...\cr ...}` as in Table 2-1; `\ruled` is the cell template.
- Integer columns (codes, pin and bit numbers, clock counts, ranges, `8+4n`) are flush right
  (`\ruled\hfil#\hspace{6pt}`); symbols, flags and single letters are centred (`\ruled\hfil#\hfil\hspace{6pt}`).
- `\example{asm}{hex}{expansion}` is one row of an examples table.

Instruction pages (`instructions.texish`, Section 8). A page is one call: `\regop` (a register
operation), `\immop` (a register-and-constant operation), or `\instruction{MN}{Name}{ ... }` with
entries written out. Read the header comment of the file for the argument lists, and the ADD, ADDI
and ADDPC pages of `section8.texish` for working calls.

- Entries: `\operation{words}{formula}`, `\syntax{rows}`, `\attributes{text}`, `\description{text}`,
  `\ccodes{N}{Z}{V}{C}{notes}`, `\formats{long}{shorts}`, `\fields{...}`, `\examples{rows}`.
- Rows and pieces: `\form{assembly}{note}`, `\shortforms{heading}{body}`,
  `\shortform{diagram}{assembly}`, `\field{name}{text}`, `\fieldsplit{names}{text}`.
- Standard wording: `\ccN \ccZ \ccZsticky \ccV \ccC \ccnot{flag} \ccnone`, `\longonly`,
  `\withshort{count}`, `\sameas{}`, `\fieldrd`, `\fieldimm`.
- Diagrams and examples are generated: `formats.texish` defines `\fmt<mnemonic>long`,
  `\fmt<mnemonic>short`, `\ex<mnemonic>long` and `\ex<mnemonic>short` (for example `\fmtaddlong`,
  `\exaddshort`). Its header comment does not list them; `grep "^\\\\newcommand" manual/formats.texish`
  does. Never edit that file; if an encoding is wrong, report it.

## texish rules writers trip on

- A document macro call may put its arguments on separate lines, each line break followed by `{`.
  A bare word after a line break is text, not an argument.
- `$`, `~`, `{`, `}` and `\` are special in text, and `&` and `#` in a table: write `\$`, `\~{}`, `\{`,
  `\}`, `\&`, `\#`, and `\textbackslash{}` where a backslash is wanted; `\\` is a line break. A `//`
  starts a comment.
- A control-sequence name is letters only: `\fmtaddlong`, never `\fmt_add_long` or `\ex2`.
- What a macro sets ends with the macro. One that is there to set something writes `\keep\set` or
  `\keep\renewcommand`, or `\global` where it has to outlast the group too.
- In an expression a word is a variable and a text stands in quotes: `\if {kind = "Figure"}`,
  `\if {given(count)}`, `\set gap = {hsize / 2}`.
- A command does not swallow the space after it. Write `\larrow{} Source`, and close a symbol command
  that must touch a word with `{}`.
- Package files (`\usepackage`, such as `instructions.texish`) treat line breaks as layout; document files,
  yours included, do not: a line break in a document is a space.
- A page ends with `\vfill\clearpage`. Use `\par`, `\medskip`, `\smallskip` for spacing.

## Rule 9

If texish cannot do something a page needs, or the only way to do it is a workaround, **stop and
report**: the shortest input that shows it, and the exact diagnostic. Never work around it, and never
simplify a page to avoid it. The same holds for a macro in `instructions.texish` that cannot express
what a page owes: report it.
