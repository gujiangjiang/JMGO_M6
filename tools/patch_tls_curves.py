#!/usr/bin/env python3
"""Restore TLS P-384/P-521 support on JMGO M6 (Android 7.0, build 1.0.53).

Background (see docs/tls-curves.md):
  Conscrypt's NativeCrypto_SSL_CTX_new() creates an SSL_CTX and then pins the
  ECDH curve to P-256:
      EC_KEY_new_by_curve_name(NID_X9_62_prime256v1)   # 0x19f
      SSL_CTX_set_tmp_ecdh(sslCtx, ec)
  In this Android 7.0 BoringSSL, SSL_CTX_set_tmp_ecdh() overwrites the
  ClientHello supported_groups list with that single curve.  The client then
  only advertises secp256r1, so TLS handshakes fail against servers whose
  certificate or ECDHE group uses P-384/P-521.

  Patch: turn the SSL_CTX_set_tmp_ecdh() call in libjavacrypto.so into NOPs,
  letting BoringSSL use its built-in default curve list
  (secp256r1, secp384r1, secp521r1).  The EC_KEY is still allocated/freed.

Patched instructions (build 1.0.53 only, guarded by surrounding context):
  64-bit (arm64):  file offset 0x15310  bl  SSL_CTX_set_tmp_ecdh
                   a2 d3 ff 97  ->  1f 20 03 d5  (nop)
  32-bit (arm):    file offset 0xc5c2   blx SSL_CTX_set_tmp_ecdh (Thumb-2)
                   f9 f7 5c ef  ->  00 bf 00 bf  (nop; nop)

Usage:
  patch_tls_curves.py <input.so> <output.so>     # arch auto-detected from ELF
  patch_tls_curves.py --in-img <system.img>      # patch both libs in place
"""
import sys, os, hashlib
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from ext4 import Ext4

# Surrounding instructions are checked so a different build is rejected.
#   pre  = bytes right before the patched instruction
#   post = bytes right after the patched instruction
SPECS = {
    64: dict(
        arch='arm64', name='lib64/libjavacrypto.so',
        offset=0x15310,
        pre=bytes.fromhex('e10315aa'),   # mov x1, x21
        post=bytes.fromhex('e00315aa'),  # mov x0, x21 (before bl EC_KEY_free)
        old=bytes.fromhex('a2d3ff97'),   # bl  SSL_CTX_set_tmp_ecdh@plt
        new=bytes.fromhex('1f2003d5'),   # nop
    ),
    32: dict(
        arch='arm', name='lib/libjavacrypto.so',
        offset=0xc5c2,
        pre=bytes.fromhex('20463146'),   # mov r0, r4 ; mov r1, r6
        post=bytes.fromhex('3046'),      # mov r0, r6 (before blx EC_KEY_free)
        old=bytes.fromhex('f9f75cef'),   # blx SSL_CTX_set_tmp_ecdh@plt
        new=bytes.fromhex('00bf00bf'),   # nop ; nop
    ),
}

IMG_PATHS = (('/lib64/libjavacrypto.so', 64), ('/lib/libjavacrypto.so', 32))


def classify(data, spec):
    """Return 'unpatched' or 'patched'; abort on context/bytes mismatch."""
    off = spec['offset']
    pre, post = spec['pre'], spec['post']
    if bytes(data[off - len(pre):off]) != pre or \
       bytes(data[off + 4:off + 4 + len(post)]) != post:
        sys.exit(f"context mismatch at 0x{off:x} ({spec['arch']}) — "
                 f"not the expected build (1.0.53)? aborting")
    cur = bytes(data[off:off + 4])
    if cur == spec['old']:
        return 'unpatched'
    if cur == spec['new']:
        return 'patched'
    sys.exit(f"unexpected bytes at 0x{off:x} ({spec['arch']}): {cur.hex()} — "
             f"already patched or different build? aborting")


def patch_bytes(data, spec):
    if classify(data, spec) == 'patched':
        sys.exit(f"already patched ({spec['arch']})")
    off = spec['offset']
    data[off:off + 4] = spec['new']
    return data


def patch_image(img):
    fs = Ext4(img)
    plans = []
    for path, arch in IMG_PATHS:
        ino = fs.resolve(path)
        if ino is None:
            sys.exit(f"not found in image: {path}")
        data = bytearray(fs.read_file(ino))
        spec = SPECS[arch]
        state = classify(data, spec)
        plans.append((path, arch, ino, data, state))

    if all(state == 'patched' for _, _, _, _, state in plans):
        print("already patched: nothing to do")
        return
    if any(state == 'patched' for _, _, _, _, state in plans):
        bad = [p for p, _, _, _, s in plans if s == 'patched']
        sys.exit(f"inconsistent state (already patched: {', '.join(bad)}); aborting")

    bs = fs.block_size
    with open(img, 'r+b') as f:
        for path, arch, ino, data, _ in plans:
            patch_bytes(data, SPECS[arch])
            spec = SPECS[arch]
            offset = spec['offset']
            new = spec['new']
            mapping = {}
            for start, phys, length in fs.file_blocks(ino):
                for k in range(length):
                    mapping[start + k] = phys + k
            p = offset
            left = len(new)
            ni = 0
            while left:
                lb, within = divmod(p, bs)
                phys = mapping.get(lb)
                if phys is None:
                    sys.exit(f"logical block {lb} not mapped ({path})")
                n = min(bs - within, left)
                f.seek(phys * bs + within)
                f.write(new[ni:ni + n])
                p += n
                left -= n
                ni += n
            print(f"in-image patch done: {img} :: {path} ({arch}) @ 0x{offset:x}")


def main():
    if len(sys.argv) == 3 and sys.argv[1] == '--in-img':
        patch_image(sys.argv[2])
        return
    if len(sys.argv) != 3:
        print(__doc__)
        sys.exit(1)
    src, dst = sys.argv[1], sys.argv[2]
    d = bytearray(open(src, 'rb').read())
    if len(d) < 8 or bytes(d[:4]) != b'\x7fELF':
        sys.exit(f"not an ELF file: {src}")
    elf_class = d[4]
    if elf_class not in (1, 2):
        sys.exit(f"unknown ELF class {elf_class}: {src}")
    arch = 64 if elf_class == 2 else 32
    spec = SPECS[arch]
    sha_before = hashlib.sha256(d).hexdigest()
    d = patch_bytes(d, spec)
    open(dst, 'wb').write(d)
    print(f"input : {src} sha256={sha_before}")
    print(f"output: {dst} sha256={hashlib.sha256(d).hexdigest()}")
    print(f"arch  : {spec['arch']}  change: 0x{spec['offset']:x}: "
          f"{spec['old'].hex()} -> {spec['new'].hex()} (SSL_CTX_set_tmp_ecdh call -> nop)")


if __name__ == '__main__':
    main()
