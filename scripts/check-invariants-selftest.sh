#!/bin/bash
# Proves that scripts/check-invariants.sh can fail: plants violations in a copy of the tree, requires each plant
# to FAIL exactly the rules it expects, and requires every rule to be expected by at least one plant.
# usage: scripts/check-invariants-selftest.sh    exit 0 when every plant behaves
set -euo pipefail
cd "$(dirname "$0")/.."

work=$(mktemp -d "${TMPDIR:-/tmp}/invariants-selftest.XXXXXX")
trap 'rm -rf "$work"' EXIT

# The working tree, not a commit, so an edit is tested before it is committed.
# Only the inputs of check-invariants.sh are copied. A rule that reads anything else fails the baseline.
mkdir -p "$work/base/scripts"
cp -R Package.swift Sources Tests "$work/base/"
cp scripts/check-invariants.sh "$work/base/scripts/"

plants=0
missed=0
covered=""
# run <name> <expected FAIL rules, one per line, empty for none> <plant command run at the tree root>
run() {
  local name=$1 expected=$2 plant=$3 dir="$work/$1" out got rc=0 want=0
  plants=$((plants + 1))
  cp -R "$work/base" "$dir"
  if ! (cd "$dir" && eval "$plant"); then
    echo "MISS  $name: the plant did not apply"
    missed=$((missed + 1))
    return
  fi
  out=$(/bin/bash "$dir/scripts/check-invariants.sh" 2>&1) || rc=$?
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
    [ -n "$got" ] || printf '%s\n' "$out" | tail -2 | sed 's/^/      last: /'
    missed=$((missed + 1))
  fi
}
append() { printf '\n%s\n' "$2" >>"$1"; }
prepend() { { printf '%s\n' "$2"; cat "$1"; } >"$1.new" && mv "$1.new" "$1"; }

R_UNCHECKED='no @unchecked anywhere'
R_CORE_IMPORT='HintCore imports nothing'
R_ROLES='AX role strings appear only in RoleTable.swift'
R_KAX='no kAX role constants, roles come from the table'
R_FLIP='the AppKit flip appears only in Geometry.swift'
R_IPC='AX IPC calls appear only in Scan.swift'
R_PROMPT='the system Accessibility prompt is called only from SettingsWindow.swift'
R_DIAG_IMPORT='Diagnostics imports only HintCore and Foundation'
R_NET='no network code: no transport API, web URL or package dependency'
APP=Sources/EverythingShortcutApp
nl='
'

run baseline "" ":"
run unchecked "$R_UNCHECKED" "append Sources/HintCore/Labels.swift 'final class Planted: @unchecked Sendable {}'"
run core-import "$R_CORE_IMPORT" "prepend Sources/HintCore/Labels.swift 'import Foundation'"
run core-public-import "$R_CORE_IMPORT" "prepend Sources/HintCore/Labels.swift 'public import Foundation'"
run core-spi-import "$R_CORE_IMPORT" "prepend Sources/HintCore/Labels.swift '@_spi(X) internal import Foundation'"
run role-from-table "$R_ROLES" "append $APP/Overlay.swift 'let plantedRole = \"AXButton\"'"
run role-not-in-table "$R_ROLES" "append $APP/Overlay.swift 'let plantedRole = \"AXTabGroup\"'"
run role-in-comment-only "" "append $APP/Overlay.swift '// \"AXTabGroup\" in a comment is fine'"
run kax-constant "$R_KAX" "append $APP/Overlay.swift 'let plantedRole = kAXButtonRole'"
run flip "$R_FLIP" "append $APP/Overlay.swift 'let plantedY = frame.origin.y - (rect.y + rect.height)'"
run ax-ipc "$R_IPC" "append $APP/Overlay.swift 'let plantedError = AXUIElementPerformAction(element, \"AXPress\" as CFString)'"
run prompt "$R_PROMPT" "append $APP/AppDelegate.swift 'let plantedTrust = AXIsProcessTrustedWithOptions(nil)'"
run diag-import "$R_DIAG_IMPORT" "prepend Sources/Diagnostics/DiagnosticsSink.swift 'import AppKit'"
run diag-public-import "$R_DIAG_IMPORT" "prepend Sources/Diagnostics/DiagnosticsSink.swift 'public import AppKit'"
run diag-public-foundation "" "prepend Sources/Diagnostics/DiagnosticsSink.swift 'public import Foundation'"
run net-urlsession "$R_NET" "append $APP/Overlay.swift 'let plantedSession = URLSession.shared'"
run net-import-network "$R_NET" "prepend $APP/Overlay.swift 'import Network'"
run net-url-literal "$R_NET" "append $APP/Overlay.swift 'let plantedURL = URL(string: \"https://example.com/ingest\")!'"
run net-package-dep "$R_NET" "sed -i '' 's|^    platforms: \[.macOS(.v15)\],|&\\$nl    dependencies: [.package(url: \"https://github.com/getsentry/sentry-cocoa\", from: \"8.0.0\")],|' Package.swift && grep -q '\.package(url:' Package.swift"
run missing-hintcore "$R_CORE_IMPORT$nl$R_ROLES$nl$R_FLIP" "mv Sources/HintCore Sources/Core"
run missing-scan "$R_IPC" "rm $APP/Scan.swift"
run missing-diagnostics "$R_DIAG_IMPORT" "rm -r Sources/Diagnostics"

# A rule that no plant expects could never fail here, and the baseline would not notice.
unplanted=0
while IFS= read -r rule; do
  if ! printf '%s' "$covered" | grep -qxF "$rule"; then
    echo "MISS  no plant expects the rule: $rule"
    unplanted=$((unplanted + 1))
  fi
done < <(sed -n 's/^check "\([^"]*\)".*/\1/p' scripts/check-invariants.sh)

echo "$plants plants, $missed missed, $unplanted rules without a plant"
[ "$missed" = 0 ] && [ "$unplanted" = 0 ]
