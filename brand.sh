#!/bin/bash
# Replace Wealthfolio's brand files in a built dist/ with Plutus's (Gaia
# RFC-006 §15.2, second layer; spec docs/specs/g6-09-brand-assets.md §2).
# The upstream source is not touched: this works on the program directory's
# copy of dist/ after the build.
#
# Usage: brand.sh <dist directory> <1024 PNG> [<directory for the generated images>]
#   build.sh runs it as: brand.sh "$APP/dist" "$here/shell/icon/plutus-1024.png" "$PKG/brand"
#
# 1. Checks, and changes nothing unless all pass (brand_unexpected): the
#    seven expected images are at the root of dist/; the root has no other
#    .png than those and the four unused upstream brand images; index.html
#    has exactly one <title>, <title>Wealthfolio</title>, and still refers
#    to /app-icon-192.png, /apple-touch-icon.png and /manifest.json;
#    manifest.json has exactly one "name": "Wealthfolio" and one
#    "short_name": "Wealthfolio".
# 2. Makes the seven images from the 1024 PNG with sips (same sizes as
#    upstream's) and checks their sizes (brand_failed).
# 3. Copies them over, sets the title and the two manifest names to Plutus,
#    deletes the five unused upstream brand files.
#    Appends rules to splash.css that keep the sidebar's logo from being
#    mirrored while the sidebar is collapsed (spec §6; checked in step 1:
#    splash.css is there without them, and a script has the sidebar's
#    collapsed classes next to its link and /logo.png).
# 4. Checks the result (brand_failed).
# Only the system's programs.
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin

say() { printf 'brand.sh: %s\n' "$*"; }
unexpected() { printf 'brand.sh: brand_unexpected: %s; nothing in dist/ was changed. Look at what upstream changed, then update brand.sh (spec g6-09-brand-assets.md §2.2)\n' "$*" >&2; exit 1; }
failed() { printf 'brand.sh: brand_failed: %s\n' "$*" >&2; exit 1; }
sha() { /usr/bin/shasum -a 256 "$1" | /usr/bin/awk '{print $1}'; }

[ $# -ge 2 ] && [ $# -le 3 ] || failed "usage: brand.sh <dist directory> <1024 PNG> [<directory for the generated images>]"
DIST=$1
PNG=$2
NAME=Plutus

# name:size of the seven images that are replaced.
SEVEN="app-icon-192.png:192 app-icon-512.png:512 app-icon-maskable-512.png:512 apple-touch-icon.png:180 logo.png:512 logo-vantage.png:1024 logo-gold.png:200"
# Upstream brand files nothing refers to (survey §2.1): deleted.
FIVE="splashscreen.png wf-vector.png wf-vector2.png button-buy-me-a-coffee.png screenshot.webp"

# The sidebar logo's classes while collapsed, and its link's (spec §6).
COLLAPSED='motion-safe:[transform:rotateY(180deg)] motion-safe:group-hover/logo:[transform:rotateY(180deg)_rotate(-90deg)]'
LINK_CLASS='group/logo block shrink-0'
MARK='/* Gaia G6-09 brand.sh: sidebar logo not mirrored while collapsed */'

[ -d "$DIST" ] || failed "$DIST is not a directory"
[ -f "$PNG" ] || failed "the source image $PNG is not there"
INDEX="$DIST/index.html"
MANIFEST="$DIST/manifest.json"

# ---- 1. check ----
missing=""
for e in $SEVEN; do
  f=${e%%:*}
  [ -f "$DIST/$f" ] || missing="$missing $f"
done
[ -z "$missing" ] || unexpected "expected at the root of dist/ but missing:$missing"

unknown=""
for p in "$DIST"/*.png; do
  [ -e "$p" ] || continue
  b=$(basename "$p")
  case " $SEVEN " in *" $b:"*) continue ;; esac
  case " $FIVE " in *" $b "*) continue ;; esac
  unknown="$unknown $b"
done
[ -z "$unknown" ] || unexpected "unknown .png at the root of dist/ (a new upstream brand image?):$unknown"

[ -f "$INDEX" ] || unexpected "no index.html in dist/"
titles=$(grep -o '<title>[^<]*</title>' "$INDEX" || true)
[ "$titles" = "<title>Wealthfolio</title>" ] ||
  unexpected "index.html must have exactly one <title>, <title>Wealthfolio</title>; it has: $(printf '%s' "${titles:-none}" | tr '\n' ' ')"
for ref in /app-icon-192.png /apple-touch-icon.png /manifest.json; do
  grep -q "href=\"$ref\"" "$INDEX" || unexpected "index.html no longer refers to $ref"
done

[ -f "$MANIFEST" ] || unexpected "no manifest.json in dist/"
for k in name short_name; do
  v=$(/usr/bin/plutil -extract "$k" raw -o - "$MANIFEST" 2>/dev/null || true)
  n=$(grep -c "^[[:space:]]*\"$k\": \"Wealthfolio\",\{0,1\}[[:space:]]*\$" "$MANIFEST" || true)
  [ "$v" = Wealthfolio ] && [ "$n" -eq 1 ] ||
    unexpected "manifest.json: $k is \"${v:-?}\" on $n matching line(s); expected \"Wealthfolio\" on one line"
done

# The sidebar's logo is mirrored while the sidebar is collapsed (upstream
# app-sidebar.tsx: rotateY(180deg)); splash.css gets rules that undo that
# for this one image (spec §6). They select it by these classes, so check
# that upstream still has them next to the sidebar's link.
CSS="$DIST/splash.css"
[ -f "$CSS" ] || unexpected "no splash.css in dist/ (the sidebar rules go there)"
! grep -qF "$MARK" "$CSS" || unexpected "splash.css already has the sidebar rules ($MARK)"
found=""
for js in "$DIST"/assets/*.js; do
  [ -f "$js" ] || continue
  grep -qF "$COLLAPSED" "$js" || continue
  if grep -qF "$LINK_CLASS" "$js" && grep -qF '/logo.png' "$js"; then found=$js; break; fi
  unexpected "$(basename "$js") has the sidebar's collapsed classes but not \"$LINK_CLASS\" and /logo.png; the sidebar rules in splash.css would not match"
done
[ -n "$found" ] || unexpected "no script in dist/assets has the sidebar's collapsed classes \"$COLLAPSED\" (did upstream change the sidebar logo?); the sidebar rules in splash.css would not match"

gone=""
for f in $FIVE; do [ -e "$DIST/$f" ] || gone="$gone $f"; done

# ---- 2. make the images ----
if [ $# -eq 3 ]; then
  OUT=$3
  rm -rf "$OUT"
  mkdir -p "$OUT"
  KEEP=1
else
  OUT=$(mktemp -d "${TMPDIR:-/tmp}/brand.XXXXXX")
  KEEP=0
fi
[ "$KEEP" -eq 1 ] || trap 'rm -rf "$OUT"' EXIT

for e in $SEVEN; do
  f=${e%%:*}; px=${e##*:}
  /usr/bin/sips -z "$px" "$px" "$PNG" --out "$OUT/$f" >/dev/null 2>&1 || failed "sips could not make $f (${px}x$px) from $PNG"
  got=$(/usr/bin/sips -g pixelWidth -g pixelHeight "$OUT/$f" 2>/dev/null | /usr/bin/awk '/pixelWidth|pixelHeight/ {print $2}' | tr '\n' 'x')
  [ "$got" = "${px}x${px}x" ] || failed "$f came out ${got%x}, not ${px}x$px"
done

# ---- 3. replace ----
for e in $SEVEN; do
  f=${e%%:*}
  cp "$OUT/$f" "$DIST/$f"
  chmod 644 "$DIST/$f"
done
/usr/bin/sed -i '' "s|<title>Wealthfolio</title>|<title>$NAME</title>|" "$INDEX"
/usr/bin/sed -i '' -E "s/^([[:space:]]*\"(name|short_name)\": )\"Wealthfolio\"/\\1\"$NAME\"/" "$MANIFEST"
for f in $FIVE; do rm -f "$DIST/$f"; done
css_before=$(sha "$CSS")
css_bytes=$(/usr/bin/stat -f %z "$CSS")
cat >> "$CSS" <<EOF_CSS

$MARK
@media (prefers-reduced-motion: no-preference) {
  a.group\\/logo > img[src="/logo.png"][class*="motion-safe:[transform:rotateY(180deg)]"] {
    transform: rotateY(0deg) !important;
  }
  a.group\\/logo:hover > img[src="/logo.png"][class*="motion-safe:[transform:rotateY(180deg)]"] {
    transform: rotateY(0deg) rotate(90deg) !important;
  }
}
EOF_CSS

# ---- 4. check the result ----
[ "$(grep -c 'Wealthfolio' "$INDEX" || true)" -eq 0 ] || failed "index.html still has Wealthfolio"
[ "$(grep -o "<title>$NAME</title>" "$INDEX" | wc -l | tr -d ' ')" -eq 1 ] || failed "index.html does not have one <title>$NAME</title>"
/usr/bin/plutil -convert json -o /dev/null "$MANIFEST" >/dev/null 2>&1 || failed "manifest.json is no longer valid JSON"
for k in name short_name; do
  v=$(/usr/bin/plutil -extract "$k" raw -o - "$MANIFEST" 2>/dev/null || true)
  [ "$v" = "$NAME" ] || failed "manifest.json: $k is \"$v\" after the change"
done
for e in $SEVEN; do
  f=${e%%:*}
  [ "$(sha "$DIST/$f")" = "$(sha "$OUT/$f")" ] || failed "$f in dist/ is not the generated one"
done
for f in $FIVE; do [ ! -e "$DIST/$f" ] || failed "$f is still there"; done
left=$(cd "$DIST" && ls -1 ./*.png 2>/dev/null | sed 's|^\./||' | LC_ALL=C sort | tr '\n' ' ')
want=$(for e in $SEVEN; do echo "${e%%:*}"; done | LC_ALL=C sort | tr '\n' ' ')
[ "$left" = "$want" ] || failed "the .png at the root of dist/ are now: $left"
[ "$(grep -cF "$MARK" "$CSS")" -eq 1 ] || failed "splash.css does not have the sidebar rules once"
[ "$(/usr/bin/head -c "$css_bytes" "$CSS" | /usr/bin/shasum -a 256 | /usr/bin/awk '{print $1}')" = "$css_before" ] ||
  failed "splash.css changed before the appended sidebar rules"

say "dist/: title and manifest name $NAME, 7 images replaced, $(echo $FIVE | wc -w | tr -d ' ') unused upstream brand files deleted${gone:+ (already not there:$gone)}, sidebar logo rules added to splash.css (classes found in $(basename "$found"))"
