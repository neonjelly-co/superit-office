#!/usr/bin/env bash
# Check that this machine can build Superit Office. Needs no registry login and changes nothing.
# Exit 0: ready. Exit 1: something required is missing. Warnings do not fail the check.
# This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
# If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
source "$(dirname "$0")/lib.sh"

# Observed needs of one platform's engine build (docs/evidence/build-status.md): the builder's storage grew by 60 to
# 70 GB. Memory: AMD64 under Rosetta peaked at 6.4 GiB in Docker's VM with SIO_JOBS=8, but native ARM64 ran out of
# memory with 8 jobs in 7.65 GiB (BuildKit itself was killed) and peaked at 7.0 GiB with 6: about 0.9 GiB per compile
# job on top of 1.5 GiB for BuildKit and Docker. Below these the check warns.
MIN_DOCKER_DISK_GIB="${MIN_DOCKER_DISK_GIB:-80}"
MIN_HOST_DISK_GIB="${MIN_HOST_DISK_GIB:-20}"

missing=0
need() {
  if command -v "$1" >/dev/null 2>&1; then
    printf '  %-10s %s\n' "$1" "$(command -v "$1")"
  else
    printf '  %-10s MISSING (%s)\n' "$1" "$2"
    missing=1
  fi
}

log "Tools"
need git "fetching the pinned sources"
need jq "reading sources.lock.json"
need curl "downloads"
need python3 "the WOPI check and the compliance checks"
need tar "source archives"
need docker "builds and checks"
if ! command -v sha256sum >/dev/null 2>&1 && ! command -v shasum >/dev/null 2>&1; then
  echo "  sha256     MISSING (sha256sum or shasum)"
  missing=1
fi
[ "$missing" = 0 ] || die "install the missing tools above"

log "Lock file"
jq -e '.schema == 1' "$LOCK" >/dev/null || die "sources.lock.json is not schema 1"
echo "  online $(lock .sources.online.ref) at $ONLINE_REV"
locked_base="$(lock .base_images.ubuntu.reference)@$(lock .base_images.ubuntu.index_digest)"
grep -q "^ARG UBUNTU_IMAGE=$locked_base\$" "$ROOT/build/Dockerfile" ||
  die "build/Dockerfile's UBUNTU_IMAGE default differs from the lock ($locked_base)"

log "Docker"
docker info >/dev/null 2>&1 || die "the Docker daemon is not running"
docker buildx version >/dev/null 2>&1 || die "Docker Buildx is missing: https://docs.docker.com/build/install-buildx/"
echo "  engine  $(docker version --format '{{.Server.Version}} {{.Server.Os}}/{{.Server.Arch}}')"
echo "  buildx  $(docker buildx version | cut -d' ' -f2)"
builder="${SIO_BUILDER:-superit-office}"
if docker buildx inspect "$builder" >/dev/null 2>&1; then
  echo "  builder $builder, $(docker buildx inspect "$builder" | awk -F': *' '/^Status/ {print $2; exit}')"
else
  echo "  builder $builder, not created yet (make build creates it from build/buildkitd.toml)"
fi
# The platforms of the builder make build uses, or of the current one until that exists.
inspect_out="$(docker buildx inspect "$builder" 2>/dev/null || docker buildx inspect 2>/dev/null || true)"
builder_platforms="$(awk -F': *' '/^Platforms/ {print $2; exit}' <<<"$inspect_out")"
case ",${builder_platforms// /}," in
  *",$PLATFORM,"* | *",$PLATFORM*,"*) ;;
  *) die "the current buildx builder cannot build $PLATFORM (it offers: $builder_platforms)" ;;
esac
native="linux/$(docker version --format '{{.Server.Arch}}')"
if [ "$native" = "$PLATFORM" ]; then
  echo "  target  $PLATFORM, native"
else
  # A builder may list a platform it cannot run. Execute something for it, through Buildx as the build does.
  if printf 'FROM %s\nRUN true\n' "$(lock .base_images.ubuntu.reference)@$(lock .base_images.ubuntu.index_digest)" |
    docker buildx build --quiet --platform "$PLATFORM" --output type=cacheonly - >/dev/null 2>&1; then
    echo "  target  $PLATFORM, under emulation on $native (expect a much slower engine build)"
  else
    die "this Docker cannot run $PLATFORM programs (no emulation for it on $native). On Docker Desktop for Mac, turn on 'Use Rosetta for x86_64/amd64 emulation' in Settings > General, or build on a $PLATFORM machine. See docs/maintaining.md."
  fi
fi

mem_bytes="$(docker info --format '{{.MemTotal}}')"
mem_gib=$((mem_bytes / 1024 / 1024 / 1024))
cpus="$(docker info --format '{{.NCPU}}')"
echo "  memory  ${mem_gib} GiB, ${cpus} CPUs available to containers"
jobs="${SIO_JOBS:-$cpus}"
need_mem_gib=$(((15 + 9 * jobs + 9) / 10))
[ "$mem_bytes" -ge $((need_mem_gib * 1024 * 1024 * 1024 - 512 * 1024 * 1024)) ] ||
  warn "$jobs compile jobs need about $need_mem_gib GiB: the engine build may run out of memory; set SIO_JOBS=$(((mem_gib * 10 - 15) / 9)) or lower"

# Free space where Docker keeps images and build cache, measured from inside a container (Docker Desktop's VM).
# On a Mac that figure is not the limit: Docker Desktop's disk is a sparse file on the Mac's own disk, and the VM sees
# its full size (hundreds of GB) however little the Mac has left. When the Mac's disk fills, the VM's disk fails, under
# every project on this Docker. So there the check also measures the volume that holds the disk image
# (SIO_DOCKER_DISK_DIR, by default Docker Desktop's own location) and counts the smaller figure. BuildKit's own
# minFreeSpace rule (build/buildkitd.toml) sees only the VM's figure, so it cannot prevent this either.
ubuntu_ref="$(lock .base_images.ubuntu.reference)@$(lock .base_images.ubuntu.index_digest)"
host_free_gib="$(df -Pk "$ROOT" | awk 'NR==2 {print int($4/1024/1024)}')"
host_volume="$(df -P "$ROOT" | awk 'NR==2 {print $6}')"
if docker image inspect "$ubuntu_ref" >/dev/null 2>&1; then
  free_kib="$(docker run --rm --network none --platform "$PLATFORM" --entrypoint df "$ubuntu_ref" -Pk / | awk 'NR==2 {print $4}')"
  free_gib=$((free_kib / 1024 / 1024))
  echo "  disk    ${free_gib} GiB free for Docker, as its VM sees it"
  disk_dir="${SIO_DOCKER_DISK_DIR:-$HOME/Library/Containers/com.docker.docker/Data/vms/0/data}"
  if [ "$(uname -s)" = Darwin ] && [ "$(docker info --format '{{.OperatingSystem}}' 2>/dev/null)" = "Docker Desktop" ]; then
    [ -d "$disk_dir" ] || disk_dir="$HOME"
    mac_free_gib="$(df -Pk "$disk_dir" | awk 'NR==2 {print int($4/1024/1024)}')"
    mac_volume="$(df -P "$disk_dir" | awk 'NR==2 {print $6}')"
    echo "  disk    ${mac_free_gib} GiB free on the Mac's volume $mac_volume, which holds Docker Desktop's disk image"
    [ "$mac_free_gib" -ge "$free_gib" ] || free_gib="$mac_free_gib"
    # .cache and .work on the same volume take from the same free space.
    if [ "$mac_volume" = "$host_volume" ]; then
      [ "$free_gib" -ge $((MIN_DOCKER_DISK_GIB + MIN_HOST_DISK_GIB)) ] ||
        warn "under $((MIN_DOCKER_DISK_GIB + MIN_HOST_DISK_GIB)) GiB free on $mac_volume for Docker's disk image and this checkout together: the engine build may fill the Mac's disk, and Docker's disk with it"
    fi
  fi
  [ "$free_gib" -ge "$MIN_DOCKER_DISK_GIB" ] || warn "under ${MIN_DOCKER_DISK_GIB} GiB free for Docker: the engine build may fill the disk"
else
  echo "  disk    not measured: the pinned base image is not pulled yet (make fetch pulls it)"
fi

echo "  host    ${host_free_gib} GiB free under $ROOT (.cache and .work need about 15 GiB)"
[ "$host_free_gib" -ge "$MIN_HOST_DISK_GIB" ] || warn "under ${MIN_HOST_DISK_GIB} GiB free on the host for .cache and .work"

log "Ready to build $PLATFORM. Nothing here needs or uses a registry login."
