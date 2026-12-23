#!/bin/bash
# test-app-icon.sh: the game's icon and name in the app's Mac driver, without Wine or macOS. Needs
# only a C compiler ($CC). Two functions cut out of patches/winemac-app-icon.patch and the place of
# a call in it, each checked again on controls (without a guard, or in the wrong order), which must
# fail:
# - swtor_app_icon_path: a readable file, a missing one, an empty SWTOR_APP_ICON and none
# - swtor_set_app_identity on a stand-in LaunchServices: the name, the bundle and its identifier set
#   in the default session; without a readable bundle only the name; nothing called when the
#   library, a symbol, the key or the process's record is missing
# - its call comes before the process becomes a foreground app (the Dock reads the bundle there)
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/app-icon.XXXXXX")
trap 'rm -rf "$work"' EXIT
patch=patches/winemac-app-icon.patch
cut_out() { sed -n "/^+static .*$1(.*)\$/,/^+}\$/s/^+//p" "$patch"; }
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
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#define RTLD_LAZY 1
#define RTLD_LOCAL 4
#define CFSTR(s) s
#define kCFStringEncodingUTF8 8
typedef const void *CFTypeRef, *CFStringRef, *CFDictionaryRef;
static const char *missing;
static int strings;
static CFStringRef key = "name";
static CFStringRef CFStringCreateWithFileSystemRepresentation(const void *a, const char *s) { (void)a; strings++; return s; }
static CFStringRef CFStringCreateWithCString(const void *a, const char *s, int e) { (void)a; (void)e; strings++; return s; }
static void CFRelease(CFTypeRef s) { (void)s; strings--; }
static CFTypeRef get_asn_stub(void) { return strcmp(missing, "asn") ? "asn" : NULL; }
static int32_t set_item_stub(int32_t session, CFTypeRef asn, CFStringRef k, CFTypeRef value, CFDictionaryRef *info)
{
    if (session == -2 && !strcmp(asn, "asn") && !info) printf("%s=%s;", (const char *)k, (const char *)value);
    return 0;
}
static void *dlopen(const char *path, int mode) { (void)path; (void)mode; return strcmp(missing, "lib") ? &strings : NULL; }
static void *dlsym(void *lib, const char *name)
{
    (void)lib;
    if (!strcmp(missing, name)) return NULL;
    if (!strcmp(name, "_LSGetCurrentApplicationASN")) return get_asn_stub;
    if (!strcmp(name, "_LSSetApplicationInformationItem")) return set_item_stub;
    return strcmp(name, "_kLSDisplayNameKey") ? NULL : &key;
}
EOF_C
  cut_out swtor_set_app_identity
  cat <<'EOF_C'
int main(int argc, char **argv)
{
    missing = argc > 1 ? argv[1] : "";
    if (!strcmp(missing, "key")) key = NULL;
    swtor_set_app_identity("SWTOR");
    puts(strings ? "leak" : "");
    return 0;
}
EOF_C
} >"$work/identity.c"
sed '/^    if (!get_asn || /s/.*/    asn = get_asn();/' "$work/identity.c" >"$work/identity-control.c"
sed 's/ || access(bundle, R_OK | X_OK)//' "$work/identity.c" >"$work/identity-control2.c"
sed '/^    if (!bundle_id || /d' "$work/identity.c" >"$work/identity-control3.c"

# the patch with the call after the policy change, as 0.1.18-dev.3 had it
awk '/^[+]            if \(appName\) swtor_set_app_identity/ { call = $0; next }
  { print }
  call != "" && /^ .*setActivationPolicy:NSApplicationActivationPolicyRegular/ { print call; call = "" }' "$patch" >"$work/order-control"
cp "$patch" "$work/order"

mkdir "$work/The Game.app"
touch "$work/app.icns"
icon_ok() { # <program>
  [ "$(SWTOR_APP_ICON="$work/app.icns" "$1")" = "$work/app.icns" ] &&
    [ "$(SWTOR_APP_ICON="$work/missing.icns" "$1")" = "the exe's" ] &&
    [ "$(SWTOR_APP_ICON="" "$1")" = "the exe's" ] &&
    [ "$(env -u SWTOR_APP_ICON "$1")" = "the exe's" ]
}
identity_ok() { # <program>
  local m b="$work/The Game.app"
  [ "$(SWTOR_APP_BUNDLE="$b" SWTOR_APP_BUNDLE_ID=the.game "$1")" = "name=SWTOR;LSBundlePath=$b;CFBundleIdentifier=the.game;" ] &&
    [ "$(env -u SWTOR_APP_BUNDLE_ID SWTOR_APP_BUNDLE="$b" "$1")" = "name=SWTOR;LSBundlePath=$b;" ] &&
    [ "$(SWTOR_APP_BUNDLE="$b" SWTOR_APP_BUNDLE_ID="" "$1")" = "name=SWTOR;LSBundlePath=$b;" ] &&
    [ "$(SWTOR_APP_BUNDLE="$work/Missing.app" SWTOR_APP_BUNDLE_ID=the.game "$1")" = "name=SWTOR;" ] &&
    [ "$(SWTOR_APP_BUNDLE="" SWTOR_APP_BUNDLE_ID=the.game "$1")" = "name=SWTOR;" ] &&
    [ "$(env -u SWTOR_APP_BUNDLE SWTOR_APP_BUNDLE_ID=the.game "$1")" = "name=SWTOR;" ] || return 1
  for m in lib _LSGetCurrentApplicationASN _LSSetApplicationInformationItem _kLSDisplayNameKey key asn; do
    [ -z "$(SWTOR_APP_BUNDLE="$b" SWTOR_APP_BUNDLE_ID=the.game "$1" "$m" 2>/dev/null)" ] || return 1
  done
}
order_ok() { # <patch>
  awk '/^[+ ].*swtor_set_app_identity\(\(CFStringRef\)appName\);/ { call = NR }
    /^[+ ].*setActivationPolicy:NSApplicationActivationPolicyRegular/ { policy = NR }
    END { exit !(call && policy && call < policy) }' "$1"
}
for t in icon:control identity:control identity:control2 identity:control3 order:control; do
  c=${t%:*}-${t#*:} t=${t%:*}
  if [ -f "$work/$t.c" ]; then
    ! cmp -s "$work/$t.c" "$work/$c.c" || { echo "$c is the same as the driver" >&2; exit 1; }
    build "$t"; build "$c"
  fi
  "${t}_ok" "$work/$t" || { echo "the driver's $t is wrong" >&2; exit 1; }
  if "${t}_ok" "$work/$c" 2>/dev/null; then echo "$c passed, but must fail" >&2; exit 1; fi
done
grep -q 'swtor_set_app_identity((CFStringRef)appName)' "$work/order-control" || { echo "order-control lost the call" >&2; exit 1; }
echo "app icon and name passed, their controls fail as they must"
