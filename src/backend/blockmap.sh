#!/bin/bash
set -eu
umask 077
som="$HOME/Library/Application Support/SWTOR on Mac"
logs="$HOME/Library/Logs/SWTOR on Mac"
dir=$logs/blockmap

[ ! -L "$som/diag-blockmap" ] && [ -f "$som/diag-blockmap" ] || exit 1
[ ! -L "$HOME/Library/Logs" ] && [ ! -L "$logs" ] && [ -d "$logs" ] && [ -O "$logs" ] && [ -w "$logs" ] && [ -x "$logs" ] || exit 1
mode=$(stat -f %Lp "$logs")
case "$mode" in [37][0145][0145]) ;; *) exit 1 ;; esac
[ ! -L "$dir" ] || exit 1
if [ "$1" = prepare ] && [ ! -e "$dir" ]; then
  mkdir -m 700 "$dir"
fi
[ -d "$dir" ] && [ -O "$dir" ] && [ -r "$dir" ] && [ -w "$dir" ] && [ -x "$dir" ] || exit 1
mode=$(stat -f %Lp "$dir")
[ "$mode" = 700 ] || exit 1
unsafe=$(find "$dir" -mindepth 1 -prune \( ! -type f -o ! -links 1 \) -print)
[ -z "$unsafe" ]
