import binascii
import json
import statistics
import sys

from build import banks

areas = ['main', 'text', 'BG1', 'object palette', 'palette low', 'palette high']
pages = ['report', 'bars', 'gray', 'white', 'red', 'green', 'blue', 'black']


def mismatch(data):
    return dict(address=f'{int.from_bytes(data[:2], "little"):04X}',
                expected=f'{data[3]:02X}', read=f'{data[2]:02X}')


def decode(packet):
    if packet[:2] == b'\xa7\x02' and len(packet) == 6:
        return dict(failures=['main'], first_error=mismatch(packet[2:]))
    if packet[:2] == b'\xa7\x03' and len(packet) == 8 and packet[2] in (1, 8):
        result = dict(failures=[], sound_latch=packet[7])
        if packet[2] == 8:
            result.update(failures=['sound'], first_error=mismatch(packet[3:7]))
        return result
    if len(packet) != 26 or packet[:2] != b'\xa7\x01':
        raise ValueError('Unknown diagnostic packet')
    if binascii.crc_hqx(packet[:24], 65535) != int.from_bytes(packet[24:], 'little'):
        raise ValueError('Packet CRC mismatch')
    failed = [name for bit, name in enumerate(areas) if packet[2] & (1 << bit)]
    result = dict(failures=failed, page=pages[packet[21]], frame=packet[22],
                  system=f'{packet[23]:02X}', irq=f'{packet[3]:02X}')
    if failed:
        result['first_error'] = mismatch(packet[5:9])
    if packet[3] != 3:
        failed.append('IRQ')
    crc = [int.from_bytes(packet[i:i+2], 'little') for i in range(9, 21, 2)]
    result['bank_crc'] = [f'{v:04X}' for v in crc]
    bad = [i for i in range(6) if banks[i] != crc[i]]
    if sum(1 << i for i in bad) != packet[4]:
        raise ValueError('Inconsistent CRC status')
    failed.extend('bank ' + str(i) for i in bad)
    return result


def summarize(events):
    samples = []
    data = bytearray()
    for ev in events:
        a = ev['address']
        if a < 256:
            continue
        if not data:
            if a != 0x1a7:
                continue
            start = ev['time_us']
        data.append(a & 255)
        if len(data) >= 2:
            size = {1: 26, 2: 6, 3: 8}.get(data[1])
            if not size:
                data.clear()
            elif len(data) == size:
                samples.append(dict(time_us=start, **decode(data)))
                data.clear()
    if not samples:
        raise ValueError('No complete diagnostic packet')
    periods = []
    for a, b in zip(samples, samples[1:]):
        if 'frame' in a and 'frame' in b and (b['frame'] - a['frame']) % 256 == 32:
            periods.append(((b['time_us'] - a['time_us']) % (1 << 32)) / 32)
    result = dict(packets=len(samples), latest=samples[-1],
                  failures=sorted({f for s in samples for f in s['failures']}),
                  pages=list(dict.fromkeys(s['page'] for s in samples if 'page' in s)))
    if periods and statistics.median(periods) > 0:
        result['vertical_hz'] = round(1e6 / statistics.median(periods), 3)
    return result


if __name__ == '__main__':
    result = summarize(json.load(sys.stdin)['events'])
    print(json.dumps(result, indent=2))
    sys.exit(1 if result['failures'] else 0)
