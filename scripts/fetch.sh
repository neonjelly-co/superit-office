#!/usr/bin/env bash
# Fetch every locked input for PLATFORM into .cache and verify it against sources.lock.json.
# An input that does not match its lock entry is deleted and the script fails.
# This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
# If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
source "$(dirname "$0")/lib.sh"

mkdir -p "$CACHE/sources" "$CACHE/git"

# --- Git sources: the Online monorepo (server, browser client, engine) and the core's translations -------------
# fetch_git <lock key> <tarball> <size hint>: fetch the locked tag into .cache/git/<key>.git, check that it resolves to
# the locked commit and tree, and write `git archive --prefix=<key>/` of that commit, checked against the lock.
# SIO_ONLINE_MIRROR, SIO_TRANSLATIONS_MIRROR may name a local clone that already holds the revision.
fetch_git() {
  local name="$1" tarball="$2" size="$3"
  local origin ref rev tree archive_sha mirror mirror_var got_rev got_tree got_sha
  origin="$(lock ".sources.$name.origin")"
  ref="$(lock ".sources.$name.ref")"
  rev="$(lock ".sources.$name.revision")"
  tree="$(lock ".sources.$name.tree")"
  archive_sha="$(lock ".sources.$name.archive.sha256")"
  mirror="$CACHE/git/$name.git"
  mirror_var="SIO_$(tr '[:lower:]' '[:upper:]' <<<"$name")_MIRROR"
  if [ -f "$tarball" ] && [ "$(sha256_of "$tarball")" = "$archive_sha" ]; then
    log "$name ${rev:0:10}: cached archive verified"
    return 0
  fi
  rm -f "$tarball"
  [ -d "$mirror" ] || git init -q --bare "$mirror"
  if ! git -C "$mirror" cat-file -e "$rev^{commit}" 2>/dev/null; then
    log "$name: fetching $ref from ${!mirror_var:-$origin} ($size)"
    git -C "$mirror" fetch --quiet --depth 1 "${!mirror_var:-$origin}" "+$ref:refs/tags/locked" ||
      die "could not fetch $ref of $name"
  fi
  got_rev="$(git -C "$mirror" rev-parse "refs/tags/locked^{commit}" 2>/dev/null || true)"
  [ "$got_rev" = "$rev" ] || die "$name $ref is $got_rev upstream, but the lock says $rev. Upstream moved a tag: stop and review."
  got_tree="$(git -C "$mirror" rev-parse "$rev^{tree}")"
  [ "$got_tree" = "$tree" ] || die "tree of $name $rev is $got_tree, lock says $tree"
  log "$name: writing archive"
  git -C "$mirror" archive --format=tar --prefix="$name/" "$rev" >"$tarball.part"
  got_sha="$(sha256_of "$tarball.part")"
  if [ "$got_sha" != "$archive_sha" ]; then
    rm -f "$tarball.part"
    die "$name archive sha256 $got_sha does not match the lock ($archive_sha)"
  fi
  mv "$tarball.part" "$tarball"
  log "$name ${rev:0:10}: commit, tree and archive verified"
}

fetch_git online "$ONLINE_TARBALL" "about 2.5 GB"
fetch_git translations "$TRANSLATIONS_TARBALL" "about 60 MB"

# The engine's own tree, which the engine cache key names (scripts/prepare.sh). The archive's digest pins it too; this
# checks the lock's copy of it wherever the git cache is there to ask.
if git -C "$CACHE/git/online.git" cat-file -e "$ONLINE_REV^{commit}" 2>/dev/null; then
  got="$(git -C "$CACHE/git/online.git" rev-parse "$ONLINE_REV:$(lock .sources.engine.path)")"
  [ "$got" = "$(lock .sources.engine.tree)" ] || die "the engine tree of $ONLINE_SHORT is $got, lock says $(lock .sources.engine.tree)"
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
