#!/usr/bin/env python3
# Copyright (c) Andrew Hague (Commander Coder), 21 September 2026
#
# This code may not be reused, in whole or in part, without attribution
# to the author, Andrew Hague (Commander Coder).

"""Wrap a raw machine-code binary in an MZF header.

    bin2mzf.py NAME EXECADDR_HEX < infile.bin > outfile.mzf

The program is loaded and run at EXECADDR. Replaces the earlier bin2mzf.c
(after Markku Reunanen's crude bin -> mzf converter) and writes the same
128-byte header:

    0x00      file type, 01 = machine code
    0x01-0x11 name, CR-terminated and padded with 00 to 17 bytes
    0x12-0x13 file size, little-endian
    0x14-0x15 load address
    0x16-0x17 execution address
    0x18-0x7F comment, 00
"""
import sys

MZF_MACHINE_CODE = 0x01
NAME_FIELD = 17   # including the CR
HEADER_SIZE = 128


def make_header(name: bytes, size: int, addr: int) -> bytes:
    header = bytearray(HEADER_SIZE)
    header[0x00] = MZF_MACHINE_CODE
    header[0x01:0x01 + len(name) + 1] = name + b"\r"
    header[0x12:0x14] = size.to_bytes(2, "little")
    header[0x14:0x16] = addr.to_bytes(2, "little")   # load
    header[0x16:0x18] = addr.to_bytes(2, "little")   # execute
    return bytes(header)


def main(argv):
    if len(argv) != 3:
        print("bin2mzf.py filename_on_tape execaddr_hex < infile.bin > outfile.mzf",
              file=sys.stderr)
        return 1

    name = argv[1].encode("ascii")
    if len(name) > NAME_FIELD - 1:
        print(f"bin2mzf.py: name '{argv[1]}' is longer than {NAME_FIELD - 1} characters",
              file=sys.stderr)
        return 1

    try:
        addr = int(argv[2], 16)
    except ValueError:
        print(f"bin2mzf.py: '{argv[2]}' is not a hex address", file=sys.stderr)
        return 1
    if not 0 <= addr <= 0xFFFF:
        print(f"bin2mzf.py: address {argv[2]} is outside 0000-FFFF", file=sys.stderr)
        return 1

    data = sys.stdin.buffer.read()
    if len(data) > 0xFFFF:
        print(f"bin2mzf.py: {len(data)} bytes is too big for an MZF file",
              file=sys.stderr)
        return 1

    sys.stdout.buffer.write(make_header(name, len(data), addr))
    sys.stdout.buffer.write(data)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
