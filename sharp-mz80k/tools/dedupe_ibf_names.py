#!/usr/bin/env python3
# Copyright (c) Andrew Hague (Commander Coder), 21 September 2026
#
# This code may not be reused, in whole or in part, without attribution
# to the author, Andrew Hague (Commander Coder).

"""Give every .mzf file in a folder its own IBF name.

    dedupe_ibf_names.py FOLDER            show what would change
    dedupe_ibf_names.py FOLDER --apply    rewrite the headers

The IBF name is the name held in the file's header, which is what the Pico
lists and what BASIC's LOAD looks for. Copies and variants of a program
usually keep the header of the original, so a card can hold several
OTHELLOs; the Pico then tags them OTHELLO;1, OTHELLO;2 ... in an order that
moves as files come and go.

This gives each member of such a group a name of its own, built from what
its SD filename adds to the shared name:

    OTHELLO-80K.mzf              OTHELLO          (adds nothing - unchanged)
    OTHELLO-KNIGHTS-80K-01.mzf   OTHELLO-K-01
    OTHELLO-KNIGHTS-80K-02.mzf   OTHELLO-K-02
    OTHELLO-NEWBEAR-80K.mzf      OTHELLO-N

Words already in the IBF name and machine markers such as 80K are dropped,
numbers are kept whole, and other words are cut to their first letter (two-
letter words such as FD are kept). If that still clashes, whole words are
used, and failing that a number is added. Names are kept to 16 characters
plus the terminating CR, shortening the shared part if needed.

Only the 17-byte name field of the header is rewritten: the SD filename and
the program itself are untouched. Names are compared the way the Pico does,
ignoring case and leading/trailing spaces. macOS "._" files are ignored.
"""

import argparse
import os
import re
import sys

HEADER_SIZE = 128
NAME_OFFSET = 0x01
NAME_FIELD = 17          # bytes in the header, including the CR
NAME_MAX = NAME_FIELD - 1

# Machine markers that say nothing about which variant a file is
MACHINE_TOKEN = re.compile(r"^(MZ)?(80K|80A|80B|700|800|1500|2000)$")


# Sharp ASCII codes of lower case a to z (as asciiToSharp() in pico-xb80.cpp).
# The MZ-80K keeps its lower case at 0x92-0xBD in an order of its own.
SHARP_LOWER = bytes([
    0xA1, 0x9A, 0x9F, 0x9C, 0x92, 0xAA, 0x97, 0x98, 0xA6, 0xAF, 0xA9, 0xB8, 0xB3,
    0xB0, 0xB7, 0x9E, 0xA0, 0x9D, 0xA4, 0x96, 0xA5, 0xAB, 0xA3, 0x9B, 0xBD, 0xA2,
])
ASCII_LOWER = {code: chr(ord("a") + i) for i, code in enumerate(SHARP_LOWER)}


def sharp_to_ascii(name: bytes) -> str:
    """Sharp ASCII -> plain text: lower case converted, anything else that
    is not printable shown as '.'."""
    return "".join(chr(b) if 32 <= b <= 126 else ASCII_LOWER.get(b, ".") for b in name)

def read_name(header: bytes) -> bytes:
    field = header[NAME_OFFSET:NAME_OFFSET + NAME_FIELD]
    end = field.find(b"\r")
    return field if end == -1 else field[:end]


def key(name: bytes) -> bytes:
    """How the Pico compares names: case-insensitive, outer spaces trimmed."""
    return name.strip(b" ").upper()


def tokens(text: str):
    return [t for t in re.split(r"[^A-Za-z0-9]+", text.upper()) if t]


def variant_parts(ibf_name: bytes, sd_name: str):
    """The parts of the SD filename that the IBF name does not already say."""
    in_name = set(tokens(sharp_to_ascii(ibf_name)))
    stem = os.path.splitext(sd_name)[0]
    return [t for t in tokens(stem) if t not in in_name and not MACHINE_TOKEN.match(t)]


def short(part: str) -> str:
    if part.isdigit() or len(part) <= 2 or not part.isalpha():
        return part
    return part[0]


def with_suffix(base: bytes, suffix: str) -> bytes:
    if not suffix:
        return base[:NAME_MAX]
    tail = ("-" + suffix).encode("ascii")
    if len(tail) >= NAME_MAX:
        tail = tail[-(NAME_MAX - 1):]
    room = NAME_MAX - len(tail)
    return base[:room].rstrip(b" -") + tail


def candidates(base: bytes, parts):
    yield with_suffix(base, "-".join(short(p) for p in parts))
    if parts:
        yield with_suffix(base, "-".join(parts))
    n = 1
    while True:
        yield with_suffix(base, "-".join([short(p) for p in parts] + [str(n)]))
        n += 1


def plan(folder: str):
    files = []
    for fname in sorted(os.listdir(folder)):
        path = os.path.join(folder, fname)
        if fname.startswith("._") or not fname.lower().endswith(".mzf"):
            continue
        if not os.path.isfile(path):
            continue
        with open(path, "rb") as f:
            header = f.read(HEADER_SIZE)
        if len(header) < HEADER_SIZE:
            print(f"skipped {fname}: too short for an MZF header", file=sys.stderr)
            continue
        files.append((fname, read_name(header)))

    groups = {}
    for fname, name in files:
        groups.setdefault(key(name), []).append((fname, name))

    # Every name that will exist afterwards, so a new name never lands on one
    # that is already taken anywhere in the folder.
    taken = {k for k, members in groups.items() if len(members) == 1}
    changes = []

    for k, members in sorted(groups.items()):
        if len(members) < 2:
            continue
        for fname, name in members:
            base = name.strip(b" ")
            for cand in candidates(base, variant_parts(base, fname)):
                if key(cand) not in taken:
                    taken.add(key(cand))
                    if cand != name:
                        changes.append((fname, name, cand))
                    break
    return changes


def apply_change(folder: str, fname: str, new_name: bytes):
    path = os.path.join(folder, fname)
    field = new_name + b"\r" * (NAME_FIELD - len(new_name))
    with open(path, "r+b") as f:
        f.seek(NAME_OFFSET)
        f.write(field)


def show(name: bytes) -> str:
    return sharp_to_ascii(name)


def main():
    parser = argparse.ArgumentParser(
        description="Give every .mzf file in a folder its own IBF (header) name, "
                    "using what its SD filename adds to a shared name.")
    parser.add_argument("folder", help="Folder of .mzf files, e.g. the card's MZ_FD")
    parser.add_argument("--apply", action="store_true",
                        help="Rewrite the headers (default: only show the changes)")
    args = parser.parse_args()

    if not os.path.isdir(args.folder):
        print(f"Error: '{args.folder}' is not a folder", file=sys.stderr)
        return 1

    changes = plan(args.folder)
    if not changes:
        print("No duplicate IBF names.")
        return 0

    row = "{:<18} {:<18} {}"
    print(row.format("IBF name", "New IBF name", "File"))
    print("-" * 72)
    for fname, old, new in changes:
        print(row.format(show(old.strip(b" ")), show(new), fname))

    if args.apply:
        for fname, _old, new in changes:
            apply_change(args.folder, fname, new)
        print(f"\nRenamed {len(changes)} file(s).")
    else:
        print(f"\n{len(changes)} file(s) would be renamed. Run again with --apply to do it.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
