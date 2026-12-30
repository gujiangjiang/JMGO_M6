"""Prepare the pinned Theos device stubs in a fresh, disposable build directory."""
import hashlib
import json
from pathlib import Path
import plistlib
import subprocess
import sys

SHA = '39df195271aadab894e740ae957005b9af8090593399dffc9aa6204008de3cc1'


def prepare(archive, work):
    if hashlib.sha256(archive.read_bytes()).hexdigest() != SHA:
        raise ValueError('iPhoneOS9.3.sdk.tar.xz SHA-256 mismatch')
    sdk = work/'iPhoneOS9.3.sdk'
    if sdk.exists():
        raise ValueError('Use a clean workspace')
    subprocess.run(['tar', '-xJf', archive, '-C', work], check=True)
    meta = plistlib.loads((sdk/'SDKSettings.plist').read_bytes())
    if (meta['CanonicalName'], meta['Version']) != ('iphoneos9.3', '9.3'):
        raise ValueError('Expected iPhoneOS 9.3 device SDK')
    (sdk/'SDKSettings.json').write_text(json.dumps(meta))
    # This archive omits the public C memory routines declared in usr/include/string.h:71–74.
    # Import them from libSystem, never from the newer private libsystem_platform.
    system = sdk/'usr/lib/libSystem.tbd'
    exports = system.read_text()
    marker = '[ ___System_BVersionNumber,'
    if exports.count(marker) != 1:
        raise ValueError('Review libSystem exports')
    system.write_text(exports.replace(marker, '[ _memcmp, _memset, _memcpy, _memmove, ___System_BVersionNumber,'))
    # theos/sdks #84: recent TAPI treats mixed stubs as simulator-only.
    for path in sdk.rglob('*.tbd'):
        if not path.is_symlink():
            raw = path.read_bytes()
            fixed = raw.replace(b'[ armv7, armv7s, arm64, i386, x86_64 ]', b'[ armv7, armv7s, arm64 ]')
            if fixed != raw:
                path.write_bytes(fixed)
    # theos/sdks #83: libSystem re-exports liblaunch; the symbols are provided by libxpc.
    stub = sdk/'usr/lib/system/liblaunch.tbd'
    with stub.open('x') as stream:
        stream.write('''---
archs: [ armv7, armv7s, arm64 ]
platform: ios
install-name: /usr/lib/system/liblaunch.dylib
current-version: 765.50.8
compatibility-version: 1
exports:
  - archs: [ armv7, armv7s, arm64 ]
    re-exports: [ /usr/lib/system/libxpc.dylib ]
...
''')


if __name__ == '__main__':
    prepare(Path(sys.argv[1]), Path(sys.argv[2]))
