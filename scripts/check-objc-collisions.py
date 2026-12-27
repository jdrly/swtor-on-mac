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
    segments, lists = [], []
    symbols = None
    for _ in range(count):
        cmd, length = struct.unpack_from("<II", data, pos)
        if length < 8 or pos + length > 32 + size:
            raise ValueError("invalid load command")
        if cmd == 0x19:  # LC_SEGMENT_64
            vm, span, start, length_on_disk, sections = struct.unpack_from("<4Q8xI", data, pos + 24)
            end = start + length_on_disk
            if end > len(data) or length != 72 + 80 * sections:
                raise ValueError("invalid segment")
            segments.append((vm, start, start + min(span, length_on_disk)))
            for section in range(pos + 72, pos + length, 80):
                name, address, size_bytes, offset = struct.unpack_from("<16s16xQQI", data, section)
                if name.rstrip(b"\0") == b"__objc_classlist":
                    if (size_bytes % 8 or offset < start or offset + size_bytes > end
                            or address != vm + offset - start or address + size_bytes > vm + span):
                        raise ValueError("invalid class list")
                    lists.extend(range(offset, offset + size_bytes, 8))
        if cmd == 2:  # LC_SYMTAB
            if length != 24 or symbols is not None:
                raise ValueError("invalid LC_SYMTAB")
            symbols = struct.unpack_from("<4I", data, pos + 8)
        pos += length
    if pos != 32 + size or (symbols is None and not lists):
        raise ValueError("invalid load commands or missing class metadata")

    def pointer(field, width, flags=0):
        # I keep the low 36 target bits of arm64 chained rebases and clear class data flags.
        address = struct.unpack_from("<Q", data, field)[0] & ((1 << 36) - 1) & ~flags
        for base, first, last in segments:
            index = first + address - base
            if address and first <= index and index + width <= last:
                return index, last
        raise ValueError("unmapped Objective-C pointer")

    names = set()
    for entry in lists:
        cls, _ = pointer(entry, 40)
        ro, _ = pointer(cls + 32, 32, 7)
        start, end = pointer(ro + 24, 1)
        names.add(data[start:data.index(b"\0", start, end)])

    offset, count, strings, size = symbols or (0, 0, 0, 0)
    if offset + 16 * count > len(data) or strings + size > len(data):
        raise ValueError("truncated symbol or string table")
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
    return {name.decode("utf-8") for name in names}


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
