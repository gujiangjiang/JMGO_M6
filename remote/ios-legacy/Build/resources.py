"""Generate the Classic bundle's iOS 6 PNGs and a short mechanical click, without actool."""
from pathlib import Path
import math
import plistlib
import random
import struct
import sys
import wave
import zlib

ROOT = Path(__file__).resolve().parents[1]
LAUNCH = {
    'Default': (320, 480), 'Default@2x': (640, 960), 'Default-568h@2x': (640, 1136),
    'Default-Portrait~ipad': (768, 1004), 'Default-Portrait@2x~ipad': (1536, 2008),
    'Default-Landscape~ipad': (1024, 748), 'Default-Landscape@2x~ipad': (2048, 1496),
}
ICONS = {'Icon-Small': 29, 'Icon-50': 50, 'Icon': 57, 'Icon-72': 72}


def png(path, width, height, rows, alpha=False):
    def chunk(name, payload):
        return struct.pack('>I', len(payload)) + name + payload + struct.pack('>I', zlib.crc32(name + payload))

    header = struct.pack('>IIBBBBB', width, height, 8, 6 if alpha else 2, 0, 0, 0)
    pixels = b''.join(b'\0' + row for row in rows)
    if len(pixels) != height * (1 + width * (4 if alpha else 3)):
        raise ValueError(path)
    path.write_bytes(b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', header) +
                     chunk(b'IDAT', zlib.compress(pixels, 7)) + chunk(b'IEND', b''))


def dial(x, y):
    r = math.hypot(x, y)
    a, b = sorted((abs(x), abs(y)))
    if r < 0.26:
        return (255, 173 - int(145*y), 45) if r < 0.23 else (160, 85, 16)
    if 0.46 < b < 0.63 and a < 0.63-b:
        return (247, 248, 249)
    if r < 0.33 or 0.69 < r < 0.74 or (r < 0.73 and b-a < 0.036):
        return (12, 14, 17)
    if r < 0.69:
        level = int(88-60*y)
    elif r < 0.83:
        level = int(157-85*y)
    elif r < 0.87:
        level = 15
    else:
        level = int(51-22*y)
    return (level, level+3, level+7)


def icon(size):
    # Four samples per pixel to keep the thin bezel on the 29-point version.
    for y in range(size):
        row = bytearray()
        for x in range(size):
            samples = [dial((x+i)*2/size-1, (y+j)*2/size-1) for i in (0.25, 0.75) for j in (0.25, 0.75)]
            row.extend(sum(c)//4 for c in zip(*samples))
        yield bytes(row)


def launch(w, h):
    size = int(min(w, h)*0.28)
    left, top = (w-size)//2, (h-size)//2
    for y in range(h):
        level = 72-44*y//h
        row = bytearray([level, level+3, level+7])*w
        if top <= y < top+size:
            for x in range(size):
                u, v = x*2/size-1, (y-top)*2/size-1
                if u*u+v*v < 0.87**2:
                    row[(left+x)*3:(left+x+1)*3] = bytes(dial(u, v))
        yield bytes(row)


def generate(dest):
    dest.mkdir(parents=True)
    info = plistlib.loads((ROOT/'Info.plist').read_bytes())
    (dest/'Info.plist').write_bytes(plistlib.dumps(info, fmt=plistlib.FMT_BINARY))
    for name, size in ICONS.items():
        for suffix, n in [('', size), ('@2x', size*2)]:
            png(dest/f'{name}{suffix}.png', n, n, icon(n))
    for name, (w, h) in LAUNCH.items():
        png(dest/f'{name}.png', w, h, launch(w, h))
    rng = random.Random(6)
    rows = []
    for _ in range(64):
        row = bytearray()
        for _ in range(32):
            color = rng.choice([0, 255])
            row.extend(bytes((color, color, color, rng.randrange(1, 10)))*4)
        rows.append(bytes(row))
    png(dest/'Grain.png', 128, 64, rows, True)
    with wave.open(str(dest/'Click.wav'), 'wb') as sound:
        sound.setparams((1, 2, 22050, 0, 'NONE', ''))
        samples = [int(rng.uniform(-11500, 11500)*math.exp(-i/92)) for i in range(660)]
        sound.writeframes(struct.pack('<660h', *samples))


if __name__ == '__main__':
    generate(Path(sys.argv[1]))
