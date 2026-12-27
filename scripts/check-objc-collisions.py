"""I compare defined classes in two thin arm64 Mach-O bridges without loading them."""

import argparse
from pathlib import Path
import struct
import sys


def classes(path):
    data = path.read_bytes()
    magic, cpu, _, _, count, size, _, _ = struct.unpack_from("<8I", data)
    if magic != 0xFEEDFACF or cpu != 0x0100000C or 32 + size > len(data):
        raise ValueError(f"{path.name}: expected an arm64 Mach-O")
    pos = 32
    symbols = None
    for _ in range(count):
        cmd, length = struct.unpack_from("<II", data, pos)
        if length < 8 or pos + length > 32 + size:
            raise ValueError("invalid load command")
        if cmd == 2:  # LC_SYMTAB
            if length != 24 or symbols is not None:
                raise ValueError("invalid LC_SYMTAB")
            symbols = struct.unpack_from("<4I", data, pos + 8)
        pos += length
    if symbols is None or pos != 32 + size:
        raise ValueError("missing symbol table or invalid load commands")
    offset, count, strings, size = symbols
    if offset + 16 * count > len(data) or strings + size > len(data):
        raise ValueError("truncated symbol or string table")
    names = set()
    prefix = b"_OBJC_CLASS_$_"
    for i in range(count):
        index, kind = struct.unpack_from("<IB", data, offset + 16 * i)
        if kind & 0xEE != 0x0E:  # N_SECT, excluding N_STAB
            continue
        start = strings + index
        if index >= size:
            raise ValueError("invalid symbol name offset")
        if data.startswith(prefix, start):
            end = data.index(b"\0", start, strings + size)
            names.add(data[start + len(prefix):end])
    if not names:
        print(f"WARNING: {path.name} has no defined class symbols to compare", file=sys.stderr)
    return names


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--warn", action="store_true")
    parser.add_argument("d9mt", type=Path)
    parser.add_argument("mullion", type=Path)
    args = parser.parse_args()
    try:
        shared = classes(args.d9mt) & classes(args.mullion)
    except (OSError, ValueError, struct.error) as error:
        parser.error(str(error))
    if shared:
        print("WARNING: Objective-C class collision:", *sorted(shared), file=sys.stderr)
        sys.exit(0 if args.warn else 1)
