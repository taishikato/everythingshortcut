#!/bin/bash
# Builds the app bundle and signs it.
#
# debug and release write build/EverythingShortcut.app for this Mac's architecture, signed with
# ES_SIGNING_IDENTITY, else the first Apple Development identity in the keychain, else ad hoc.
# The same CFBundleIdentifier and a stable identity on every build keep the TCC Accessibility
# grant across rebuilds. Ad hoc signing resets it each time.
#
# dist writes build/dist/EverythingShortcut.app, a universal release build signed with
# ES_DIST_IDENTITY, else the first Developer ID Application identity, with the hardened runtime
# and secure timestamp that notarization needs. Its binary is stripped, and the matching dSYM goes
# to build/dist/EverythingShortcut.app.dSYM. scripts/release.sh notarizes it.
#
# release and dist stop if the binary contains the DEBUG automation hook.
#
# ES_APP_PACKAGE names a package to build the app binary from instead of this one. It must depend on
# this checkout by path and have an executable product EverythingShortcutDistribution that calls
# runEverythingShortcut(diagnostics:) with its own sink. The official download is built this way, so the
# sink and its keys stay out of this repo. Unset, the bundle is the open-source app, which sends nothing.
#
# usage: scripts/bundle.sh [debug|release|dist]    prints the bundle path on success
set -euo pipefail

MODE="${1:-debug}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

if [ -n "${ES_APP_PACKAGE:-}" ]; then
  APP_PACKAGE="$(cd "$ES_APP_PACKAGE" && pwd)"
  APP_PRODUCT=EverythingShortcutDistribution
  # A package pointing at another checkout would ship code this tree never tested.
  if ! swift package --package-path "$APP_PACKAGE" show-dependencies --format json | grep -qF "\"$ROOT\""; then
    echo "error: $APP_PACKAGE does not depend on this checkout ($ROOT) by path" >&2
    exit 1
  fi
else
  APP_PACKAGE="$ROOT"
  APP_PRODUCT=EverythingShortcut
fi

# The SHA-1 of the first valid code signing identity whose name starts with $1, or nothing.
# A hash, unlike a name, stays unambiguous when a renewed certificate shares the old one's name.
first_identity() {
  security find-identity -v -p codesigning \
    | sed -nE "s/^ *[0-9]+\) ([0-9A-F]{40}) \"$1.*\"\$/\1/p" \
    | head -n 1
}

case "$MODE" in
  debug | release)
    CONFIG="$MODE"
    ARCHS=()
    OUT="$ROOT/build"
    IDENTITY="${ES_SIGNING_IDENTITY:-$(first_identity 'Apple Development: ')}"
    if [ -z "$IDENTITY" ]; then
      IDENTITY=-
      echo "warning: no Apple Development identity, signing ad hoc; macOS asks for Accessibility again after each build" >&2
    fi
    SIGN_FLAGS=(--timestamp=none)
    ;;
  dist)
    CONFIG=release
    ARCHS=(--arch arm64 --arch x86_64)
    OUT="$ROOT/build/dist"
    IDENTITY="${ES_DIST_IDENTITY:-$(first_identity 'Developer ID Application: ')}"
    if [ -z "$IDENTITY" ]; then
      echo "error: no Developer ID Application identity in the keychain; set ES_DIST_IDENTITY to one" >&2
      exit 1
    fi
    SIGN_FLAGS=(--options runtime --timestamp)
    ;;
  *)
    echo "usage: scripts/bundle.sh [debug|release|dist]" >&2
    exit 64
    ;;
esac

APP="$OUT/EverythingShortcut.app"

# The bash 3.2 that ships with macOS treats an empty array as unbound under set -u, hence the guard.
# usage: build <package path> <swift build arguments>
build() {
  local package="$1"
  shift
  swift build --package-path "$package" -c "$CONFIG" ${ARCHS[@]+"${ARCHS[@]}"} "$@"
}

build "$APP_PACKAGE" --product "$APP_PRODUCT" >&2
build "$ROOT" --product es-dev >&2
BIN_DIR="$(build "$ROOT" --show-bin-path)"
BIN="$(build "$APP_PACKAGE" --show-bin-path)/$APP_PRODUCT"

# The DEBUG automation hook must never ship. Checked on the very binary this bundle is made from.
# The symbols go through a variable, because `nm | grep -q` under pipefail can hide a match behind SIGPIPE.
if [ "$CONFIG" = release ]; then
  SYMBOLS="$(nm -a "$BIN")"
  if grep -q AutomationServer <<<"$SYMBOLS"; then
    echo "error: the release binary contains the DEBUG automation hook (AutomationServer)" >&2
    exit 1
  fi
fi

mkdir -p "$OUT"
STAGE="$(mktemp -d "$OUT/.stage.XXXXXX")"
trap 'rm -rf "$STAGE"' EXIT

mkdir -p "$STAGE/EverythingShortcut.app/Contents/MacOS" "$STAGE/EverythingShortcut.app/Contents/Resources"
STAGED_BIN="$STAGE/EverythingShortcut.app/Contents/MacOS/EverythingShortcut"
cp "$BIN" "$STAGED_BIN"

if [ "$MODE" = dist ]; then
  # The dSYM is made first, from the unstripped binary and this build's object files, so a crash report
  # from the stripped download can still be symbolicated. It sits beside the bundle, never inside it.
  DSYM="$OUT/EverythingShortcut.app.dSYM"
  rm -rf "$DSYM"
  xcrun dsymutil "$BIN" -o "$DSYM" >&2
  # The linked binary carries a debug map with absolute build paths and every local symbol.
  xcrun strip -S -x "$STAGED_BIN" >&2
  SYMBOLS="$(nm -ap "$STAGED_BIN")"
  if grep -q ' OSO ' <<<"$SYMBOLS"; then
    echo "error: the stripped binary still carries a debug map" >&2
    exit 1
  fi
fi
cp "$ROOT/Support/Info.plist" "$STAGE/EverythingShortcut.app/Contents/Info.plist"
# The build number is the version, so CFBundleShortVersionString is the one place a release bumps.
plutil -insert CFBundleVersion -string "$(plutil -extract CFBundleShortVersionString raw "$ROOT/Support/Info.plist")" \
  "$STAGE/EverythingShortcut.app/Contents/Info.plist"
plutil -lint "$STAGE/EverythingShortcut.app/Contents/Info.plist" >&2

# es-dev draws the icon from the badge code on every build, so the bundle's icon cannot drift from the code.
"$BIN_DIR/es-dev" icon "$STAGE/AppIcon.iconset" >&2
iconutil -c icns "$STAGE/AppIcon.iconset" -o "$STAGE/EverythingShortcut.app/Contents/Resources/AppIcon.icns"

# Signing comes last, because any change to the bundle after it breaks the seal.
codesign --force "${SIGN_FLAGS[@]}" --sign "$IDENTITY" "$STAGE/EverythingShortcut.app" >&2
codesign --verify --strict "$STAGE/EverythingShortcut.app" >&2

# Swap in the finished bundle in one rename, so a failed build never leaves a half-written app.
rm -rf "$APP"
mv "$STAGE/EverythingShortcut.app" "$APP"
echo "$APP"
