#!/bin/bash
# Fails when a tracked file names a Sources/, Tests/, scripts/ or Support/ path that is not tracked,
# or names docs/ or plans/, which stay out of the repo.
# Only tracked files are read, so an untracked docs/ or plans/ in a checkout is neither scanned nor counted as present.
#
# usage: scripts/check-doc-paths.sh [repo] [rev] [layout-rev]    exit 0 when every rule holds
#   no rev:  the working tree, so uncommitted edits count. Tracked means in the index and on disk.
#   rev:     the files of that commit, against the paths tracked at layout-rev (default rev).
#            A later layout asks what an old text would leave dangling after a file move.
set -euo pipefail
repo=${1:-$(dirname "$0")/..}
rev=${2:-}
layout=${3:-$rev}
# Excluded from the scan: it names the allowlisted paths and the folders.
self=scripts/check-doc-paths.sh
# Each line: a file, a path it names in the private package that builds the download, and why that is fine.
allowed='
CONTRIBUTING.md scripts/release-hook.sh  tells a maintainer that the private package runs its own release hook
scripts/release.sh scripts/release-hook.sh  runs that hook from the private package checkout, never from this repo
'

if [ -n "$rev" ]; then
  tracked=$(git -C "$repo" ls-tree -r --name-only "$layout")
else
  # A tracked file deleted on disk counts as missing, as it would after git commit -a.
  tracked=$(git -C "$repo" ls-files | grep -vxF -f <(git -C "$repo" ls-files --deleted) || true)
fi
files=(-- '*.md' '*.sh' '*.swift' '*.yml' ":(exclude)$self")

# Prints path:line:match for each match of the pattern.
hits() {
  if [ -n "$rev" ]; then
    { git -C "$repo" grep -I -n -o -E "$1" "$rev" "${files[@]}" || [ $? = 1 ]; } | sed "s/^[^:]*://"
  else
    git -C "$repo" grep -I -n -o -E "$1" "${files[@]}" || [ $? = 1 ]
  fi
}

# A token starts after a non-path character, so ../other-repo/scripts/x and $VAR/scripts/x do not count.
# Keeps tokens that are not a tracked file, not a tracked directory, and not allowed for that file.
dangling=$(hits '(^|[^A-Za-z0-9_./$-])(Sources|Tests|scripts|Support)/[A-Za-z0-9_./-]*' \
  | ALLOWED=$allowed awk '
    BEGIN { n = split(ENVIRON["ALLOWED"], lines, "\n"); for (i = 1; i <= n; i++) if (split(lines[i], w, " ") >= 2) ok[w[1] " " w[2]] = 1 }
    FNR == NR { f[$0] = 1; p = $0; while (sub(/\/[^\/]*$/, "", p)) d[p] = 1; next }
    {
      path = $0; sub(/:.*/, "", path)
      line = $0; sub(/^[^:]*:/, "", line); sub(/:.*/, "", line)
      tok = $0; sub(/^[^:]*:[^:]*:/, "", tok); sub(/^[^A-Za-z]/, "", tok); sub(/[.\/]+$/, "", tok)
      if (!(tok in f) && !(tok in d) && !((path " " tok) in ok)) print path ":" line "  " tok
    }' <(printf '%s\n' "$tracked") -)

mentions=$(hits '(^|[^A-Za-z0-9_./-])(\./|\.\./)*(docs|plans)/[A-Za-z0-9_./-]*' \
  | sed -E 's/^([^:]*:[0-9]+):[^A-Za-z.]?(.*)$/\1  \2/')

status=0
report() {
  if [ -n "$2" ]; then
    echo "FAIL: $1"
    printf '%s\n' "$2" | awk '!seen[$0]++ { print "  " $0 }'
    status=1
  else
    echo "ok: $1"
  fi
}
report "tracked files name only tracked repo paths" "$dangling"
report "no tracked file names a folder that stays untracked" "$mentions"
exit $status
