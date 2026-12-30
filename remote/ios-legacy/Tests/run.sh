#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d "${SANDBOX_WORK:-${TMPDIR:-/tmp}}/classic-tests.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
clang -fobjc-arc -fblocks -Wall -Wextra -Werror -I Core Core/*.m Tests/*.m -framework Foundation -framework CoreGraphics -framework ImageIO -o "$work/tests"
"$work/tests" "$@"
python3 -B Tests/check_ui.py
