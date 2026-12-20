#!/bin/bash
# Build Wealthfolio's server and web frontend for macOS arm64 from upstream
# source, lay them out as the wealthfolio package's program directory, and
# smoke-test the result (Gaia RFC-006 §5.2, §5.3, §5.5, §17 group A; spec
# docs/specs/g6-01-wealthfolio-package.md).
#
# Usage: packages/wealthfolio/build.sh
#   (gaia pack wealthfolio runs it as its build step; it can also be run by
#   hand from anywhere.)
#
# Follows upstream's Dockerfile without cross-compiling. Everything is under
# the build directory ~/.gaia/build/wealthfolio/<version>/ (GAIA_WF_BUILD
# replaces ~/.gaia/build/wealthfolio): HOME, TMPDIR, RUSTUP_HOME,
# CARGO_HOME, Node, npm and pnpm all point inside it and PATH has only its
# tools and the system directories. Nothing is installed globally. Needs
# git, curl, rustup (a copy is taken into the build directory) and Xcode's
# command line tools.
#
# The laid-out program directory is <build>/pkg/app; at the end it is
# copied (APFS clones) to target/app next to this script, which git
# ignores, and gaia-service.toml's [package].files take it from there.
#
# A stamp (the upstream commit and the digests of this script, upstream.toml
# and the patches) skips the clone, the toolchains and the compiles when it
# matches; the layout and the smoke test always run. Any failed smoke case
# fails the build. Exit 0 only when everything passed.
#
# Patches (Gaia RFC-013 §11, spec docs/specs/g13-05-about-patch.md):
# patches/*.patch next to this script, in file name order, are applied to the
# pinned source with `git apply` before anything is compiled; any that does
# not apply stops the build (patch_failed) with nothing compiled. After the
# compiles the source must differ from the pinned commit by exactly the
# patches. The files the applied patches touch are recorded in
# <build>/patched-files, so that a later run with other patches can put the
# source back to the pinned commit first (and stops on any change it does not
# recognise). No patches/ directory, or an empty one: an unmodified build.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
SYS_PATH=/usr/bin:/bin:/usr/sbin:/sbin
MIN_FREE_GB=10
T0=$(date +%s)

say() { printf 'build.sh: %s\n' "$*"; }
fail() { printf 'build.sh: %s\n' "$*" >&2; exit 1; }
sha() { /usr/bin/shasum -a 256 "$1" | /usr/bin/awk '{print $1}'; }
# key = "value" from upstream.toml.
up() {
  /usr/bin/sed -n "s/^$1[[:space:]]*=[[:space:]]*\"\\([^\"]*\\)\".*/\\1/p" "$here/upstream.toml" | /usr/bin/head -n 1
}
elapsed() { echo $(( $(date +%s) - $1 )); }

VERSION=$(up version)
COMMIT=$(up commit)
REPO=$(up repo)
NODE_SHA=$(up node_sha256)
[ -n "$VERSION" ] && [ -n "$COMMIT" ] && [ -n "$REPO" ] && [ -n "$NODE_SHA" ] ||
  fail "upstream.toml must have version, commit, repo and node_sha256"
case "$COMMIT" in
  *[!0-9a-f]*) fail "upstream.toml: commit must be 40 lowercase hexadecimal digits" ;;
esac
[ ${#COMMIT} -eq 40 ] || fail "upstream.toml: commit must be 40 lowercase hexadecimal digits"

REAL_HOME=${HOME:?HOME is not set}
ROOT=${GAIA_WF_BUILD:-$REAL_HOME/.gaia/build/wealthfolio}
B="$ROOT/$VERSION"
mkdir -p "$B"
B=$(cd "$B" && pwd -P)

# ---- disk space first ----
free_kb=$(/bin/df -Pk "$B" | /usr/bin/awk 'NR==2 {print $4}')
free_gb=$(( free_kb / 1024 / 1024 ))
if [ "$free_kb" -lt $(( MIN_FREE_GB * 1024 * 1024 )) ]; then
  fail "only ${free_gb} GB free where the build goes ($B); a cold build needs about 5 GB and this script wants at least ${MIN_FREE_GB} GB free. Free some space (or delete old build directories under $ROOT) and run it again"
fi
say "Wealthfolio $VERSION ($COMMIT), build directory $B (${free_gb} GB free)"

# The developer's tools, looked up before PATH is narrowed.
GIT=$(PATH="${PATH:-}:$SYS_PATH" command -v git || true)
CURL=$(PATH="${PATH:-}:$SYS_PATH" command -v curl || true)
RUSTUP=$(PATH="${PATH:-}:$REAL_HOME/.cargo/bin:$SYS_PATH" command -v rustup || true)
[ -n "$GIT" ] || fail "git is not found"
[ -n "$CURL" ] || fail "curl is not found"
[ -x /usr/bin/cc ] && /usr/bin/xcrun --find clang >/dev/null 2>&1 ||
  fail "Xcode's command line tools are not installed (xcode-select --install)"

# ---- the isolated environment ----
export HOME="$B/home"
export TMPDIR="$B/tmp"
export RUSTUP_HOME="$B/rustup"
export CARGO_HOME="$B/cargo"
export XDG_CONFIG_HOME="$B/home/.config"
export XDG_CACHE_HOME="$B/home/.cache"
export XDG_DATA_HOME="$B/home/.local/share"
export npm_config_prefix="$B/tools/npm"
export npm_config_cache="$B/cache/npm"
export npm_config_store_dir="$B/cache/pnpm-store"
export npm_config_update_notifier=false
export PNPM_HOME="$B/tools/pnpm-home"
export CARGO_REGISTRIES_CRATES_IO_PROTOCOL=sparse
unset RUSTC RUSTFLAGS CARGO_TARGET_DIR CARGO_BUILD_TARGET NODE_OPTIONS NODE_PATH \
  CONNECT_AUTH_URL CONNECT_AUTH_PUBLISHABLE_KEY CONNECT_API_URL CONNECT_STORAGE_ALLOWED_HOSTS
mkdir -p "$HOME" "$TMPDIR" "$RUSTUP_HOME" "$CARGO_HOME/bin" "$B/tools" "$B/cache" "$B/downloads" "$B/logs"
export PATH="$CARGO_HOME/bin:$SYS_PATH"

SRC="$B/src"
STAMP="$B/stamp"
PATCHED="$B/patched-files"

# The patches, in file name order (the glob sorts), and one digest of them all.
PATCHES=()
if [ -d "$here/patches" ]; then
  for p in "$here"/patches/*.patch; do
    [ -f "$p" ] && PATCHES+=("$p")
  done
fi
if [ ${#PATCHES[@]} -eq 0 ]; then
  PATCH_SUM=none
else
  PATCH_SUM=$(for p in "${PATCHES[@]}"; do printf '%s %s\n' "$(basename "$p")" "$(sha "$p")"; done |
    /usr/bin/shasum -a 256 | /usr/bin/awk '{print $1}')
fi
want_stamp=$(printf '%s\n%s\n%s\npatches %s\n' "$COMMIT" "$(sha "$here/build.sh")" "$(sha "$here/upstream.toml")" "$PATCH_SUM")

# Runs "$@", output to logs/<name>.log; on failure shows its tail.
logged() {
  local name=$1; shift
  local log="$B/logs/$name.log" t=$(date +%s)
  if ! "$@" >"$log" 2>&1; then
    printf 'build.sh: %s failed; the last lines of %s:\n' "$name" "$log" >&2
    /usr/bin/tail -n 40 "$log" >&2
    exit 1
  fi
  say "$name: $(elapsed "$t") s (log $log)"
}

check_commit() {
  local head
  head=$("$GIT" -C "$SRC" rev-parse HEAD)
  if [ "$head" != "$COMMIT" ]; then
    fail "upstream_commit_mismatch: $SRC is at $head, upstream.toml pins $COMMIT (tag v$VERSION of $REPO). Nothing was built"
  fi
}

check_clean() {
  local dirty
  dirty=$("$GIT" -C "$SRC" status --porcelain --untracked-files=all)
  [ -z "$dirty" ] || fail "the upstream source in $SRC has changes or untracked files (it must be unmodified): $(printf '%s' "$dirty" | /usr/bin/head -n 5 | tr '\n' ' ')"
}

# The paths a patch touches (old and new names), one per line.
patch_paths() {
  "$GIT" -C "$SRC" apply --numstat -z "$1" | tr '\0' '\n' | /usr/bin/awk -F '\t' 'NF >= 3 { if ($3 != "") print $3; next } NF == 1 && $1 != "" {print $1}'
}

# Puts $SRC back to the pinned commit when the only changes are the files
# recorded in $PATCHED (by an earlier run's patches): tracked files are
# checked out again, files the patches added are deleted. Anything else
# changed or untracked: stop, touching nothing.
restore_source() {
  local dirty path unknown="" tracked=() added=()
  dirty=$("$GIT" -C "$SRC" status --porcelain --untracked-files=all)
  if [ -z "$dirty" ]; then rm -f "$PATCHED"; return 0; fi
  [ -f "$PATCHED" ] ||
    fail "the upstream source in $SRC has changes or untracked files, and no earlier patches are recorded ($PATCHED); it must be unmodified: $(printf '%s' "$dirty" | /usr/bin/head -n 5 | tr '\n' ' ')"
  while IFS= read -r line; do
    path=${line:3}
    if ! /usr/bin/grep -qxF -- "$path" "$PATCHED"; then
      unknown="$unknown $path"
    elif [ "${line:0:2}" = "??" ]; then
      added+=("$path")
    else
      tracked+=("$path")
    fi
  done <<< "$dirty"
  [ -z "$unknown" ] ||
    fail "the upstream source in $SRC has changes the recorded patches do not explain:$unknown; nothing was put back or built. Look at them, then delete $SRC (build.sh clones it again)"
  if [ ${#tracked[@]} -gt 0 ]; then "$GIT" -C "$SRC" checkout -q "$COMMIT" -- "${tracked[@]}"; fi
  for path in ${added[@]+"${added[@]}"}; do rm -f "$SRC/$path"; done
  rm -f "$PATCHED"
  say "upstream source put back to $COMMIT (it carried earlier patches: ${#tracked[@]} changed, ${#added[@]} added)"
}

# Applies the patches to the unmodified source, in order. One that does not
# apply: the ones before it are taken back off and the build stops.
apply_patches() {
  if [ ${#PATCHES[@]} -eq 0 ]; then
    say "no patches: unmodified upstream source"
    return 0
  fi
  local p
  : > "$PATCHED.new"
  for p in "${PATCHES[@]}"; do
    patch_paths "$p" >> "$PATCHED.new" 2>/dev/null || true
    mv "$PATCHED.new" "$PATCHED.tmp"; /usr/bin/sort -u "$PATCHED.tmp" > "$PATCHED.new"; rm -f "$PATCHED.tmp"
    if ! "$GIT" -C "$SRC" apply --check "$p" 2>"$B/logs/patch.log" || ! "$GIT" -C "$SRC" apply "$p" 2>>"$B/logs/patch.log"; then
      mv "$PATCHED.new" "$PATCHED"
      restore_source
      fail "patch_failed: $(basename "$p") does not apply to upstream $VERSION ($COMMIT): $(/usr/bin/head -n 3 "$B/logs/patch.log" | tr '\n' ' '); look at what upstream changed, then update the patch (its header says how). Nothing was built"
    fi
  done
  mv "$PATCHED.new" "$PATCHED"
  say "patches applied: $(for p in "${PATCHES[@]}"; do basename "$p"; done | tr '\n' ' ')"
}

# The source must be the pinned commit plus exactly the patches: the tree of
# the working tree (tracked files and any untracked, not ignored, file) must
# equal the pinned tree with the patches applied. Temporary indexes only;
# $SRC's own index is not touched.
check_patched() {
  if [ ${#PATCHES[@]} -eq 0 ]; then
    check_clean
    return 0
  fi
  local idx want got p
  idx=$(/usr/bin/mktemp "$TMPDIR/patched-index.XXXXXX")
  GIT_INDEX_FILE="$idx" "$GIT" -C "$SRC" read-tree "$COMMIT"
  for p in "${PATCHES[@]}"; do
    GIT_INDEX_FILE="$idx" "$GIT" -C "$SRC" apply --cached "$p" ||
      { rm -f "$idx"; fail "patch_failed: $(basename "$p") does not apply to the pinned tree"; }
  done
  want=$(GIT_INDEX_FILE="$idx" "$GIT" -C "$SRC" write-tree)
  cp "$("$GIT" -C "$SRC" rev-parse --absolute-git-dir)/index" "$idx"
  GIT_INDEX_FILE="$idx" "$GIT" -C "$SRC" add -A
  got=$(GIT_INDEX_FILE="$idx" "$GIT" -C "$SRC" write-tree)
  if [ "$got" != "$want" ]; then
    local what
    what=$(GIT_INDEX_FILE="$idx" "$GIT" -C "$SRC" diff --cached --name-status "$want" | /usr/bin/head -n 5 | tr '\n\t' '  ')
    rm -f "$idx"
    fail "the source in $SRC is not the pinned commit plus exactly the patches (differs in: $what); delete $STAMP and run again, or delete $SRC"
  fi
  rm -f "$idx"
}

if [ -f "$STAMP" ] && [ "$(cat "$STAMP")" = "$want_stamp" ] \
   && [ -x "$SRC/target/release/wealthfolio-server" ] && [ -f "$SRC/dist/index.html" ]; then
  say "stamp matches: clone, toolchains and compiles skipped"
  check_commit
  check_patched
else
  rm -f "$STAMP"
  # ---- 2. clone, check the commit ----
  if [ -d "$SRC/.git" ]; then
    say "source already cloned in $SRC"
  else
    rm -rf "$SRC"
    logged clone "$GIT" -c advice.detachedHead=false clone --depth 1 --branch "v$VERSION" "$REPO" "$SRC"
  fi
  check_commit
  # A source carrying an earlier run's patches goes back to the pinned commit first.
  restore_source
  check_clean
  # ---- 2b. patches (RFC-013 §11) ----
  apply_patches

  # ---- 3. toolchains ----
  RUST_CHANNEL=$(/usr/bin/sed -n 's/^channel[[:space:]]*=[[:space:]]*"\([^"]*\)".*/\1/p' "$SRC/rust-toolchain.toml")
  NODE_VERSION=$(tr -d ' \n\r' < "$SRC/.node-version")
  PNPM_SPEC=$(/usr/bin/sed -n 's/.*"packageManager":[[:space:]]*"\([^"]*\)".*/\1/p' "$SRC/package.json")
  [ -n "$RUST_CHANNEL" ] && [ -n "$NODE_VERSION" ] && [ -n "$PNPM_SPEC" ] ||
    fail "cannot read the Rust channel, .node-version or packageManager from the upstream source"
  say "upstream wants Rust $RUST_CHANNEL, Node $NODE_VERSION, $PNPM_SPEC"

  # rustup: a copy, never a link to the developer's (a link would let rustup
  # update the developer's copy, as in the G5-12 trial).
  [ -n "$RUSTUP" ] || fail "rustup is not found (it is needed to install Rust $RUST_CHANNEL into the build directory)"
  if [ ! -x "$CARGO_HOME/bin/rustup" ] || [ -L "$CARGO_HOME/bin/rustup" ]; then
    rm -f "$CARGO_HOME/bin/rustup"
    cp "$RUSTUP" "$CARGO_HOME/bin/rustup"
    chmod 755 "$CARGO_HOME/bin/rustup"
  fi
  logged rustup-settings "$CARGO_HOME/bin/rustup" set auto-self-update disable
  logged rust "$CARGO_HOME/bin/rustup" toolchain install "$RUST_CHANNEL" --profile minimal --no-self-update
  TOOLCHAIN="$RUSTUP_HOME/toolchains/$RUST_CHANNEL-aarch64-apple-darwin"
  [ -x "$TOOLCHAIN/bin/cargo" ] || fail "no cargo in $TOOLCHAIN after rustup"

  NODE_DIR="$B/tools/node-v$NODE_VERSION-darwin-arm64"
  if [ ! -x "$NODE_DIR/bin/node" ]; then
    tarball="$B/downloads/node-v$NODE_VERSION-darwin-arm64.tar.gz"
    url="https://nodejs.org/dist/v$NODE_VERSION/node-v$NODE_VERSION-darwin-arm64.tar.gz"
    if [ ! -f "$tarball" ] || [ "$(sha "$tarball")" != "$NODE_SHA" ]; then
      rm -f "$tarball" "$tarball.part"
      "$CURL" -fsSL --retry 2 --connect-timeout 20 -o "$tarball.part" "$url" ||
        { rm -f "$tarball.part"; fail "cannot download $url"; }
      got=$(sha "$tarball.part")
      if [ "$got" != "$NODE_SHA" ]; then
        rm -f "$tarball.part"
        fail "checksum mismatch for $url: upstream.toml's node_sha256 is $NODE_SHA, the download is $got (a new .node-version needs a new node_sha256); the download was deleted"
      fi
      mv "$tarball.part" "$tarball"
    fi
    /usr/bin/tar -xzf "$tarball" -C "$B/tools" || fail "cannot unpack $tarball"
  fi
  say "Node $("$NODE_DIR/bin/node" --version) (checksum ok)"
  export PATH="$NODE_DIR/bin:$npm_config_prefix/bin:$TOOLCHAIN/bin:$CARGO_HOME/bin:$SYS_PATH"
  logged pnpm-install npm install -g "$PNPM_SPEC"

  # ---- 4. compile (no Connect build parameters) ----
  export CI=1 BUILD_TARGET=web
  logged pnpm-deps sh -c "cd '$SRC' && pnpm install --frozen-lockfile"
  logged frontend sh -c "cd '$SRC' && pnpm --filter 'frontend...' build"
  logged server sh -c "cd '$SRC' && cargo build --locked --release --manifest-path apps/server/Cargo.toml"
  unset CI BUILD_TARGET
  # The build must not have changed or added tracked-looking files: the
  # source is the pinned commit plus exactly the patches.
  check_patched
  printf '%s' "$want_stamp" > "$STAMP"
fi

NODE_VERSION=$(tr -d ' \n\r' < "$SRC/.node-version")
NODE="$B/tools/node-v$NODE_VERSION-darwin-arm64/bin/node"
[ -x "$NODE" ] || fail "no Node in the build directory ($NODE); delete $STAMP and run again"

# ---- 5. lay out the program directory (RFC-006 §5.3) ----
PKG="$B/pkg"
APP="$PKG/app"
rm -rf "$PKG"
mkdir -p "$APP/bin" "$APP/source"
cp -p "$SRC/target/release/wealthfolio-server" "$APP/bin/wealthfolio-server"
/usr/bin/ditto "$SRC/dist" "$APP/dist"
: > "$APP/.env"
cp "$SRC/LICENSE" "$APP/LICENSE"
/usr/bin/sed -e "s|@VERSION@|$VERSION|g" -e "s|@COMMIT@|$COMMIT|g" -e "s|@REPO@|$REPO|g" \
  "$here/NOTICE.md" > "$APP/NOTICE.md"
cp "$here/build.sh" "$APP/source/build.sh"
cp "$here/upstream.toml" "$APP/source/upstream.toml"
cp "$here/brand.sh" "$APP/source/brand.sh"
if [ ${#PATCHES[@]} -gt 0 ]; then
  cp -R "$here/patches" "$APP/source/patches"
  chmod 755 "$APP/source/patches"
  chmod 644 "$APP"/source/patches/*
fi
chmod 755 "$APP/bin/wealthfolio-server" "$APP/source/build.sh" "$APP/source/brand.sh"
chmod 644 "$APP/.env" "$APP/LICENSE" "$APP/NOTICE.md" "$APP/source/upstream.toml"

# ---- 5b. Plutus's title, manifest names and images in dist/ (RFC-006
# §15.2 second layer, spec g6-09-brand-assets.md). Checks first and stops
# the build if upstream's brand files are not as expected. Only the
# program directory's copy changes; $SRC stays unmodified. ----
"$here/brand.sh" "$APP/dist" "$here/shell/icon/plutus-1024.png" "$PKG/brand"

# ---- 6. smoke test (RFC-006 §17 group A, spec g6-09 A11, A12 and A13, spec g13-05 A14) ----
S="$B/smoke"
rm -rf "$S"
mkdir -p "$S/home" "$S/tmp"
SERVER="$APP/bin/wealthfolio-server"
PID=""
FAILED=0
PARENT_ENV="$PKG/.env"
cleanup() {
  if [ -n "$PID" ]; then kill -KILL "$PID" 2>/dev/null || true; fi
  rm -f "$PARENT_ENV"
  [ -f "$S/app.env.away" ] && mv "$S/app.env.away" "$APP/.env"
  return 0
}
trap cleanup EXIT

pass() { say "smoke $1 ok: $2"; }
bad() { printf 'build.sh: smoke %s FAILED: %s\n' "$1" "$2" >&2; FAILED=1; }

# A free TCP port on 127.0.0.1 from the system; never 8080, 8088 or 8760.
free_port() {
  local p
  while :; do
    p=$("$NODE" -e 'const s=require("net").createServer();s.listen(0,"127.0.0.1",()=>{console.log(s.address().port);s.close()})')
    case "$p" in 8080|8088|8760) ;; *) echo "$p"; return ;; esac
  done
}

PASSWORD=$(/usr/bin/openssl rand -hex 12)
SECRET_KEY=$(/usr/bin/openssl rand -base64 32)
# argon2id PHC string with Node's own argon2 (no other tool needed).
HASH=$(WF_SMOKE_PW="$PASSWORD" "$NODE" -e '
const c=require("crypto");
const salt=c.randomBytes(16);
const m=19456,t=2,p=1;
const tag=c.argon2Sync("argon2id",{message:Buffer.from(process.env.WF_SMOKE_PW),nonce:salt,parallelism:p,tagLength:32,memory:m,passes:t});
const b=(x)=>x.toString("base64").replace(/=+$/,"");
console.log(`$argon2id$v=19$m=${m},t=${t},p=${p}$${b(salt)}$${b(tag)}`);
') || fail "cannot compute the password hash with Node's crypto.argon2Sync"

PORT=$(free_port)
BASE="http://127.0.0.1:$PORT"
RUN=0

# start <mcp true|false> [fresh]: the server in a clean environment, working
# directory the program directory, on $PORT; log in $S/run-N.log.
start() {
  RUN=$((RUN + 1))
  DATA="$S/data-$RUN"
  mkdir -p "$DATA"
  LOG="$S/run-$RUN.log"
  # Double fork: the server is not this shell's job (no "Terminated"
  # notices, and launchd reaps it, so kill -0 sees it gone at once).
  PID=$( ( cd "$APP" && exec /usr/bin/env -i \
      HOME="$S/home" TMPDIR="$S/tmp" PATH="$SYS_PATH" \
      WF_LISTEN_ADDR="127.0.0.1:$PORT" \
      WF_DB_PATH="$DATA/wealthfolio.db" \
      WF_STATIC_DIR="$APP/dist" \
      WF_AUTH_REQUIRED=true \
      WF_AUTH_TOKEN_TTL_MINUTES=1440 \
      WF_CORS_ALLOW_ORIGINS="http://localhost:$PORT" \
      WF_MCP_ENABLED="$1" \
      WF_SECRET_KEY="$SECRET_KEY" \
      WF_AUTH_PASSWORD_HASH="$HASH" \
      "$SERVER" >"$LOG" 2>&1 </dev/null ) & echo $! )
}

# Seconds (with fraction) until healthz is 200, at most $1 s; empty if not.
wait_healthy() {
  local limit=$1 t0 now code
  t0=$("$NODE" -e 'console.log(Date.now())')
  while :; do
    code=$("$CURL" -s -o /dev/null -w '%{http_code}' --max-time 1 "$BASE/api/v1/healthz" || true)
    now=$("$NODE" -e 'console.log(Date.now())')
    if [ "$code" = 200 ]; then
      "$NODE" -e "console.log(((${now}-${t0})/1000).toFixed(2))"
      return 0
    fi
    if ! kill -0 "$PID" 2>/dev/null; then return 1; fi
    [ $((now - t0)) -ge $((limit * 1000)) ] && return 1
    /bin/sleep 0.1
  done
}

stop() {
  [ -n "$PID" ] || return 0
  kill -TERM "$PID" 2>/dev/null || true
  local i=0
  while kill -0 "$PID" 2>/dev/null && [ $i -lt 50 ]; do /bin/sleep 0.1; i=$((i + 1)); done
  kill -KILL "$PID" 2>/dev/null || true
  PID=""
}

status_of() { "$CURL" -s -o /dev/null -w '%{http_code}' --max-time 5 "$@" || true; }

MCP_INIT='{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-03-26","capabilities":{},"clientInfo":{"name":"gaia-smoke","version":"1"}}}'

# A6: static, on the file.
other=$(/usr/bin/otool -L "$SERVER" | /usr/bin/tail -n +2 | /usr/bin/awk '{print $1}' | grep -v -e '^/usr/lib/' -e '^/System/' || true)
if [ -z "$other" ]; then pass A6 "otool -L: only /usr/lib and /System"; else bad A6 "links outside the system: $other"; fi

# A9: the WF_ variables the server reads, from the source, against wf-env.txt.
from_src=$(cd "$SRC" && grep -rhoE '"WF_[A-Z0-9_]+"' --include='*.rs' apps/server/src crates | tr -d '"' | LC_ALL=C sort -u |
  grep -vE '^WF_(EVAL|LIVE|VAULT|TEST|OWNERSHIP_TEST|BACKUP_BENCH)_|_TEST|^WF_CONFIG_EXPECT_ERROR$' || true)
listed=$(grep -v '^[[:space:]]*$' "$here/wf-env.txt" | LC_ALL=C sort)
if [ "$from_src" = "$listed" ]; then
  pass A9 "$(printf '%s\n' "$listed" | wc -l | tr -d ' ') WF_ variables, the same as wf-env.txt"
else
  bad A9 "the server's WF_ variables differ from wf-env.txt (< source, > wf-env.txt); read each one, change the manifest where needed, then update wf-env.txt:
$(diff <(printf '%s\n' "$from_src") <(printf '%s\n' "$listed") || true)"
fi

# Run 1: empty data directory, MCP on — A1, A2, A3, A4, A10, A7.
start true
if t=$(wait_healthy 10); then pass A1 "healthz 200 after ${t} s (empty data directory, port $PORT)"; else bad A1 "healthz not 200 within 10 s; log: $(tail -n 5 "$LOG")"; fi

ct=$("$CURL" -s -o "$S/index.html" -w '%{http_code} %{content_type}' --max-time 5 "$BASE/" || true)
main_js=$(grep -oE 'src="/assets/[^"]+\.js"' "$S/index.html" 2>/dev/null | /usr/bin/head -n 1 | sed 's/^src="//; s/"$//' || true)
js_code=$([ -n "$main_js" ] && status_of "$BASE$main_js" || echo none)
case "$ct" in
  "200 text/html"*) if [ "$js_code" = 200 ]; then pass A2 "GET / is $ct; $main_js is 200"; else bad A2 "GET / is $ct but the main script ${main_js:-(none found)} is $js_code"; fi ;;
  *) bad A2 "GET / is $ct" ;;
esac

# A11: the title and the manifest names are Plutus's, as served.
manifest_names=$("$CURL" -s --max-time 5 "$BASE/manifest.json" | "$NODE" -e '
let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{try{const m=JSON.parse(s);console.log(m.name+"/"+m.short_name)}catch(e){console.log("not JSON")}})' || true)
if grep -q '<title>Plutus</title>' "$S/index.html" 2>/dev/null && ! grep -q Wealthfolio "$S/index.html" &&
   [ "$manifest_names" = "Plutus/Plutus" ]; then
  pass A11 "GET / has <title>Plutus</title> and no Wealthfolio; manifest.json name/short_name $manifest_names"
else
  bad A11 "title: $(grep -o '<title>[^<]*</title>' "$S/index.html" 2>/dev/null || echo none), Wealthfolio in GET /: $(grep -c Wealthfolio "$S/index.html" 2>/dev/null || echo ?), manifest name/short_name: $manifest_names"
fi

# A12: the seven images as served are the generated ones, not upstream's;
# the five unused upstream brand files are gone.
a12=""
for f in app-icon-192.png app-icon-512.png app-icon-maskable-512.png apple-touch-icon.png logo.png logo-vantage.png logo-gold.png; do
  "$CURL" -s -o "$S/served-$f" --max-time 5 "$BASE/$f" || true
  got=$([ -f "$S/served-$f" ] && sha "$S/served-$f" || echo none)
  [ "$got" = "$(sha "$PKG/brand/$f")" ] || a12="$a12 $f is not the generated image;"
  [ "$got" != "$(sha "$SRC/dist/$f")" ] || a12="$a12 $f is upstream's;"
done
for f in splashscreen.png wf-vector.png wf-vector2.png button-buy-me-a-coffee.png screenshot.webp; do
  [ ! -e "$APP/dist/$f" ] || a12="$a12 $f is in dist/;"
  ct=$("$CURL" -s -o /dev/null -w '%{content_type}' --max-time 5 "$BASE/$f" || true)
  case "$ct" in image/*) a12="$a12 GET /$f is $ct;" ;; esac
done
if [ -z "$a12" ]; then pass A12 "7 images served are the generated ones (not upstream's); 5 unused brand files not served"; else bad A12 "$a12"; fi

# A13: splash.css as served has the sidebar logo rules, and the main script
# still has the classes they select (spec g6-09 §6).
a13=""
"$CURL" -s -o "$S/splash.css" --max-time 5 "$BASE/splash.css" || true
grep -qF '/* Gaia G6-09 brand.sh: sidebar logo not mirrored while collapsed */' "$S/splash.css" 2>/dev/null || a13="$a13 no sidebar rules in GET /splash.css;"
n_sel=$(grep -cF 'a.group\/logo' "$S/splash.css" 2>/dev/null || true)
[ "${n_sel:-0}" -eq 2 ] || a13="$a13 GET /splash.css does not have the two a.group\/logo selectors;"
if [ -n "$main_js" ]; then
  "$CURL" -s -o "$S/main.js" --max-time 5 "$BASE$main_js" || true
  grep -qF 'motion-safe:[transform:rotateY(180deg)] motion-safe:group-hover/logo:[transform:rotateY(180deg)_rotate(-90deg)]' "$S/main.js" 2>/dev/null ||
    a13="$a13 $main_js lacks the sidebar's collapsed classes;"
else
  a13="$a13 no main script;"
fi
if [ -z "$a13" ]; then pass A13 "GET /splash.css has the sidebar logo rules; $main_js has the classes they select"; else bad A13 "$a13"; fi

# A14 (spec g13-05 §3.4): with the patches, dist/ has none of the About
# page's upstream addresses (support mail link, legal pages, docs start page),
# the main script has no link to upstream's issues, no profile recovery
# sentence (patch 0002) names upstream's support address, and the public
# repository's address and the trademark sentence are there. Counted over
# every file (text or not). The support address in Connect's pages, other
# pages' docs links and the issues link of the add-on runtime stay in dist/
# (not patched, RFC-013 §11.2; g13-questions 7): only counted and shown.
count_in() { { grep -rhoaF -- "$1" "$2" 2>/dev/null || true; } | wc -l | tr -d ' '; }
if [ ${#PATCHES[@]} -eq 0 ]; then
  say "smoke A14 skipped: no patches (an unmodified build keeps upstream's links)"
else
  a14="" counts=""
  for needle in "mailto:support@wealthfolio.app" "wealthfolio.app/legal" "wealthfolio.app/docs/introduction"; do
    n=$(count_in "$needle" "$APP/dist")
    counts="$counts $needle=$n"
    [ "$n" -eq 0 ] || a14="$a14 $needle appears $n times in dist/;"
  done
  n=$([ -f "$S/main.js" ] && count_in "wealthfolio/wealthfolio/issues" "$S/main.js" || echo none)
  counts="$counts wealthfolio/wealthfolio/issues(main script)=$n"
  [ "$n" = 0 ] || a14="$a14 wealthfolio/wealthfolio/issues in the main script: $n;"
  for needle in "github.com/junpang10/plutus" "Wealthfolio is a trademark of Teymz Inc."; do
    n=$(count_in "$needle" "$APP/dist")
    counts="$counts \"$needle\"=$n"
    [ "$n" -ge 1 ] || a14="$a14 $needle is not in dist/;"
  done
  # Patch 0002: the profile recovery sentence (one per language) no longer
  # names upstream's support address.
  rec=$( { grep -rhoaE 'registryRecoveryHelp(":"[^"]*"|:`[^`]*`|:"[^"]*")' "$APP/dist" 2>/dev/null || true; } )
  rec_n=$(printf '%s' "$rec" | grep -c . || true)
  rec_up=$(printf '%s' "$rec" | grep -cF "support@wealthfolio.app" || true)
  counts="$counts registryRecoveryHelp=${rec_n} (with support@wealthfolio.app: ${rec_up})"
  [ "${rec_n:-0}" -ge 1 ] || a14="$a14 no registryRecoveryHelp sentence found in dist/;"
  [ "${rec_up:-0}" -eq 0 ] || a14="$a14 $rec_up registryRecoveryHelp sentences still name support@wealthfolio.app;"
  others=""
  for needle in "support@wealthfolio.app" "wealthfolio.app/docs" "wealthfolio/wealthfolio/issues"; do
    others="$others $needle=$(count_in "$needle" "$APP/dist")"
  done
  if [ -z "$a14" ]; then pass A14 "dist/:$counts; left elsewhere (not patched):$others"; else bad A14 "$a14 (dist/:$counts; elsewhere:$others)"; fi
fi

wrong=$(status_of -X POST -H 'Content-Type: application/json' -d '{"password":"not-the-password"}' "$BASE/api/v1/auth/login")
right=$("$CURL" -s -o /dev/null -D "$S/login-headers" -w '%{http_code}' --max-time 5 -X POST \
  -H 'Content-Type: application/json' -d "{\"password\":\"$PASSWORD\"}" "$BASE/api/v1/auth/login" || true)
if [ "$wrong" = 401 ] && [ "$right" = 200 ] && grep -qi '^set-cookie: wf_session=' "$S/login-headers"; then
  pass A3 "wrong password 401, right password 200 with a wf_session cookie"
else
  bad A3 "wrong password $wrong, right password $right, cookie: $(grep -i '^set-cookie' "$S/login-headers" 2>/dev/null | cut -c1-40 || echo none)"
fi

mcp=$(status_of -X POST -H 'Content-Type: application/json' -H 'Accept: application/json, text/event-stream' -d "$MCP_INIT" "$BASE/mcp")
if [ "$mcp" = 401 ]; then pass A4 "WF_MCP_ENABLED=true: POST /mcp 401"; else bad A4 "WF_MCP_ENABLED=true: POST /mcp $mcp"; fi

listening=$(/usr/sbin/lsof -nP -a -p "$PID" -iTCP -sTCP:LISTEN 2>/dev/null | /usr/bin/awk 'NR>1 {print $9}' | LC_ALL=C sort -u | tr '\n' ' ' | sed 's/ $//')
if [ "$listening" = "127.0.0.1:$PORT" ]; then pass A10 "listens only on 127.0.0.1:$PORT"; else bad A10 "listens on: ${listening:-nothing}"; fi

t0=$("$NODE" -e 'console.log(Date.now())')
kill -TERM "$PID" 2>/dev/null || true
i=0
while kill -0 "$PID" 2>/dev/null && [ $i -lt 20 ]; do /bin/sleep 0.1; i=$((i + 1)); done
if kill -0 "$PID" 2>/dev/null; then
  bad A7 "still running 2 s after SIGTERM"
else
  t1=$("$NODE" -e 'console.log(Date.now())')
  pass A7 "exited $("$NODE" -e "console.log(((${t1}-${t0})/1000).toFixed(2))") s after SIGTERM"
fi
stop

# Run 2: MCP off — A5.
start false
if wait_healthy 10 >/dev/null; then
  mcp=$(status_of -X POST -H 'Content-Type: application/json' -H 'Accept: application/json, text/event-stream' -d "$MCP_INIT" "$BASE/mcp")
  if [ "$mcp" = 405 ]; then pass A5 "WF_MCP_ENABLED=false: POST /mcp 405"; else bad A5 "WF_MCP_ENABLED=false: POST /mcp $mcp"; fi
else
  bad A5 "did not start; log: $(tail -n 5 "$LOG")"
fi
stop

# A8: a .env one level above the program directory must not get in.
json_lines() { grep -c '^{' "$1" || true; }
text_lines() { grep -vc '^{' "$1" || true; }
printf 'WF_LISTEN_ADDR=127.0.0.1:1\n' > "$PARENT_ENV"
start false
a8a=""
if wait_healthy 10 >/dev/null; then a8a="ok"; else a8a="healthz on $PORT not 200 with WF_LISTEN_ADDR=127.0.0.1:1 one level up; log: $(tail -n 3 "$LOG")"; fi
stop
printf 'WF_LOG_FORMAT=json\n' > "$PARENT_ENV"
start false
wait_healthy 10 >/dev/null || true
stop
a8_log=$LOG
# Control: the same without the empty .env, to show the parent .env would
# get in (otherwise the case above proves nothing).
mv "$APP/.env" "$S/app.env.away"
start false
wait_healthy 10 >/dev/null || true
stop
mv "$S/app.env.away" "$APP/.env"
control_log=$LOG
rm -f "$PARENT_ENV"
if [ "$a8a" != ok ]; then
  bad A8 "$a8a"
elif [ "$(json_lines "$control_log")" -eq 0 ]; then
  bad A8 "control: without the empty .env the parent's WF_LOG_FORMAT=json did not take effect either, so the case shows nothing; stopping here (spec g6-01 questions)"
elif [ "$(json_lines "$a8_log")" -ne 0 ] || [ "$(text_lines "$a8_log")" -eq 0 ]; then
  bad A8 "with the empty .env the parent's WF_LOG_FORMAT=json still got in ($(json_lines "$a8_log") JSON lines): the empty .env does not stop the search; stopping here (spec g6-01 questions)"
else
  pass A8 "parent .env ignored: listened on $PORT despite WF_LISTEN_ADDR=127.0.0.1:1; log stayed text ($(text_lines "$a8_log") lines) while the control without the empty .env logged JSON ($(json_lines "$control_log") lines)"
fi

trap - EXIT
cleanup
[ "$FAILED" -eq 0 ] || fail "smoke test failed (logs in $S); the program was not handed to gaia pack"

# ---- hand the program directory to gaia pack ----
OUT="$here/target/app"
rm -rf "$OUT"
mkdir -p "$here/target"
/bin/cp -cRp "$APP" "$OUT" 2>/dev/null || /usr/bin/ditto "$APP" "$OUT"

kb() { /usr/bin/du -sk "$1" | /usr/bin/awk '{print $1}'; }
say "sizes: program $(( $(/usr/bin/stat -f %z "$APP/bin/wealthfolio-server") / 1024 / 1024 )) MB ($(/usr/bin/stat -f %z "$APP/bin/wealthfolio-server") bytes), dist $(( $(kb "$APP/dist") / 1024 )) MB ($(/usr/bin/find "$APP/dist" -type f | wc -l | tr -d ' ') files), program directory $(( $(kb "$APP") / 1024 )) MB, build directory $(( $(kb "$B") / 1024 )) MB"
say "done in $(elapsed "$T0") s; the program directory is in $OUT"
