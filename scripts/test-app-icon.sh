#!/bin/bash
# test-app-icon.sh: which .icns the app's Mac driver takes for the game's icon, without Wine.
# Cuts swtor_app_icon_path out of patches/winemac-app-icon.patch and runs it on a readable file, a
# missing one, an empty SWTOR_APP_ICON and none; then again without its access() check, the
# control, which must fail. Needs only a C compiler ($CC).
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/app-icon.XXXXXX")
trap 'rm -rf "$work"' EXIT
{
  printf '#include <stdio.h>\n#include <stdlib.h>\n#include <unistd.h>\n'
  sed -n '/^+static const char \*swtor_app_icon_path(void)$/,/^+}$/s/^+//p' patches/winemac-app-icon.patch
  printf 'int main(void) { const char *p = swtor_app_icon_path(); puts(p ? p : "the exe'"'"'s"); return 0; }\n'
} >"$work/icon.c"
sed 's/ && !access(path, R_OK)//' "$work/icon.c" >"$work/control.c"
! cmp -s "$work/icon.c" "$work/control.c"
for t in icon control; do "${CC:-cc}" -std=gnu99 -Wall -Wextra -Werror -o "$work/$t" "$work/$t.c"; done
touch "$work/app.icns"
picks() { # <program>
  [ "$(SWTOR_APP_ICON="$work/app.icns" "$1")" = "$work/app.icns" ] &&
    [ "$(SWTOR_APP_ICON="$work/missing.icns" "$1")" = "the exe's" ] &&
    [ "$(SWTOR_APP_ICON="" "$1")" = "the exe's" ] &&
    [ "$(env -u SWTOR_APP_ICON "$1")" = "the exe's" ]
}
picks "$work/icon" || { echo "the driver picks the wrong icon" >&2; exit 1; }
if picks "$work/control"; then echo "the control passed, but must fail" >&2; exit 1; fi
echo "app icon choice passed, its control fails as it must"
