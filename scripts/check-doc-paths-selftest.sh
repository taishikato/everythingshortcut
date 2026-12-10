#!/bin/bash
# Proves that scripts/check-doc-paths.sh can fail: plants uncommitted breaks in a scratch repo built from the
# tracked files, requires each plant to FAIL exactly the rules it expects, and requires every rule to be expected by a plant.
# Plants never spell a stale path or an untracked folder, because this file is scanned too.
# usage: scripts/check-doc-paths-selftest.sh    exit 0 when every plant behaves
set -euo pipefail
cd "$(dirname "$0")/.."

work=$(mktemp -d "${TMPDIR:-/tmp}/doc-paths-selftest.XXXXXX")
trap 'rm -rf "$work"' EXIT

# The working tree, not a commit, so an edit is tested before it is committed.
mkdir "$work/base"
git ls-files -z | while IFS= read -r -d '' f; do
  [ -e "$f" ] || continue
  mkdir -p "$work/base/$(dirname "$f")"
  cp "$f" "$work/base/$f"
done
git -C "$work/base" init -q
git -C "$work/base" add -A

plants=0
missed=0
covered=""
# run <name> <expected FAIL rules, one per line, empty for none> <plant command run at the scratch repo root>
run() {
  local name=$1 expected=$2 plant=$3 dir="$work/$1" out got rc=0 want=0
  plants=$((plants + 1))
  cp -R "$work/base" "$dir"
  if ! (cd "$dir" && eval "$plant"); then
    echo "MISS  $name: the plant did not apply"
    missed=$((missed + 1))
    return
  fi
  out=$(scripts/check-doc-paths.sh "$dir" 2>&1) || rc=$?
  got=$(printf '%s\n' "$out" | sed -n 's/^FAIL: //p' | sort)
  expected=$(printf '%s' "$expected" | sed '/^$/d' | sort)
  [ -z "$expected" ] || want=1
  covered+="$expected$nl"
  if [ "$got" = "$expected" ] && [ "$rc" = "$want" ]; then
    echo "pass  $name (exit $rc)"
  else
    echo "MISS  $name"
    echo "      expected: $(printf '%s' "$expected" | paste -sd '|' -)"
    echo "      got:      $(printf '%s' "$got" | paste -sd '|' -) (exit $rc)"
    printf '%s\n' "$out" | tail -2 | sed 's/^/      last: /'
    missed=$((missed + 1))
  fi
}
append() { printf '\n%s\n' "$2" >>"$1"; }
# Renames bump-version.sh where a file names it, so the file names a script that does not exist.
stale() { sed -i '' 's|bump-version\.sh|bump.sh|' "$1" && grep -q '/bump\.sh' "$1"; }

R_PATHS='tracked files name only tracked repo paths'
R_FOLDERS='no tracked file names a folder that stays untracked'
# The folder names are built here so that this file never spells them as paths.
design_notes=docs
plan_notes=plans
nl='
'

run baseline "" ":"
run edited-reference "$R_PATHS" "stale AGENTS.md"
run deleted-file "$R_PATHS" "rm scripts/bump-version.sh"
run untracked-file "" "cp AGENTS.md NOTES.md && stale NOTES.md"
run staged-file "$R_PATHS" "cp AGENTS.md NOTES.md && stale NOTES.md && git add NOTES.md"
run allowlist-is-per-file "$R_PATHS" "cp CONTRIBUTING.md NOTES.md && git add NOTES.md"
run other-repo-path "" "append README.md 'See ../everything-shortcut-diagnostics/scripts/release-hook.sh.'"
run design-folder "$R_FOLDERS" "append README.md 'See $design_notes/design.md.'"
run plans-folder "$R_FOLDERS" "append Sources/HintCore/Labels.swift '// See ./$plan_notes/README.md.'"

# A rule that no plant expects could never fail here, and the baseline would not notice.
unplanted=0
while IFS= read -r rule; do
  if ! printf '%s' "$covered" | grep -qxF "$rule"; then
    echo "MISS  no plant expects the rule: $rule"
    unplanted=$((unplanted + 1))
  fi
done < <(sed -n 's/^report "\([^"]*\)".*/\1/p' scripts/check-doc-paths.sh)

echo "$plants plants, $missed missed, $unplanted rules without a plant"
[ "$missed" = 0 ] && [ "$unplanted" = 0 ]
