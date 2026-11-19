# Hardware

## Current board: `board_nochips` (v1.1u)

KiCad project in [`board_nochips/`](board_nochips/). It is a passive adapter (headers only, no chips) between the Olimex Pico2-XXL (Rev A, B and C) and the MZ-80K 50-way expansion connector. It is based on the `xb80_universal` v1.0u design, with the floating PWR_FLAG wired onto GND so ERC is clean.

- Schematic: [`board_nochips_schematic.pdf`](board_nochips/board_nochips_schematic.pdf)
- Fabrication files for JLCPCB / PCBWay: [`board_nochips_gerbers.zip`](board_nochips/board_nochips_gerbers.zip)
  (the same files unzipped are in `board_nochips/fab/`)

![Top](board_nochips/board_nochips_top.png)
![Bottom](board_nochips/board_nochips_bottom.png)

Pico on top with headers underneath.  Ribbon cable underneath that.

### Ordering

2 layers, 1.6 mm FR-4, 1 oz copper, 81.3 x 80.8 mm. The smallest features are 0.2 mm tracks, 0.3 mm drills and 0.6 mm vias, which are all within the standard process at both fabs. No assembly is needed: every part is a through-hole header.

The zip contains Protel-extension gerbers (`.gtl/.gbl/.gts/.gbs/.gto/.gbo/.gm1`) and separate PTH/NPTH Excellon drill files in mm.

## Archive

Older projects are in [`archive/`](archive/):

- `xb80_1`: the first layout.
- `xb80_universal`: v1.0u, the universal Olimex header position. This is the source of `board_nochips`.
- `xb80_revAB_levels`: an experimental version with three TSSOP-20 level-shifter chips.
- `xb80_revAB_singlesided`: an unfinished single-sided routing attempt.
- `xb80_universal.pdf/.png/.jpg`: the original Revision 1 schematic and board images.
