# pico-xb80

pico-xb80 is a small expansion-bus interface for 1970s and 1980s desktop machines, designed to allow an Olimex Pico2-XXL (with a Raspberry Pi RP2350B on board) to present an SD card-backed storage device to a Sharp MZ80K system.

https://youtu.be/xSwXQkPeJl4?si=bnu4Bi942s_XvJiR

[![Work in progress video of the pico-xb80](http://img.youtube.com/vi/xSwXQkPeJl4/0.jpg)](http://www.youtube.com/watch?v=xSwXQkPeJl4?si=bnu4Bi942s_XvJiR "raw Olimex Pico2-XXL on Sharp MZ80K")

[![Final pico-xb80 board](http://img.youtube.com/vi/f944Tc3zUCA/0.jpg)](https://youtu.be/f944Tc3zUCA?si=lhfQqXNThU-dmZ9w&t=33 "pico-xb80 connected to Sharp MZ80K")



## Supported hardware

Currently supported:

* [Sharp MZ80K](https://en.wikipedia.org/wiki/Sharp_MZ)

Possible future targets with additional effort:

* [Tandy TRS-80 and clones](https://en.wikipedia.org/wiki/List_of_TRS-80_clones)

## What it does

The project uses an Olimex Pico2-XXL (with a Raspberry Pi RP2350B on board) and an SD card to provide a file system to the Sharp MZ80K through the expansion bus. A small monitor ROM extension and host-side software allow the machine to access files stored on an SD card in a way that is compatible with the existing monitor and tape-handling model.

The software stack includes:

* SD card interface support for the Olimex Pico2-XXL board configuration used here, over hardware SPI where the wiring allows it and bit-banged 1-bit native SD mode otherwise
* `fatfs` by ChaN
* a custom expansion-bus implementation using the Pico PIO and DMA subsystems
* Sharp MZ80K-specific glue logic and ROM support for monitor commands such as `*FD`

## Hardware overview

Off-the-shelf components are used to keep the project accessible and inexpensive.

* [Olimex Pico2-XXL](https://www.olimex.com/Products/RaspberryPi/PICO/PICO2-XXL/open-source-hardware) (with a Raspberry Pi RP2350B on board)
* SD card socket mounted on the board
* Ribbon cable and jumper wires to connect the bus to the computer
  * Sharp MZ80K uses a [50-way ribbon cable](https://www.google.com/search?q=50+way+ribbon+cable)
  * [DuPont or similar jump wires](https://en.wikipedia.org/wiki/Jump_wire)

This is a prototype-style design intended to be simple to build and experiment with. A dedicated single-board version may be possible in the future, but the current approach uses the Olimex board for flexibility.

## Development environment

The project is built and developed with:

* VS Code
* Raspberry Pi Pico SDK
* Git - [git in VSCode](https://code.visualstudio.com/docs/sourcecontrol/overview) 
* Python 3

### Z80 code tooling

> Important: you will need to build your own copy of `sjasmplus` for your platform.

The repository includes support for:

* [sjasmplus](https://github.com/z00m128/sjasmplus) for assembling Z80 code into machine-code binaries. The build expects it at `tools/sjasmplus`
* `bin2header.py` to convert binary output into a C header suitable for inclusion in the Pico firmware

## Utility tools

The project includes a small set of helper scripts for working with Sharp MZ80K file images:

* `filehandle_patch.py` — scans a Sharp MZ80K binary for tape-handler calls and rewrites them to use the SD-backed handlers: `filehandle_patch.py IN.mzf [OUT.mzf]`, patching `IN.mzf` in place when no output file is given
* `mz_tape_info.py` — inspects file images and reports the file type plus whether they have already been patched
* `bin2mzf.py` — wraps a raw machine-code binary in an MZF header: `bin2mzf.py NAME EXECADDR_HEX < in.bin > out.mzf`
* `dedupe_ibf_names.py` — gives files that share an IBF name a name of their own, built from their SD filename (`OTHELLO-KNIGHTS-80K-01.mzf` becomes `OTHELLO-K-01`). It only shows the changes unless run with `--apply`
* `rename_ibf.py` — shows or changes the IBF name of one file: `rename_ibf.py FILE [NEWNAME]`. It refuses a name another file in the folder already has unless run with `--force`

All of the tools, `sjasmplus` included, live in `tools/`.

# Build and upload

## Wiring

Only the right-hand (odd) column of pins is used from EXT1 and EXT2 on the Olimex board, except pin 40 on both headers, which is GND and is tied to ground along with pin 39.

<div style="display: flex; gap: 1rem;">
  <div style="flex: 1;">

| Olimex EXT1 | MZ80K | XB Signal |
|----------|----------|----------|
| P1 | nc | |
| P3 | A25 (mark) | D0 |
| P5 | A24 | D1 |
| P7 | A23 | D2 |
| P9 | A22 | D3 |
| P11 | A21 | D4 |
| P13 | A20  | D5 |
| P15 | A19 | D6 |
| P17 | A18 | D7 |
| P19 | nc | |
| P21 | nc | |
| P23 | nc | |
| P25 | nc | |
| P27 | nc | |
| P29 | nc | |
| P31 | B10 | NWR |
| P33 | B8 | NRD |
| P35 | B6 | NIOREQ |
| P37 | B4 | NMREQ |
| P39 | A17, B odd pins | GND |

  </div>

  <div style="flex: 1;">

| Olimex EXT2 | MZ80K | Signal |
|----------|----------|----------|
| P1 | nc | |
| P3 | A16 | A0 |
| P5 | A15 | A1 |
| P7 | A14 | A2 |
| P9 | A13 | A3 |
| P11 | A12 | A4 |
| P13 | A11 | A5 |
| P15 | A10 | A6 |
| P17 | A9 | A7 |
| P19 | nc | |
| P21 | nc | |
| P23 | A8 | A8 |
| P25 | A7 | A9 |
| P27 | A6 | A10 |
| P29 | A5 | A11 |
| P31 | A4 | A12 |
| P33 | A3 | A13 |
| P35 | A2 | A14 |
| P37 | A1 | A15 |
| P39 | A17, B odd pins | GND |

  </div>
</div>

![sharp-mz80k-bus-pins](docs/images/mz80k-bus-pins.png)

## Building

From the project root:

```bash
cmake -S . -B build -G Ninja
cmake --build build
```

To clean build outputs (objects, generated PIO/ROM headers, and firmware binaries):

```bash
cmake --build build --target clean
```

For a full clean including the CMake cache (for example, after moving or renaming source files):

```bash
rm -rf build
cmake -S . -B build -G Ninja
cmake --build build
```

## Uploading

To put the Pico into bootloader mode:

* hold the BOOT button
* connect the board to your computer via USB

Then upload the firmware using VS Code with the Pico extension, or use the project task configuration already provided in the workspace.

## SD card layout

Create an SD card with a root-level folder named `MZ_FD`. Place the files you want to access inside that directory and give them the `.MZF` extension. The file `0000.MZF` is loaded whenever `*FD` is used from the monitor.

## Patch workflow

Because the monitor ROM cannot be modified in software, a replacement ROM or a patched program image is required to redirect tape-file operations to the SD-backed handlers.

The helper scripts make this easier:

* `mz_tape_info.py` identifies files that use tape-file logic
* `filehandle_patch.py` patches those files to call the SD-handler routines instead

## Power

The board can be powered either from the host laptop USB port or from a standard USB power supply.

## Serial output (`minicom`)

The firmware enables USB serial logging (`pico_enable_stdio_usb(pico-xb80 1)` in `CMakeLists.txt`) for startup messages, SD card file listings, and diagnostic output.

On macOS, the board typically appears as `/dev/tty.usbmodem101`. You can check the exact device name with:

```bash
ls /dev/tty.usbmodem*
```

If `minicom` is not installed, install it with Homebrew:

```bash
brew install minicom
```

Connect to the board at 115200 baud:

```bash
minicom -D /dev/tty.usbmodem101 -b 115200
```

To also save the session output to `minicom.cap`, pass `-C`:

```bash
minicom -D /dev/tty.usbmodem101 -b 115200 -C minicom.cap
```

Press `Ctrl-A` followed by `X` to exit `minicom`.

## Testing in MAME

You can test changes to `rom/sharp-mz80k/pico-xb80.asm` in MAME without hardware using the Lua Pico mailbox emulator (`tools/pico_emu.lua`), which backs the SD interface with the sample `.mzf` files in `samples/sharp-mz80k/`.

Requires `mame` on your `$PATH` and `tools/sjasmplus`. From `rom/sharp-mz80k`:

```bash
make build-pico   # assemble pico-xb80.asm into mame/roms/mz80k/pico_xb80.rom
make run-pico     # launch windowed MAME with pico_xb80.rom as the FD ROM (type FD at the * prompt)
make test-pico    # run the headless MAME integration test (FD menu, cursor, Save, Exit)
```

From the project root, you can run `make -C rom/sharp-mz80k <target>`, or use the **`Build FD ROM`** and **`Run FD ROM in MAME`** VS Code tasks.

# Operating instructions

See [docs/OPERATING.md](docs/OPERATING.md) for instructions on using the interface from the Sharp monitor ROM.

# Reference and acknowledgements

Thanks to:

* [MZ80K_SD](https://github.com/yanataka60/MZ80K_SD)
* [Atom-DVI](https://github.com/cmoulang/Atom-DVI)
* [MZ-80A](https://mz-80a.com/)
* [MZ-Archive](https://mz-archive.co.uk/)
* [Sharp MZ](https://www.sharpmz.net/)
* the wider retro-computing community for technical discussion and reference material

This project also benefited from discussions and examples from several AI systems used during development, but the project itself is intended to stand on its own technical merits.

# Technical notes

## The software:
* SD Card interface software (initially from prompts to Claude.ai).  The Olimex Pico2-XXL has two variants.  One use 1-bit communication protocol and the other uses the 4-bit protocol.  My board used 1-bit so the software was originally built for this.

  `SdCard::detect_board_revision()` works out which board it is running on first, since the two Olimex revisions wire the card differently.  Revision A puts SD_DAT0 on GPIO12 and leaves R24 - the link between GPIO9 and the card's CS pin - unpopulated, so it can only be bit-banged.  Revision B moved SD_DAT0 to GPIO24 (GPIO12 collides with the RP2350's HSTX/HDMI block) and ships wired for SPI.  The check is electrical, not a conversation with the card: it looks for the 10k pull-up the SD_DAT0 net carries on the board, so it needs no card in the socket and sends no commands - which matters, because a `CMD0` seen with CS low latches a card into SPI mode until it is next powered down.

  That gives two transports, picked at startup by `SdCard::initialize()`:
  * **SPI** - used on Revision B.  The card is driven by one of the RP2350 SPI blocks, so a sector moves as 512 hardware-clocked bytes at 12.5MHz rather than 4096 bit-banged GPIO transitions.  This needs CS on a GPIO and CLK/DI/DO on pins that can carry the SCK/TX/RX functions of a single SPI instance - GPIO9/10/11/24 are all `spi1`, so they qualify.
  * **1-bit native SD** - used on Revision A, and the fallback everywhere else: whenever the wiring cannot carry SPI or the card does not answer the SPI probe.  CMD/CLK/DAT0 are bit-banged at roughly 500kHz with the CPU busy-waiting for the whole sector.

  If the detected wiring fails to initialise, the other revision's wiring is tried before giving up.

* Expansion Bus - provides a shared memory on the address bus.  [Pico PIOs](https://www.raspberrypi.com/news/what-is-pio/) rapidly reads addresses and data which several DMAs pump in and out of 64Kx16bit words (128Kb).
  * heavily influenced by [ATOM-DVI](https://github.com/cmoulang/Atom-DVI) after speaking with Chris about his project at an ABUG event. 
* pico-xb80_mz80k - the specific Sharp MZ80K interface.  
  * Z80 *ROM* this is shared on the bus at `0xF000` so that the Monitor ROM can jump to it with an `*FD` command.
  * Mailbox addresses so that the Z80 can send and receive commands and data to/from the Pico
  * Communcation with the SD card via the SD Card interface and `fatfs`
