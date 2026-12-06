# Z80 File Browser — Implementation Spec for Sharp MZ-80K

Write complete, working Z80 assembler source implementing the file browser described below. Verify any Sharp MZ-80K monitor ROM entry points (keyboard input, screen memory base, tape load routine) you rely on before using them, and note their addresses explicitly in the code comments — do not guess silently. Ask me if any platform detail below is ambiguous before writing code.

## Target platform
Sharp MZ-80K.

## Load/execution constraints
- Program is loaded via the monitor's **FD** command and must be assembled with **ORG 0F000H**.
- The **first byte at 0F000H must be 00H** — this is required for FD to load/run correctly. Confirm the correct way to satisfy this (e.g. a leading NOP or dedicated zero byte before the real entry point) and structure the ORG accordingly.
- RAM from **0F800H–0FFFFH (2048 bytes)** is reserved for this program's working buffers/state. Code and any embedded test data live below 0F800H (i.e. in the 0F000H–0F7FFH region); do not let code or embedded static test data spill into 0F800H–0FFFFH — that range is buffers/state only.
- Reserve a small stack within 0F800H–0FFFFH as well, sized appropriately, and account for it in the memory map you document in the code header.

## Screen / input
- MZ-80K text screen: confirm actual base address and dimensions (assumed 40×25 in design discussion, one byte per character cell) before coding.
- Highlighting the selected row: use inverse video via the character ROM's high-bit-set range (write the row's character codes with bit 7 set) rather than a separate colour/attribute buffer.
- Keyboard input: use the monitor ROM's existing blocking key-input routine (do not write custom matrix scanning/debounce logic). Confirm and cite the correct monitor entry point.
- Keys used: **W** (up), **S** (down), **A** (previous page), **D** (next page), **O** (open/load+run selected file). No wraparound on any of these — clamp at ends.

## Data model

### File record (fixed 32 bytes, one entry per file)
| Field | Bytes | Notes |
|---|---|---|
| Name | 17 | space-padded |
| Type/attr | 1 | e.g. BASIC vs machine-code flag |
| Size | 2 | little-endian |
| Load address | 2 | little-endian |
| Exec address | 2 | little-endian |
| (pad to 32) | 8 | unused/reserved |

### Pagination
- `ROWS_PER_PAGE = 16` (fixed, chosen so page-to-index math is a left-shift, not a multiply).
- Global index of an entry = `(PAGE << 4) + CURSOR`.

## Layered architecture (implement exactly this call structure)

**Layer 1 — `QUERY_TOTAL`**
- Returns the *current* total number of file entries.
- Test backend: return a fixed constant (see Test backend section).
- Real backend (comment as a TODO/stub): issue a peripheral (SD card reader/writer) command to report live entry count. This must be queried fresh every time it's needed — never cached across calls — because a future version of this system will support writing to the peripheral (add/delete files), so the total can change mid-session.

**Layer 1 — `FETCH_ENTRY`**
- Input: a global entry index, already known by the caller to be in range (this routine performs **no bounds check** — `GET_PAGE` guarantees validity before calling it).
- Loads/copies exactly one 32-byte record into a fixed scratch buffer `WORKING_STORE` (32 bytes, lives in the 0F800H–0FFFFH region).
- Returns a pointer to `WORKING_STORE`.
- Test backend: copy from a static in-memory table (see below).
- Real backend (comment as a TODO/stub): issue a peripheral read for that record index into `WORKING_STORE`.

**Layer 2 — `GET_PAGE`**
- Input: requested page number.
- Output: pointer to `PAGE_BUFFER` (16 × 32 = 512 bytes, lives in the 0F800H–0FFFFH region) and a count of valid entries in it (0–16).
- Behaviour:
  1. If the requested page number equals `CACHED_PAGE`, return the existing `PAGE_BUFFER`/`CACHED_COUNT` immediately — no re-fetch, no re-query (this makes pure cursor movement zero-I/O).
  2. Otherwise: call `QUERY_TOTAL` once to get the current live total. Compute this page's start index (`page << 4`). Loop up to 16 times calling `FETCH_ENTRY` for each index that is still `< total`, copying each returned record into the next slot of `PAGE_BUFFER`. Stop early if the index would exceed the current total (last page may be a partial page).
  3. Update `CACHED_PAGE` and `CACHED_COUNT` to reflect what was just loaded.
- `PAGE_RIGHT` navigation should work by speculatively calling `GET_PAGE(PAGE+1)`: if it returns 0 entries, there is no such page — stay on the current page, do not redraw. If it returns entries, commit the page change.
- Provide a documented cache-invalidation mechanism for future write support: setting `CACHED_PAGE` to an invalid sentinel (e.g. `$FF`) forces the next `GET_PAGE` call to re-query and re-fetch. (No write functionality needs implementing now — just leave this hook in place and mention it in a comment.)

**Layer 3 — UI**
- State (single bytes, placed in the 0F800H–0FFFFH region): `PAGE`, `CURSOR` (row within current page, 0–15), `CACHED_PAGE`, `CACHED_COUNT`.
- `MOVE_UP`: if `CURSOR > 0`, decrement; redraw.
- `MOVE_DOWN`: if `CURSOR < CACHED_COUNT-1`, increment; redraw.
- `PAGE_LEFT`: if `PAGE > 0`, decrement `PAGE`, reset `CURSOR = 0`, call `GET_PAGE`, redraw.
- `PAGE_RIGHT`: as described above (speculative fetch of `PAGE+1`); on success reset `CURSOR = 0` and redraw.
- `DRAW_LIST`: call `GET_PAGE(PAGE)`, then **redraw the entire visible window from scratch every time** (title row, header row, up to 16 file rows, footer row) — do not attempt incremental/partial redraws or diffing. Blank out any unused rows on a short final page. Render the row matching `CURSOR` in inverse video.
- `OPEN_SELECTED` (triggered by **O**): call `GET_PAGE(PAGE)` (guaranteed cache hit), guard `CURSOR < CACHED_COUNT`, read the load address/exec address/size fields from the corresponding slot in `PAGE_BUFFER`, load the file's data to its load address (via the tape/peripheral load routine — confirm correct routine), then jump to its exec address. This does not return to the menu.

## Screen layout
```
Row 0:  title
Row 1:  column headers (NAME / TYPE / SIZE / LOAD / EXEC)
Row 2–17: up to 16 file entries (ROWS_PER_PAGE)
Row 24: control hint — "W/S move  A/D page  O open"
```
(Adjust exact row numbers once real screen dimensions are confirmed.)

## Test backend (for this build)
- `STATIC_TABLE`: an in-memory table of sample records used in place of real peripheral I/O, sized to comfortably fit below 0F800H alongside the code. Use a modest entry count (e.g. 16–32 sample entries) rather than filling all available space, since this is test scaffolding, not part of the reserved buffer budget.
- `QUERY_TOTAL` (test backend) simply returns the fixed count of entries in `STATIC_TABLE`.
- `FETCH_ENTRY` (test backend) copies the requested 32-byte record out of `STATIC_TABLE` into `WORKING_STORE`.
- Structure both routines so the test backend's internals can later be swapped for real peripheral I/O without changing their call signatures or anything in `GET_PAGE`/the UI layer.

## Memory map to document at the top of the source
Lay out and comment exact addresses for: code start (0F000H), `WORKING_STORE`, `PAGE_BUFFER`, `PAGE`/`CURSOR`/`CACHED_PAGE`/`CACHED_COUNT`, stack, and `STATIC_TABLE`, confirming nothing but the intended buffers/state occupies 0F800H–0FFFFH.

## Deliverable
Complete, assembled-ready Z80 source (standard Zilog mnemonics), organised into clearly labelled sections matching the layers above, with a header comment giving the full memory map and noting every monitor ROM address you relied on and how you confirmed it.
