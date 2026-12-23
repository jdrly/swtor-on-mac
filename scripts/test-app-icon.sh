#!/bin/bash
# test-app-icon.sh: the game's icon and name in the app's Mac driver, without Wine or macOS. Needs
# only a C compiler ($CC). Two functions cut out of patches/winemac-app-icon.patch, each run again
# without its guard, the control, which must fail:
# - swtor_app_icon_path: a readable file, a missing one, an empty SWTOR_APP_ICON and none
# - swtor_set_display_name on a stand-in LaunchServices: the name set in the default session, and
#   nothing called when the library, a symbol, the key or the process's record is missing
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/app-icon.XXXXXX")
trap 'rm -rf "$work"' EXIT
cut_out() { sed -n "/^+static .*$1(.*)\$/,/^+}\$/s/^+//p" patches/winemac-app-icon.patch; }
build() { "${CC:-cc}" -std=gnu99 -Wall -Wextra -Werror -o "$work/$1" "$work/$1.c"; }

{
  printf '#include <stdio.h>\n#include <stdlib.h>\n#include <unistd.h>\n'
  cut_out swtor_app_icon_path
  printf 'int main(void) { const char *p = swtor_app_icon_path(); puts(p ? p : "the exe'"'"'s"); return 0; }\n'
} >"$work/icon.c"
sed 's/ && !access(path, R_OK)//' "$work/icon.c" >"$work/icon-control.c"

{
  cat <<'EOF_C'
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#define RTLD_LAZY 1
#define RTLD_LOCAL 4
typedef const void *CFTypeRef, *CFStringRef, *CFDictionaryRef;
static const char *missing;
static int calls;
static CFStringRef key = "key";
static CFTypeRef get_asn_stub(void) { return strcmp(missing, "asn") ? "asn" : NULL; }
static int32_t set_item_stub(int32_t session, CFTypeRef asn, CFStringRef k, CFTypeRef name, CFDictionaryRef *info)
{
    calls += session == -2 && !strcmp(asn, "asn") && !strcmp(k, "key") && !strcmp(name, "SWTOR") && !info;
    return 0;
}
static void *dlopen(const char *path, int mode) { (void)path; (void)mode; return strcmp(missing, "lib") ? &calls : NULL; }
static void *dlsym(void *lib, const char *name)
{
    (void)lib;
    if (!strcmp(missing, name)) return NULL;
    if (!strcmp(name, "_LSGetCurrentApplicationASN")) return get_asn_stub;
    if (!strcmp(name, "_LSSetApplicationInformationItem")) return set_item_stub;
    return strcmp(name, "_kLSDisplayNameKey") ? NULL : &key;
}
EOF_C
  cut_out swtor_set_display_name
  cat <<'EOF_C'
int main(int argc, char **argv)
{
    missing = argc > 1 ? argv[1] : "";
    if (!strcmp(missing, "key")) key = NULL;
    swtor_set_display_name("SWTOR");
    printf("%d\n", calls);
    return 0;
}
EOF_C
} >"$work/name.c"
sed '/^    if (!get_asn || /s/.*/    asn = get_asn();/' "$work/name.c" >"$work/name-control.c"

for t in icon name; do
  ! cmp -s "$work/$t.c" "$work/$t-control.c" || { echo "the $t control is the same as the driver" >&2; exit 1; }
  build "$t"; build "$t-control"
done
touch "$work/app.icns"
icon_ok() { # <program>
  [ "$(SWTOR_APP_ICON="$work/app.icns" "$1")" = "$work/app.icns" ] &&
    [ "$(SWTOR_APP_ICON="$work/missing.icns" "$1")" = "the exe's" ] &&
    [ "$(SWTOR_APP_ICON="" "$1")" = "the exe's" ] &&
    [ "$(env -u SWTOR_APP_ICON "$1")" = "the exe's" ]
}
name_ok() { # <program>
  local m
  [ "$("$1")" = 1 ] || return 1
  for m in lib _LSGetCurrentApplicationASN _LSSetApplicationInformationItem _kLSDisplayNameKey key asn; do
    [ "$("$1" "$m" 2>/dev/null)" = 0 ] || return 1
  done
}
for t in icon name; do
  "${t}_ok" "$work/$t" || { echo "the driver's $t is wrong" >&2; exit 1; }
  if "${t}_ok" "$work/$t-control" 2>/dev/null; then echo "the $t control passed, but must fail" >&2; exit 1; fi
done
echo "app icon and name passed, their controls fail as they must"
