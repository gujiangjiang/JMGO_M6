#!/usr/bin/env bash
# Same deployment target and linker layout as iClassicTV's iOS 6 armv7 build.
set -euo pipefail
cd "$(dirname "$0")/.."
: "${WORK:?fresh build directory}" "${SDK_ARCHIVE:?pinned SDK archive}"
bin=${BIN:-/usr/bin}
sdk="$WORK/iPhoneOS9.3.sdk"
out="$WORK/JMGOClassic"
python3 -B Build/sdk.py "$SDK_ARCHIVE" "$WORK"
mkdir "$WORK/obj"
for source in Core/*.m App/*.m; do
    "$bin/clang" -target armv7-apple-ios6.0 -isysroot "$sdk" -I Core -Os -std=gnu11 \
        -fobjc-arc -fblocks -Wall -Wextra -Werror -Wunguarded-availability \
        -c "$source" -o "$WORK/obj/${source##*/}.o"
done
"$bin/ld" -arch armv7 -platform_version ios 6.0 9.3 -syslibroot "$sdk" \
    -pie -no_data_const -no_fixup_chains -no_adhoc_codesign -segalign 4000 \
    "$WORK"/obj/*.o -lSystem -lobjc -framework UIKit -framework Foundation \
    -framework CoreFoundation -framework CoreGraphics -framework QuartzCore \
    -framework AudioToolbox -framework ImageIO -framework Security -o "$out"
"$bin/strip" -x "$out"
"${LDID:-$bin/ldid}" -S -Cadhoc -Hsha1 -Icom.gujiangjiang.JMGOClassic "$out"
