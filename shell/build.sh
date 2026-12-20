#!/bin/bash
# Build Plutus.app, the window for the native Wealthfolio (Gaia RFC-006 §14; spec docs/specs/g6-07-plutus-app.md §5).
#
# Usage:
#   shell/build.sh                      the package's: Plutus.app into ../target/Plutus.app (gaia pack's second
#                                       build step; [package].files takes it from there)
#   shell/build.sh --dev <port> <dir>   only for the manual checklist (spec §8): a copy of the source with 8080
#                                       replaced by <port>, named "Plutus Dev", id local.gaia.Plutus.dev, into <dir>;
#                                       never into ../target, never packed
#
# Only the system's and the Xcode command line tools' programs (swift, sips, iconutil, codesign, plutil, otool,
# ditto); no network, nothing installed. Exit 0 only when every check of step 5 passed.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
pkg=$(cd "$here/.." && pwd)
say() { printf 'shell/build.sh: %s\n' "$*"; }
fail() { printf 'shell/build.sh: %s\n' "$*" >&2; exit 1; }
T0=$(date +%s)

NAME=Plutus
ID=local.gaia.Plutus
SRC=$here
OUT="$pkg/target/Plutus.app"
DEV_PORT=""
if [ "${1:-}" = "--dev" ]; then
  [ $# -eq 3 ] || fail "usage: shell/build.sh --dev <port> <output directory>"
  DEV_PORT=$2
  case "$DEV_PORT" in ''|*[!0-9]*) fail "--dev: the port must be a number" ;; esac
  [ "$DEV_PORT" != 8080 ] || fail "--dev: 8080 is the real Wealthfolio; give the temporary server's port"
  mkdir -p "$3"
  dev_out=$(cd "$3" && pwd -P)
  case "$dev_out/" in "$(cd "$pkg" && pwd -P)/target/"*) fail "--dev: not into target/ (that is what gets packed)" ;; esac
  NAME="Plutus Dev"
  ID=local.gaia.Plutus.dev
  # Never packed: always ad hoc (spec G8-10 §7).
  unset GAIA_SIGN_IDENTITY GAIA_SIGN_TEAM
  OUT="$dev_out/Plutus Dev.app"
elif [ $# -ne 0 ]; then
  fail "usage: shell/build.sh [--dev <port> <output directory>]"
fi

# key = "value" from upstream.toml (as build.sh does).
up() {
  /usr/bin/sed -n "s/^$1[[:space:]]*=[[:space:]]*\"\\([^\"]*\\)\".*/\\1/p" "$pkg/upstream.toml" | /usr/bin/head -n 1
}
VERSION=$(up version)
COMMIT=$(up commit)
REPO=$(up repo)
[ -n "$VERSION" ] && [ -n "$COMMIT" ] && [ -n "$REPO" ] || fail "upstream.toml must have version, commit and repo"
BUILD=$(/usr/bin/git -C "$here" rev-parse --short HEAD 2>/dev/null || echo 0)

WORK=$(/usr/bin/mktemp -d "${TMPDIR:-/tmp}/plutus-build.XXXXXX")
trap 'rm -rf "$WORK"' EXIT

if [ -n "$DEV_PORT" ]; then
  # A copy of the source; only the port changes (the package's Site.swift is never edited).
  /usr/bin/ditto "$here/Package.swift" "$WORK/src/Package.swift"
  /usr/bin/ditto "$here/Sources" "$WORK/src/Sources"
  /usr/bin/ditto "$here/Tests" "$WORK/src/Tests"
  /usr/bin/sed -i '' "s/127\\.0\\.0\\.1:8080/127.0.0.1:$DEV_PORT/g; s/port = 8080/port = $DEV_PORT/" \
    "$WORK/src/Sources/PlutusCore/Site.swift"
  grep -q "port = $DEV_PORT" "$WORK/src/Sources/PlutusCore/Site.swift" || fail "--dev: could not change the port"
  # RFC-007 (spec g7-03 §4): the dev copy looks for Hermes at <dir>/hermes, not ~/.gaia/bin/hermes, and cleans
  # into ~/Library/Caches/Plutus Dev/hermes, so the manual checks never touch what the real Plutus uses.
  /usr/bin/sed -i '' -e "s|home.appendingPathComponent(\".gaia/bin/hermes\")|URL(fileURLWithPath: \"$dev_out/hermes\")|" \
    -e 's|"Library/Caches/Plutus/hermes"|"Library/Caches/Plutus Dev/hermes"|' "$WORK/src/Sources/PlutusCore/Clean.swift"
  grep -q "\"$dev_out/hermes\"" "$WORK/src/Sources/PlutusCore/Clean.swift" &&
    grep -q '"Library/Caches/Plutus Dev/hermes"' "$WORK/src/Sources/PlutusCore/Clean.swift" ||
    fail "--dev: could not change where Hermes and its temporary directories are"
  SRC="$WORK/src"
  say "dev build for 127.0.0.1:$DEV_PORT"
fi

# ---- 2. compile ----
say "Plutus for Wealthfolio $VERSION ($COMMIT), build $BUILD"
# SwiftPM's build directory is kept out of shell/ (in the ignored target/): it holds symbolic links, and gaia pack
# lists everything under shell/ (source/shell) and asks git about each path, which git refuses beyond a link.
if [ -e "$here/.build" ]; then
  fail "shell/.build exists (left by a plain swift build or swift test); gaia pack cannot list it. Delete it, and use --scratch-path ../target/shell-build next time"
fi
SCRATCH="$pkg/target/shell-build"
[ -n "$DEV_PORT" ] && SCRATCH="$WORK/.build"
/usr/bin/swift build -c release --arch arm64 --package-path "$SRC" --scratch-path "$SCRATCH" --product Plutus \
  > "$WORK/swift-build.log" 2>&1 || { tail -n 40 "$WORK/swift-build.log" >&2; fail "swift build failed"; }
BIN=$(/usr/bin/swift build -c release --arch arm64 --package-path "$SRC" --scratch-path "$SCRATCH" --show-bin-path)/Plutus
[ -x "$BIN" ] || fail "no Plutus program at $BIN"

# ---- 3. lay out the bundle ----
APP="$WORK/$NAME.app"
C="$APP/Contents"
mkdir -p "$C/MacOS" "$C/Resources/en.lproj" "$C/Resources/zh-Hans.lproj"
cp "$BIN" "$C/MacOS/Plutus"
chmod 755 "$C/MacOS/Plutus"
/usr/bin/sed -e "s|@BUILD@|$BUILD|g" -e "s|@NAME@|$NAME|g" -e "s|@ID@|$ID|g" "$here/Info.plist.in" > "$C/Info.plist"
printf 'APPL????' > "$C/PkgInfo"
cp "$pkg/upstream.toml" "$C/Resources/upstream.toml"
# The icon: one 1024 PNG to the ten sizes of an .iconset, then .icns (spec §0.3).
SET="$WORK/Plutus.iconset"
mkdir -p "$SET"
PNG="$here/icon/plutus-1024.png"
for s in 16 32 128 256 512; do
  /usr/bin/sips -z $s $s "$PNG" --out "$SET/icon_${s}x${s}.png" >/dev/null
  /usr/bin/sips -z $((s * 2)) $((s * 2)) "$PNG" --out "$SET/icon_${s}x${s}@2x.png" >/dev/null
done
/usr/bin/iconutil -c icns "$SET" -o "$C/Resources/Plutus.icns"
chmod -R u=rwX,go=rX "$APP"

# ---- 4. sign: hardened runtime, no sandbox (spec §3.10). With GAIA_SIGN_IDENTITY (gaia pack, Gaia RFC-008 G8-10)
# a Developer ID signature with a secure timestamp, else ad hoc; shell/sign-app.sh also checks it (B6's signature
# half). ----
/bin/bash "$here/sign-app.sh" "$APP" "$here/Plutus.entitlements" "$ID" 2> "$WORK/codesign.log" ||
  { cat "$WORK/codesign.log" >&2; fail "signing failed"; }

# ---- 5. checks (B1-B6) ----
bad=0
check() { if eval "$2"; then say "check $1 ok"; else printf 'shell/build.sh: check %s FAILED\n' "$1" >&2; bad=1; fi; }
plist() { /usr/libexec/PlistBuddy -c "Print :$1" "$C/Info.plist" 2>/dev/null; }
check "B1 no symbolic links (gaia pack follows them)" '[ -z "$(/usr/bin/find "$APP" -type l)" ]'
check "B2 Info.plist" '/usr/bin/plutil -lint -s "$C/Info.plist" && [ "$(plist CFBundleIdentifier)" = "$ID" ] && [ "$(plist CFBundleName)" = "$NAME" ] && [ "$(plist CFBundleVersion)" = "$BUILD" ]'
check "B3 upstream.toml as in the repository" '/usr/bin/cmp -s "$pkg/upstream.toml" "$C/Resources/upstream.toml"'
about=$("$C/MacOS/Plutus" --print-about en || true)
check "B4 About from upstream.toml" 'case "$about" in *"Forked from Wealthfolio"*"$VERSION"*"${COMMIT:0:12}"*"AGPL-3.0"*"github.com/junpang10/plutus"*"Teymz Inc."*) true ;; *) false ;; esac'
others=$(/usr/bin/otool -L "$C/MacOS/Plutus" | /usr/bin/tail -n +2 | /usr/bin/awk '{print $1}' | grep -v -e '^/usr/lib/' -e '^/System/' || true)
check "B5 links only /usr/lib and /System" '[ -z "$others" ]'
# --verbose=2: plain -dv prints no Authority= lines.
sig=$(/usr/bin/codesign -dv --verbose=2 "$APP" 2>&1 || true)
# Developer ID when gaia pack gave an identity (G8-10), else ad hoc.
sig_kind() {
  if [ -n "${GAIA_SIGN_IDENTITY:-}" ]; then
    case "$sig" in *"Authority=Developer ID Application: "*) return 0 ;; esac
  else
    case "$sig" in *"Signature=adhoc"*) return 0 ;; esac
  fi
  return 1
}
check "B6 icon and signature" '[ -s "$C/Resources/Plutus.icns" ] && sig_kind && case "$sig" in *flags=*runtime*) true ;; *) false ;; esac'
[ "$bad" -eq 0 ] || fail "checks failed; nothing handed over"

# ---- 6. hand over ----
rm -rf "$OUT"
mkdir -p "$(dirname "$OUT")"
/usr/bin/ditto "$APP" "$OUT"
/usr/bin/codesign --verify --strict "$OUT" || fail "the copy at $OUT does not verify"
say "done in $(( $(date +%s) - T0 )) s: $OUT ($(/usr/bin/du -sk "$OUT" | /usr/bin/awk '{print $1}') KB)"
