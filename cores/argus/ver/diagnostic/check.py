import os
import pathlib
import subprocess
import tempfile
import zipfile

from PIL import Image

import build
from report import decode, summarize, pages

errors = {
    'ram': ('main', 'E256'),
    'text': ('text', 'D101'),
    'video': ('BG1', 'D851'),
    'obj': ('object palette', 'C453'),
    'low': ('palette low', 'CB55'),
    'high': ('palette high', 'CF63'),
    'audio': ('sound', '8123'),
}


def run(work, archive, fault):
    with zipfile.ZipFile(work / 'argus.zip', 'w') as dst:
        for entry in archive.namelist():
            name = entry.split('/')[-1]
            if not name:
                continue
            if name in ('ag_01.bin', 'ag_02.bin'):
                chip = 'ic44' if name == 'ag_02.bin' else 'ic20'
                data = bytearray((work / f'argus-{chip}.bin').read_bytes())
                data[len(data)-1024+4] = 1
            else:
                data = bytearray(archive.read(entry))
            if fault == 'bank' and name == 'ag_04.bin':
                data[0x4837] ^= 0x40
            dst.writestr(name, data)
    cmd = ['timeout', '-k', '10', '60', 'mame', 'argus', '-noreadconfig', '-rompath', '.',
           '-video', 'none', '-sound', 'none', '-skip_gameinfo', '-nothrottle',
           '-autoboot_delay', '0', '-autoboot_script', str(build.src / 'check.lua'),
           '-snapshot_directory', '.', '-seconds_to_run', '50']
    address = str(int(errors[fault][1], 16)) if fault in errors else ""
    log = subprocess.check_output(cmd, cwd=work, stderr=subprocess.STDOUT, text=True,
                                  env=dict(os.environ, SDL_VIDEODRIVER='dummy', ARGUS_FAULT=fault, ARGUS_FAULT_ADDR=address))
    packets = [bytes.fromhex(line.split()[1]) for line in log.splitlines() if line.startswith('TX\t')]
    audio = [decode(bytes.fromhex(line.split()[1])) for line in log.splitlines() if line.startswith('SOUND\t')]
    assert len(packets) >= 2 and audio, log[-1000:]
    frames = [decode(p) for p in packets]
    want = ['bank 3'] if fault == 'bank' else []
    if fault in errors and fault != 'audio':
        want = [errors[fault][0]]
        assert frames[-1]['first_error']['address'] == errors[fault][1]
    assert all(f['failures'] == want for f in frames), frames[-1]
    if fault == 'audio':
        assert all(f['failures'] == ['sound'] and f['first_error']['address'] == '8123' for f in audio)
    else:
        assert all(not f['failures'] for f in audio)
    if fault == 'command':
        assert frames[-1]['page'] == 'blue', frames[-1]
    if not fault:
        events = [dict(address=256+b, time_us=(i * 32 * 18688 + 4294900000) % (1 << 32))
                  for i, p in enumerate(packets[1:]) for b in p]
        summary = summarize(events)
        assert summary['vertical_hz'] == 53.51 and summary['pages'] == pages
        events[8]['address'] ^= 1
        try:
            summarize(events)
        except ValueError as exc:
            assert 'CRC mismatch' in str(exc)
        else:
            raise AssertionError('corrupt packet accepted')
        for page, rgb in enumerate([0x888, 0xfff, 0xf00, 0x0f0, 0x00f, 0], 2):
            with Image.open(work / f'page{page}.png') as im:
                color = tuple(int(c, 16)*17 for c in f'{rgb:03x}')
                assert im.convert('RGB').getcolors() == [(224*256, color)], page
        with Image.open(work / 'page1.png') as im:
            assert len(im.convert('RGB').getcolors()) == 22
    print('PASS', fault or 'RAM, CRC, IRQ, eight pages and packet timing')


def main():
    archive = pathlib.Path(os.environ.get('ARGUS_ZIP', pathlib.Path(os.environ.get('MAME_ROMS', '.')) / 'argus.zip'))
    with tempfile.TemporaryDirectory() as tmp, zipfile.ZipFile(archive) as source:
        work = pathlib.Path(tmp)
        build.build(work)
        for fault in ('', *errors, 'bank', 'command'):
            run(work, source, fault)


if __name__ == '__main__':
    main()
