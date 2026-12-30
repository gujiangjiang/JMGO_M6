"""Package Classic and check the executable, embedded CodeDirectory and IPA contents."""
import argparse
import hashlib
from pathlib import Path
import plistlib
import stat
import struct
import tempfile
import zipfile

from resources import generate, ROOT, ICONS, LAUNCH

APP = 'JMGOClassic'
PREFIX = f'Payload/{APP}.app/'
INFO = plistlib.loads((ROOT/'Info.plist').read_bytes())


def require(ok, message):
    if not ok:
        raise ValueError(message)


def check_signature(data, offset, length):
    require(offset + length == len(data), 'Unexpected signature location')
    sig = data[offset:]
    magic, size, count = struct.unpack_from('>III', sig)
    require(magic == 0xfade0cc0 and 12+8*count <= size <= length, 'Invalid SuperBlob')
    directories = [struct.unpack_from('>II', sig, 12+i*8) for i in range(count)]
    require([kind for kind, _ in directories].count(0) == 1, 'Missing primary CodeDirectory')
    start = dict(directories)[0]
    cd = sig[start:size]
    magic, size, _, flags, hashes, name, _, pages, limit, width, kind, _, shift = struct.unpack_from('>9I4B', cd)
    require(magic == 0xfade0c02 and flags == 2 and (width, kind, shift) == (20, 1, 12), 'Expected LDID ad-hoc SHA-1')
    require(cd[name:size].split(b'\0')[0].decode() == INFO['CFBundleIdentifier'], 'Bundle ID mismatch')
    require(limit == offset and pages == (limit+4095)//4096 and hashes+width*pages <= size <= len(cd), 'Bad code bounds')
    for i in range(pages):
        digest = hashlib.sha1(data[i*4096:min(limit, (i+1)*4096)]).digest()
        require(cd[hashes+i*width:hashes+(i+1)*width] == digest, f'Invalid code signature at page {i}')


def check_binary(data):
    magic, cpu, variant, kind, count, total, flags = struct.unpack_from('<7I', data)
    require((magic, cpu, variant & 0xffffff, kind) == (0xfeedface, 12, 9, 2) and flags & 0x200000,
            'Expected an ARMv7 PIE executable')
    pos = 28
    versions, signatures, imports = [], [], set()
    for _ in range(count):
        cmd, length = struct.unpack_from('<II', data, pos)
        require(8 <= length <= 28+total-pos and length % 4 == 0, 'Bad Mach-O command')
        record = data[pos:pos+length]
        if cmd == 0x25:
            versions.append(struct.unpack_from('<II', record, 8))
        if cmd == 0x1d:
            signatures.append(struct.unpack_from('<II', record, 8))
        if cmd == 1:
            require(not record[8:].startswith(b'__DATA_CONST'), 'Unexpected constant segment')
        if cmd in (0xc, 0x80000018):
            off, = struct.unpack_from('<I', record, 8)
            lib = record[off:].split(b'\0')[0].decode()
            require(lib.startswith(('/usr/lib/', '/System/Library/Frameworks/')), 'Non-system dependency')
            imports.add(lib.rsplit('/', 1)[-1])
        require(cmd not in (0x32, 0x80000033, 0x80000034, 0x8000001c), 'Incompatible dyld command')
        pos += length
    require(pos == 28+total and versions == [(0x60000, 0x90300)], f'Expected iOS 6.0, SDK 9.3: {versions}')
    require({'UIKit', 'Foundation', 'Security', 'libSystem.B.dylib', 'libobjc.A.dylib'} <= imports, 'Missing framework')
    require(len(signatures) == 1, 'Missing or duplicate signature')
    check_signature(data, *signatures[0])


def verify(ipa):
    with zipfile.ZipFile(ipa) as z:
        files = {APP, 'Info.plist', 'Click.wav', 'Grain.png'}
        sizes = {name+'.png': size for name, size in LAUNCH.items()}
        for icon, n in ICONS.items():
            sizes[f'{icon}.png'] = (n, n)
            sizes[f'{icon}@2x.png'] = (2*n, 2*n)
        files.update(sizes)
        require(sorted(z.namelist()) == sorted(PREFIX+f for f in files), 'Wrong IPA members')
        require(z.testzip() is None, 'ZIP CRC error')
        for entry in z.infolist():
            mode = entry.external_attr >> 16
            require(mode == stat.S_IFREG | (0o755 if entry.filename == PREFIX+APP else 0o644), 'Bad Unix mode')
        info = plistlib.loads(z.read(PREFIX+'Info.plist'))
        require(info == INFO and info['CFBundleExecutable'] == APP and info['MinimumOSVersion'] == '6.0' and
                info['UIDeviceFamily'] == [1, 2] and info['UIRequiredDeviceCapabilities'] == ['armv7'], 'Bad Info.plist')
        for name, size in sizes.items():
            image = z.read(PREFIX+name)
            require(image.startswith(b'\x89PNG\r\n\x1a\n') and struct.unpack_from('>II', image, 16) == size, name)
        require(z.read(PREFIX+'Click.wav')[8:12] == b'WAVE', 'Bad button sound')
        check_binary(z.read(PREFIX+APP))
    print('Verified ARMv7 · iOS 6.0 · SDK 9.3 · ad-hoc · resources:', ipa.name)


def package(executable, out):
    out.mkdir(parents=True, exist_ok=True)
    ipa = out/f"{APP}_{INFO['CFBundleShortVersionString']}_iOS6_armv7.ipa"
    check_binary(executable.read_bytes())
    with tempfile.TemporaryDirectory(dir=out) as temp:
        dest = Path(temp)/'resources'
        generate(dest)
        with zipfile.ZipFile(ipa, 'x') as z:
            for path in [executable, *sorted(dest.iterdir())]:
                item = zipfile.ZipInfo(PREFIX+(APP if path == executable else path.name))
                item.create_system = 3
                item.external_attr = (stat.S_IFREG | (0o755 if path == executable else 0o644)) << 16
                z.writestr(item, path.read_bytes(), compress_type=zipfile.ZIP_DEFLATED)
    verify(ipa)
    line = f'{hashlib.sha256(ipa.read_bytes()).hexdigest()}  {ipa.name}\n'
    ipa.with_suffix('.ipa.sha256').write_text(line)
    print(line, end='')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('file', type=Path, help='signed binary to package, or existing IPA to verify')
    parser.add_argument('--out', type=Path, help='create an IPA and checksum here')
    args = parser.parse_args()
    if args.out:
        package(args.file, args.out)
    else:
        verify(args.file)
