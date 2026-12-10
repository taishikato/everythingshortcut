#!/bin/bash
# Fails when a single-source-of-truth rule is broken.
# usage: scripts/check-invariants.sh    exit 0 when every rule holds
# scripts/check-invariants-selftest.sh plants one violation per rule in a copy of the tree and requires each to FAIL.
set -euo pipefail
cd "$(dirname "$0")/.."

fail=0
check() {
  if [ -n "$2" ]; then
    echo "FAIL: $1"
    echo "$2" | sed 's/^/  /'
    fail=1
  else
    echo "ok: $1"
  fi
}

# A rule over a path that is gone would pass on nothing, so a missing path is a hit.
need() {
  local p
  for p in "$@"; do
    [ -e "$p" ] || echo "missing: $p (renamed or deleted? update this script)"
  done
}

# grep, where exit 1 (no match) is clean and exit 2 (missing path, bad pattern) is a hit.
g() {
  local out rc=0
  out=$(grep "$@" 2>&1) || rc=$?
  if [ "$rc" -ge 2 ]; then echo "grep error: $out"; else printf '%s' "$out"; fi
}

# Hits in Sources, minus lines that are only a comment and minus the one file allowed to match.
code_hits() {
  local pattern="$1" allowed="$2"
  need Sources ${allowed:+"$allowed"}
  g -rnE "$pattern" Sources --include='*.swift' \
    | grep -vE '^[^:]+:[0-9]+:[[:space:]]*//' \
    | { if [ -n "$allowed" ]; then grep -v "^$allowed:"; else cat; fi; } \
    || true
}

# Attributes (with arguments, as in @_spi(X)) and access modifiers that may precede `import`.
mods='((@[A-Za-z_]+(\([^)]*\))?|public|package|internal|fileprivate|private)[[:space:]]+)*'
import_re="^[[:space:]]*${mods}import[[:space:]]"

check "no @unchecked anywhere" \
  "$(need Sources Tests; g -rn '@unchecked' Sources Tests --include='*.swift')"

check "HintCore imports nothing" \
  "$(need Sources/HintCore; g -rnE "$import_re" Sources/HintCore)"

# Any "AX..." literal outside the table is a role unless it is listed here as an attribute, action or option name.
# The list is not built from the table, so a role the table lacks is caught too.
roles_file=Sources/HintCore/RoleTable.swift
not_roles="AXDirection AXDirectionNext AXEnhancedUserInterface AXExtrasMenuBar AXImmediateDescendantsOnly"
not_roles+=" AXManualAccessibility AXPress AXResultsLimit AXSearchKey AXTrustedCheckOptionPrompt"
not_roles+=" AXUIElementsForSearchPredicate AXVisibleOnly"
check "AX role strings appear only in RoleTable.swift" \
  "$(code_hits '"AX[A-Za-z]+"' "$roles_file" | awk -v allowed="$not_roles" '
    BEGIN { n = split(allowed, a, /[[:space:]]+/); for (i = 1; i <= n; i++) ok["\"" a[i] "\""] = 1 }
    { s = $0; while (match(s, /"AX[A-Za-z]+"/)) { if (!(substr(s, RSTART, RLENGTH) in ok)) { print; next }; s = substr(s, RSTART + RLENGTH) } }' || echo "awk error")"
check "no kAX role constants, roles come from the table" "$(code_hits 'kAX[A-Za-z]+Role\b' "")"

check "the AppKit flip appears only in Geometry.swift" \
  "$(code_hits '[A-Za-z_.]+[[:space:]]*-[[:space:]]*\([^()]*\+[^()]*[hH]eight[[:space:]]*\)' Sources/HintCore/Geometry.swift)"

check "AX IPC calls appear only in Scan.swift" \
  "$(code_hits 'AXUIElement(Copy[A-Za-z]*|PerformAction|Set[A-Za-z]*)[[:space:]]*\(' Sources/EverythingShortcutApp/Scan.swift)"

check "the system Accessibility prompt is called only from SettingsWindow.swift" \
  "$(code_hits 'AXIsProcessTrustedWithOptions' Sources/EverythingShortcutApp/SettingsWindow.swift)"

check "Diagnostics imports only HintCore and Foundation" \
  "$(need Sources/Diagnostics; g -rnE "$import_re" Sources/Diagnostics \
    | grep -vE ":[0-9]+:[[:space:]]*${mods}import[[:space:]]+((struct|class|enum|protocol|typealias|func|var|let)[[:space:]]+)?(HintCore|Foundation)(\.[A-Za-z_]+)*[[:space:]]*$" || true)"

# CONTRIBUTING.md promises that a build from this repo sends nothing. Transport arrives as an API call, a URL or a package.
# Not covered: Data(contentsOf:) or NSWorkspace.open with a URL built at run time.
net_re='URLSession|URLRequest|NSURLConnection|NWConnection|NWListener|NWEndpoint|NWBrowser|NWPathMonitor|CFNetwork|CFStream|CFSocket|CFHost|getaddrinfo|getStreamsToHost|WebSocket|(^|[^A-Za-z_])import[[:space:]]+(Network|FoundationNetworking)([^A-Za-z_]|$)|"(https?|wss?)://'
check "no network code: no transport API, web URL or package dependency" \
  "$(code_hits "$net_re" ""; need Package.swift; g -nE '\.package[[:space:]]*\(' Package.swift | sed 's/^/Package.swift:/')"

exit $fail
