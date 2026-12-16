#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/d3dx9-scene-scale.XXXXXX")
trap 'rm -rf "$work"' EXIT
sed -n '/^+static float parse_scene_scale/,/^@@/s/^+//p' patches/d3dx9-scene-scale.patch >"$work/scene_scale.h"
"${CC:-cc}" -std=c11 -Wall -Wextra -Werror -fsanitize=address,undefined -fno-sanitize-recover=all \
    -I"$work" scripts/d3dx9-scene-scale-test.c -o "$work/test"
"$work/test"
