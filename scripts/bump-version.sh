#!/bin/bash
# Sets CFBundleShortVersionString in Support/Info.plist and changes no other line.
# `plutil -replace` would rewrite the whole file in its own key order, so this edits the one line with sed.
# It refuses a version that is not MAJOR.MINOR.PATCH or that equals the current one, and it leaves the commit to you.
#
# usage: scripts/bump-version.sh <version>    for example scripts/bump-version.sh 0.2.4
set -euo pipefail
cd "$(dirname "$0")/.."

plist=Support/Info.plist
key=CFBundleShortVersionString

if [ $# -ne 1 ] || ! [[ $1 =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]]; then
  echo "usage: scripts/bump-version.sh <MAJOR.MINOR.PATCH>, for example 0.2.4" >&2
  exit 2
fi
version=$1

current=$(plutil -extract "$key" raw "$plist")
if [ "$version" = "$current" ]; then
  echo "error: $plist is already at $version" >&2
  exit 1
fi

if [ "$(grep -c "<key>$key</key>" "$plist")" -ne 1 ]; then
  echo "error: $plist must name $key exactly once" >&2
  exit 1
fi

# The value is the <string> line right after the key.
tmp=$(mktemp)
trap 'rm -f "$tmp"' EXIT
sed "/<key>$key<\/key>/{
n
s|<string>[^<]*</string>|<string>$version</string>|
}" "$plist" >"$tmp"

# sed exits 0 even when nothing matched, so prove the edit before it replaces the file.
changed=$(diff "$plist" "$tmp" | grep -c '^>' || true)
if [ "$changed" -ne 1 ] || [ "$(plutil -extract "$key" raw "$tmp")" != "$version" ] || ! plutil -lint -s "$tmp"; then
  echo "error: could not change only the $key line of $plist; it is left as it was" >&2
  exit 1
fi
cat "$tmp" >"$plist"

echo "$plist: $key $current -> $version"
