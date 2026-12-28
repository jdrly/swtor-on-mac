"""I rebuild a v1 state cache from learned DX9 pipeline identities only."""
import os
import stat
import struct
import sys

HEADER, ENTRY = 64, 384
SIGNATURES = (0xfe527ecd960909b5, 0x5c03de80f775bb40)
HEAD = struct.Struct('<8s4IQ24x')
DEFAULT_COLOR = struct.pack('<I8B', 0, 0, 15, 1, 0, 0, 1, 0, 0)
MAX_BYTES = HEADER + 16384 * ENTRY  # d9mt MaxMaxEntries


def read_cache(home):
    flags = os.O_RDONLY | os.O_NOFOLLOW
    directory = os.open(home, flags | os.O_DIRECTORY)
    try:
        for folder in ('Library', 'Caches', 'SWTOR on Mac', 'arm64', 'd9mt', 'state'):
            child = os.open(folder, flags | os.O_DIRECTORY, dir_fd=directory)
            os.close(directory)
            directory = child
        fd = os.open('swtor.exe.d9mtstate', flags | os.O_NONBLOCK, dir_fd=directory)
    finally:
        os.close(directory)
    with os.fdopen(fd, 'rb') as cache:
        info = os.fstat(fd)
        if not stat.S_ISREG(info.st_mode) or not HEADER <= info.st_size <= MAX_BYTES:
            raise ValueError
        data = cache.read(info.st_size + 1)
        if len(data) != info.st_size:
            raise ValueError
        return data


def check(data):
    h = 0xcbf29ce484222325
    for byte in data:
        h = ((h ^ byte) * 0x100000001b3) & 0xffffffffffffffff
    return struct.pack('<Q', h)


def sanitize(data):
    magic, version, header, entry, count, signature = HEAD.unpack_from(data)
    if ((magic, version, header, entry) != (b'D9MTSTC\0', 1, HEADER, ENTRY)
            or signature not in SIGNATURES or len(data) != HEADER + count * ENTRY
            or check(data[:56]) != data[56:HEADER]):
        raise ValueError

    recipes = []
    for at in range(HEADER, len(data), ENTRY):
        body = data[at + 8:at + ENTRY]
        if check(body) != data[at:at + 8]:
            raise ValueError
        vs, ps, linked, used = struct.unpack_from('<3B5xI', body)
        if not used:
            continue
        if vs not in (1, 2) or ps > 2 or linked > 1 or (linked and (vs, ps) != (1, 1)):
            raise ValueError
        # I leave flags, session counters, firstUseMs and padding zero.
        recipe = bytearray(ENTRY - 8)
        recipe[:3] = body[:3]
        if vs == 1:
            recipe[16:36] = body[16:36]
        if ps == 1:
            recipe[36:56] = body[36:56]
        key = body[56:360]
        attrs, layouts, colors = key[240], key[241], key[292]
        if (attrs > 20 or layouts > 20 or colors > 4 or key[293] not in (1, 2, 4, 8)
                or key[294] or key[295] > 1 or any(key[296:])):
            raise ValueError
        state = memoryview(recipe)[56:360]
        for i in range(0, attrs * 8, 8):
            state[i:i + 7] = key[i:i + 7]
        state[160:160 + layouts * 4] = key[160:160 + layouts * 4]
        state[240:244 + colors * 12] = key[240:244 + colors * 12]
        # d9mt compares the full key, including default blend values in unused slots.
        for i in range(244 + colors * 12, 292, 12):
            if key[i:i + 12] == DEFAULT_COLOR:
                state[i:i + 12] = DEFAULT_COLOR
        state[292:] = key[292:]
        recipes.append(bytes(recipe))

    if not recipes:
        raise ValueError
    head = HEAD.pack(magic, version, header, entry, len(recipes), signature)
    return head + check(head) + b''.join(check(r) + r for r in sorted(recipes))


if __name__ == '__main__':
    try:
        sys.stdout.buffer.write(sanitize(read_cache(sys.argv[1])))
    except (OSError, ValueError):
        sys.exit(1)
