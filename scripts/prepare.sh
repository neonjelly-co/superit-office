#!/usr/bin/env bash
# Unpack the verified Online archive, apply our patches and split it into the two build contexts:
#   .work/tree/engine  the office core (engine/), its own cached build
#   .work/tree/online  everything else: server, browser client, packaging
# Prints nothing to stdout but the engine cache key on the last line when called with --key.
# This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
# If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
source "$(dirname "$0")/lib.sh"

[ -f "$ONLINE_TARBALL" ] || die "no verified source archive; run make fetch"

src="$WORK/src"
tree="$WORK/tree"
rm -rf "$src" "$tree"
mkdir -p "$src" "$tree"

log "unpacking online $ONLINE_SHORT"
tar -xf "$ONLINE_TARBALL" -C "$src"

# apply_series <dir under patches/> <path prefix every patch must stay inside, or ! prefix it must avoid>
apply_series() {
  local set="$1" rule="$2" series="$ROOT/patches/$1/series" p
  [ -f "$series" ] || return 0
  while IFS= read -r p || [ -n "$p" ]; do
    case "$p" in '' | '#'*) continue ;; esac
    local file="$ROOT/patches/$set/$p"
    [ -f "$file" ] || die "patches/$set/series names $p, which does not exist"
    # Keep the engine cache honest: engine patches touch only engine/, online patches never do.
    local paths
    paths="$(git apply --numstat "$file" | cut -f3)"
    if [ "${rule:0:1}" = "!" ]; then
      ! grep -q "^${rule:1}" <<<"$paths" || die "patches/$set/$p changes ${rule:1}, which belongs in patches/engine"
    else
      ! grep -vq "^$rule" <<<"$paths" || die "patches/$set/$p changes files outside $rule"
    fi
    git -C "$src/online" apply --check "$file" 2>/dev/null ||
      die "patches/$set/$p does not apply to online $ONLINE_SHORT: refresh it (see docs/maintaining.md)"
    git -C "$src/online" apply "$file"
    log "applied patches/$set/$p"
  done <"$series"
}

# git apply needs a repository to resolve paths; an empty one is enough.
git -C "$src/online" init -q
apply_series engine engine/
apply_series online '!engine/'
rm -rf "$src/online/.git"

log "splitting build contexts"
mv "$src/online/engine" "$tree/engine"
# Our core branding replaces upstream's brand_cp (see branding/README.md); the engine build points --with-branding here.
cp -R "$ROOT/branding/engine" "$tree/engine/superit-brand"
mv "$src/online" "$tree/online"
rmdir "$src"

# The engine cache key: everything an engine build depends on, and nothing it does not. A change to the browser,
# the server, branding or the runtime stage leaves it unchanged.
engine_tree="$(git -C "$CACHE/git/online.git" rev-parse "$ONLINE_REV:engine" 2>/dev/null)" ||
  die "the git cache lost $ONLINE_SHORT; run make fetch again"
key="$(
  {
    echo "platform $PLATFORM"
    echo "engine-tree $engine_tree"
    for f in $(grep -v '^#' "$ROOT/patches/engine/series" 2>/dev/null || true); do echo "patch $f $(sha256_of "$ROOT/patches/engine/$f")"; done
    (cd "$ROOT/branding/engine" && find . -type f | LC_ALL=C sort | while read -r f; do echo "brand $f $(sha256_of "$f")"; done)
    jq -c '{base: .base_images, apt: .apt, node: .sources.node}' "$LOCK"
    sed -n '1,/^# ---- end of engine inputs ----$/p' "$ROOT/build/Dockerfile"
  } | sha256_stdin
)"
echo "$key" >"$WORK/engine-key-$PLATFORM_SLUG"
log "engine cache key for $PLATFORM: ${key:0:16}"
