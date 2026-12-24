import sys
import zipfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from video_gates import read_rom


def read(archive, number, crc):
    return read_rom(archive, f"ag_{number:02d}.bin", 32768, crc)


def pixel(tiles, graphics, block, x, y):
    offset = block * 16 + (y >> 4) * 2
    code, attr = tiles[offset:offset+2]
    u = (x & 15) ^ (15 if attr & 16 else 0)
    v = (y & 15) ^ (15 if attr & 32 else 0)
    addr = code * 128 + (u // 8) * 64 + v * 4 + (u % 8) // 2
    data = graphics[attr >> 6][addr]
    pen = data & 15 if u & 1 else data >> 4
    return attr, data, (attr & 15) * 16 + pen


def vertical_edges(words, tiles, graphics, mirror):
    matches = samples = 0
    for i, word in enumerate(words):
        if i % 4 == 3:
            continue
        below = words[i+1]
        if (word | below) & 0x8000:
            last = 0 if mirror and word & 0x8000 else 127
            first = 127 if mirror and below & 0x8000 else 0
            for x in range(16):
                a = pixel(tiles, graphics, word & 2047, x, last)
                b = pixel(tiles, graphics, below & 2047, x, first)
                matches += a[2] == b[2]
                samples += 1
    return matches, samples


def write_vector(output, index, tiles, graphics, i, x, y):
    lo, hi = index[2*i:2*i+2]
    block = lo + ((hi & 7) << 8)
    row = 127-y if hi & 128 else y
    code = tiles[block*16 + (row >> 4)*2]
    attr, data, expected = pixel(tiles, graphics, block, x, row)
    scan = (i & 3) * 128 + y
    position = (i // 4) * 16 + x
    print(f"{scan:03x} {position:04x} {lo:02x} {hi:02x} {code:02x} {attr:02x} {data:02x} {expected:02x}", file=output)
    wrong_phase = (lo ^ hi) & 64
    phase_error = bool(wrong_phase) and pixel(tiles, graphics, block, x ^ 7, row)[2] != expected
    if attr & 16:
        _, other_data, other_pen = pixel(tiles, graphics, block, x ^ 8, row)
        return expected, (1, data != other_data, expected != other_pen), phase_error
    return expected, (0, 0, 0), phase_error


def write_lines(path, index, tiles, graphics):
    strips = {}
    differences = {}
    for y in range(512):
        line = []
        for x in range(4096):
            pos = x * 8 + (y // 128) * 2
            lo, hi = index[pos:pos+2]
            block = lo + ((hi & 7) << 8)
            row = (y % 128) ^ (127 if hi & 128 else 0)
            key = block, row
            if key not in strips:
                strips[key] = bytes(pixel(tiles, graphics, block, i, row)[2] for i in range(16))
            line.append(strips[key])
        for x, (a, b) in enumerate(zip(line[:2048], line[2048:])):
            if a != b:
                k = x * 8 + (y // 128) * 2
                differences[k] = differences.get(k, 0) + sum(u != v for u, v in zip(a, b))
        path.write(b"".join(line))
    if differences != {0x26a2: 1998, 0x3696: 2048}:
        raise ValueError(f"Unexpected A14 sensitivity: {differences}")
    print(f"ROM15 A14: {sum(differences.values())} differing pixels between the two map halves")


def pattern_coverage(archive):
    names = {path.split("/")[-1] for path in archive.namelist()}
    if not {"ag_10.bin", "ag_17.bin"}.issubset(names):
        return b""
    coverage = bytearray()
    for rom, width in ((read_rom(archive, "ag_10.bin", 16384, 0x2DE696C4), 8),
                       (read(archive, 17, 0x0F12D09B), 16)):
        size = width * width // 2
        mirror_mask = 0x87 if width == 16 else 0x07
        for base in range(0, len(rom), size):
            pixels = [pen for value in rom[base:base+size] for pen in (value >> 4, value & 15)]
            opaque = sum(p != 15 for p in pixels)
            mirror = sum(p != pixels[i ^ mirror_mask] for i, p in enumerate(pixels))
            coverage.extend(opaque.to_bytes(2, "little"))
            coverage.extend(mirror.to_bytes(2, "little"))
    return coverage


def main():
    with zipfile.ZipFile(sys.argv[1]) as archive:
        index = read(archive, 15, 0x99834C1B)
        tiles = read(archive, 16, 0x39A51714)
        graphics = [read(archive, n, crc) for n, crc in (
            (13, 0x20274268), (14, 0xCEB8860B), (11, 0x99CE8556), (12, 0xE0E5377C)
        )]

        if sys.argv[3:] == ["--boot"]:
            with open(sys.argv[2], "wb") as pack:
                pack.write(index + tiles + b"".join(graphics))
                write_lines(pack, index, tiles, graphics)
                pack.write(pattern_coverage(archive))
            return

    for suffix, data in (("index", index), ("tiles", tiles), ("gfx", b"".join(graphics))):
        with open(f"{sys.argv[2]}.{suffix}", "w") as memory:
            memory.write(data.hex("\n") + "\n")

    with open(f"{sys.argv[2]}.pixels", "wb") as pixels:
        write_lines(pixels, index, tiles, graphics)

    for start in (0, 16384):
        words = [index[i] | index[i+1] << 8 for i in range(start, start+16384, 2)]
        plain = vertical_edges(words, tiles, graphics, False)
        flipped = vertical_edges(words, tiles, graphics, True)
        if (plain, flipped) != ((8, 320), (175, 320)):
            raise ValueError(f"Unexpected vertical edge counts: {plain}, {flipped}")
        print(f"A14={start >> 14} vertical matches without / with D7: {plain[0]} / {flipped[0]} of {plain[1]}")

    count = changed = 0
    d7_phase_errors = map_phase_errors = 0
    d7_half_errors = (0, 0, 0)
    map_half_errors = (0, 0, 0)
    with open(sys.argv[2], "w") as vectors:
        for i in range(8192):
            lo, hi = index[2*i:2*i+2]
            if not hi & 128:
                continue
            block = lo + ((hi & 7) << 8)
            for y in range(128):
                for x in range(16):
                    expected, half_error, phase_error = write_vector(vectors, index, tiles, graphics, i, x, y)
                    d7_phase_errors += phase_error
                    d7_half_errors = tuple(map(sum, zip(d7_half_errors, half_error)))
                    changed += expected != pixel(tiles, graphics, block, x, y)[2]
                    count += 1
        for i in range(len(index)//2):
            for row in range(8):
                x = (i+row) % 16
                y = 16*row + (i//16+row) % 16
                _, half_error, phase_error = write_vector(vectors, index, tiles, graphics, i, x, y)
                map_phase_errors += phase_error
                map_half_errors = tuple(map(sum, zip(map_half_errors, half_error)))
    if (d7_phase_errors, map_phase_errors) != (20020, 27729):
        raise ValueError(f"Unexpected D6 coverage: {d7_phase_errors}, {map_phase_errors}")
    print(f"D6 from low byte: {d7_phase_errors} D7 and {map_phase_errors} descriptor palette indices differ")
    if (d7_half_errors, map_half_errors) != ((0, 0, 0), (2588, 1578, 1058)):
        raise ValueError(f"Unexpected IC5.12 coverage: {d7_half_errors}, {map_half_errors}")
    print(f"IC5.12 held low (address, byte, palette): D7 {d7_half_errors}, descriptors {map_half_errors}")
    if (count, changed) != (26624, 21176):
        raise ValueError(f"Unexpected reference coverage: {count} pixels, {changed} differences")
    print(f"ROM15 D7: {count} pixel vectors, {changed} logical reference addresses differ from ignoring D7")


if __name__ == "__main__":
    main()
