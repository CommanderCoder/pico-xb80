# Sharp MZ-80K FD File Browser (`mz80k_fd_menu`)

Z80 assembly file-browser menu for the **Sharp MZ-80K**, assembled as an FD interface ROM (`mame/roms/mz80k/pico_xb80.rom`, or embedded into the Pico firmware via `CMakeLists.txt`) and launched via the Monitor `FD` command.

## Build & Run Commands
- **Assemble ROM** (uses `tools/sjasmplus`):
  ```sh
  make -C rom/sharp-mz80k build-pico
  ```
- **Run in MAME** (uses `mame` on `$PATH` with `tools/pico_emu.lua`):
  ```sh
  make -C rom/sharp-mz80k run-pico
  ```
- **Run headless MAME integration test**:
  ```sh
  make -C rom/sharp-mz80k test-pico
  ```

## Memory Map & Platform Constraints
- **ROM (`0F000H–0F7FFH`, up to 2 KB)**:
  - `0F000H` **must** be `00H` (required by the MZ-80K Monitor `FD` loader).
  - Program entry point starts at `0F001H`.
- **Working RAM (`0C800H+`, user RAM)**:
  - `0C800H–0C81FH`: `WORKING_STORE` (32 bytes, single fetched record)
  - `0C820H–0CA1FH`: `PAGE_BUFFER` (512 bytes, 16 × 32-byte records)
  - `0CB20H`: `PAGE_VAR` (current page index)
  - `0CB21H`: `CURSOR_VAR` (row within current page, `0–15`)
  - `0CB22H`: `CACHED_PAGE` (`0FFH` = invalidated sentinel)
  - `0CB23H`: `CACHED_COUNT` (valid entries on cached page, `0–16`)
- **Video RAM (`0D000H`)**:
  - 40×25 text display, 1 byte per cell.
  - Uses the **Sharp European display character set** (not standard ASCII; e.g., `00H` = space, `0C6H` = arrow marker, high bit set for inverse video).

## Verified MZ-80K Monitor ROM Entry Points
- `0012H` (`MON_VIDEO`): Output single char in `A` (`16H` clears screen)
- `0015H` (`MON_MESSAGE`): Output raw text (`DE` = string, `0DH` terminated)
- `0018H` (`MON_STRING`): Output string with special chars (`DE` = string, `0DH` terminated)
- `001BH` (`MON_GETKEY`): Blocking keyboard input
- `0082H` (`MONITOR_80K`): Monitor re-entry
- `03C3H` (`MON_PRTBYT`): Print byte in `A` as hex
- `0410H` (`MON_CONVERT`): Convert `HL` to 2-byte hex ASCII
- `041FH` (`MON_TWOHEX`): Convert `A` to 2-digit hex ASCII
- `01171H` (`CURSOR`): Monitor cursor row/col (`H` = row, `L` = col)
- `01194H` (`CHARCOUNT`): Monitor character count

## Architecture & Conventions
- Use **standard Zilog Z80 mnemonics** compatible with `sjasmplus`.
- Follow the 3-layer design in `../../docs/mz80k-file-browser-spec.md`:
  1. **Layer 1 (`QUERY_TOTAL` / `FETCH_ENTRY`)**: Returns live entry count and copies one 32-byte record into `WORKING_STORE` (currently backed by `STATIC_TABLE` at `0F200H`; future SD-card peripheral I/O).
  2. **Layer 2 (`GET_PAGE`)**: Caches 16 entries (`ROWS_PER_PAGE = 16`) in `PAGE_BUFFER`; setting `CACHED_PAGE = 0FFH` invalidates the cache.
  3. **Layer 3 (UI)**: `W`/`S` move cursor, `A`/`D` page left/right, `O` opens selected entry.
