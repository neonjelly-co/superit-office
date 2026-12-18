#!/usr/bin/env bash
# make release VERSION=x.y.z: the only command that publishes. It publishes the two candidates that
# dist/<version>/release-manifest.json ties together (make manifest), from a clean checkout of a commit on origin/main.
#
#    1. stage the release files in dist/<version>/release/assets (local; the source archive is cut into parts)
#    2. a draft GitHub release v<version> (a draft is visible to maintainers only)
#    3. the release files, uploaded to the draft
#    4. each platform image, pushed as <image>:<version>-linux-amd64 and <image>:<version>-linux-arm64
#    5. one index <image>:<version> of exactly those two manifests, by digest. Never latest
#    6. the index and both platforms pulled without credentials; a private package stops the run here
#    7. the revisions and digests file and SHA256SUMS, added to the draft
#    8. the git tag v<version>, pushed to origin
#    9. the release, published
#   10. every release file downloaded without credentials and compared with the staged one
#   then dist/<version>/release/record.json: the index digest and the release URL
#
# Each step first reads what is published already. What matches is skipped, so an interrupted run resumes where it
# stopped; anything that differs stops the run. Nothing is ever overwritten, moved or deleted. A run that has started
# publishing keeps a journal in dist/<version>/release/journal; without one, any existing tag, release or image of
# the version is refused. docs/release.md describes recovery.
#
#   DRY_RUN=1     run every check and the local staging, and print each publishing command instead of running it
#   SIO_RESUME=1  resume although the journal is lost; everything already published must still match exactly
#   SIO_IMAGE_REPO, SIO_GITHUB_REPO  (default ghcr.io/neonjelly-co/superit-office, neonjelly-co/superit-office)
#   SIO_SOURCE_PART_BYTES  the size of the source archive's parts (default 1 GiB). For tests: a release, and every
#                 run that resumes it, keeps the default
#
# Needs: gh logged in (gh auth login), and for the push a Docker login to the registry with a token that may write
# packages. Exit 2: bad usage. 3: refused. 4: stopped after publishing something, because a check without
# credentials does not pass yet (the message says what to do; rerunning continues).
#
# This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
# If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
set -euo pipefail
version="${1:-}"
if [ -z "$version" ]; then
  echo "error: make release needs an explicit version: make release VERSION=0.1.0" >&2
  exit 2
fi
semver='^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$'
if ! [[ "$version" =~ $semver ]]; then
  echo "error: VERSION must be MAJOR.MINOR.PATCH, not $version" >&2
  exit 2
fi
source "$(dirname "$0")/lib.sh"
cd "$ROOT"

DRY_RUN="${DRY_RUN:-0}"
case "$DRY_RUN" in
  "" | 0) DRY_RUN=0 ;;
  1) ;;
  *) die "DRY_RUN must be 1 or unset, not $DRY_RUN" ;;
esac
IMAGE_REPO="${SIO_IMAGE_REPO:-ghcr.io/neonjelly-co/superit-office}"
GITHUB_REPO="${SIO_GITHUB_REPO:-neonjelly-co/superit-office}"
SOURCE_URL="https://github.com/$GITHUB_REPO"
PLATFORMS="linux/amd64 linux/arm64"
ASSET_LIMIT=2147483648 # GitHub takes release files under 2 GiB
# The source archive is larger, and is released as parts of this size (the last one shorter). docs/release.md says why.
PART_BYTES="${SIO_SOURCE_PART_BYTES:-1073741824}"
[[ "$PART_BYTES" =~ ^[1-9][0-9]{0,15}$ ]] && [ "$PART_BYTES" -lt "$ASSET_LIMIT" ] ||
  die "SIO_SOURCE_PART_BYTES must be a number of bytes under GitHub's limit of $ASSET_LIMIT, not $PART_BYTES"
tag="v$version"
P="superit-office-$version" # every release file is named after it
out="dist/$version"
manifest="$out/release-manifest.json"
rel="$out/release"
assets="$rel/assets"
journal="$rel/journal"
record="$rel/record.json"
reg_host="${IMAGE_REPO%%/*}"
reg_name="${IMAGE_REPO#*/}"
owner="${reg_name%%/*}"
package="${reg_name#*/}"
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT

# --- Helpers ----------------------------------------------------------------------------------------------------
published=0
resuming=0
refuse() {
  printf '\033[31mrefused:\033[0m %s\n' "$*" >&2
  if [ "$published" = 1 ] || [ "$resuming" = 1 ]; then
    echo "This release has published some steps ($journal lists them). Nothing is undone; docs/release.md, Recovery, says how to go on." >&2
  else
    echo "Nothing was published by this run." >&2
  fi
  exit 3
}

quote() {
  local a s=""
  for a in "$@"; do s="$s $(printf '%q' "$a")"; done
  printf '%s' "${s# }"
}

# run <command...>: a command that publishes. Under DRY_RUN=1 it is printed, not run.
run() {
  if [ "$DRY_RUN" = 1 ]; then
    printf '  \033[36mDRY RUN\033[0m %s\n' "$(quote "$@")"
    return 0
  fi
  printf '  \033[36m+\033[0m %s\n' "$(quote "$@")" >&2
  published=1
  "$@" || {
    local status=$?
    printf '\033[31merror:\033[0m %s failed (exit %s). %s lists what this release has published so far. Rerun make release VERSION=%s once the cause is fixed: it resumes.\n' \
      "$1" "$status" "$journal" "$version" >&2
    exit "$status"
  }
}

note_done() { [ "$DRY_RUN" = 1 ] || printf '%s done %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*" >>"$journal"; }
mf() { jq -r "$1" "$manifest"; }
pvar() { local n="${1}_${2//[\/-]/_}"; printf '%s' "${!n:-}"; } # pvar digest linux/amd64 -> $digest_linux_amd64

# http_get <url> <out file> [header...]: a GET that sends no credentials (no netrc, no curlrc); prints the status.
http_get() {
  local url="$1" file="$2" h
  shift 2
  local args=(-q -sS -L -o "$file" -w '%{http_code}')
  for h in "$@"; do args+=(-H "$h"); done
  curl "${args[@]}" "$url" 2>/dev/null || true
}

owner_kind=""
package_api() {
  [ -n "$owner_kind" ] || owner_kind="$(gh api "users/$owner" --jq .type 2>/dev/null || echo unknown)"
  if [ "$owner_kind" = Organization ]; then echo "orgs/$owner/packages/container/${package//\//%2F}"; else echo "users/$owner/packages/container/${package//\//%2F}"; fi
}
package_settings_url() {
  package_api >/dev/null
  if [ "$owner_kind" = Organization ]; then echo "https://github.com/orgs/$owner/packages/container/$package/settings"; else echo "https://github.com/users/$owner/packages/container/$package/settings"; fi
}

# reg_state <ref>: REG=present (the raw manifest or index in $scratch/raw, its digest in REG_DIGEST) or absent.
# Refuses when the registry will not say.
reg_state() {
  REG_DIGEST=""
  if docker buildx imagetools inspect --raw "$1" >"$scratch/raw" 2>"$scratch/reg.err"; then
    REG=present
    REG_DIGEST="sha256:$(sha256_of "$scratch/raw")"
    return 0
  fi
  case "$(cat "$scratch/reg.err")" in
    *"not found"* | *"manifest unknown"* | *MANIFEST_UNKNOWN* | *NAME_UNKNOWN*)
      REG=absent
      return 0
      ;;
  esac
  # ghcr.io answers 403 for a package that does not exist yet as for one this login may not read. Ask GitHub.
  if ! gh api "$(package_api)" >/dev/null 2>"$scratch/pkg.err" && grep -q 'HTTP 404' "$scratch/pkg.err"; then
    REG=absent
    return 0
  fi
  refuse "cannot tell whether $1 exists: $(tr '\n' ' ' <"$scratch/reg.err" | cut -c1-300)
  Log in to $reg_host with a token that may read and write packages (docker login $reg_host), or let gh read packages (gh auth refresh -s read:packages), and run again."
}

# is_candidate <platform> <local image ID> <local tag>: true when $scratch/raw, just read from the registry, is that
# image. Sets PLAT_DIGEST and CONF_DIGEST. A push keeps the manifest digest of an image in the containerd image
# store (its ID) and the config digest of one in the classic store (its ID). Failing both, the layers, creation time
# and labels must be the local image's.
is_candidate() {
  local os="${1%/*}" arch="${1#*/}" id="$2" top="$REG_DIGEST"
  PLAT_DIGEST="$REG_DIGEST"
  CONF_DIGEST=""
  if jq -e '.manifests' "$scratch/raw" >/dev/null 2>&1; then
    PLAT_DIGEST="$(jq -r --arg os "$os" --arg arch "$arch" '[.manifests[] | select(.platform.os == $os and .platform.architecture == $arch)] | if length == 1 then .[0].digest else "" end' "$scratch/raw")"
    [ -n "$PLAT_DIGEST" ] || return 1
    docker buildx imagetools inspect --raw "$IMAGE_REPO@$PLAT_DIGEST" >"$scratch/raw" 2>"$scratch/reg.err" || return 1
  fi
  CONF_DIGEST="$(jq -r '.config.digest // empty' "$scratch/raw")"
  [ "$top" != "$id" ] && [ "$PLAT_DIGEST" != "$id" ] && [ "$CONF_DIGEST" != "$id" ] || return 0
  local remote here
  remote="$(docker buildx imagetools inspect --format '{{json .Image}}' "$IMAGE_REPO@$PLAT_DIGEST" 2>/dev/null |
    jq -c '{os, architecture, created, layers: .rootfs.diff_ids, labels: (.config.Labels // {})}' 2>/dev/null)" || return 1
  here="$(docker image inspect --format '{{json .}}' "$3" |
    jq -c '{os: .Os, architecture: .Architecture, created: .Created, layers: .RootFS.Layers, labels: (.Config.Labels // {})}')" || return 1
  [ -n "$remote" ] && [ "$remote" = "$here" ] || return 1
  warn "$IMAGE_REPO@$PLAT_DIGEST is not byte-identical to $3, but has its layers, creation time and labels"
}

# index_is <amd64 digest> <arm64 digest>: true when $scratch/raw is an index of exactly those two manifests.
index_is() {
  jq -e --arg a "$1" --arg b "$2" '(.manifests | length) == 2
    and ([.manifests[] | select(.platform.os == "linux" and .platform.architecture == "amd64") | .digest] == [$a])
    and ([.manifests[] | select(.platform.os == "linux" and .platform.architecture == "arm64") | .digest] == [$b])' \
    "$scratch/raw" >/dev/null 2>&1
}

# release_state: REL=absent, draft or published, the release as gh shows it in $scratch/release.json.
release_state() {
  if gh release view "$tag" -R "$GITHUB_REPO" --json isDraft,tagName,targetCommitish,url,assets >"$scratch/release.json" 2>"$scratch/gh.err"; then
    REL=published
    [ "$(jq -r .isDraft "$scratch/release.json")" != true ] || REL=draft
    REL_TARGET="$(jq -r .targetCommitish "$scratch/release.json")"
  elif grep -q 'release not found' "$scratch/gh.err"; then
    REL=absent
    REL_TARGET=""
    echo '{"assets": []}' >"$scratch/release.json"
  else
    refuse "cannot read the releases of $GITHUB_REPO: $(tr '\n' ' ' <"$scratch/gh.err")"
  fi
}

remote_tag_commit() {
  local refs
  refs="$(git ls-remote origin "refs/tags/$tag" "refs/tags/$tag^{}")" || refuse "cannot list the tags on origin"
  awk -v t="refs/tags/$tag" '$2 == t {plain = $1} $2 == t "^{}" {peeled = $1} END {print (peeled != "" ? peeled : plain)}' <<<"$refs"
}
local_tag_commit() { git rev-parse -q --verify "refs/tags/$tag^{commit}" || true; }

# The source archive's parts, in order (set once the release manifest is checked).
SOURCE_PARTS=""
source_parts() { printf '%s' "$SOURCE_PARTS"; }
size_words() {
  if [ $(($1 % 1073741824)) = 0 ]; then echo "$(($1 / 1073741824)) GiB"; elif [ $(($1 % 1048576)) = 0 ]; then echo "$(($1 / 1048576)) MiB"; else echo "$1 bytes"; fi
}

# The release files known before anything is pushed, the source archive first (the largest, the likeliest to fail).
static_assets() {
  local p f
  source_parts
  for p in $PLATFORMS; do
    for f in sbom.spdx.json components.json THIRD-PARTY-NOTICES.txt manifest.json; do echo "$P-${p//\//-}.$f"; done
  done
  echo "$P-release-manifest.json"
  echo "$P-MPL-2.0.txt"
  echo "$P-NOTICE.md"
}
all_assets() {
  static_assets
  echo "$P-revisions.json"
  echo SHA256SUMS
}

# --- Checks: nothing below publishes until every one has passed --------------------------------------------------
if [ "$DRY_RUN" = 1 ]; then
  log "make release $version, dry run: every check, then the publishing commands printed, not run"
else
  log "make release $version"
fi
for t in git jq curl docker gh python3; do command -v "$t" >/dev/null 2>&1 || refuse "$t is missing"; done
case "$(docker buildx imagetools create --help 2>&1 || true)" in
  *--annotation*) ;;
  *) refuse "this Docker Buildx cannot annotate an image index (docker buildx imagetools create --annotation); update it" ;;
esac
gh auth status >/dev/null 2>&1 || refuse "gh is not logged in (gh auth login): it reads and creates the GitHub release"
docker_config="${DOCKER_CONFIG:-$HOME/.docker}/config.json"
if ! jq -e --arg h "$reg_host" '((.auths // {}) | has($h)) or ((.credHelpers // {}) | has($h))' "$docker_config" >/dev/null 2>&1; then
  warn "Docker has no login for $reg_host. The push needs one: docker login $reg_host, with a token that may write packages"
fi

log "checkout"
[ -z "$(git status --porcelain)" ] || refuse "the checkout has uncommitted or untracked changes. Release from a clean checkout."
commit="$(git rev-parse HEAD)"
git fetch --quiet origin "+refs/heads/main:refs/remotes/origin/main" || refuse "cannot fetch main from origin"
git merge-base --is-ancestor "$commit" refs/remotes/origin/main ||
  refuse "HEAD ($commit) is not on origin/main. Release only a commit that is merged."
echo "  $commit, on origin/main, clean"

log "candidates"
[ -f "$manifest" ] || refuse "no $manifest. Build both platforms (make candidate VERSION=$version, for linux/amd64 then linux/arm64), then make manifest VERSION=$version"
VERSION="$version" "$ROOT/scripts/release-manifest.sh" --check ||
  refuse "$manifest does not match the candidates, their evidence or this checkout (above)"
manifest_sha="$(sha256_of "$manifest")"
[ "$(mf .version)" = "$version" ] && [ "$(mf .distribution.commit)" = "$commit" ] || refuse "$manifest is not for $version at $commit"
# As many parts as the tar's size takes, the last one shorter
tar_bytes="$(mf .source_archive.bytes)"
[[ "$tar_bytes" =~ ^[0-9]+$ ]] || refuse "$manifest gives no size of the source archive"
parts=$(((tar_bytes + PART_BYTES - 1) / PART_BYTES))
[ "$parts" -ge 1 ] || parts=1
[ "$parts" -le 999 ] || refuse "the source archive would be $parts parts of $PART_BYTES bytes, more than a release can hold"
for ((i = 1; i <= parts; i++)); do SOURCE_PARTS="$SOURCE_PARTS$(printf '%s-src.tar.part%03d' "$P" "$i")"$'\n'; done
echo "  source archive: $tar_bytes bytes, released in $parts part(s) of at most $(size_words "$PART_BYTES")"
for p in $PLATFORMS; do
  t="$(mf ".platforms[\"$p\"].image.tag")"
  src="$(docker image inspect --format '{{index .Config.Labels "org.opencontainers.image.source"}}' "$t")"
  [ "$src" = "$SOURCE_URL" ] ||
    refuse "$p: the image's org.opencontainers.image.source label is '$src', not $SOURCE_URL, so the package would not be linked to the repository"
done

if [ -f "$record" ]; then
  refuse "$version is released already ($(jq -r .release_url "$record"); $record). A version is never published twice."
fi
if [ -f "$journal" ]; then
  first="$(head -n 1 "$journal")"
  case "$first" in
    *" start commit=$commit manifest=$manifest_sha") resuming=1 ;;
    *) refuse "$journal is from a release of other candidates or another commit ($first). See docs/release.md, Recovery." ;;
  esac
  log "resuming the release begun ${first%% *}: every step checks what is published already"
elif [ "${SIO_RESUME:-}" = 1 ]; then
  resuming=1
  log "SIO_RESUME=1: whatever is published already must match exactly"
fi

log "what exists of $version"
existing=""
lt="$(local_tag_commit)"
rt="$(remote_tag_commit)"
[ -z "$lt" ] || existing="$existing"$'\n'"  git tag $tag in this clone, at $lt"
[ -z "$rt" ] || existing="$existing"$'\n'"  git tag $tag on origin, at $rt"
release_state
[ "$REL" = absent ] || existing="$existing"$'\n'"  GitHub release $tag ($REL, for $REL_TARGET)"
for p in $PLATFORMS; do
  ref="$IMAGE_REPO:$version-${p//\//-}"
  reg_state "$ref"
  if [ "$REG" = present ]; then
    existing="$existing"$'\n'"  image $ref ($REG_DIGEST)"
    if [ "$resuming" = 1 ]; then
      is_candidate "$p" "$(mf ".platforms[\"$p\"].image.id")" "$(mf ".platforms[\"$p\"].image.tag")" ||
        refuse "$ref holds $REG_DIGEST, which is not the $p candidate. Never overwritten; see docs/release.md, Recovery."
      printf -v "have_${p//[\/-]/_}" '%s' "$PLAT_DIGEST"
    fi
  fi
done
reg_state "$IMAGE_REPO:$version"
if [ "$REG" = present ]; then
  existing="$existing"$'\n'"  image $IMAGE_REPO:$version ($REG_DIGEST)"
  if [ "$resuming" = 1 ]; then
    a="$(pvar have linux/amd64)"
    b="$(pvar have linux/arm64)"
    [ -n "$a" ] && [ -n "$b" ] && index_is "$a" "$b" ||
      refuse "$IMAGE_REPO:$version exists and is not the index of the two pushed candidates. Never overwritten; see docs/release.md, Recovery."
  fi
fi
if [ -z "$existing" ]; then
  echo "  nothing: no tag, release or image"
elif [ "$resuming" = 0 ]; then
  refuse "$version exists already:$existing
A version is never republished or overwritten. If this is an interrupted make release of these candidates whose journal is lost, SIO_RESUME=1 continues it; see docs/release.md, Recovery."
else
  echo "  published by the interrupted run, and matching:$existing"
  [ "$lt" = "" ] || [ "$lt" = "$commit" ] || refuse "the tag $tag in this clone points at $lt, not $commit"
  [ "$rt" = "" ] || [ "$rt" = "$commit" ] || refuse "the tag $tag on origin points at $rt, not $commit. Never moved; see docs/release.md, Recovery."
  [ "$REL" = absent ] || [ "$REL_TARGET" = "$commit" ] || refuse "the GitHub release $tag is for $REL_TARGET, not $commit"
  extra="$(comm -23 <(jq -r '.assets[].name' "$scratch/release.json" | LC_ALL=C sort) <(all_assets | LC_ALL=C sort) | xargs)"
  [ -z "$extra" ] || refuse "the GitHub release $tag holds $extra, which this run does not release: parts of the source archive cut at another SIO_SOURCE_PART_BYTES, or a file added by hand. Never replaced; see docs/release.md, Recovery."
fi

# The first publication of a package is private on ghcr.io; say so now rather than after the push.
code="$(http_get "https://$reg_host/token?scope=repository:$reg_name:pull&service=$reg_host" "$scratch/probe")"
if [ "$code" = 200 ]; then
  echo "  $IMAGE_REPO can be read without credentials"
else
  warn "$IMAGE_REPO cannot be read without credentials yet (HTTP $code): it does not exist or is private. A package's first push makes it private; the run stops at the checks without credentials and says how to make it public."
fi
log "all checks passed"

# --- Publishing ----------------------------------------------------------------------------------------------------
if [ "$DRY_RUN" != 1 ]; then
  mkdir -p "$rel"
  [ -f "$journal" ] || printf '%s start commit=%s manifest=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$commit" "$manifest_sha" >"$journal"
fi

stage_copy() { cmp -s "$1" "$assets/$2" 2>/dev/null || cp "$1" "$assets/$2"; }
step_stage() {
  log "1. release files, staged in $assets (local)"
  mkdir -p "$assets"
  local p f n size
  for p in $PLATFORMS; do
    for f in sbom.spdx.json components.json THIRD-PARTY-NOTICES.txt manifest.json; do stage_copy "$out/${p//\//-}/$f" "$P-${p//\//-}.$f"; done
  done
  stage_copy "$manifest" "$P-release-manifest.json"
  stage_copy licenses/MPL-2.0.txt "$P-MPL-2.0.txt"
  stage_copy licenses/NOTICE.md "$P-NOTICE.md"
  # The source archive, the tar the release manifest names, cut into parts: as one file it is over GitHub's limit.
  # A plain cut, so the same tar always gives the same parts. Parts staged already are kept if, joined, they are
  # that tar; otherwise all are written again. Parts of another cut are removed (here, not from the release).
  local tar_file tar_sha started
  tar_file="$out/$(mf .source_archive.path)"
  tar_sha="$(mf .source_archive.sha256)"
  started="$SECONDS"
  python3 -I -c '
import hashlib, os, sys
tar, want_sha, want_bytes, part_bytes, assets, base = sys.argv[1:7]
want_bytes, part_bytes = int(want_bytes), int(part_bytes)
size = os.stat(tar).st_size
if size != want_bytes:
    sys.exit(f"{tar} has {size} bytes; the release manifest says {want_bytes}")
n = max(1, -(-size // part_bytes))
parts =[("%s.part%03d" % (base, i + 1), min(part_bytes, size - i * part_bytes)) for i in range(n)]
names = {name for name, _ in parts}
for f in sorted(os.listdir(assets)):
    if f.startswith(base + ".part") and f not in names:
        os.remove(os.path.join(assets, f))
        print(f"  removed {f}, a part of another cut")
BLOCK = 1 << 20

def staged():
    joined = hashlib.sha256()
    for name, length in parts:
        p = os.path.join(assets, name)
        if not os.path.isfile(p) or os.path.getsize(p) != length:
            return False
        with open(p, "rb") as f:
            for block in iter(lambda: f.read(BLOCK), b""):
                joined.update(block)
    return joined.hexdigest() == want_sha

if staged():
    print(f"  {base}: staged already in {n} part(s) that join into it")
    sys.exit(0)
whole = hashlib.sha256()
with open(tar, "rb") as src:
    for name, length in parts:
        with open(os.path.join(assets, name + ".tmp"), "wb") as dst:
            left = length
            while left:
                block = src.read(min(BLOCK, left))
                if not block:
                    sys.exit(f"{tar} ended early")
                whole.update(block)
                dst.write(block)
                left -= len(block)
    if src.read(1) or whole.hexdigest() != want_sha:
        for name, _ in parts:
            os.remove(os.path.join(assets, name + ".tmp"))
        sys.exit(f"{tar} changed while it was cut into parts: it is not the archive the release manifest names")
for name, _ in parts:
    os.replace(os.path.join(assets, name + ".tmp"), os.path.join(assets, name))
print(f"  {base}: cut into {n} part(s) of at most {part_bytes} bytes")
' "$tar_file" "$tar_sha" "$(mf .source_archive.bytes)" "$PART_BYTES" "$assets" "$P-src.tar" ||
    refuse "the source archive could not be staged (above)"
  echo "  joined in order, the parts are $(basename "$tar_file"), sha256 $tar_sha ($((SECONDS - started)) s)"
  for n in $(static_assets); do
    size="$(wc -c <"$assets/$n" | tr -d ' ')"
    [ "$size" -lt "$ASSET_LIMIT" ] || refuse "$n is $size bytes; GitHub takes release files under 2 GiB"
    printf '  %-58s %12s bytes\n' "$n" "$size"
  done
}

step_draft() {
  log "2. draft release $tag (visible to maintainers only until it is published)"
  release_state
  case "$REL" in
    absent)
      printf 'Draft of Superit Office %s. make release replaces this text when it publishes the release.\n' "$version" >"$rel/notes.md"
      run gh release create "$tag" -R "$GITHUB_REPO" --draft --target "$commit" --title "Superit Office $version" --notes-file "$rel/notes.md"
      note_done draft
      ;;
    *) echo "  $tag exists ($REL), for $REL_TARGET" ;;
  esac
}

# step_upload <name>...: attach each staged file to the draft unless it is there already, identical. Never replaces.
step_upload() {
  release_state
  local n f want have state size digest
  for n in "$@"; do
    f="$assets/$n"
    if [ ! -f "$f" ]; then
      [ "$DRY_RUN" = 1 ] || die "$f is missing"
      run gh release upload "$tag" "$f" -R "$GITHUB_REPO"
      continue
    fi
    want="sha256:$(sha256_of "$f")"
    have="$(jq -r --arg n "$n" '.assets[] | select(.name == $n) | "\(.state) \(.size) \(.digest // "-")"' "$scratch/release.json")"
    if [ -z "$have" ]; then
      [ "$REL" != published ] || refuse "the published release $tag has no $n"
      run gh release upload "$tag" "$f" -R "$GITHUB_REPO"
      note_done "upload $n $want"
      continue
    fi
    read -r state size digest <<<"$have"
    [ "$state" = uploaded ] ||
      refuse "$n on $tag is an unfinished upload ($state). Delete it from the draft (gh release delete-asset $tag $n -R $GITHUB_REPO) and run again."
    if [ "$digest" != "-" ]; then
      [ "$digest" = "$want" ] || refuse "$n on $tag is $digest, not $want. Never replaced; see docs/release.md, Recovery."
    else
      [ "$size" = "$(wc -c <"$f" | tr -d ' ')" ] || refuse "$n on $tag has $size bytes, not those of $f. Never replaced; see docs/release.md, Recovery."
    fi
    echo "  $n: on $tag already, identical"
  done
}

step_platforms() {
  log "4. platform images"
  local p s ref local_tag id
  for p in $PLATFORMS; do
    s="${p//\//-}"
    ref="$IMAGE_REPO:$version-$s"
    local_tag="$(mf ".platforms[\"$p\"].image.tag")"
    id="$(mf ".platforms[\"$p\"].image.id")"
    reg_state "$ref"
    if [ "$REG" = present ]; then
      is_candidate "$p" "$id" "$local_tag" || refuse "$ref holds $REG_DIGEST, not the candidate $id. Never overwritten; see docs/release.md, Recovery."
      echo "  $ref is the candidate already ($PLAT_DIGEST)"
    else
      run docker tag "$local_tag" "$ref"
      run docker push "$ref"
      if [ "$DRY_RUN" = 1 ]; then
        PLAT_DIGEST="<digest of the pushed $p manifest>"
        CONF_DIGEST=""
        [ "$(mf ".platforms[\"$p\"].build.image_store")" != containerd ] || PLAT_DIGEST="$id"
      else
        reg_state "$ref"
        [ "$REG" = present ] && is_candidate "$p" "$id" "$local_tag" ||
          die "$ref was pushed but does not read back as the candidate $id. Stop and inspect it (docs/release.md, Recovery)."
        note_done "push $ref $PLAT_DIGEST"
      fi
    fi
    printf -v "digest_${s//-/_}" '%s' "$PLAT_DIGEST"
    printf -v "config_${s//-/_}" '%s' "$CONF_DIGEST"
  done
}

step_index() {
  log "5. index $IMAGE_REPO:$version (linux/amd64 and linux/arm64, by digest; no latest)"
  local ref="$IMAGE_REPO:$version" a b t
  a="$(pvar digest linux/amd64)"
  b="$(pvar digest linux/arm64)"
  INDEX_DIGEST=""
  reg_state "$ref"
  if [ "$REG" = present ]; then
    index_is "$a" "$b" || refuse "$ref exists and is not the index of $a and $b. Never overwritten; see docs/release.md, Recovery."
    INDEX_DIGEST="$REG_DIGEST"
    echo "  $ref exists already: $INDEX_DIGEST"
    return 0
  fi
  # Annotations on the index: ghcr.io shows the description and links the package to the source repository by them.
  t="$(mf '.platforms["linux/amd64"].image.tag')"
  lbl() { docker image inspect --format "{{index .Config.Labels \"$1\"}}" "$t"; }
  run docker buildx imagetools create --tag "$ref" \
    --annotation "index:org.opencontainers.image.source=$SOURCE_URL" \
    --annotation "index:org.opencontainers.image.version=$version" \
    --annotation "index:org.opencontainers.image.revision=$commit" \
    --annotation "index:org.opencontainers.image.title=$(lbl org.opencontainers.image.title)" \
    --annotation "index:org.opencontainers.image.description=$(lbl org.opencontainers.image.description)" \
    --annotation "index:org.opencontainers.image.licenses=$(lbl org.opencontainers.image.licenses)" \
    --annotation "index:org.opencontainers.image.vendor=$(lbl org.opencontainers.image.vendor)" \
    "$IMAGE_REPO@$a" "$IMAGE_REPO@$b"
  [ "$DRY_RUN" != 1 ] || return 0
  reg_state "$ref"
  [ "$REG" = present ] && index_is "$a" "$b" || die "$ref was created but does not read back as the index of $a and $b. Inspect it (docs/release.md, Recovery)."
  INDEX_DIGEST="$REG_DIGEST"
  note_done "index $ref $INDEX_DIGEST"
}

step_revisions() {
  log "7. revisions, digests and checksums, added to the draft"
  if [ -z "$INDEX_DIGEST" ]; then
    echo "  (written once the index digest is known: $assets/$P-revisions.json, $assets/SHA256SUMS, $rel/notes.md)"
    step_upload "$P-revisions.json" SHA256SUMS
    return 0
  fi
  local n
  (cd "$assets" && for n in $(static_assets); do printf '%s  %s\n' "$(sha256_of "$n")" "$n"; done) >"$scratch/sums"
  for n in $(source_parts); do
    printf '%s %s %s\n' "$n" "$(awk -v f="$n" '$2 == f {print $1}' "$scratch/sums")" "$(wc -c <"$assets/$n" | tr -d ' ')"
  done | jq -R -s 'split("\n") | map(select(length > 0) | split(" ") | {file: .[0], sha256: .[1], bytes: (.[2] | tonumber)})' >"$scratch/parts.json"
  jq -n --arg version "$version" --arg tag "$tag" --arg commit "$commit" --arg repo "$SOURCE_URL" \
    --arg image "$IMAGE_REPO" --arg index "$INDEX_DIGEST" \
    --arg a "$(pvar digest linux/amd64)" --arg ac "$(pvar config linux/amd64)" \
    --arg b "$(pvar digest linux/arm64)" --arg bc "$(pvar config linux/arm64)" \
    --arg archive "$P-src.tar" --slurpfile parts "$scratch/parts.json" \
    --arg manifest_file "$P-release-manifest.json" --arg manifest_sha "$manifest_sha" \
    --slurpfile m "$manifest" --slurpfile l "$LOCK" \
    'def platform($p; $d; $c): {tag: ($image + ":" + $version + "-" + ($p | sub("/"; "-"))), manifest_digest: $d,
       config_digest: (if $c == "" then null else $c end), candidate_image_id: $m[0].platforms[$p].image.id,
       engine_key: $m[0].platforms[$p].engine.key, built: $m[0].platforms[$p].build.execution,
       built_on: $m[0].platforms[$p].build.host_platform};
     {version: $version,
      source: {repository: $repo, tag: $tag, commit: $commit},
      upstream: ($m[0].upstream + {reference_image: $l[0].upstream.reference_image}),
      lock_sha256: $m[0].distribution.lock_sha256,
      image: {index: ($image + ":" + $version), digest: $index, pinned: ($image + "@" + $index),
              platforms: {"linux/amd64": platform("linux/amd64"; $a; $ac), "linux/arm64": platform("linux/arm64"; $b; $bc)}},
      base_image: ($l[0].base_images.ubuntu | {reference, index_digest, platforms}),
      source_archive: {file: $archive, sha256: $m[0].source_archive.sha256, bytes: $m[0].source_archive.bytes,
                       parts: $parts[0], join: ("cat " + $archive + ".part* > " + $archive)},
      release_manifest: {file: $manifest_file, sha256: $manifest_sha}}' >"$assets/$P-revisions.json"
  { cat "$scratch/sums" && printf '%s  %s\n' "$(sha256_of "$assets/$P-revisions.json")" "$P-revisions.json"; } >"$assets/SHA256SUMS"
  write_notes
  step_upload "$P-revisions.json" SHA256SUMS
}

write_notes() {
  local a b checks parts count src_files note=""
  # What this version fixes or changes, in its own words, when the commit has them (docs/release-notes/<version>.md).
  [ ! -f "docs/release-notes/$version.md" ] || note="$(cat "docs/release-notes/$version.md")"$'\n\n'
  a="$(pvar digest linux/amd64)"
  b="$(pvar digest linux/arm64)"
  parts="$(source_parts)"
  count="$(wc -l <<<"$parts" | tr -d ' ')"
  src_files="\`$(head -n 1 <<<"$parts")\`"
  [ "$count" = 1 ] || src_files="$src_files to \`$(tail -n 1 <<<"$parts")\`, $count files"
  # How each platform passed the WOPI checks: as deployed, or under emulation with an option the manifest accepted.
  checks="$(jq -r '.platforms | to_entries[] | .key as $p | .value.wopi |
    if .as_deployed then "- \($p): passed as deployed (\(.execution // "native or emulated, not recorded")), and the licence and asset checks."
    else "- \($p): passed only under emulation, with \(.extra_params_added | map("`" + . + "`") | join(" ")) added to the deployment'"'"'s options (accepted by `\(.accepted_by)`), and the licence and asset checks. Its document processes ran without their seccomp lockdown, which the emulation refuses. It has not been checked as deployed on a \($p) host." end' "$manifest")"
  cat >"$rel/notes.md" <<EOF
Superit Office $version, built from Collabora Online $(mf .upstream.tag) (revision $(mf .upstream.revision | cut -c1-10)) and its LibreOffice-based office core, from the sources in \`sources.lock.json\` at $tag.

$note\`\`\`
docker pull $IMAGE_REPO:$version
docker pull $IMAGE_REPO@$INDEX_DIGEST
\`\`\`

One image index for two platforms, with no \`latest\` tag:

| Platform | Manifest digest |
| --- | --- |
| linux/amd64 | \`$a\` |
| linux/arm64 | \`$b\` |

## Files

- $src_files: the complete corresponding source, one tar cut into parts of $(size_words "$PART_BYTES") (the last one shorter), because GitHub takes release files under 2 GiB. Join them in order, and check the result against the digest the release manifest names:

  \`\`\`
  cat $P-src.tar.part* > $P-src.tar
  echo "$(mf .source_archive.sha256)  $P-src.tar" | sha256sum -c -
  \`\`\`

  On macOS, \`shasum -a 256 -c -\`. The tar holds the upstream source and the office core's translations, every third-party tarball the office core used, and this repository at $tag. \`BUILDING.md\` inside says how to rebuild the image.
- \`$P-linux-amd64.sbom.spdx.json\`, \`$P-linux-arm64.sbom.spdx.json\`: a software bill of materials for each platform.
- \`$P-linux-amd64.components.json\`, \`$P-linux-arm64.components.json\`: the components built from source, which a package scanner misses.
- \`$P-linux-amd64.THIRD-PARTY-NOTICES.txt\`, \`$P-linux-arm64.THIRD-PARTY-NOTICES.txt\`: licences and notices of what each image contains.
- \`$P-MPL-2.0.txt\`, \`$P-NOTICE.md\`: the licence of this distribution and its notice.
- \`$P-release-manifest.json\` and \`$P-linux-*.manifest.json\`: what was built, from which sources, on which builder, and the results of its checks.
- \`$P-revisions.json\`: the source tag and commit, the upstream revision, the lock, every image digest, and the source archive's parts.
- \`SHA256SUMS\`: checksums of every file above, each part of the source archive included (\`sha256sum -c SHA256SUMS\`).

Before publication, against Superit Drive's WOPI checks, which also load the editor page and the scripts and stylesheets it names over HTTP, and the automated licence and asset checks:

$checks

The licence and asset checks are not a legal opinion.
EOF
}

step_tag() {
  log "8. git tag $tag"
  local lt rt
  lt="$(local_tag_commit)"
  if [ -z "$lt" ]; then
    run git tag -a "$tag" -m "Superit Office $version" "$commit"
  elif [ "$lt" != "$commit" ]; then
    refuse "the tag $tag in this clone points at $lt, not $commit"
  fi
  rt="$(remote_tag_commit)"
  if [ -z "$rt" ]; then
    run git push origin "refs/tags/$tag"
    note_done "tag $tag $commit"
  elif [ "$rt" != "$commit" ]; then
    refuse "the tag $tag on origin points at $rt, not $commit. Never moved; see docs/release.md, Recovery."
  else
    echo "  $tag is on origin already, at $commit"
  fi
}

step_publish() {
  log "9. publish release $tag"
  release_state
  if [ "$REL" = published ]; then
    echo "  published already: $(jq -r .url "$scratch/release.json")"
    return 0
  fi
  if [ "$DRY_RUN" != 1 ]; then
    local want have
    want="$(all_assets | LC_ALL=C sort)"
    have="$(jq -r '.assets[].name' "$scratch/release.json" | LC_ALL=C sort)"
    [ "$have" = "$want" ] || refuse "the draft $tag does not hold exactly the release files. It differs in: $(comm -3 <(echo "$have") <(echo "$want") | tr -d '\t' | tr '\n' ' ')"
  fi
  run gh release edit "$tag" -R "$GITHUB_REPO" --draft=false --verify-tag --notes-file "$rel/notes.md"
  note_done publish
}

pass() { printf '  \033[32mPASS\033[0m  %s\n' "$*"; }
fail() {
  printf '  \033[31mFAIL\033[0m  %s\n' "$*"
  vfailed=1
}

# Before the tag and the release make the version public: the index and both platforms must be pullable by anyone.
step_pull_check() {
  log "6. the image, pulled without credentials, before anything announces it"
  if [ "$DRY_RUN" = 1 ]; then
    echo "  then fetch the index and both platform manifests and configurations of $IMAGE_REPO:$version with an anonymous token,"
    echo "  and stop here if the package is private (the first push of a package makes it private)"
    return 0
  fi
  vfailed=0
  local code token p d cfg linked private=0
  local accept_index='Accept: application/vnd.oci.image.index.v1+json, application/vnd.docker.distribution.manifest.list.v2+json'
  local accept_manifest='Accept: application/vnd.oci.image.manifest.v1+json, application/vnd.docker.distribution.manifest.v2+json'
  code="$(http_get "https://$reg_host/token?scope=repository:$reg_name:pull&service=$reg_host" "$scratch/token.json")"
  token="$(jq -r '.token // empty' "$scratch/token.json" 2>/dev/null || true)"
  if [ "$code" != 200 ] || [ -z "$token" ]; then
    fail "$reg_host gives no anonymous pull token for $reg_name (HTTP $code)"
    private=1
  else
    code="$(http_get "https://$reg_host/v2/$reg_name/manifests/$version" "$scratch/index.json" "Authorization: Bearer $token" "$accept_index")"
    if [ "$code" != 200 ]; then
      fail "$IMAGE_REPO:$version: HTTP $code without credentials"
      private=1
    elif [ "sha256:$(sha256_of "$scratch/index.json")" != "$INDEX_DIGEST" ]; then
      fail "$IMAGE_REPO:$version serves sha256:$(sha256_of "$scratch/index.json"), not $INDEX_DIGEST"
    else
      pass "$IMAGE_REPO:$version is the index $INDEX_DIGEST"
      for p in $PLATFORMS; do
        d="$(pvar digest "$p")"
        code="$(http_get "https://$reg_host/v2/$reg_name/manifests/$d" "$scratch/m.json" "Authorization: Bearer $token" "$accept_manifest")"
        if [ "$code" != 200 ] || [ "sha256:$(sha256_of "$scratch/m.json")" != "$d" ]; then
          fail "$p manifest $d: HTTP $code"
          continue
        fi
        cfg="$(jq -r .config.digest "$scratch/m.json")"
        code="$(http_get "https://$reg_host/v2/$reg_name/blobs/$cfg" "$scratch/c.json" "Authorization: Bearer $token")"
        if [ "$code" = 200 ] && [ "sha256:$(sha256_of "$scratch/c.json")" = "$cfg" ] &&
          [ "$(jq -r '.os + "/" + .architecture' "$scratch/c.json")" = "$p" ]; then
          pass "$p: manifest $d and its configuration"
        else
          fail "$p configuration $cfg: HTTP $code"
        fi
      done
    fi
  fi
  # The link to the repository comes from the images' source label. Reading it needs gh's read:packages scope.
  if linked="$(gh api "$(package_api)" --jq '.repository.full_name // ""' 2>/dev/null)"; then
    if [ "$linked" = "$GITHUB_REPO" ]; then pass "the package is connected to $GITHUB_REPO"; else fail "the package is connected to '${linked:-no repository}', not $GITHUB_REPO"; fi
  else
    echo "  NOTE  cannot read the package settings (gh needs read:packages); check that $(package_settings_url) shows it connected to $GITHUB_REPO"
  fi
  if [ "$private" = 1 ]; then
    cat <<EOF
        Nobody can pull $IMAGE_REPO without credentials yet. GitHub makes a package private when it is first
        pushed, and a normal token cannot change that through the API. Do it once, by hand:
          1. open $(package_settings_url)
          2. check that it is connected to $GITHUB_REPO
          3. under Danger Zone, change the visibility to Public
        Then run make release VERSION=$version again. It finds the images pushed and continues from here.
        The tag and the release are not published yet.
EOF
  fi
  [ "$vfailed" = 0 ]
}

step_download_check() {
  log "10. the release, downloaded without credentials"
  if [ "$DRY_RUN" = 1 ]; then
    echo "  then read release $tag from the GitHub API and download every file of it, sending no credentials, compare each with the staged file,"
    echo "  and check that the downloaded parts of the source archive join into the tar the release manifest names"
    return 0
  fi
  vfailed=0
  local code n joined=1 hasher
  code="$(http_get "https://api.github.com/repos/$GITHUB_REPO/releases/tags/$tag" "$scratch/rel.json" 'Accept: application/vnd.github+json')"
  RELEASE_URL=""
  if [ "$code" = 200 ] && [ "$(jq -r .draft "$scratch/rel.json")" = false ]; then
    RELEASE_URL="$(jq -r .html_url "$scratch/rel.json")"
    pass "release $tag is public: $RELEASE_URL"
    [ "$(jq -r '[.assets[].name] | sort | join(" ")' "$scratch/rel.json")" = "$(all_assets | LC_ALL=C sort | tr '\n' ' ' | sed 's/ $//')" ] ||
      fail "release $tag lists other files than the staged ones"
    # The parts, as downloaded, are joined into a digest as a recipient joins them, without a second copy on disk.
    mkfifo "$scratch/joined"
    sha256_stdin <"$scratch/joined" >"$scratch/joined.sha" &
    hasher=$!
    exec 3>"$scratch/joined"
    for n in $(all_assets); do
      code="$(http_get "https://github.com/$GITHUB_REPO/releases/download/$tag/$n" "$scratch/download")"
      if [ "$code" = 200 ] && [ "$(sha256_of "$scratch/download")" = "$(sha256_of "$assets/$n")" ]; then
        pass "download $n"
      else
        fail "download $n: HTTP $code, or not the staged file"
        case "$n" in "$P-src.tar.part"*) joined=0 ;; esac
      fi
      case "$n" in "$P-src.tar.part"*) [ ! -f "$scratch/download" ] || cat "$scratch/download" >&3 ;; esac
      rm -f "$scratch/download"
    done
    exec 3>&-
    wait "$hasher"
    if [ "$joined" = 1 ] && [ "$(cat "$scratch/joined.sha")" = "$(mf .source_archive.sha256)" ]; then
      pass "the downloaded parts join into $P-src.tar, sha256 $(mf .source_archive.sha256), as the release manifest names"
    else
      fail "the downloaded parts do not join into $P-src.tar of the release manifest"
    fi
  else
    fail "release $tag is not public (HTTP $code)"
  fi
  [ "$vfailed" = 0 ]
}

step_record() {
  jq -n --arg version "$version" --arg tag "$tag" --arg commit "$commit" --arg url "$RELEASE_URL" \
    --arg index_ref "$IMAGE_REPO:$version" --arg index "$INDEX_DIGEST" --arg image "$IMAGE_REPO" \
    --arg a "$(pvar digest linux/amd64)" --arg b "$(pvar digest linux/arm64)" \
    --arg manifest_sha "$manifest_sha" --arg when "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
    '{version: $version, tag: $tag, commit: $commit, release_url: $url,
      image: {index: $index_ref, digest: $index, pinned: ($image + "@" + $index),
              platforms: {"linux/amd64": $a, "linux/arm64": $b}},
      release_manifest_sha256: $manifest_sha, verified_without_credentials_at: $when}' >"$record.part"
  mv "$record.part" "$record"
  note_done record
  log "released Superit Office $version"
  echo "  index    $IMAGE_REPO:$version"
  echo "  digest   $INDEX_DIGEST"
  echo "  release  $RELEASE_URL"
  echo "  record   $record"
  echo "Record the index digest and the release URL in docs/evidence/ and on the release issue."
}

step_stage
step_draft
log "3. release files, uploaded to the draft"
read -r -a static <<<"$(static_assets | tr '\n' ' ')"
step_upload "${static[@]}"
step_platforms
step_index
if ! step_pull_check; then
  echo "stopped: the images of $version are pushed but cannot be pulled without credentials (above). Nothing announces them yet. Fix that and rerun make release VERSION=$version; it continues from here." >&2
  exit 4
fi
step_revisions
step_tag
step_publish
if ! step_download_check; then
  echo "stopped: $tag is published, but its files cannot be downloaded without credentials (above). Rerun make release VERSION=$version once fixed; it only repeats the checks." >&2
  exit 4
fi
if [ "$DRY_RUN" = 1 ]; then
  log "dry run: nothing was published. The DRY RUN lines are the commands make release VERSION=$version would run."
  exit 0
fi
step_record
