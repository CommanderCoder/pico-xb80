# Changes

Bringing `sharp-mz80k/FD_rom.s` into line with `OPERATING.md`.

`OPERATING.md` was treated as the specification throughout. Where the ROM and the
document disagreed, the ROM was changed; the document was only edited where it
contradicted itself or left behaviour undefined.

## Summary

Before this pass the ROM implemented roughly a quarter of what the operator guide
described. There was no monitor command-line parser at all — `*FD` went straight to
the file menu — and the menu supported six keys out of the thirteen documented. Four
of the Pico-side handlers that the documented menu operations depend on were
addressing the wrong directory and could never have succeeded.

Every monitor command and menu key documented in `OPERATING.md` is now implemented. The
ROM grew from 1342 to 3181 bytes, leaving 908 bytes of the 4089-byte budget free.

One documented behaviour is still missing: the guide says that pressing ENTER after
`LOAD` without naming a file should bring up the File Menu. `MLHED` still reports
`NO FILENAME` instead. Entering the menu from inside BASIC means never returning to it,
so this needs a decision about what should happen afterwards rather than a quick patch.

---

## Decision that needed a call

`OPERATING.md` assigned `A` and `D` to two different things each: page-back and
page-forward under "Navigation", and "copy to 0000.mzf" (`A`) and "delete" (`D`) in
the per-key list below it. Both could not be true.

Resolved in favour of the per-key list, because it is the more detailed and more
recently written of the two. Paging moved to `,` and `.`, and the Navigation section
of `OPERATING.md` was updated to match.

---

## `sharp-mz80k/FD_rom.s`

### Monitor command line — all of this was missing

The ROM had no parser. It jumped straight to the file menu from `0xF001`, so none of
the documented commands worked and `*FD` did the wrong thing.

Added `FDSTART`, which reads the command line out of `LBUF` (tolerating a missing
`*` prompt character) and dispatches:

| Command | Behaviour |
| --- | --- |
| `*FD` | Loads and runs `0000.mzf` (SD command `0x81`) |
| `*FDF` | Opens the file menu |
| `*FDS saddr eaddr xaddr name` | Saves a memory block (SD command `0x80`) |
| `*FDM saddr` | Displays memory, 128 bytes per screen — no Pico traffic |
| `*FDW saddr hexbytes` | Writes hex byte pairs into memory, then re-prompts |

`*FDS` validates that the end address is above the start address and that a filename
is present, reporting `ADDRESS FAILED!` / `FILENAME FAILED!` as the guide describes.

`*FDM` honours the documented "cancel at any time with SHIFT+BREAK, even while a
single screen is being displayed" by testing the key between every byte printed, not
just at the page prompt.

`*FDW` re-prints `*FDW nnnn ` after each line so the monitor's line editor picks the
whole line back up, stops on an empty line, and writes the valid data up to the first
non-hex character — all as documented.

### File menu keys

Previously only `W`, `S`, `A`, `D`, `R`, `/` and BREAK did anything. Now:

| Key | Action | Status |
| --- | --- | --- |
| `W` / `S` | Up / down one line | was present |
| `,` / `.` | Page back / forward | replaces `A`/`D` |
| `X` or ENTER | Load and run | `X` added |
| `L` | Load without running | added |
| `H` | Help page | added |
| `F` | Filter by next letter typed | replaces the old `/` line-input search |
| `T` | Cycle ALL → BASIC → M-CODE → OTHER | added |
| `A` | Copy to `0000.mzf` (SD `0x82`) | added |
| `C` | Copy file (SD `0x87`) | added |
| `R` | Rename file (SD `0x85`) | added, was "run" |
| `D` | Delete file (SD `0x84`) | added, was "next page" |
| `P` | Print/dump file (SD `0x86`) | added |
| SHIFT+BREAK | Exit to monitor | was present |

`L` reports the load address and returns to the monitor rather than to the menu,
since a loaded program may sit on top of the menu's own work area at `0xC800`.

A status line now shows the active type filter and letter filter.

### Key code handling — corrected

The monitor's `GETKY` at `001BH` returns *device* codes, not plain ASCII: CR is `66H`
and SHIFT+BREAK is `64H` (confirmed against the SP-1002 subprogram documentation).
Both alias onto lower-case letters once bit 5 is cleared — `64H & 5FH` is `'D'` and
`66H & 5FH` is `'F'`.

The older `artefacts/FD_rom_v0.1.s` masks with `AND 5FH` *before* testing for BREAK,
which means BREAK reads as `D` and CR reads as `F`. That idiom was deliberately **not**
carried over. The new dispatcher tests `64H` and `66H` first and never masks, which is
what makes it safe to bind `D` (delete) and `F` (filter) at all.

### Paging with a filter active — fixed

`GET_PAGE` used to start at raw index `page × 16` and scan exactly 16 entries, keeping
whichever matched. With a filter on, that produced short pages and silently skipped
files. It now counts *matching* entries: it skips `page × 16` matches, then collects up
to 16 more.

### Repeated directory rescans — fixed

`LOAD_SELECTED` called `GET_FILE_COUNT` on every iteration of its file-scanning loop,
and each of those triggers a full directory scan on the Pico. The scan is gone
entirely: `GET_PAGE` now records each row's Pico file index in a new `INDEX_BUFFER`,
so the selected file is looked up directly.

### Other fixes in the ROM

- `CLEAR_SCREEN` used to reset `CURSOR_POS`, so every redraw jerked the highlight back
  to the top of the page. It now only clears the screen.
- `DRAW_SCREEN` clamps `CURSOR_POS` to the last populated row, so changing a filter
  cannot leave the marker pointing past the end of a now-shorter page.
- `MOVE_DOWN` returned the cursor unchanged on an empty page and could step past the
  end if `CURSOR_POS` was already out of range; both are now guarded.
- Filenames are sent with the new `SNDNAME`, which emits the name, its CR, then NUL
  padding to exactly 33 bytes. The Pico needs the CR for `addmzf()` and the NUL for
  `addrootdir()`; the old code sent whatever happened to follow the name in memory.
- `*FDW`'s re-prompt loop now detects a BREAK out of `GETL` (reported as `1BH` in the
  first column) instead of re-parsing a line that is not there and looping forever.
- Dropped the unused `STCMD` wrapper and the write-only `FILE_COUNT` variable.
- `ENT1`–`ENT5` remain at `0xF004`, `0xF007`, `0xF00A`, `0xF00D` and `0xF010` —
  verified against the addresses `sharp-mz80k/tools/filehandle_patch.py` patches in.

---

## `sharp-mz80k/sharp_mz.cpp`

### Wrong directory on four handlers — fixed

`f_del()`, `f_ren()`, `f_dump()` and `f_copy()` called `addmzf()` but never
`addrootdir()`, unlike `f_save()`, `astart()` and `mon_whead()` which call both.

`ffconf.h` sets `FF_FS_RPATH 2` and nothing in the project ever calls `f_chdir()`, so a
bare `TEST.mzf` resolves to `/TEST.mzf` — not `/MZ_FD/TEST.mzf`. Every delete, rename,
dump and copy would therefore have reported "file not found". Since `OPERATING.md`
documents all four as working menu operations, they had to be fixed for the new ROM
keys to do anything.

Added a `recv_path()` helper that receives the name and builds the full path. It also
guarantees the CR and NUL terminators that `addmzf()` and `addrootdir()` each rely on,
which the raw 33-byte read did not.

### `FILEINFO` (`0xA1`) now reports the file type

The `T` key needs to know whether each file is BASIC or machine code, and the listing
protocol carried only the name. `sendFileName()` now sends the MZF header type byte
(header offset 0) immediately after the status byte and before the name.

`getFileAttribute()` reads that byte by opening the file at the given index. It is read
per listed entry rather than cached during `establishFileList()`, which would have
added an open for all 255 possible files to every directory scan.

**This is a protocol change.** The ROM and the Pico firmware must be updated together —
an old ROM against this firmware will read the type byte as the first character of the
filename.

### Off-by-one in ROM upload

`SharpMZ_initialise()` copied the ROM with `i <= fd_rom_start + fd_rom_size`, reading
one byte past the end of `fd_rom_data[]`. Changed to `<`.

---

## `OPERATING.md`

Only the parts that were self-contradictory or undefined:

- Navigation split into `W`/`S` for line movement and `,`/`.` for paging, resolving the
  clash with `A` (autoboot copy) and `D` (delete).
- `R` and `C` now state that the new name is written to the IBF filename as well as
  the SDCard filename. The guide said this for SAVE but not for rename or copy, which
  left it ambiguous whether a rename touches the header.
- `L` now states that it reports the load address and returns to the monitor.
- `F` now states that ENTER or SHIFT+BREAK at the prompt clears the filter. The guide
  described how to set a filter but not how to remove one.
- `T` now states that it cycles through three settings rather than two. A two-way
  toggle gives no way back to showing every file, which contradicts `*FDF` listing all
  files on entry. Also records that type byte `01H` means machine code.

The `H` (help) entry was already present and is unchanged.

---

## IBF filenames used for listing and matching

`OPERATING.md` is explicit that the name a user sees and types is the **IBF name** —
the one stored inside the file header — not the name on the SD card:

> "when listing filenames and referencing files from programs like BASIC, the IBF
> filename is used from within the file header"
>
> "All filenames are their IBF filename not the filename on the SDCard."

The code used the SD card filename throughout. That is now fixed.

### Reading the name out of the header

`FileEntry` gained `displayname` (the IBF name) and `attr`, both filled by a new
`readHeaderInfo()` that reads the first 18 bytes of each file: byte 0 is the type and
bytes `01H`–`11H` are the name, CR-terminated. Space padding is trimmed from both ends
— a leading space would otherwise defeat the menu's first-letter filter.

A file with no readable header falls back to its SD filename minus `.mzf`, so a damaged
file is still listed and still reachable rather than showing as a blank row.

This also replaced the per-entry `getFileAttribute()` open added earlier: the type byte
now comes from the same read as the name, so listing costs one file open per entry
instead of two.

### Matching a name back to a file

New `resolve_name()` maps a name from the Z80 to a real SD path, trying in order:

1. exact IBF name
2. exact SD filename
3. IBF name prefix (only for BASIC's `LOAD`, which allows abbreviation)

Step 2 is what keeps `*FD` booting `0000.mzf` by its SD name — that file's IBF name is
whatever program it holds, so an IBF-only lookup would break the documented autoboot.

Now resolving through IBF names: `f_del`, `f_ren`, `f_dump`, `f_copy`, `astart`,
`f_load` and `mon_lhead`. `sendFileData` still uses the SD path directly because the
menu loads by index, not by name.

`dirlist` (`0x83`) was rewritten to walk the cached list and send IBF names, which also
fixed its "previous page" branch — it reopened the directory and reset to page 1, so
paging back always jumped to the start.

#### `LOAD "CURS"` looped on the header step — fixed

Step 3 found the right file, but BASIC does its own check after `LHEAD` returns: at
`2A83H` it compares the name in the header buffer (`10F1H`) byte-for-byte with the name
typed, and on any difference jumps back to `CALL F00AH` — the tape "skip to the next
file" loop. With `CURSED CHAMBERS` in the header and `CURS` requested, the `E` where
BASIC expects the CR terminator failed the compare every time, so the header was
fetched again forever. The full name worked because the compare passed.

`mon_lhead` now writes the requested name into bytes 1–17 of the header it returns
(CR padded, as saved headers are) whenever a name was given. This also covers a match
by SD filename and a `NAME<n` tag, both of which differ from the header name in the
same way. The file on the card is untouched; a monitor `L` with no name gets the
header as stored.

### Rename and copy update the header

Since the listing shows IBF names, renaming or copying a file now writes the new name
into the header as well (`write_ibf_name()`). Without that, a rename would appear to do
nothing in the menu.

Both check the destination against existing **IBF** names, as the guide describes.
Rename excludes the file being renamed from that check, so giving a file an IBF name
that already matches its own SD filename is not reported as a collision with itself.

### Duplicate IBF names are tagged in the listing

IBF names are not unique, and duplicates are common in practice — a patched `_FD` build
keeps the same header name as the original it came from. Three of the seven distinct
IBF names in `sharp-mz80k/mzFiles/` are duplicated for exactly this reason.

Left alone that is dangerous: the second file of a pair is unreachable by name, so a
menu delete or rename aimed at it would silently act on the first instead.

`disambiguateNames()` now tags each member of a duplicate group `<1`, `<2`, `<3` … in
directory-scan order, so every file can be named on its own. The tag is appended, or
overwrites the tail when the name is already too long to grow:

| SD filename | listed as |
| --- | --- |
| `BASIC_SP_5025.mzf` | `BASIC SP-5025<1` |
| `BASIC_SP_5025_FD.mzf` | `BASIC SP-5025<2` |
| `EXTENDED-SP5025-BASIC-80K-FD.mzf` | `*EXTENDED BASIC<1` |
| `EXTENDED-SP5025-BASIC-80K.mzf` | `*EXTENDED BASIC<2` |

Later the tag changed from `<` to `;` (`BASIC SP-5025;1`): `;` is a single key on the
MZ-80K keyboard, so a tagged name is easy to type after `LOAD`.

**Only the scanned listing is tagged — no file on the card is modified.** `FileEntry`
keeps both forms: `rawname` is exactly what the header says, `displayname` carries the
tag. They are used differently:

- `resolve_name()` matches the tagged name first (the only way to single out one file
  of a group), then the raw header name, then the SD filename, then a raw-name prefix.
  So `LOAD "BASIC SP-5025"` from BASIC still works untagged and finds the first match.
- `ibf_name_taken()` compares against `rawname`, because a tag is a label this scan
  invented and must not make a name look free or taken when rename and copy check it.

Because a tag depends on what else is on the card, it can move when files are added or
removed. `OPERATING.md` says so and points at `R` for giving a file a permanent name of
its own.

### Menu file operations act by index, not by name

Even with tags, sending a *name* back to the Pico for delete, rename, copy, print and
autoboot left a window where the Pico's rescan could number the duplicates differently
from the listing the user was looking at. The ROM already records each row's Pico file
index in `INDEX_BUFFER` for loading, so those five operations now send that index too.

Five index-based commands were added alongside the existing `0xA0`–`0xA2` family:

| Command | Code | Replaces |
| --- | --- | --- |
| `FILEDEL_IDX` | `0xA3` | `FILEDEL` `0x84` |
| `FILEREN_IDX` | `0xA4` | `FILEREN` `0x85` |
| `FILEDUMP_IDX` | `0xA5` | `FILEDUMP` `0x86` |
| `FILECOPY_IDX` | `0xA6` | `FILECOPY` `0x87` |
| `ASTART_IDX` | `0xA7` | `ASTART` `0x82` |

Each has the same shape as `FILELOAD`: command, dispatch ack, index byte, status — and
from the status onward the exchange is byte-for-byte identical to the name-based
version. On the Pico each operation was split into a `*_core(path)` that does the work
and two thin wrappers that only differ in how they find the path (`resolve_name()` for
the name-based command, `recv_source_index()` for the index-based one). The name-based
commands still exist, unchanged in behaviour, for anything that must address a file by
name.

In the ROM, `GET_SELECTED` (which re-fetched the row's name from the Pico) became
`SEL_INDEX`, and a shared `SEND_INDEX_CMD` sends command + index and returns the
status. Rename and copy still prompt for the new name *before* opening the exchange, so
a cancelled prompt cannot leave the Pico waiting mid-protocol. The ROM shrank by 62
bytes as a result of no longer shipping names back.

`OPERATING.md` now says that menu operations act on the highlighted row, and that tags
matter only for telling rows apart there — naming a file is only needed from BASIC or
the command line.

### ROM name field widened

The cached name field grew from 16 bytes (15 characters) to `NAME_FIELD` = 18 bytes
(17 characters plus CR), so a full-length IBF name and its tag both stay visible —
`*EXTENDED BASIC<1` is 17 characters and would otherwise have been cut back to
`*EXTENDED BASI`, hiding the very tag that distinguishes it.

`PAGE_BUFFER` therefore grew from 256 to 288 bytes and the buffers after it moved:
`ATTR_BUFFER` to `0C950H`, `INDEX_BUFFER` to `0C960H`, `NAMEBUF` to `0C970H`. The slot
address calculation in `STORE_ENTRY` is now `slot * 18` rather than a shift by four.

## `*FDF` appeared to hang with 157 files on the card — fixed

Not a deadlock: the directory scan had become quadratic. `establishFileList()` did an
`f_open()` per file to read the MZF header, and every `f_open()` walks the directory
from the start. With 157 long filenames (~500 directory entries, ~32 sectors) that is
around 16 sector reads per file, ~2700 per scan, and on the bit-banged 1-bit SD driver
(~12–17 ms a sector) a single scan took 30–45 s. The ROM asked for two of them before
drawing the first page (`MENU_START`, then `GET_PAGE`) and one more on every page
turn. The `minicom.cap` in the repo stops at `FILE COUNT START` for exactly this
reason. Every path that calls `establishFileList()` was affected — `*FD`, `LOAD` by
name from BASIC, rename and copy — not just the menu.

### `fatfs/ff.c`, `fatfs/ff.h` — local extension

`FILINFO` gains `fclust`, the entry's first cluster, filled in by `get_fileinfo()` for
FAT and exFAT volumes. A new `f_readhead(DIR*, const FILINFO*, void*)` reads the first
data sector of the item `f_readdir()` just returned, straight from that cluster: one
disk read, no directory walk. Both additions are marked `pico-xb80 extension` in the
source so they can be carried across a FatFs upgrade.

### `pico-xb80.cpp`

`establishFileList()` reads each header through `f_readhead()` instead of
`f_open()`/`f_read()`/`f_close()`. Files shorter than a header (`fsize <
IBF_NAME_OFFSET + IBF_NAME_MAX`) and empty files take the existing "no usable header"
fallback, as before. The scan is now one read per file plus the directory itself:
about 190 reads for 157 files, roughly 3 s.

### `sharp-mz80k/FD_rom.s`

`GET_PAGE` no longer sends `SD_FILECOUNT` — which triggers the Pico rescan — on every
page it builds. The count is held in a new `FILE_TOTAL` (`0CB2BH`) and refreshed by
`REFRESH_LIST`, which is called on entry to the menu and after delete, rename, copy
and astart. Paging, the letter filter and the type filter now work from the cached
count and only re-fetch the 157 `SD_DIRLIST` entries, which is quick. Menu entry costs
one scan instead of two.

### Second symptom: `NO FILES FOUND` with 157 files present

Once the scan was fast, a capture showed a different failure at the same command:
Pico logs `FileCount: 157` and returns to waiting for a command, yet the Z80 reports
`NO FILES FOUND`. One try in six worked (it paged and loaded a file). Both boot logs
were byte-identical, so it is a timing race, not a logic error, and it sits in the
one exchange with a multi-second gap between the ack and the next byte.

The most likely mechanism is the one already suspected in `xb_if.pio`: a Z80 write
to the shadow memory whose data is captured a cycle late. `RCVBYTE` clears the flag
with `LD (PICO_TO_Z80_FLAG),A` and the next bus cycle fetches `LD A,C` (0x79); a late
capture leaves `FLAG = 0x79`, the next `RCVBYTE` sees "non-zero, data ready", and the
ack (0x00) is re-read as the count. The old firmware had the same hole but was hiding
behind a 40 s scan.

The bus timing itself is untouched. The handshake was made tolerant of it instead:

- **`PICO_READY` (0xA5) replaces 1** as the PICO's "byte ready" flag value, in
  `xb_if.c` and `FD_rom.s`. `RCVBYTE` now waits for exactly that value. A flag that
  is neither 0 nor `PICO_READY` can only be a mis-captured clear of the Z80's own,
  so `RCVBYTE` rewrites the 0 instead of consuming a stale byte.
- **`CLEAR_PICO_FLAG`** writes the 0, reads it back and repeats until it reads 0 (or
  `PICO_READY`, meaning the PICO has already placed the next byte). Used by `RCVBYTE`
  and `COMMS_INIT`.
- **`SNDBYTE`** reads `Z80_TO_PICO_DATA` back and rewrites it until it holds before
  raising the flag; only the Z80 touches that byte until then, so this is safe. The
  flag write is not verified — the PICO clears it as soon as it reads the byte, so a
  read back cannot tell "consumed" from "lost".
- **`COMMS_INIT`** discards a byte left in the PICO→Z80 mailbox rather than waiting
  on it. It runs at the start of a command, when nothing is in flight, so any such
  byte is a leftover from an abandoned exchange. Previously the only way past one was
  a power cycle.
- **`FILECOUNT` on the Pico scans before answering**, so the status and the count go
  out back to back like every other exchange, rather than the ack, a 3 s pause of
  Z80 polling, then the count.

Limits: a Z80 flag write that is *lost outright* (never lands) is still not
detectable without a per-byte sequence marker, which would need a reliable byte of
Z80 RAM that the BASIC-resident hooks can also use.

### Verification

- Host harness (FatFs built for macOS with a file-backed `diskio`) against a FAT32
  image holding the 157 filenames from `minicom.cap` plus an empty file: `f_readhead()`
  matched `f_open()`+`f_read()` byte-for-byte on all 315 non-empty entries (macOS
  `._` sidecars included), at 1.0 sector reads per file against 65.6 for `f_open()`.
  The empty file returns `FR_NO_FILE`.
- `sjasmplus` assembles clean; ROM is 3243 bytes against the 4089-byte limit.
- Full Pico firmware links clean via `ninja`.
- **Not run on hardware.**

## `*FDF` stalls traced to bus noise; `*FDD` mailbox diagnostic

### The diagnostic

`*FDD` started as a layered test: an idle check, raw write/read-back of the mailbox
bytes, a write burst, and then (through a new PICO command `0xAF`, `MAILBOX_DIAG`) an ack,
an echo, and streams in both directions. The Z80 side used its own `DG_SND`/`DG_RCV`/`DG_CLR`.
These time out instead of hanging, read back and classify every clear, and confirm every
flag read with a second one. The PICO side used `xb_if_sndbyte_timeout`/
`xb_if_recbyte_timeout`, so an abandoned run returns to the command loop after 3s. For
the investigation it also put load on the test: an SD scan before the ack and sector
reads during the streams.

Once the fault was fixed, it was cut down to what finds poor wiring and grounding:

- **RAM:** write and read back `FFFA`, `FFFC` and `FFFD`.
- **ECHO:** 256 lockstep round trips. Before each reply the PICO spends 2ms printing over
  USB, because the fault only showed while the PICO was busy running flash code.
- **Two counters:** `BAD` (writes that did not land as written) and `GHOST` (flag reads
  that the next read contradicted).

`MAILBOX_DIAG` is dispatched before the `sd_missing` check, so no card is needed.

All of `*FDD` is behind the CMake option `FDD_DIAG`, which is off by default. Turning it
on passes `-DFDD_DIAG` to sjasmplus (`IFDEF FDD_DIAG` in `FD_rom.s`) and defines
`FDD_DIAG` for the PICO code (`mailbox_diag()`, the timed send/receive and
`xb_if_late_flags()`). The default ROM ends at `FCAB`; with the test it ends at `FEA8`.

### What it found

- **Fault-free without load.** All steps passed with every counter at 0.
- **The scan made it fail.** In step 3, while the Z80 polled the empty mailbox, one
  read came back as `A5` (`PICO_READY`). The Z80 took a byte that was never sent, read
  the stale `FFFC`, and moved on without the PICO. This is the original `*FDF`
  symptom: the ack read twice, the count taken as 0, and `NO FILES FOUND`.
- **Not caused by:** SD bus activity (1000 raw sector reads at 12.5MHz or 1MHz), DMA or
  `memcpy` load, or interrupt or core 1 starvation (the bus path uses neither).
  DMA bus priority made no difference.
- **What triggers it:** the PICO running a lot of varied, uncached code from flash.
  The scan with USB stdio off, and a plain `printf` flood with the card idle, both
  failed.
- **Not timing.** New late-cycle detectors in `xb_if.pio` (`late_rd`/`late_w`, read
  by `xb_if_late_flags()`) never fired. The PIO answered every read and sampled every
  write before the Z80 ended the cycle.
- **The bad value was always `A5`, and it was an address fault, not a data fault.** The
  ghost read of `FFFD` returned the byte at `FAFD`, the `A5` operand of the
  `CP PICO_READY` that follows the read. `FAFD` differs from `FFFD` only in A8 and A10,
  and the cycle before was the operand fetch at `FAFB`, where both are 0. The read state
  machine latched the address the moment `/RD` fell, before those lines had finished
  rising. NMOS Z80 outputs pull up weakly, and there is a ribbon on top, so 0→1 edges are
  slow. On an opcode fetch the address leads `/RD` by only about 250ns, and a busy PICO
  shifts its input thresholds enough to tip the balance. The same fault on an opcode
  fetch crashed the Z80, which is why a double read of the flag did not help.

**Cause: signal integrity on the address lines.** The board has no bus buffers (RP2350
GPIOs straight onto the bus over a ribbon), and the ribbon had **one** ground wire.

### Fixes

- **More ground wires** between the MZ-80K and the board. This took the `printf` flood
  from failing every time to passing, but the scan still failed. For the next revision:
  all connector grounds used, a buffer on the bus, and stronger pull-ups on the address
  lines so they rise faster.
- **Address-settle delay in `eb2_read`** (`ADDR_DELAY` in `xb_if.pio`): 31 PIO cycles,
  about 207ns, between `/RD` falling and latching the address. 20 cycles cured `*FDD`
  but not `*FDF`. How likely the fault is depends on which address lines rise, and
  `RCVBYTE`'s loop at `FC5x` has A8 and A9 both rising into `FFFD`. The Z80 samples read
  data at least 750ns after `/RD` falls, and the `late_rd` flag reports it if the delay
  plus the DMA round trip ever overruns. It never has.
- **Data pins D0–D7 drive at 12mA** instead of 4mA (`eb_gpio_init()`), slow slew kept.
- **`RCVBYTE` reads the flag twice** and only takes a byte when both reads show
  `PICO_READY`. This is a cheap safety net.
- **`CLEAR_PICO_FLAG` verifies again.** It reads back and rewrites a mis-captured clear,
  but only after a second read confirms the odd value, so a bad read cannot trigger a
  rewrite that wipes out a byte the PICO has just sent. A read back of `PICO_READY` is
  still taken as the PICO's next byte. A lost clear would look the same, but `*FDD` never
  saw one.
- **`*FDD` became a wiring test** (see above), counting `BAD` writes and `GHOST` reads.
- **The `STALL` report shows where the Z80 is.** It samples the address the read chain
  last served, which includes every opcode fetch.

Note when testing: a failed exchange leaves the PICO stuck in `xb_if_sndbyte()` (which
has no timeout), and every later command then fails until the PICO is reset. Power-cycle
both sides between failed runs.

Cutting `*FDD` down freed the ROM space that the double read and the verified clear
needed.

- Assembles clean, full firmware links clean via `ninja`.
- On hardware: `*FDD` passes repeatedly under the scan load, and `*FDF` works on the
  157-file card after a power cycle.

## Pre-existing bug found: `f_save` wrote a malformed header

`f_save()` wrote the type byte, the 17-byte name, and then **an extra null** before the
size, load and exec addresses. That pushed all three fields one byte past where the MZF
format puts them (`12H`, `14H`, `16H`) and one byte past where `f_send()` reads them
back, so anything saved with `*FDS` would have reloaded with the wrong size and
addresses.

The stray null is gone and the trailing pad grew from 103 to 104 bytes to keep the
header at 128. `mon_whead()` was never affected — it writes the 128-byte header
verbatim from the Z80.

## Verification

- `sjasmplus` assembles clean: 0 errors, 0 warnings.
- Full Pico firmware links clean via `ninja`.
- ROM is 3181 bytes against the 4089-byte limit asserted in `SharpMZ_initialise()`.
- Entry point addresses checked byte-for-byte in the generated `FD_rom.h` against
  `filehandle_patch.py`.
- Every ROM/Pico exchange was traced by hand against the handler in `sharp_mz.cpp` —
  byte counts and status-byte ordering for save, load, astart, delete, rename, copy,
  dump, file count and file info.
- The header-parsing logic was run against the real `.mzf` files in
  `sharp-mz80k/mzFiles/`, and returns sensible IBF names and type bytes for all ten.
- The duplicate-tagging pass was run over the same ten files: all ten listed names come
  out unique, and the longest is 17 characters — exactly what the widened field holds.

**Not tested on hardware.** No MZ-80K was available, so nothing here has been run on a
real machine. The command-line commands (`*FDS`, `*FDM`, `*FDW`) and the new menu file
operations are the least proven: they depend on monitor routines (`HLHEX`, `TWOHEX`,
`PRTWRD`, `ADCN`, `DISPCH`) whose register-preservation behaviour was inferred from the
working code in `artefacts/FD_rom_v0.1.s` rather than from a datasheet. The call
patterns used here mirror that file's.
