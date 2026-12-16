#!/usr/bin/env bash
# Licence, asset and source checks on an image and its release evidence (scripts/compliance.py does the checking).
#
#   IMAGE     the image to check (default: the local candidate for PLATFORM)
#   EVIDENCE  the evidence directory from make sources (default: dist/<version>/<platform>, if it exists)
#
# The report, .work/compliance-<image id>.json, also says what was checked: the image, the evidence and the digest
# of its SHA256SUMS, the upstream tree and the engine build. make manifest uses that to tell a current pass from a
# stale one.
#
# Exit 0 only when every check passes. A pass is not a legal opinion; see docs/compliance.md.
# This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
# If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
source "$(dirname "$0")/lib.sh"

key=""
if [ -z "${IMAGE:-}" ]; then
  env_file="$WORK/candidate-$PLATFORM_SLUG.env"
  [ -f "$env_file" ] || die "no local candidate for $PLATFORM: run make build, or set IMAGE=<image>"
  IMAGE="$(sed -n 's/^tag=//p' "$env_file")"
  # The engine build this candidate used, which a later make prepare may have moved on from.
  key="$(sed -n 's/^engine_key=//p' "$env_file")"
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

report="$WORK/compliance-${image_id:7:12}.json"
args=(--root "$root" --exceptions "$ROOT/docs/compliance-exceptions.json" --report "$report")
tree=false
if [ -d "$WORK/tree/online" ]; then
  args+=(--upstream-tree "$WORK/tree")
  tree=true
fi
key_file="$WORK/engine-key-$PLATFORM_SLUG"
[ -n "$key" ] || [ ! -f "$key_file" ] || key="$(cat "$key_file")"
engine_checked=""
if [ -n "$key" ]; then
  engine_cfg="$CACHE/engine/$PLATFORM_SLUG-${key:0:16}/config_host.mk"
  if [ -f "$engine_cfg" ]; then
    args+=(--engine-config "$engine_cfg")
    engine_checked="$key"
  fi
fi
[ -d "$EVIDENCE" ] && args+=(--evidence "$EVIDENCE")

rm -f "$report"
rc=0
python3 -I "$ROOT/scripts/compliance.py" "${args[@]}" || rc=$?
if [ -f "$report" ]; then
  sums=""
  evidence=""
  if [ -d "$EVIDENCE" ]; then
    evidence="${EVIDENCE#$ROOT/}"
    [ ! -f "$EVIDENCE/SHA256SUMS" ] || sums="$(sha256_of "$EVIDENCE/SHA256SUMS")"
  fi
  jq --arg when "$(date -u +%Y-%m-%dT%H:%M:%SZ)" --arg image "$IMAGE" --arg id "$image_id" --arg platform "$PLATFORM" \
    --arg evidence "$evidence" --arg sums "$sums" --argjson tree "$tree" --arg engine "$engine_checked" \
    'def opt: if . == "" then null else . end;
     . + {checked: {when: $when, image: $image, image_id: $id, platform: $platform,
                    evidence: ($evidence | opt), evidence_sha256sums: ($sums | opt),
                    upstream_tree: $tree, engine_key: ($engine | opt)}}' "$report" >"$report.part"
  mv "$report.part" "$report"
fi
exit "$rc"
