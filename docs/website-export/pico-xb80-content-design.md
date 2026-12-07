# Pico-XB80 — Website Content Design Document

- **Target page:** `./content/pico-xb80.html`
- **Bundled images:** `./images/` (copy alongside this document into your website's asset directory)
- **Hardware scope:** Unbuffered PCB (`board_nochips` / `board_nochips_rev_ab` / `board_nochips_rev_c`) — built and tested on a real Sharp MZ-80K.

---

## 1. Page Metadata

- **Title:** `Pico-XB80 — SD Card & Expansion Bus Interface for Sharp MZ-80K`
- **Meta Description:** `Open-hardware SD card storage and expansion-bus interface for the Sharp MZ-80K, powered by an Olimex Pico2-XXL (with a Raspberry Pi RP2350B on board).`
- **Machine Badge / Tag:** `SHARP MZ-80K`
- **Status:** `Built & Tested (Unbuffered PCB)`

---

## 2. Hero / Introduction Copy

- **Headline:** `Pico-XB80`
- **Subtitle:** `An SD card storage interface for the Sharp MZ-80K, powered by an Olimex Pico2-XXL (with a Raspberry Pi RP2350B on board).`
- **Intro Paragraph:**
  `Pico-XB80 connects an Olimex Pico2-XXL board directly to the Sharp MZ-80K 50-way expansion bus through a passive, unbuffered adapter PCB and ribbon cable. Using the RP2350's PIO and DMA subsystems, it presents an SD-backed ROM and mailbox at 0xF000–0xFFFF so you can boot, browse, load, and save .mzf programs in seconds without a cassette deck.`
- **Demo Video Link:**
  - URL: `https://youtu.be/xSwXQkPeJl4`
  - Caption: `Short video of Pico-XB80 running on a Sharp MZ-80K`
- **Primary Image:**
  - `images/board_nochips_top.png` (alt: `Pico-XB80 unbuffered adapter PCB top view`)

---

## 3. What It Does (Feature Content)

1. **Instant Autoboot (`*FD`) & File Menu (`*FDF`)**
   - `*FD` immediately loads and runs `/MZ_FD/0000.mzf` (such as BASIC SP-5025).
   - `*FDF` opens a 40×25 paged file browser on the MZ-80K screen listing files by their internal IBF header name, with `[B]`/`[M]`/`[?]` type tags, `LOADING` status, and a flashing eye progress indicator at the cursor.

2. **On-the-Fly Tape Call Patching**
   - Programs loaded through the menu or BASIC have monitor tape calls (`0021H–002DH`) redirected to the Pico-XB80 ROM jump table (`0F004H–0F010H`), allowing unmodified software to load and save directly to the SD card.

3. **Sequential Cassette Emulation**
   - Multi-part `.mzf` tapes sharing the same IBF header name are sorted by SD filename and tracked with a tape-position cursor, so repeated `LOAD` calls advance through `-01`, `-02`, `-03` automatically. Duplicate names are also tagged `;1`, `;2`, … in the menu for direct selection.

4. **BASIC Directory Shortcuts**
   - `LOAD "?"` lists all BASIC programs on the SD card.
   - `LOAD "X?"` filters the BASIC listing to programs starting with `X`.
   - `LOAD "NAME"` loads by IBF name (or `NAME;2` for a specific duplicate).

5. **Monitor Diagnostic & Memory Commands**
   - `*FDS saddr eaddr xaddr filename` — save a memory block to `/MZ_FD/<filename>.mzf`.
   - `*FDM saddr` — dump MZ-80K memory, 128 bytes per screen.
   - `*FDW saddr hexbytes...` — interactively write hex bytes into memory.
   - `*FDD` — optional bus wiring and mailbox echo test (`cmake -DFDD_DIAG=ON`).

6. **RP2350 PIO + DMA Expansion Bus & Dual SD Transport**
   - PIO state machines and DMA shadow the Z80 64K address space in Pico RAM, serving the Z80 ROM (`0F000H–0FFF9H`) and mailbox registers (`0FFFAH–0FFFDH`).
   - Automatically detects Olimex board revision at startup to use hardware SPI (Rev B, 12.5 MHz) or 1-bit native SD PIO bit-banging (Rev A).

---

## 4. Hardware: Unbuffered PCB (`board_nochips`)

- **Summary Copy:**
  `The unbuffered adapter PCB is a passive 2-layer board (no active ICs) that bridges the 50-way MZ-80K expansion bus ribbon cable to the EXT1 and EXT2 headers of an Olimex Pico2-XXL (RP2350B). Power the Pico over USB whenever the MZ-80K is switched on.`

- **Board Revisions (choose the one matching your Olimex Pico2-XXL):**

  | Board Variant | Revision | Fits | EXT1–EXT2 Spacing | Top Image | Bottom Image |
  |---|---|---|---|---|---|
  | `board_nochips_rev_ab` | v1.1ab | Olimex Rev A and Rev B | 23.54 mm | `images/board_nochips_rev_ab_top.png` | `images/board_nochips_rev_ab_bottom.png` |
  | `board_nochips_rev_c` | v1.1c | Olimex Rev C | 22.86 mm | `images/board_nochips_rev_c_top.png` | `images/board_nochips_rev_c_bottom.png` |
  | `board_nochips` | v1.1u | Universal (fits either using header slack) | 23.20 mm | `images/board_nochips_top.png` | `images/board_nochips_bottom.png` |

- **PCB & Mechanical Specifications:**
  - 2-layer, 1.6 mm FR-4, 1 oz copper, 73.66 × 86.36 mm (2.9 × 3.4 in)
  - Mounting: four M3 non-plated holes (3.2 mm), 3.81 mm from each edge (66.04 × 78.74 mm rectangle); use ≥10 mm standoffs to clear the underside 50-way IDC header
  - Parts (through-hole only):
    - `EXT1`, `EXT2`: 2×20 female pin socket, 2.54 mm, straight (top side — Olimex board plugs in from above)
    - `XB80`: 2×25 (50-way) shrouded IDC box header, 2.54 mm, straight (bottom side — ribbon cable plugs in from below)

- **Bus Wiring Reference Image:**
  - `images/mz80k-bus-pins.png` (alt: `Sharp MZ-80K 50-way expansion bus pinout`)

---

## 5. Operating Reference

### Monitor Commands (`*` Prompt)

All filenames use the internal **IBF filename** (max 16 characters), falling back to the SD card filename if no IBF name matches.

- **`*FD`**
  Autoboots `/MZ_FD/0000.mzf` from the SD card (commonly set to BASIC SP-5025 for quick startup).

- **`*FDF`**
  Launches the interactive 40×25 File Menu listing `.mzf` files on the SD card by their IBF filename (`[B]` for BASIC, `[M]` for machine code, `[?]` for other).

- **`*FDS saddr eaddr xaddr filename`**
  Saves MZ-80K memory from `saddr` to `eaddr` with execution address `xaddr` (4-digit hex) to `/MZ_FD/<filename>.mzf`, setting both the IBF filename and SD filename.
  - Example: `*FDS 1200 2FFF 1200 TEST`

- **`*FDM saddr`**
  Dumps MZ-80K memory starting at `saddr` (4-digit hex), 128 bytes per screen.
  - Controls: any key for next 128 bytes, `B` for previous 128 bytes, `Shift+Break` to cancel.

- **`*FDW saddr hexbytes...`**
  Interactively writes 2-digit hex bytes into MZ-80K memory starting at `saddr` (spaces optional). Pressing `Enter` commits the line and advances to the next address; pressing `Enter` on an empty line stops.
  - Examples: `*FDW 1200 01 02 03 04` or `*FDW 1200 01020304`

### File Menu Keys (`*FDF`)

| Key | Action |
|---|---|
| `W` / `S` | Move cursor up / down |
| `A` / `D` | Page backward / forward |
| `X` or `Enter` | Load and run selected file |
| `L` | Load selected file to memory and return to Monitor |
| `F` | Filter list by starting letter (`Enter` clears filter) |
| `T` | Cycle file type filter (`ALL` → `BAS` → `MC` → `OTH`) |
| `V` | Save a memory block to SD card |
| `R` | Remove (delete) selected file (with `Y/N` confirmation) |
| `H` | Show help screen |
| `Q` or `Shift+Break` | Exit back to Sharp Monitor |

---

## 6. Getting Started & Building

1. **Prepare the SD Card**
   - Create a root-level `/MZ_FD` folder and place `.mzf` files inside it.
   - Name your autoboot program (e.g. BASIC SP-5025) `0000.mzf` for `*FD`.

2. **Build the Firmware**
   ```bash
   cmake -S . -B build -G Ninja
   cmake --build build
   ```
   *(Requires Raspberry Pi Pico SDK 2.2.0 and `sjasmplus` at `tools/sjasmplus`.)*

3. **Flash the Olimex Pico2-XXL**
   - Hold the `BOOT` button while connecting USB, then copy `build/pico-xb80.uf2` (or flash via VS Code / `picotool`).

4. **Serial Debug Output (`minicom`)**
   ```bash
   minicom -D /dev/tty.usbmodem101 -b 115200
   ```

---

## 7. Image Inventory (All Copied to `./images/`)

| Filename | Description |
|---|---|
| `board_nochips_top.png` | Universal unbuffered PCB (`board_nochips` v1.1u) — top view |
| `board_nochips_bottom.png` | Universal unbuffered PCB (`board_nochips` v1.1u) — bottom view |
| `board_nochips_rev_ab_top.png` | Rev A/B unbuffered PCB (`board_nochips_rev_ab` v1.1ab) — top view |
| `board_nochips_rev_ab_bottom.png` | Rev A/B unbuffered PCB (`board_nochips_rev_ab` v1.1ab) — bottom view |
| `board_nochips_rev_c_top.png` | Rev C unbuffered PCB (`board_nochips_rev_c` v1.1c) — top view |
| `board_nochips_rev_c_bottom.png` | Rev C unbuffered PCB (`board_nochips_rev_c` v1.1c) — bottom view |
| `mz80k-bus-pins.png` | Sharp MZ-80K 50-way expansion bus pinout diagram |
