# Hardware

## Which board to order

The distance between the EXT1 and EXT2 headers changed between Olimex Pico2-XXL revisions. It is measured from EXT1 pin 1 to EXT2 pin 1:

| Folder | Rev | Fits | Header spacing |
|---|---|---|---|
| [`board_nochips_rev_ab/`](board_nochips_rev_ab/) | v1.1ab | Olimex Rev A and Rev B | 23.54 mm |
| [`board_nochips_rev_c/`](board_nochips_rev_c/) | v1.1c | Olimex Rev C | 22.86 mm |
| [`board_nochips/`](board_nochips/) | v1.1u | either, using the headers' slack | 23.20 mm (0.34 mm off for each) |

Order the board that matches your Olimex revision. Each folder has its own `*_gerbers.zip`, schematic PDF and renders. The two revision-specific boards were made from `board_nochips`: each header and its pads moved 0.17 mm (outwards for Rev A/B, inwards for Rev C), with the tracks following. Both pass ERC and DRC.

## Universal board: `board_nochips` (v1.1u)

KiCad project in [`board_nochips/`](board_nochips/). It is a passive adapter (headers only, no chips) between the Olimex Pico2-XXL (Rev A, B and C) and the MZ-80K 50-way expansion connector. It is based on the `xb80_universal` v1.0u design, with the floating PWR_FLAG wired onto GND so ERC is clean.

- Schematic: [`board_nochips_schematic.pdf`](board_nochips/board_nochips_schematic.pdf)
- Fabrication files for JLCPCB / PCBWay: [`board_nochips_gerbers.zip`](board_nochips/board_nochips_gerbers.zip)
  (the same files unzipped are in `board_nochips/fab/`)

![Top](board_nochips/board_nochips_top.png)
![Bottom](board_nochips/board_nochips_bottom.png)

Pico on top with headers underneath.  Ribbon cable underneath that.

### Ordering

2 layers, 1.6 mm FR-4, 1 oz copper, 73.66 x 86.36 mm (2.9 x 3.4 in). The smallest features are 0.2 mm tracks, 0.3 mm drills and 0.6 mm vias, which are all within the standard process at both fabs. No assembly is needed: every part is a through-hole header.

### Mounting

All three boards share the same outline and hole pattern, so one enclosure fits any of them:

- Four M3 holes (3.2 mm, non-plated), centred 3.81 mm (0.15 in) from each edge.
- The hole centres form a 66.04 x 78.74 mm (2.6 x 3.1 in) rectangle.
- The bottom pair sits below the 50-way IDC connector, so the board is supported where the ribbon cable is plugged in.
- The IDC connector is on the underside and stands about 9 mm tall. Use standoffs of at least 10 mm under the board.

The zip contains Protel-extension gerbers (`.gtl/.gbl/.gts/.gbs/.gto/.gbo/.gm1`) and separate PTH/NPTH Excellon drill files in mm.

## Archive

Older projects are in [`archive/`](archive/):

- `xb80_1`: the first layout.
- `xb80_universal`: v1.0u, the universal Olimex header position. This is the source of `board_nochips`.
- `xb80_revAB_levels`: an experimental version with three TSSOP-20 level-shifter chips.
- `xb80_revAB_singlesided`: an unfinished single-sided routing attempt.
- `xb80_universal.pdf/.png/.jpg`: the original Revision 1 schematic and board images.
