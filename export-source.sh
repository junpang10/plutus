#!/bin/bash
# Copy Plutus's corresponding source into the public repository plutus, or
# check that it is there (Gaia RFC-013 §3, §4; spec
# docs/specs/g13-export-and-update-check.md).
#
# Usage: export-source.sh [--check] [<plutus repository directory>]
#   The directory defaults to $PLUTUS_REPO, else ~/Code/plutus.
#
# This package (packages/wealthfolio in Gaia) is the original; plutus holds
# an exported copy. Only what is committed here counts (git show HEAD:...),
# never the working tree.
#
# Without --check: copies the files of LIST and every tracked file under
# shell/ and patches/ into the plutus working tree, removes tracked files
# under its shell/ and patches/ that are no longer here, replaces wealthfolio/ with the full tree of the
# upstream commit pinned in upstream.toml (from the build directory's clone
# when it is there, else a shallow clone of the tag into a temporary
# directory), checks that tree hash in the plutus index, copies
# wealthfolio/LICENSE to LICENSE. Commits nothing, pushes nothing.
#
# --check: changes nothing. Fails with source_not_published, exit 1, unless
# plutus's HEAD has the same files (and shell/, patches/) as this package's HEAD, the
# pinned upstream tree under wealthfolio/, the same version and commit in
# upstream.toml, a clean working tree, and HEAD equal to the locally known
# origin/main (no network). gaia-service.toml runs it as the first
# [deploy].steps entry.
#
# Only the system's programs and git.
set -euo pipefail
export PATH="/usr/bin:/bin:/usr/sbin:/sbin:${PATH:-}"

here=$(cd "$(dirname "$0")" && pwd)
say() { printf 'export-source.sh: %s\n' "$*"; }
fail() { printf 'export-source.sh: %s\n' "$*" >&2; exit 1; }

# The one list of what goes to plutus besides shell/, patches/ and wealthfolio/
# (RFC-013 §3, §11.3). Not gaia-service.toml, not target/.
LIST=".gitignore NOTICE.md brand.sh build.sh upstream.toml wf-env.txt export-source.sh"
# Directories whose tracked files all go: shell/ must be there; patches/ may
# be absent (an unmodified build), and then plutus must not have one either.
DIRS="shell patches"
ORIGIN_SUFFIX="junpang10/plutus.git"

CHECK=0
if [ "${1:-}" = "--check" ]; then
  CHECK=1
  shift
fi
[ $# -le 1 ] || fail "usage: export-source.sh [--check] [<plutus repository directory>]"
T=${1:-${PLUTUS_REPO:-$HOME/Code/plutus}}

GIT=$(command -v git || true)
[ -n "$GIT" ] || fail "git is not found"
g() { "$GIT" -C "$here" "$@"; }
t() { "$GIT" -C "$T" "$@"; }

# This side: a git repository with a commit.
g rev-parse --verify -q HEAD >/dev/null ||
  fail "$here is not in a git repository with a commit; run it from Gaia's packages/wealthfolio"

# key = "value" from this side's committed upstream.toml.
UP_TEXT=$(g show HEAD:./upstream.toml) || fail "upstream.toml is not committed in $here"
up() {
  printf '%s\n' "$UP_TEXT" | /usr/bin/sed -n "s/^$1[[:space:]]*=[[:space:]]*\"\\([^\"]*\\)\".*/\\1/p" | /usr/bin/head -n 1
}
VERSION=$(up version)
COMMIT=$(up commit)
REPO=$(up repo)
[ -n "$VERSION" ] && [ -n "$COMMIT" ] && [ -n "$REPO" ] ||
  fail "upstream.toml must have version, commit and repo"
BUILD_SRC="${GAIA_WF_BUILD:-$HOME/.gaia/build/wealthfolio}/$VERSION/src"

# "mode hash" of a committed path on this side, or empty.
here_entry() { g ls-tree HEAD "./$1" | /usr/bin/awk -F '\t' '{split($1, a, " "); print a[1], a[3]}'; }
there_entry() { t ls-tree HEAD -- "$1" 2>/dev/null | /usr/bin/awk -F '\t' '{split($1, a, " "); print a[1], a[3]}'; }

# The pinned commit's tree hash from the build directory's clone, or empty.
tree_from_build() {
  [ -d "$BUILD_SRC/.git" ] || return 0
  "$GIT" -C "$BUILD_SRC" rev-parse -q --verify "$COMMIT^{tree}" 2>/dev/null || true
}

is_plutus() {
  [ -d "$T" ] || return 1
  [ "$(t rev-parse --is-inside-work-tree 2>/dev/null || true)" = true ] || return 1
  [ "$(cd "$T" && pwd -P)" = "$(cd "$(t rev-parse --show-toplevel)" && pwd -P)" ] || return 1
  case "$(t remote get-url origin 2>/dev/null || true)" in
    *"$ORIGIN_SUFFIX") return 0 ;;
  esac
  return 1
}

# ---------------------------------------------------------------- --check
if [ "$CHECK" -eq 1 ]; then
  # git status must not even refresh the index.
  export GIT_OPTIONAL_LOCKS=0
  not_published() {
    printf 'export-source.sh: source_not_published: %s\n' "$*" >&2
    printf 'export-source.sh: to fix: run packages/wealthfolio/export-source.sh, then commit in %s and git push origin main\n' "$T" >&2
    exit 1
  }
  # 1. the repository
  is_plutus || not_published "$T is not the plutus repository (a git repository whose origin ends in $ORIGIN_SUFFIX)"
  t rev-parse -q --verify HEAD >/dev/null || not_published "$T has no commit"
  # 4. upstream.toml's version and commit
  there_up=$(t show HEAD:upstream.toml 2>/dev/null || true)
  tv=$(printf '%s\n' "$there_up" | /usr/bin/sed -n 's/^version[[:space:]]*=[[:space:]]*"\([^"]*\)".*/\1/p' | /usr/bin/head -n 1)
  tc=$(printf '%s\n' "$there_up" | /usr/bin/sed -n 's/^commit[[:space:]]*=[[:space:]]*"\([^"]*\)".*/\1/p' | /usr/bin/head -n 1)
  [ "$tv" = "$VERSION" ] && [ "$tc" = "$COMMIT" ] ||
    not_published "upstream.toml in $T HEAD pins ${tv:-nothing} (${tc:-no commit}), this package pins $VERSION ($COMMIT)"
  # 2. the files and shell/
  for f in $LIST; do
    mine=$(here_entry "$f")
    [ -n "$mine" ] || fail "$f is not committed in $here"
    [ "$(there_entry "$f")" = "$mine" ] || not_published "$f in $T HEAD differs from this package's HEAD"
  done
  for d in $DIRS; do
    mine=$(g rev-parse -q --verify "HEAD:./$d" || true)
    [ -n "$mine" ] || [ "$d" != shell ] || fail "shell/ is not committed in $here"
    [ "$(t rev-parse -q --verify "HEAD:$d" 2>/dev/null || true)" = "$mine" ] ||
      not_published "$d/ in $T HEAD differs from this package's HEAD (a file added, removed or changed)"
  done
  # 3. wealthfolio/ is the pinned upstream tree
  want=$(tree_from_build)
  if [ -z "$want" ]; then
    msg=$(t log -1 --format=%B HEAD -- wealthfolio 2>/dev/null || true)
    mc=$(printf '%s\n' "$msg" | /usr/bin/sed -n 's/.*upstream commit \([0-9a-f]\{40\}\).*/\1/p' | /usr/bin/head -n 1)
    mt=$(printf '%s\n' "$msg" | /usr/bin/sed -n 's/.*tree \([0-9a-f]\{40\}\).*/\1/p' | /usr/bin/head -n 1)
    [ -n "$mt" ] && [ -n "$mc" ] ||
      not_published "cannot tell the pinned upstream tree: no clone in $BUILD_SRC, and the last commit of wealthfolio/ in $T does not record \"upstream commit <hash>\" and \"tree <hash>\""
    [ "$mc" = "$COMMIT" ] ||
      not_published "the last commit of wealthfolio/ in $T records upstream commit $mc, this package pins $COMMIT"
    want=$mt
  fi
  got=$(t rev-parse -q --verify HEAD:wealthfolio 2>/dev/null || true)
  [ "$got" = "$want" ] ||
    not_published "wealthfolio/ in $T HEAD is tree ${got:-missing}, the pinned upstream $VERSION is tree $want"
  # 5. clean working tree
  dirty=$(t status --porcelain --untracked-files=all)
  [ -z "$dirty" ] ||
    not_published "$T has uncommitted changes or untracked files: $(printf '%s' "$dirty" | /usr/bin/head -n 3 | tr '\n' ' ')"
  # 6. pushed (as far as this Mac knows; no network)
  head=$(t rev-parse HEAD)
  om=$(t rev-parse -q --verify refs/remotes/origin/main 2>/dev/null || true)
  [ "$head" = "$om" ] ||
    not_published "$T HEAD ($head) is not origin/main (${om:-unknown}): not pushed, or not on main"
  say "ok: $T HEAD ${head:0:12} has this package's source and upstream $VERSION (tree ${want:0:12})"
  exit 0
fi

# ---------------------------------------------------------------- export
is_plutus || fail "$T is not the plutus repository (a git repository whose origin ends in $ORIGIN_SUFFIX); clone git@github.com:junpang10/plutus.git there, or give its directory"
say "from $here (HEAD $(g rev-parse --short HEAD)) to $T"

# Writes the blob of a committed path here to $T/<dest> with its mode.
put() { # <mode> <blob> <dest>
  local mode=$1 blob=$2 dest="$T/$3"
  mkdir -p "$(dirname "$dest")"
  rm -f "$dest"
  case "$mode" in
    120000) ln -s "$(g cat-file blob "$blob")" "$dest" ;;
    100755) g cat-file blob "$blob" > "$dest"; chmod 755 "$dest" ;;
    100644) g cat-file blob "$blob" > "$dest"; chmod 644 "$dest" ;;
    *) fail "$3: unexpected mode $mode" ;;
  esac
}

for f in $LIST; do
  e=$(here_entry "$f")
  [ -n "$e" ] || fail "$f is not committed in $here"
  put ${e% *} ${e#* } "$f"
done

# shell/ and patches/: every tracked file here; tracked files there that are gone here are removed.
for d in $DIRS; do
  if g rev-parse -q --verify "HEAD:./$d" >/dev/null; then
    want_list=$(g ls-tree -r --full-tree "HEAD:./$d" | /usr/bin/awk -F '\t' '{print $2}')
  else
    want_list=""
  fi
  [ -n "$want_list" ] || [ "$d" != shell ] || fail "shell/ is not committed in $here"
  if [ -n "$want_list" ]; then
    g ls-tree -r --full-tree "HEAD:./$d" | while IFS=$'\t' read -r meta path; do
      set -- $meta
      [ "$2" = blob ] || fail "$d/$path: not a file ($2)"
      put "$1" "$3" "$d/$path"
    done
  fi
  t ls-files -z -- "$d" | while IFS= read -r -d '' p; do
    rel=${p#"$d"/}
    if ! printf '%s\n' "$want_list" | /usr/bin/grep -qxF -- "$rel"; then
      say "removing $p (no longer in this package)"
      t rm -q -f -- "$p"
    fi
  done
done

# wealthfolio/: the pinned upstream tree.
SRC_REPO=""
if [ -d "$BUILD_SRC/.git" ]; then
  h=$("$GIT" -C "$BUILD_SRC" rev-parse HEAD 2>/dev/null || true)
  [ "$h" = "$COMMIT" ] ||
    fail "the build directory's clone $BUILD_SRC is at ${h:-nothing}, upstream.toml pins $COMMIT; run build.sh first (or delete that clone)"
  # Its working tree may carry build.sh's patches (G13-05): only the pinned
  # commit's objects are read (its tree, never the working tree), so
  # wealthfolio/ is always the unmodified upstream tree.
  SRC_REPO=$BUILD_SRC
  say "upstream source from $BUILD_SRC"
else
  TMPC=$(/usr/bin/mktemp -d "${TMPDIR:-/tmp}/plutus-upstream.XXXXXX")
  trap 'rm -rf "$TMPC"' EXIT
  say "no clone in $BUILD_SRC; cloning tag v$VERSION of $REPO"
  "$GIT" -c advice.detachedHead=false clone -q --depth 1 --branch "v$VERSION" "$REPO" "$TMPC/src" ||
    fail "cannot clone tag v$VERSION of $REPO (network?)"
  h=$("$GIT" -C "$TMPC/src" rev-parse HEAD)
  [ "$h" = "$COMMIT" ] || fail "upstream_commit_mismatch: tag v$VERSION of $REPO is $h, upstream.toml pins $COMMIT"
  SRC_REPO="$TMPC/src"
fi
TREE=$("$GIT" -C "$SRC_REPO" rev-parse "$COMMIT^{tree}")

index_tree() { t write-tree --prefix=wealthfolio/ 2>/dev/null || true; }
if [ "$(index_tree)" = "$TREE" ] && [ -z "$(t status --porcelain --untracked-files=all -- wealthfolio)" ]; then
  say "wealthfolio/ is already upstream $VERSION (tree ${TREE:0:12})"
else
  # The tree's objects go over as a pack; then the index and working tree get exactly that tree.
  "$GIT" -C "$SRC_REPO" rev-list --objects "$TREE" | "$GIT" -C "$SRC_REPO" pack-objects -q --stdout |
    t unpack-objects -q
  t rm -r -q --cached --ignore-unmatch -- wealthfolio >/dev/null
  rm -rf "$T/wealthfolio"
  t read-tree --prefix=wealthfolio/ -u "$TREE"
  say "wealthfolio/ replaced with upstream $VERSION"
fi
got=$(index_tree)
[ "$got" = "$TREE" ] || fail "wealthfolio/ in the index of $T is tree ${got:-unknown}, upstream $COMMIT is $TREE; nothing to commit, look at $T/wealthfolio"
cp "$T/wealthfolio/LICENSE" "$T/LICENSE"

say "done; nothing committed. git status in $T:"
t status --short | /usr/bin/head -n 20
say "next, after looking at the changes:"
printf '  git -C %q add -A && git -C %q commit -m "<what changed> (upstream %s, commit %s, tree %s)"\n' "$T" "$T" "$VERSION" "$COMMIT" "$TREE"
printf '  git -C %q push origin main\n' "$T"
