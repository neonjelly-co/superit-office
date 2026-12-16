#!/usr/bin/env bash
# Build a local candidate image for PLATFORM from the prepared trees. Never pushes: the image goes to the local
# Docker image store only (--load), and no registry login is read.
#
#   BRANDING=superit  (default) Superit identity from branding/; BRANDING=none builds the unbranded candidate
#   SIO_JOBS          parallel compile jobs (default: all CPUs Docker has)
#   SIO_BUILDER       the Buildx builder (default superit-office, created on first use from build/buildkitd.toml)
#
# This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
# If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
source "$(dirname "$0")/lib.sh"

BRANDING="${BRANDING:-superit}"
VERSION="${VERSION:-0.0.0-candidate}"
key_file="$WORK/engine-key-$PLATFORM_SLUG"
[ -f "$key_file" ] && [ -d "$WORK/tree/engine" ] || die "no prepared tree; run make prepare"
key="$(cat "$key_file")"
engine_dir="$CACHE/engine/$PLATFORM_SLUG-${key:0:16}"

# A builder of our own, so that its build cache (the engine's compile layer and ccache mount, tens of GB) follows
# build/buildkitd.toml rather than the default builder's limit, which other projects on this Docker share. Its step
# logs are not clipped (BuildKit's default stops at 2 MiB): the engine's error is at the end of a much longer log.
builder="${SIO_BUILDER:-superit-office}"
if ! docker buildx inspect "$builder" >/dev/null 2>&1; then
  log "creating the Buildx builder $builder (docker-container driver, build/buildkitd.toml)"
  docker buildx create --name "$builder" --driver docker-container \
    --driver-opt env.BUILDKIT_STEP_LOG_MAX_SIZE=-1 --driver-opt env.BUILDKIT_STEP_LOG_MAX_SPEED=-1 \
    --buildkitd-config "$ROOT/build/buildkitd.toml" --bootstrap >/dev/null
fi

ubuntu_ref="$(lock .base_images.ubuntu.reference)@$(lock .base_images.ubuntu.index_digest)"
node_url="$(lock ".sources.node.platforms[\"$PLATFORM\"].url")"
common_args=(
  --builder "$builder"
  --platform "$PLATFORM"
  --file "$ROOT/build/Dockerfile"
  --build-arg "UBUNTU_IMAGE=$ubuntu_ref"
  --build-arg "APT_SNAPSHOT=$(lock .apt.snapshot)"
  --build-arg "NODE_TARBALL=$(basename "$node_url")"
  --build-arg "NODE_SHA256=$(lock ".sources.node.platforms[\"$PLATFORM\"].sha256")"
  --build-arg "SIO_JOBS=${SIO_JOBS:-}"
  --build-context "node=$CACHE/sources"
  --build-context "engine-src=$WORK/tree/engine"
  --provenance=false
)

started=$(date +%s)
mkdir -p "$WORK/logs"

# --- Engine: built only when no artifact exists for this key --------------------------------------------------
if [ -f "$engine_dir/engine-version" ]; then
  log "engine for $PLATFORM: cached at ${engine_dir#$ROOT/} (key ${key:0:16}), not rebuilding"
else
  log "engine for $PLATFORM: building (key ${key:0:16}). This takes hours; log in .work/logs/engine-$PLATFORM_SLUG.log"
  rm -rf "$engine_dir.part"
  docker buildx build "${common_args[@]}" \
    --target engine-artifact \
    --output "type=local,dest=$engine_dir.part" \
    "$ROOT" 2>&1 | tee "$WORK/logs/engine-$PLATFORM_SLUG.log"
  [ "${PIPESTATUS[0]}" = 0 ] || die "engine build failed; see .work/logs/engine-$PLATFORM_SLUG.log"
  mv "$engine_dir.part" "$engine_dir"
fi

# --- Branding -------------------------------------------------------------------------------------------------
branding_ctx="$WORK/branding"
rm -rf "$branding_ctx"
mkdir -p "$branding_ctx"
online_configure=""
case "$BRANDING" in
  none) log "branding: none (unbranded candidate)" ;;
  superit)
    "$ROOT/scripts/render-branding.sh" "$branding_ctx" "$VERSION"
    online_configure="--with-app-branding=/build/branding/online --with-app-name='Superit Office' --with-vendor=Superit --with-info-url=https://github.com/neonjelly-co/superit-office"
    log "branding: Superit"
    ;;
  *) die "BRANDING must be superit or none" ;;
esac

# --- Server, browser client and runtime image -----------------------------------------------------------------
tag="$CANDIDATE_TAG"
suffix=""
if [ "$BRANDING" = none ]; then
  tag="${tag/candidate-/unbranded-}"
  suffix="-unbranded"
fi
log "image $tag"
docker buildx build "${common_args[@]}" \
  --build-context "engine=$engine_dir" \
  --build-context "online-src=$WORK/tree/online" \
  --build-context "branding=$branding_ctx" \
  --build-arg "ONLINE_CONFIGURE=$online_configure" \
  --build-arg "VERSION=$VERSION" \
  --build-arg "ONLINE_REVISION=$ONLINE_REV" \
  --target runtime \
  --tag "$tag" \
  --load \
  "$ROOT" 2>&1 | tee "$WORK/logs/image-$PLATFORM_SLUG.log"
[ "${PIPESTATUS[0]}" = 0 ] || die "image build failed; see .work/logs/image-$PLATFORM_SLUG.log"

id="$(docker image inspect --format '{{.Id}}' "$tag")"
arch="$(docker image inspect --format '{{.Os}}/{{.Architecture}}' "$tag")"
[ "$arch" = "$PLATFORM" ] || die "built image is $arch, expected $PLATFORM"
{
  echo "tag=$tag"
  echo "id=$id"
  echo "platform=$arch"
  echo "branding=$BRANDING"
  echo "online_revision=$ONLINE_REV"
  echo "engine_key=$key"
  echo "seconds=$(($(date +%s) - started))"
} | tee "$WORK/candidate-$PLATFORM_SLUG$suffix.env"
log "built $tag ($id) in $(($(date +%s) - started)) s. Nothing was pushed."
