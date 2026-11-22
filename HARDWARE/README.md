# Hardware

## Which board to order

The distance between the EXT1 and EXT2 headers changed between Olimex Pico2-XXL revisions. It is measured from EXT1 pin 1 to EXT2 pin 1:

| Folder | Rev | Fits | Header spacing |
|---|---|---|---|
| [`board_nochips_rev_ab/`](board_nochips_rev_ab/) | v1.1ab | Olimex Rev A and Rev B | 23.54 mm |
| [`board_nochips_rev_c/`](board_nochips_rev_c/) | v1.1c | Olimex Rev C | 22.86 mm |
| [`board_nochips/`](board_nochips/) | v1.1u | either, using the headers' slack | 23.20 mm (0.34 mm off for each) |

Order the board that matches your Olimex revision. Each folder has its own `*_gerbers.zip`, schematic PDF and renders. The two revision-specific boards were made from `board_nochips`: each header and its pads moved 0.17 mm (outwards for Rev A/B, inwards for Rev C), with the tracks following. Both pass ERC and DRC.

### Buffered versions (A8-A15)

| Folder | Rev | Fits |
|---|---|---|
| [`board_buffered_rev_ab/`](board_buffered_rev_ab/) | v1.2ab-buf | Olimex Rev A and Rev B |
| [`board_buffered_rev_c/`](board_buffered_rev_c/) | v1.2c-buf | Olimex Rev C |

A8-A15 arrive on RP2350B GPIO40-47. Those are the ADC-capable pins, and unlike the digital-only GPIOs they are not 5V tolerant. These boards put a 74LVC541A (U1, SOIC-20W) between the MZ-80K connector and EXT2 for those eight lines:

- **Supply and inputs:** U1 runs from the Pico's +3.3V (EXT1 pin 22) with a 100nF decoupling capacitor (C1, 0805). Its inputs accept 5V, and its input threshold suits 5V TTL.
- **Unpowered Pico:** U1's inputs don't load the bus when the Pico is unpowered.
- **Delay:** it adds a few ns of delay, which is small next to the firmware's ~200ns `ADDR_DELAY`.
- **Unchanged lines:** every other signal is wired directly, as on the `board_nochips_*` boards. The other bus GPIOs are 5V tolerant only while the Pico is powered, so power the Pico whenever the MZ-80K is on.

The outline, holes and header positions match the matching `board_nochips_*` board. Each folder's `fab/` has the same BOM and placement files as the other boards (see Assembly), listing the headers plus U1 and C1. U1 and C1 are surface-mount on the top side, so these boards need SMD assembly on the top as well as through-hole assembly on both sides.

## Universal board: `board_nochips` (v1.1u)

KiCad project in [`board_nochips/`](board_nochips/). It is a passive adapter (headers only, no chips) between the Olimex Pico2-XXL (Rev A, B and C) and the MZ-80K 50-way expansion connector. It is based on the `xb80_universal` v1.0u design, with the floating PWR_FLAG wired onto GND so ERC is clean.

- Schematic: [`board_nochips_schematic.pdf`](board_nochips/board_nochips_schematic.pdf)
- Fabrication files for JLCPCB / PCBWay: [`board_nochips_gerbers.zip`](board_nochips/board_nochips_gerbers.zip)
  (the same files unzipped are in `board_nochips/fab/`)

![Top](board_nochips/board_nochips_top.png)
![Bottom](board_nochips/board_nochips_bottom.png)

Pico on top with headers underneath.  Ribbon cable underneath that.

### Ordering

2 layers, 1.6 mm FR-4, 1 oz copper, 73.66 x 86.36 mm (2.9 x 3.4 in). The smallest features are 0.2 mm tracks, 0.3 mm drills and 0.6 mm vias, which are all within the standard process at both fabs. Every part is a through-hole header, so you can solder them yourself or have the fab fit them (see Assembly).

### Assembly (headers fitted by the fab)

Each board's `fab/` folder has the two files the assembly service asks for, alongside the gerber zip:

- `<board>-bom.csv`: the bill of materials, in JLCPCB's column order (Comment, Designator, Footprint, Quantity, LCSC Part #).
- `<board>-cpl.csv`: the placement file, in mm. Positions are the centre of each part's pins.

| Part | Ref | Side | Fitted |
|---|---|---|---|
| 2x20 female pin socket, 2.54 mm, straight | EXT1, EXT2 | Top | The Olimex board plugs in from above |
| 2x25 (50-way) shrouded IDC box header, 2.54 mm, straight | XB80 | Bottom | The ribbon plugs in from below |

When ordering:

- **Two-sided assembly:** the parts are on both sides, so ask for through-hole assembly on both sides.
- **Part numbers:** the `LCSC Part #` column is empty. Pick the parts in the fab's BOM matching step and check that the pin count and pitch match the footprint. Fill the column in if you'll reorder.
- **IDC header orientation:** check its pin-1 notch in the fab's placement preview. It should match the triangle on the bottom silkscreen. The fab's rotation for this part can differ from KiCad's, and their preview lets you correct it before ordering.
- **Socket height:** the socket height decides how high the Olimex board sits. Standard 8.5 mm sockets suit male headers on the Olimex.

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
