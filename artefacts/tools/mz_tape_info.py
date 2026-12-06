#!/usr/bin/env python3
# Copyright (c) Andrew Hague (Commander Coder), 21 September 2026
#
# This code may not be reused, in whole or in part, without attribution
# to the author, Andrew Hague (Commander Coder).

"""
Scan a folder, report the file types found, and decode the tape header of
any Sharp MZ-80K / MZ-80A / MZ-700 tape image files (.MZT / .MZF).

These emulator "tape" files consist of a 128-byte header followed by the
raw program/data bytes:

    offset  size  field
    ------  ----  -----------------------------------------------------
    0x00    1     attribute / file type byte
    0x01    17    filename (ASCII-ish, terminated by 0x0D, space padded)
    0x12    2     file size, little-endian
    0x14    2     load address, little-endian
    0x16    2     exec (start) address, little-endian
    0x18    104   comment / reserved

A file such as BS.MZT (a small Z80 loader) is typically attribute 0x01
(machine code) with a non-zero exec address: it loads and jumps straight
into the machine-code BASIC interpreter, which is why it can then load
BASIC programs from tape itself.


Machine code and BASIC programs are also checked for the patch applied by
filehandle_patch.py (a BASIC program can carry machine code of its own), and
the type column says where each one works:

    MCode  (cas)   still calls the monitor's tape routines - patch it with
    BASIC  (cas)   filehandle_patch.py before using it with the SD ROM
    MCode  (FD)    patched: calls the SD ROM's file handlers instead
    BASIC  (FD)
    MCode          uses neither, so it needs no patching
    BASIC

macOS "._" resource-fork files, which copying onto a FAT card leaves next to
every file, are ignored.
"""

import argparse
import os
import sys
from collections import Counter
from dataclasses import dataclass

HEADER_SIZE = 128
NAME_SIZE = 17
SIZE_OFFSET = 0x12
LOAD_OFFSET = 0x14
EXEC_OFFSET = 0x16

# Short names for the Type column:
#   01 machine code, 02 BASIC program (tokenised), 03/04 BASIC numeric/string
#   array, 05 BASIC data, 06/07 MZ-700 BASIC byte code/ASCII text,
#   11 MZ-700 BASIC Textwriter file
ATTRIBUTE_NAMES = {
    0x01: "MCode",
    0x02: "BASIC",
    0x03: "NumArr",
    0x04: "StrArr",
    0x05: "BData",
    0x06: "700BC",
    0x07: "700TXT",
    0x11: "700TW",
}


# Calls into the FD ROM's file handlers (0xF004-0xF010) that
# filehandle_patch.py puts in place of the tape calls below. Finding one
# means the file has been patched.
PATCHED_CALLS = [
    bytes([0xCD, 0x04, 0xF0]),
    bytes([0xCD, 0x07, 0xF0]),
    bytes([0xCD, 0x0A, 0xF0]),
    bytes([0xCD, 0x0D, 0xF0]),
    bytes([0xCD, 0x10, 0xF0]),
]

# These are the calls to the monitor ROM's tape routines (0021H-002DH) that
# filehandle_patch.py redirects into rom/sharp-mz80k/pico-xb80.asm. If these are found, it indicates
# that the patch has not been applied.
FILECALLS = [
    bytes([0xCD, 0x21, 0x00]), 
    bytes([0xCD, 0x24, 0x00]), 
    bytes([0xCD, 0x27, 0x00]), 
    bytes([0xCD, 0x2A, 0x00]), 
    bytes([0xCD, 0x2D, 0x00]), 
]


@dataclass
class MZHeader:
    attribute: int
    name: str
    file_size: int
    load_address: int
    exec_address: int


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

def decode_name(raw: bytes) -> str:
    end = raw.find(0x0D)
    if end == -1:
        end = len(raw)
    return sharp_to_ascii(raw[:end]).rstrip()


def parse_mz_header(data: bytes) -> MZHeader:
    if len(data) < HEADER_SIZE:
        raise ValueError(f"too short for an MZ header ({len(data)} of {HEADER_SIZE} bytes)")
    attribute = data[0]
    name = decode_name(data[1:1 + NAME_SIZE])
    file_size = int.from_bytes(data[SIZE_OFFSET:SIZE_OFFSET + 2], "little")
    load_address = int.from_bytes(data[LOAD_OFFSET:LOAD_OFFSET + 2], "little")
    exec_address = int.from_bytes(data[EXEC_OFFSET:EXEC_OFFSET + 2], "little")
    return MZHeader(attribute, name, file_size, load_address, exec_address)


def attribute_description(attr: int) -> str:
    return ATTRIBUTE_NAMES.get(attr, f"0x{attr:02X}")


def type_column(header: MZHeader, data: bytes) -> str:
    """Short type name, plus (cas) or (FD) for programs - see the module notes."""
    name = attribute_description(header.attribute)
    if header.attribute not in (0x01, 0x02):
        return name
    if any(fc in data for fc in FILECALLS):
        where = "cas"           # still needs patching, even if partly done
    elif any(pc in data for pc in PATCHED_CALLS):
        where = "FD"
    else:
        return name             # no file handling of its own
    return f"{name:<6} ({where})"


def is_resource_fork(path: str) -> bool:
    return os.path.basename(path).startswith("._")


def iter_files(folder: str, recursive: bool):
    if recursive:
        for root, _dirs, files in os.walk(folder):
            for fname in sorted(files):
                path = os.path.join(root, fname)
                if not is_resource_fork(path):
                    yield path
    else:
        for fname in sorted(os.listdir(folder)):
            path = os.path.join(folder, fname)
            if os.path.isfile(path) and not is_resource_fork(path):
                yield path


def main():
    parser = argparse.ArgumentParser(
        description="List file types in a folder and decode Sharp MZ-80K/MZ-700 "
                     "tape image (.MZT/.MZF) headers: filename, load address, "
                     "exec address and length."
    )
    parser.add_argument("folder", help="Folder to scan")
    parser.add_argument("-r", "--recursive", action="store_true",
                         help="Recurse into subfolders")
    args = parser.parse_args()

    if not os.path.isdir(args.folder):
        print(f"Error: '{args.folder}' is not a folder", file=sys.stderr)
        sys.exit(1)

    ext_counter = Counter()
    mz_files = []

    for path in iter_files(args.folder, args.recursive):
        ext = os.path.splitext(path)[1].lower() or "(no extension)"
        ext_counter[ext] += 1
        if ext in (".mzt", ".mzf"):
            mz_files.append(path)

    print("=" * 72)
    print(f"File types in: {args.folder}")
    print("=" * 72)
    for ext, count in sorted(ext_counter.items(), key=lambda kv: (-kv[1], kv[0])):
        print(f"  {ext:<16} {count:>5}")
    print()

    if not mz_files:
        print("No .MZT / .MZF tape image files found.")
        return

    print("=" * 72)
    print(f"MZ-80K/MZ-700 tape image details ({len(mz_files)} file(s))")
    print("=" * 72)

    # The SD card filename goes last: it is the longest, so nothing after it
    # needs to line up.
    row_fmt = "{:<18} {:<14} {:>7} {:>7} {:>7}  {}"
    print(row_fmt.format("Header name", "Type", "Length", "Load", "Exec", "File"))
    print("-" * 82)

    for path in mz_files:
        fname = os.path.basename(path)
        try:
            with open(path, "rb") as f:
                data = f.read()
            header = parse_mz_header(data)
            print(row_fmt.format(
                header.name,
                type_column(header, data),
                header.file_size,
                f"0x{header.load_address:04X}",
                f"0x{header.exec_address:04X}",
                fname,
            ))

            actual_data_size = os.path.getsize(path) - HEADER_SIZE
            if actual_data_size != header.file_size:
                print(f"    -> warning: header declares {header.file_size} bytes "
                      f"but file contains {actual_data_size} bytes of data")
        except ValueError as e:
            print(row_fmt.format("-", "ERROR", "-", "-", "-", f"{fname}: {e}"))


if __name__ == "__main__":
    main()
