#!/usr/bin/env python3
# Copyright (c) Andrew Hague (Commander Coder), 21 September 2026
#
# This code may not be reused, in whole or in part, without attribution
# to the author, Andrew Hague (Commander Coder).

"""Show or change the IBF name held in an MZF file's header.

    rename_ibf.py FILE              show the current IBF name
    rename_ibf.py FILE NEWNAME      change it
    rename_ibf.py FILE NEWNAME --force
                                    change it even if another .mzf in the
                                    same folder already has that name

The IBF name is what the Pico lists and what BASIC's LOAD looks for. Only the
17-byte name field of the header is rewritten: the SD filename and the
program itself are untouched.

A name may be up to 16 characters (the 17th byte holds the CR that ends it).
Lower case letters are stored in the MZ-80K's own character set, as the
machine would store them, so they show correctly on the Z80 and match what
is typed after LOAD. Names are compared the way the Pico does when checking
for a clash: ignoring case and leading/trailing spaces.
"""

import argparse
import os
import sys

HEADER_SIZE = 128
NAME_OFFSET = 0x01
NAME_FIELD = 17          # bytes in the header, including the CR
NAME_MAX = NAME_FIELD - 1

# Sharp ASCII codes of lower case a to z (as asciiToSharp() in pico-xb80.cpp)
SHARP_LOWER = bytes([
    0xA1, 0x9A, 0x9F, 0x9C, 0x92, 0xAA, 0x97, 0x98, 0xA6, 0xAF, 0xA9, 0xB8, 0xB3,
    0xB0, 0xB7, 0x9E, 0xA0, 0x9D, 0xA4, 0x96, 0xA5, 0xAB, 0xA3, 0x9B, 0xBD, 0xA2,
])
ASCII_LOWER = {code: chr(ord("a") + i) for i, code in enumerate(SHARP_LOWER)}


def to_sharp(name: str) -> bytes:
    out = bytearray()
    for ch in name:
        if "a" <= ch <= "z":
            out.append(SHARP_LOWER[ord(ch) - ord("a")])
        elif " " <= ch <= "~":
            out.append(ord(ch))
        else:
            raise ValueError(f"'{ch}' cannot be stored in an IBF name")
    return bytes(out)


def to_ascii(name: bytes) -> str:
    return "".join(chr(b) if 32 <= b <= 126 else ASCII_LOWER.get(b, ".") for b in name)


def read_name(path: str) -> bytes:
    with open(path, "rb") as f:
        header = f.read(HEADER_SIZE)
    if len(header) < HEADER_SIZE:
        raise ValueError("too short for an MZF header")
    field = header[NAME_OFFSET:NAME_OFFSET + NAME_FIELD]
    end = field.find(b"\r")
    return field if end == -1 else field[:end]


def key(name: bytes) -> str:
    """How the Pico compares names: case-insensitive, outer spaces trimmed."""
    return to_ascii(name.strip(b" ")).upper()


def name_used_elsewhere(path: str, new_name: bytes):
    """(filename, its IBF name) of another .mzf in the same folder that
    already has new_name, or None."""
    folder = os.path.dirname(os.path.abspath(path))
    me = os.path.abspath(path)
    for fname in sorted(os.listdir(folder)):
        other = os.path.join(folder, fname)
        if (fname.startswith("._") or not fname.lower().endswith(".mzf")
                or os.path.abspath(other) == me or not os.path.isfile(other)):
            continue
        try:
            name = read_name(other)
        except ValueError:
            continue
        if key(name) == key(new_name):
            return fname, name
    return None


def write_name(path: str, new_name: bytes):
    field = new_name + b"\r" * (NAME_FIELD - len(new_name))
    with open(path, "r+b") as f:
        f.seek(NAME_OFFSET)
        f.write(field)


def main():
    parser = argparse.ArgumentParser(
        description="Show or change the IBF (header) name of an MZF file.")
    parser.add_argument("file", help="The .mzf file")
    parser.add_argument("name", nargs="?", help="New IBF name, up to 16 characters")
    parser.add_argument("--force", action="store_true",
                        help="Allow a name another .mzf in the same folder already has")
    args = parser.parse_args()

    try:
        old = read_name(args.file)
    except (OSError, ValueError) as e:
        print(f"Error: {args.file}: {e}", file=sys.stderr)
        return 1

    if args.name is None:
        print(to_ascii(old))
        return 0

    try:
        new = to_sharp(args.name)
    except ValueError as e:
        print(f"Error: {e}", file=sys.stderr)
        return 1
    if not new.strip(b" "):
        print("Error: the new name is empty", file=sys.stderr)
        return 1
    if len(new) > NAME_MAX:
        print(f"Error: '{args.name}' is longer than {NAME_MAX} characters", file=sys.stderr)
        return 1

    clash = name_used_elsewhere(args.file, new)
    if clash and not args.force:
        print(f"Error: {clash[0]} is already called '{to_ascii(clash[1])}'. "
              "Use --force to give both files the same name.", file=sys.stderr)
        return 1

    write_name(args.file, new)
    print(f"{os.path.basename(args.file)}: '{to_ascii(old)}' -> '{args.name}'")
    if clash:
        print(f"Note: {clash[0]} has the same name; the Pico will tag the two ;1 and ;2.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
