# The installed 0.1.18.1 wrapper reads the first short version even on macOS 26.
NR == FNR { legacy = legacy $0 ORS; next }
/^[[:space:]]*<item>$/ { count++; printf "%s", legacy }
count == 1 { sub(/<sparkle:minimumSystemVersion>26\.0</, "<sparkle:minimumSystemVersion>27.0<") }
{ print }
END { if (count != 1) exit 1 }
