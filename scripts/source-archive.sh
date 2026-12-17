#!/usr/bin/env bash
# Write the release evidence for the local candidate of PLATFORM into dist/<version>/:
#
#   source/superit-office-<version>-src.tar   the complete corresponding source, shared by both platforms:
#       upstream/online-<rev>.tar                 the exact upstream archive (sha256 in sources.lock.json)
#       upstream/translations-<rev>.tar           the core's translations, as locked (placed at engine/translations)
#       engine-externals/                         every third-party tarball the engine build used
#       distribution/                             this repository at the release commit: patches, branding, scripts
#       BUILDING.md                               how to rebuild the image from these files
#   <platform>/sbom.spdx.json         SPDX SBOM of the image (Syft, pinned in the lock)
#   <platform>/components.json        what a package scanner misses: the source-built engine, its translations,
#                                     the server and client
#   <platform>/THIRD-PARTY-NOTICES.txt
#   <platform>/manifest.json          ties image ID, platform, sources, lock and SBOM together
#   <platform>/SHA256SUMS
#
# Needs a clean checkout (the distribution/ part must be a commit), a built candidate and its engine artifact.
# This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
# If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
source "$(dirname "$0")/lib.sh"

env_file="$WORK/candidate-$PLATFORM_SLUG.env"
[ -f "$env_file" ] || die "no branded local candidate for $PLATFORM: run make build"
image="$(sed -n 's/^tag=//p' "$env_file")"
image_id="$(docker image inspect --format '{{.Id}}' "$image")" || die "$image is gone from the local image store"
version="$(docker image inspect --format '{{index .Config.Labels "org.opencontainers.image.version"}}' "$image")"
key="$(sed -n 's/^engine_key=//p' "$env_file")"
engine_dir="$CACHE/engine/$PLATFORM_SLUG-${key:0:16}"
[ -f "$engine_dir/externals.sha256" ] || die "the engine artifact $engine_dir has no externals list; rebuild the engine"

dirty=false
if [ -n "$(git -C "$ROOT" status --porcelain)" ]; then
  [ "${SIO_ALLOW_DIRTY:-}" = 1 ] || die "the checkout has uncommitted changes; the source archive must match a commit"
  warn "SIO_ALLOW_DIRTY=1: the archive's distribution/ part is HEAD, not the working tree. Not for a release."
  dirty=true
fi
commit="$(git -C "$ROOT" rev-parse HEAD)"

out="$ROOT/dist/$version"
src_dir="$out/source"
ev="$out/$PLATFORM_SLUG"
mkdir -p "$src_dir" "$ev"
archive="$src_dir/superit-office-$version-src.tar"

# --- Source archive (once per version; the second platform checks it covers its externals too) ----------------
stage="$WORK/source-stage"
rm -rf "$stage" && mkdir -p "$stage/upstream" "$stage/engine-externals" "$stage/distribution"
if [ -f "$archive" ]; then
  log "source archive exists; checking it is of this commit and holds this platform's third-party tarballs"
  archived="$(tar -xOf "$archive" BUILDING.md 2>/dev/null | sed -n 's|.*(distribution/, commit \([0-9a-f]\{40\}\)).*|\1|p' | head -n 1 || true)"
  [ "$archived" = "$commit" ] ||
    die "$(basename "$archive") holds distribution/ of commit ${archived:-unknown}, not HEAD ($commit). Remove $src_dir and run make sources for every platform."
  tar -tf "$archive" | sed -n 's|^engine-externals/||p' | grep -v '^$' | LC_ALL=C sort >"$stage/have"
  cut -d' ' -f3 "$engine_dir/externals.sha256" | LC_ALL=C sort >"$stage/need"
  missing="$(comm -13 "$stage/have" "$stage/need")"
  # Both platforms' engines fetch the same tarballs (docs/evidence/build-status.md compares the lists). Should they
  # differ, rewriting the archive would not help: it is written from one platform's list. The archive would need both.
  [ -z "$missing" ] || die "the source archive lacks tarballs $PLATFORM used: $missing. The platforms' engines used different third-party tarballs, and the archive holds only those of the platform that wrote it. scripts/source-archive.sh must take both platforms' lists before this version can be released."
else
  log "writing $(basename "$archive")"
  cp "$ONLINE_TARBALL" "$stage/upstream/online-$ONLINE_REV.tar"
  cp "$TRANSLATIONS_TARBALL" "$stage/upstream/translations-$TRANSLATIONS_REV.tar"
  for f in "online-$ONLINE_REV.tar:online" "translations-$TRANSLATIONS_REV.tar:translations"; do
    [ "$(sha256_of "$stage/upstream/${f%%:*}")" = "$(lock ".sources.${f##*:}.archive.sha256")" ] ||
      die "upstream/${f%%:*} does not match sources.lock.json; run make fetch"
  done
  cp "$engine_dir/externals/"* "$stage/engine-externals/"
  (cd "$stage/engine-externals" && sha256sum -c --quiet "$engine_dir/externals.sha256" 2>/dev/null ||
    shasum -a 256 -c --quiet "$engine_dir/externals.sha256") || die "an engine tarball does not match its recorded digest"
  git -C "$ROOT" archive --format=tar "$commit" | tar -x -C "$stage/distribution"
  cat >"$stage/BUILDING.md" <<EOF
# Building Superit Office $version from this archive

This archive is the complete source of Superit Office $version: the upstream source and the office core's
translations, every third-party tarball its office core used, and Superit's patches, branding and build scripts
(distribution/, commit $commit).

1. Install Docker with Buildx, git, jq, curl, python3 (distribution/docs/maintaining.md lists what the build needs).
2. Put the upstream archives where the build expects them, so neither is downloaded:
       mkdir -p distribution/.cache/sources
       cp upstream/online-$ONLINE_REV.tar upstream/translations-$TRANSLATIONS_REV.tar distribution/.cache/sources/
   make fetch checks each against its digest in distribution/sources.lock.json. make prepare puts the translations at
   engine/translations, where upstream's own release source has them.
3. Build for a platform, from distribution/:
       cd distribution && make build PLATFORM=linux/amd64 VERSION=$version
   The engine build fetches its third-party tarballs from the URLs in engine/download.lst and checks each digest.
   The same files are in engine-externals/ here; copy them to a local web server or into the engine's
   --with-external-tar directory to build without that download.
4. make test and make compliance check the result as the release was checked.

Upstream: Collabora Online $(lock .upstream.tag), revision $ONLINE_REV, from $(lock .sources.online.origin).
Translations: $(lock .sources.translations.ref), revision $TRANSLATIONS_REV, from $(lock .sources.translations.origin).
EOF
  # Deterministic: sorted names, fixed owner and time.
  (cd "$stage" && find upstream engine-externals distribution BUILDING.md -print0 | LC_ALL=C sort -z |
    tar --null -T - --no-recursion --owner=0 --group=0 --numeric-owner --mtime='2026-01-01 00:00:00Z' -cf "$archive.part" 2>/dev/null ||
    tar -cf "$archive.part" upstream engine-externals distribution BUILDING.md)
  mv "$archive.part" "$archive"
fi
archive_sha="$(sha256_of "$archive")"

# --- SBOM ----------------------------------------------------------------------------------------------------------
syft="$(lock .tools.syft.image)@$(lock .tools.syft.index_digest)"
log "SBOM of $image with $(lock .tools.syft.image)"
docker image save "$image" -o "$WORK/image-$PLATFORM_SLUG.tar"
docker run --rm --network none -v "$WORK:/work:ro" "$syft" \
  "docker-archive:/work/image-$PLATFORM_SLUG.tar" -o spdx-json --quiet >"$ev/sbom.spdx.json"
rm -f "$WORK/image-$PLATFORM_SLUG.tar"

# The image's files that the component list and the notices are read from.
root="$WORK/rootfs/${image_id:7:12}"
if [ ! -d "$root/usr" ]; then
  mkdir -p "$root"
  cid="$(docker create --platform "$PLATFORM" "$image")"
  docker export "$cid" | tar -x -C "$root" usr/share/coolwsd usr/share/doc opt/collaboraoffice etc/coolwsd 2>/dev/null || true
  docker rm -f "$cid" >/dev/null
fi
# The core's interface languages as shipped: one language pack configuration each.
langs="$(cd "$root/opt/collaboraoffice/share/registry/res" 2>/dev/null && ls fcfg_langpack_*.xcd 2>/dev/null |
  sed 's/^fcfg_langpack_//; s/\.xcd$//' | LC_ALL=C sort | xargs || true)"
[ -n "$langs" ] || die "the image has no core language packs (share/registry/res/fcfg_langpack_*.xcd)"

# Source-built parts are invisible to a package scanner: list them, with their tarballs.
jq -n --arg rev "$ONLINE_REV" --arg origin "$(lock .sources.online.origin)" --arg tag "$(lock .upstream.tag)" \
  --arg archive_sha "$(lock .sources.online.archive.sha256)" \
  --arg engine_version "$(cat "$engine_dir/engine-version")" \
  --arg t_rev "$TRANSLATIONS_REV" --arg t_origin "$(lock .sources.translations.origin)" \
  --arg t_ref "$(lock .sources.translations.ref)" --arg t_sha "$(lock .sources.translations.archive.sha256)" \
  --arg t_licence "$(lock .sources.translations.licence)" \
  --arg langs "$langs" \
  --rawfile externals "$engine_dir/externals.sha256" \
  '{source_built: [
      {name: "Collabora Online server and browser client", version: $tag, revision: $rev, origin: $origin,
       archive_sha256: $archive_sha, licence: "MPL-2.0", paths: ["/usr/bin/cool*", "/usr/share/coolwsd"]},
      {name: "Collabora Office core (engine/)", version: $engine_version, revision: $rev, origin: $origin,
       licence: "MPL-2.0 AND LGPL-3.0-or-later", paths: ["/opt/collaboraoffice"]},
      {name: "Collabora Office core translations (engine/translations)", version: ($t_ref | sub("^refs/tags/"; "")),
       revision: $t_rev, origin: $t_origin, archive_sha256: $t_sha, licence: $t_licence,
       languages: ($langs | split(" ") | map(select(length > 0))),
       paths: ["/opt/collaboraoffice/program/resource", "/opt/collaboraoffice/share/registry/res",
               "/usr/share/coolwsd/browser/dist/l10n/uno"]}],
    engine_third_party: ($externals | split("\n") | map(select(length > 0) | split("  ") | {file: .[1], sha256: .[0]})),
    browser_third_party: "browser/node_shrinkpack in the upstream archive; licences in /usr/share/doc/superit-office/THIRDPARTYLICENSES"}' \
  >"$ev/components.json"

# --- Notices -------------------------------------------------------------------------------------------------------
{
  echo "Superit Office $version ($PLATFORM): third-party notices"
  echo "Image $image_id. Generated from the image's own licence files by scripts/source-archive.sh."
  printf '\n==== Superit Office notice ====\n\n'
  cat "$root/usr/share/doc/superit-office/NOTICE.md"
  printf '\n==== Browser client third-party licences (THIRDPARTYLICENSES) ====\n\n'
  cat "$root/usr/share/doc/superit-office/THIRDPARTYLICENSES"
  printf '\n==== Office core licence and bundled libraries (/opt/collaboraoffice/LICENSE.html, as text) ====\n\n'
  python3 -I -c 'import html,re,sys; t=open(sys.argv[1],errors="replace").read(); t=re.sub(r"(?is)<(script|style).*?</\1>","",t); print(html.unescape(re.sub(r"<[^>]+>","",t)))' "$root/opt/collaboraoffice/LICENSE.html"
  printf '\n==== Office core NOTICE ====\n\n'
  cat "$root/opt/collaboraoffice/NOTICE"
  printf '\n==== Office core translations ====\n\n'
  printf 'The user interface translations of the office core come from %s, %s (revision %s), built in at\n' \
    "$(lock .sources.translations.origin)" "$(lock .sources.translations.ref)" "$TRANSLATIONS_REV"
  printf '/opt/collaboraoffice/program/resource and share/registry/res, and into the browser client'"'"'s l10n/uno.\nLicence: %s\n' \
    "$(lock .sources.translations.licence)"
  printf '\n==== Operating system packages ====\n\nEach Ubuntu package keeps its licence in /usr/share/doc/<package>/copyright in the image; the SBOM lists them.\n'
} >"$ev/THIRD-PARTY-NOTICES.txt"

# --- Manifest and checksums ------------------------------------------------------------------------------------
jq -n --arg version "$version" --arg platform "$PLATFORM" --arg image "$image" --arg id "$image_id" \
  --arg commit "$commit" --argjson dirty "$dirty" --arg lock_sha "$(sha256_of "$LOCK")" --arg rev "$ONLINE_REV" \
  --arg t_rev "$TRANSLATIONS_REV" \
  --arg archive "../source/$(basename "$archive")" --arg archive_sha "$archive_sha" --arg key "$key" \
  '{version: $version, platform: $platform, image: {tag: $image, id: $id}, distribution_commit: $commit,
    distribution_dirty: $dirty, lock_sha256: $lock_sha, upstream_revision: $rev, translations_revision: $t_rev,
    engine_key: $key,
    source_archive: {path: $archive, sha256: $archive_sha, contains: ["online", "translations", "engine-externals", "distribution", "BUILDING.md"]},
    evidence: ["sbom.spdx.json", "components.json", "THIRD-PARTY-NOTICES.txt"]}' >"$ev/manifest.json"
(cd "$ev" && for f in sbom.spdx.json components.json THIRD-PARTY-NOTICES.txt manifest.json; do echo "$(sha256_of "$f")  $f"; done
  echo "$archive_sha  ../source/$(basename "$archive")") >"$ev/SHA256SUMS"
log "evidence for $PLATFORM in ${ev#$ROOT/}; source archive sha256 $archive_sha"
