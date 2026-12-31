import binascii
import pathlib
import shutil
import subprocess
import sys
import tempfile

src = pathlib.Path(__file__).resolve().parent
colors = [0xfff, 0xf00, 0x0f0, 0x00f, 0x888, 0, 0xff0, 0x0ff, 0xf0f]
banks = [0xe438, 0xd9f2, 0xaffb, 0xc976, 0xab1d, 0xc78b]


def offset(x, y):
    return (31 - y) * 64 + (x + 2) * 2


def put(page, x, y, string, color=0):
    assert 0 <= x and x + len(string) <= 28 and 0 <= y < 32
    for i, char in enumerate(string):
        at = offset(x + i, y)
        page[at:at+2] = bytes([ord(char), color])


def field(color):
    return bytearray([0x80, color] * 1024)


def tables(path):
    report = field(5)
    put(report, 5, 1, 'ARGUS  DIAGNOSTIC')
    rows = ['MAIN RAM', 'TEXT RAM', 'BG1 RAM', 'OBJ PAL', 'RGB LOW', 'RGB HIGH']
    for i, name in enumerate(rows):
        put(report, 1, 4+i, name)
    put(report, 1, 11, 'BANK   0  1  2  3  4  5')
    put(report, 1, 12, 'CRC')
    put(report, 1, 14, 'IRQ 08')
    put(report, 15, 14, 'IRQ 10')
    put(report, 1, 16, 'FAIL  ADDR  EXPECT  READ')
    for i, (x, name) in enumerate([(1, 'RED'), (5, 'GREEN'), (11, 'BLUE'), (16, 'WHITE'), (22, 'GRAY')]):
        put(report, x, 19, name, [1, 2, 3, 0, 4][i])
    for y in range(21, 24):
        for x in range(24):
            put(report, x+2, y, chr(0x80), [0, 6, 7, 2, 8, 1, 3, 5][x//3])
    put(report, 2, 26, 'START NEXT   FIRE HOLD')
    put(report, 2, 28, 'FIRE 2 AUTO')
    bars = field(5)
    for y in range(32):
        for x in range(28):
            if y < 24:
                put(bars, x, y, chr(0x80), [0, 6, 7, 2, 8, 1, 3][x//4])
            else:
                step = (y-24)*2 + x//14
                put(bars, x, y, chr(0x80 + step) if step < 15 else chr(0x80), 15 if step < 15 else 0)
    pages = [report, bars] + [field(c) for c in (4, 0, 1, 2, 3, 5)]
    pal = [0] * 256
    for index, rgb in enumerate(colors):
        for pen in range(13):
            pal[16 * index + pen] = rgb
    for step in range(15):
        pal[240 + step] = step * 0x111

    crc = [binascii.crc_hqx(bytes([x]), 0) for x in range(256)]
    with path.open('w') as f:
        def data(name, values):
            print(name + ':', file=f)
            for i in range(0, len(values), 16):
                print('    .db ' + ','.join(str(v) for v in values[i:i+16]), file=f)

        for i, name in enumerate(['main', 'text', 'bg', 'obj', 'low', 'high']):
            print(f'{name}_result = {0xe800+offset(10,4+i)}', file=f)
        print(f'bank_result = {0xe800+offset(7,12)}', file=f)
        for i in range(2):
            print(f'irq{i}_result = {0xe800+offset(8+14*i,14)}', file=f)
        print(f'page_count = {len(pages)}', file=f)
        print('.org 0x1000', file=f)
        data('crc_hi', [x >> 8 for x in crc])
        data('crc_lo', [x & 255 for x in crc])
        data('expected', [byte for x in banks for byte in x.to_bytes(2, 'little')])
        data('palette', [x >> 4 for x in pal] + [(x & 15) << 4 for x in pal])
        print('.org 0x2000', file=f)
        data('screens', b''.join(pages))


def build(out):
    out.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as work:
        work = pathlib.Path(work)
        tables(work / 'tables.inc')
        shutil.copy(src / 'memory.inc', work)
        for name, ic, size in [('main', 'ic44', 32768), ('sound', 'ic20', 16384)]:
            shutil.copy(src / (name + '.asm'), work)
            for cmd in [['sdasz80', '-los', name + '.asm'], ['sdldz80', '-n', '-i', name, name+'.rel'],
                        ['makebin', '-s', str(size), name+'.ihx', name+'.bin']]:
                subprocess.run(cmd, check=True, cwd=work)
            data = (work / (name + '.bin')).read_bytes()
            assert len(data) == size and data[:1] == b'\xf3'
            for length in (size, 65536):
                suffix = '' if length == size else '-64k'
                dest = out / ('argus-' + ic + suffix + '.bin')
                dest.write_bytes(data * (length // size))
                print(dest)


if __name__ == '__main__':
    build(pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else 'build'))
