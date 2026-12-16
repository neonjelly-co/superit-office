#!/usr/bin/env bash
# Fetch every locked input for PLATFORM into .cache and verify it against sources.lock.json.
# An input that does not match its lock entry is deleted and the script fails.
# This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
# If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
source "$(dirname "$0")/lib.sh"

mkdir -p "$CACHE/sources" "$CACHE/git"

# --- Online monorepo (server, browser client and engine) -------------------------------------------------------
origin="$(lock .sources.online.origin)"
ref="$(lock .sources.online.ref)"
tree="$(lock .sources.online.tree)"
archive_sha="$(lock .sources.online.archive.sha256)"
mirror="$CACHE/git/online.git"

if [ -f "$ONLINE_TARBALL" ] && [ "$(sha256_of "$ONLINE_TARBALL")" = "$archive_sha" ]; then
  log "online $ONLINE_SHORT: cached archive verified"
else
  rm -f "$ONLINE_TARBALL"
  [ -d "$mirror" ] || git init -q --bare "$mirror"
  if ! git -C "$mirror" cat-file -e "$ONLINE_REV^{commit}" 2>/dev/null; then
    log "online: fetching $ref from ${SIO_ONLINE_MIRROR:-$origin} (about 2.5 GB)"
    # SIO_ONLINE_MIRROR may name a local clone that already holds the revision, to save the download.
    git -C "$mirror" fetch --quiet --depth 1 "${SIO_ONLINE_MIRROR:-$origin}" "+$ref:refs/tags/locked" ||
      die "could not fetch $ref"
  fi
  got_rev="$(git -C "$mirror" rev-parse "refs/tags/locked^{commit}" 2>/dev/null || true)"
  [ "$got_rev" = "$ONLINE_REV" ] || die "$ref is $got_rev upstream, but the lock says $ONLINE_REV. Upstream moved a tag: stop and review."
  got_tree="$(git -C "$mirror" rev-parse "$ONLINE_REV^{tree}")"
  [ "$got_tree" = "$tree" ] || die "tree of $ONLINE_REV is $got_tree, lock says $tree"
  log "online: writing archive"
  git -C "$mirror" archive --format=tar --prefix=online/ "$ONLINE_REV" >"$ONLINE_TARBALL.part"
  got_sha="$(sha256_of "$ONLINE_TARBALL.part")"
  if [ "$got_sha" != "$archive_sha" ]; then
    rm -f "$ONLINE_TARBALL.part"
    die "online archive sha256 $got_sha does not match the lock ($archive_sha)"
  fi
  mv "$ONLINE_TARBALL.part" "$ONLINE_TARBALL"
  log "online $ONLINE_SHORT: commit, tree and archive verified"
fi

# The engine's list of third-party tarballs, which the engine build checks every download against.
lst_sha="$(lock .sources.engine.externals.list_sha256)"
got_lst="$(tar -xOf "$ONLINE_TARBALL" online/engine/download.lst | sha256_stdin)"
[ "$got_lst" = "$lst_sha" ] || die "engine/download.lst sha256 $got_lst does not match the lock ($lst_sha)"
log "engine/download.lst verified"

# --- Node.js for the browser build (build only, not shipped) -----------------------------------------------------
node_url="$(lock ".sources.node.platforms[\"$PLATFORM\"].url")"
node_sha="$(lock ".sources.node.platforms[\"$PLATFORM\"].sha256")"
node_file="$CACHE/sources/$(basename "$node_url")"
if ! [ -f "$node_file" ] || [ "$(sha256_of "$node_file")" != "$node_sha" ]; then
  log "node: downloading $(basename "$node_url")"
  curl -fsSL --retry 3 -o "$node_file.part" "$node_url"
  got="$(sha256_of "$node_file.part")"
  [ "$got" = "$node_sha" ] || {
    rm -f "$node_file.part"
    die "node tarball sha256 $got does not match the lock ($node_sha)"
  }
  mv "$node_file.part" "$node_file"
fi
log "node $(lock .sources.node.version) for $PLATFORM verified"

# --- Base image ----------------------------------------------------------------------------------------------------
ubuntu_ref="$(lock .base_images.ubuntu.reference)@$(lock .base_images.ubuntu.index_digest)"
want_manifest="$(lock ".base_images.ubuntu.platforms[\"$PLATFORM\"]")"
got_manifest="$(docker buildx imagetools inspect --raw "$ubuntu_ref" |
  jq -r --arg os "${PLATFORM%/*}" --arg arch "${PLATFORM#*/}" \
    '.manifests[] | select(.platform.os == $os and .platform.architecture == $arch) | .digest' | head -1)"
[ "$got_manifest" = "$want_manifest" ] || die "base image for $PLATFORM is $got_manifest, lock says $want_manifest"
# Buildx pulls it by this digest during the build; the registry cannot serve anything else under it.
log "base image $ubuntu_ref for $PLATFORM verified (manifest ${want_manifest:7:12})"
