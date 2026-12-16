#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/metalfx-host.XXXXXX")
trap 'rm -rf "$work"' EXIT
sed -n '/^+#ifndef D9MT_METALFX_HOST_H$/,/^+#endif$/s/^+//p' patches/winemac-metalfx-host.patch >"$work/metalfx_host.h"
"${CC:-cc}" -std=c11 -Wall -Wextra -Werror -I"$work" scripts/metalfx-host-test.c -lm -o "$work/test"
"$work/test"
sed -n '/^game_metalfx() {/,/^}/p' "${1:-src/wine-wrapper.sh}" >"$work/wrapper.sh"
# shellcheck disable=SC1091
. "$work/wrapper.sh"
export SWTOR_PREFIX="$work"
ini="$work/drive_c/users/crossover/AppData/Local/SWTOR/swtor/settings/client_settings.ini"
mkdir -p "$(dirname "$ini")"
unset SWTOR_METALFX_HOST SWTOR_METALFX_FULLSCREEN
D9MT_METALFX=0 game_metalfx swtor.exe
D9MT_METALFX=1 game_metalfx swtor_RC2.exe
D9MT_METALFX=1 game_metalfx launcher.exe swtor.exe
[ -z "${SWTOR_METALFX_HOST:-}" ]
printf '[Renderer]\r\nFullScreen = false\r\nD3DFullScreen = false\r\nWidth = 1920\r\nHeight = 1080\r\n' >"$ini"
D9MT_METALFX=1 game_metalfx swtor.exe
[ "$SWTOR_METALFX_HOST" = 1 ] && [ -z "${SWTOR_METALFX_FULLSCREEN:-}" ] || exit 1
echo 'FullScreen = true' >>"$ini"
D9MT_METALFX=1 game_metalfx start.exe /exec 'C:\Game\swtor.exe'
[ "$SWTOR_METALFX_FULLSCREEN" = 1920x1080 ]
echo "MetalFX wrapper passed"
