#!/bin/bash
# Sign Plutus.app (Gaia RFC-008 §7.2; spec docs/specs/g8-10-signing.md §7), called by build.sh step 4.
#
# Usage: shell/sign-app.sh <app> <entitlements> <identifier>
#
# With GAIA_SIGN_IDENTITY (gaia pack sets it, and GAIA_SIGN_TEAM, from [dev].sign_identity): a Developer ID
# signature with the hardened runtime and a secure timestamp (both needed for notarization; the timestamp needs
# the network). Without it: ad hoc, as before G8-10. Then `codesign --verify --strict --deep`, and the B6 check
# of build.sh: the signature is the one asked for, with the hardened runtime.
# CODESIGN replaces /usr/bin/codesign (tests only).
set -euo pipefail
cs=${CODESIGN:-/usr/bin/codesign}
[ $# -eq 3 ] || { echo "usage: shell/sign-app.sh <app> <entitlements> <identifier>" >&2; exit 2; }
app=$1 ent=$2 id=$3
if [ -n "${GAIA_SIGN_IDENTITY:-}" ]; then
  "$cs" --force --sign "$GAIA_SIGN_IDENTITY" --options runtime --timestamp \
    --identifier "$id" --entitlements "$ent" "$app"
else
  "$cs" --force --sign - --options runtime --timestamp=none \
    --identifier "$id" --entitlements "$ent" "$app"
fi
"$cs" --verify --strict --deep "$app" || { echo "the signature does not verify" >&2; exit 1; }
# --verbose=2: plain -dv prints no Authority= lines (real codesign, 2026-11-30; the cause of the first failed
# deploy of G8-10).
sig=$("$cs" -dv --verbose=2 "$app" 2>&1 || true)
case "$sig" in *flags=*runtime*) ;; *) echo "no hardened runtime" >&2; exit 1 ;; esac
if [ -n "${GAIA_SIGN_IDENTITY:-}" ]; then
  case "$sig" in *"Authority=Developer ID Application: "*) ;; *) echo "not a Developer ID signature" >&2; exit 1 ;; esac
  if [ -n "${GAIA_SIGN_TEAM:-}" ]; then
    case "$sig" in *"TeamIdentifier=$GAIA_SIGN_TEAM"*) ;; *) echo "not team $GAIA_SIGN_TEAM" >&2; exit 1 ;; esac
  fi
  case "$sig" in *Timestamp=*) ;; *) echo "no secure timestamp" >&2; exit 1 ;; esac
  # Notarization refuses com.apple.security.get-task-allow.
  ents=$("$cs" -d --entitlements - "$app" 2>/dev/null || true)
  case "$ents" in *get-task-allow*) echo "has com.apple.security.get-task-allow" >&2; exit 1 ;; esac
else
  case "$sig" in *Signature=adhoc*) ;; *) echo "not ad hoc" >&2; exit 1 ;; esac
fi
