#!/usr/bin/env bash
# Licence, asset and source checks on an image and its release evidence (scripts/compliance.py does the checking).
#
#   IMAGE     the image to check (default: the local candidate for PLATFORM)
#   EVIDENCE  the evidence directory from make sources (default: dist/<version>/<platform>, if it exists)
#
# Exit 0 only when every check passes. A pass is not a legal opinion; see docs/compliance.md.
# This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
# If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
source "$(dirname "$0")/lib.sh"

if [ -z "${IMAGE:-}" ]; then
  env_file="$WORK/candidate-$PLATFORM_SLUG.env"
  [ -f "$env_file" ] || die "no local candidate for $PLATFORM: run make build, or set IMAGE=<image>"
  IMAGE="$(sed -n 's/^tag=//p' "$env_file")"
fi
docker image inspect "$IMAGE" >/dev/null 2>&1 || die "image $IMAGE is not in the local image store"
image_id="$(docker image inspect --format '{{.Id}}' "$IMAGE")"
version="$(docker image inspect --format '{{index .Config.Labels "org.opencontainers.image.version"}}' "$IMAGE" 2>/dev/null || true)"
EVIDENCE="${EVIDENCE:-$ROOT/dist/${version:-none}/$PLATFORM_SLUG}"

root="$WORK/rootfs/${image_id:7:12}"
if [ ! -d "$root/usr" ]; then
  log "exporting the checked paths of $IMAGE"
  rm -rf "$root" && mkdir -p "$root"
  cid="$(docker create --platform "$PLATFORM" "$IMAGE")"
  trap 'docker rm -f "$cid" >/dev/null 2>&1 || true' EXIT
  docker export "$cid" | tar -x -C "$root" usr/share/coolwsd usr/share/doc opt/collaboraoffice etc/coolwsd 2>/dev/null || true
fi

args=(--root "$root" --exceptions "$ROOT/docs/compliance-exceptions.json" --report "$WORK/compliance-${image_id:7:12}.json")
[ -d "$WORK/tree/online" ] && args+=(--upstream-tree "$WORK/tree")
key_file="$WORK/engine-key-$PLATFORM_SLUG"
if [ -f "$key_file" ]; then
  engine_cfg="$CACHE/engine/$PLATFORM_SLUG-$(cut -c1-16 "$key_file")/config_host.mk"
  [ -f "$engine_cfg" ] && args+=(--engine-config "$engine_cfg")
fi
[ -d "$EVIDENCE" ] && args+=(--evidence "$EVIDENCE")
python3 -I "$ROOT/scripts/compliance.py" "${args[@]}"
