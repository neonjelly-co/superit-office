#!/usr/bin/env bash
# Run the WOPI communication checks against a candidate image. Exits non-zero when any check fails.
#
#   IMAGE        the image to check (default: the last local candidate for PLATFORM from make build)
#   DRIVE_IMAGE  the Drive release to check against (default below; its digest is recorded)
#   DRIVE_DIR    a superit-drive checkout with the Office code, for its stand-in WebDAV storage and its own WOPI unit
#                tests (default ../superit-drive). Go on PATH is optional
#   OFFICE_EXTRA_PARAMS  coolwsd options added to the deployment's, recorded in the run's summary. Only for a host
#                that cannot run the image as deployed: under Rosetta (an AMD64 image on Apple silicon) the kit cannot
#                install its seccomp filter and exits, so such a run needs --o:security.seccomp=false. It checks the
#                WOPI behaviour, not the kit's lockdown. The summary records the options and whether the run was
#                native or emulated; make manifest never counts such a run as a pass as deployed (docs/release.md)
#
# What it starts, all on one fresh Docker network, all removed afterwards:
#   office   the candidate, configured with the same environment the Superit daemon gives superit-office-1
#   drive    the Drive, its WOPI listener on :8081 reachable on this network only (never published)
#   storage  the Drive's stand-in WebDAV server, holding only the disposable file the check uploads
#
# This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
# If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
source "$(dirname "$0")/lib.sh"

DRIVE_IMAGE="${DRIVE_IMAGE:-ghcr.io/neonjelly-co/superit-drive:0.6.0}"
DRIVE_DIR="${DRIVE_DIR:-$ROOT/../superit-drive}"
if [ -z "${IMAGE:-}" ]; then
  env_file="$WORK/candidate-$PLATFORM_SLUG.env"
  [ -f "$env_file" ] || env_file="$WORK/candidate-$PLATFORM_SLUG-unbranded.env"
  [ -f "$env_file" ] || die "no local candidate for $PLATFORM: run make build, or set IMAGE=<image>"
  IMAGE="$(sed -n 's/^tag=//p' "$env_file")"
fi
docker image inspect "$IMAGE" >/dev/null 2>&1 || die "image $IMAGE is not in the local image store"
[ -d "$DRIVE_DIR/test/webdav" ] || die "DRIVE_DIR=$DRIVE_DIR is not a superit-drive checkout"
DRIVE_DIR="$(cd "$DRIVE_DIR" && pwd)"

run_id="sio-test-$(date +%s)-$$"
net="$run_id"
report_dir="$WORK/test/$run_id"
mkdir -p "$report_dir"
cleanup() {
  docker rm -f "$run_id-office" "$run_id-drive" "$run_id-storage" >/dev/null 2>&1 || true
  docker network rm "$net" >/dev/null 2>&1 || true
  rm -rf "$report_dir/members"
}
trap cleanup EXIT

free_port() { python3 -I -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1])'; }
office_port="$(free_port)"
drive_port="$(free_port)"
secret="$(python3 -I -c 'import secrets; print(secrets.token_hex(32))')"
export DRIVE_HEADER_SECRET="$secret"

drive_rev="$(git -C "$DRIVE_DIR" rev-parse HEAD 2>/dev/null || echo unknown)"
docker image inspect "$DRIVE_IMAGE" >/dev/null 2>&1 || docker pull --quiet "$DRIVE_IMAGE" >/dev/null
drive_digest="$(docker image inspect --format '{{index .RepoDigests 0}}' "$DRIVE_IMAGE" 2>/dev/null || echo "$DRIVE_IMAGE (local build, no digest)")"
image_id="$(docker image inspect --format '{{.Id}}' "$IMAGE")"
image_platform="$(docker image inspect --format '{{.Os}}/{{.Architecture}}' "$IMAGE")"

log "candidate $IMAGE ($image_platform, ${image_id:7:12})"
log "host      $drive_digest"
extra="${OFFICE_EXTRA_PARAMS:-}"
[ -z "$extra" ] || log "added to the deployment's coolwsd options: $extra (recorded in the summary)"
# Whether this Docker runs the candidate natively or emulated, for the summary: make manifest accepts an added option
# only for an emulated run (see docs/release.md).
host_platform="linux/$(docker version --format '{{.Server.Arch}}')"
execution=emulated
[ "$host_platform" != "$image_platform" ] || execution=native

failed=0

# --- The Drive's own WOPI tests (in-process, no Office): the existing contract, run from the Drive checkout -------
# With Go on PATH they run there. Without it they run in the golang image of the version the Drive's go.mod names,
# with the checkout mounted read-only and Go's caches in .cache/go: nothing is installed on the host. Modules come
# from the host's module cache when it has them, otherwise from the Go proxy, checked against the Drive's go.sum.
[ -f "$DRIVE_DIR/go.mod" ] || die "$DRIVE_DIR has no go.mod"
go_test=(go test -count=1 -v -run 'TestOfficeEditing|TestDiscovery' ./internal/server ./internal/office)
if command -v go >/dev/null 2>&1; then
  go_where="go $(go env GOVERSION)"
  go_run() { (cd "$DRIVE_DIR" && "${go_test[@]}"); }
else
  go_version="$(awk '$1 == "go" {print $2; exit}' "$DRIVE_DIR/go.mod")"
  go_image="golang:$go_version-alpine"
  go_where="$go_image (no go on PATH)"
  host_mods="${GOMODCACHE:-${GOPATH:-$HOME/go}/pkg/mod}/cache/download"
  go_args=(--rm -v "$DRIVE_DIR:/src:ro" -w /src -v "$CACHE/go:/cache" -e HOME=/tmp -e GOTOOLCHAIN=local
    -e GOCACHE=/cache/build -e GOMODCACHE=/cache/mod -e GOFLAGS=-modcacherw)
  if [ -d "$host_mods" ]; then
    go_args+=(-v "$host_mods:/host-modules:ro" -e GOPROXY=file:///host-modules,https://proxy.golang.org)
  fi
  mkdir -p "$CACHE/go"
  go_run() { docker run "${go_args[@]}" "$go_image" "${go_test[@]}"; }
fi
log "Drive's WOPI unit tests (superit-drive ${drive_rev:0:10}, $go_where)"
# A package with no test of these names passes `go test` with "no tests to run": count that as a failure, so a Drive
# checkout without the Office code (a branch from before it) cannot pass.
if go_run >"$report_dir/drive-unit.log" 2>&1 && ! grep -q 'no tests to run' "$report_dir/drive-unit.log"; then
  echo "  PASS  ${go_test[*]} ($(grep -c '^--- PASS' "$report_dir/drive-unit.log") tests)"
  drive_unit=pass
else
  echo "  FAIL  Drive's WOPI unit tests (does $DRIVE_DIR have the Office code?); see ${report_dir#$ROOT/}/drive-unit.log"
  drive_unit=fail
  failed=1
fi

# --- The candidate against the Drive, over the network --------------------------------------------------------
docker network create "$net" >/dev/null
docker build --quiet -t superit-drive-test-webdav "$DRIVE_DIR/test/webdav" >/dev/null
docker run -d --name "$run_id-storage" --network "$net" --network-alias storage superit-drive-test-webdav >/dev/null

mkdir -p "$report_dir/members"
cat >"$report_dir/members/members.json" <<'EOF'
{"schemaVersion":1,"members":[
 {"userId":"check-member","email":"member@example.com","displayName":"Check Member","role":"member","sessionVersion":1},
 {"userId":"check-outsider","email":"outsider@example.com","displayName":"Check Outsider","role":"member","sessionVersion":1}]}
EOF

# The same settings the Superit deployment gives its Office container (aliasgroup1, server_name, extra_params),
# except TLS: this local check speaks plain http, so ssl.termination is off and server_name is the published port.
# No home_mode.enable: this build has no such setting (it exists only in builds with a welcome URL), and the
# deployment does not pass it either.
docker run -d --name "$run_id-office" --network "$net" --network-alias office --platform "$image_platform" \
  -p "127.0.0.1:$office_port:9980" \
  -e aliasgroup1=http://drive:8081 \
  -e "server_name=127.0.0.1:$office_port" \
  -e DONT_GEN_SSL_CERT=true \
  -e "extra_params=--o:ssl.enable=false --o:net.frame_ancestors=http://127.0.0.1:$drive_port --o:admin_console.enable=false --o:logging.level=warning --o:num_prespawn_children=1${extra:+ $extra}" \
  "$IMAGE" >/dev/null

docker run -d --name "$run_id-drive" --network "$net" --network-alias drive \
  -p "127.0.0.1:$drive_port:8080" \
  -v "$report_dir/members:/members:ro" \
  -e DRIVE_STORAGE_URL=http://storage \
  -e DRIVE_STORAGE_USER=drive -e DRIVE_STORAGE_PASSWORD=drive-test-password -e DRIVE_STORAGE_FOLDER=/drive \
  -e DRIVE_CAPACITY=1TB \
  -e "DRIVE_ADDRESS=http://127.0.0.1:$drive_port" \
  -e "DRIVE_PROJECT_NAME=WOPI check" \
  -e DRIVE_HEADER_SECRET \
  -e DRIVE_MEMBERS_FILE=/members/members.json -e DRIVE_DATA_DIR=/data -e DRIVE_LISTEN=:8080 \
  -e "DRIVE_OFFICE_URL=http://127.0.0.1:$office_port" \
  -e DRIVE_OFFICE_DISCOVERY_URL=http://office:9980/hosting/discovery \
  -e DRIVE_WOPI_LISTEN=:8081 -e DRIVE_WOPI_ADDRESS=http://drive:8081 \
  "$DRIVE_IMAGE" >/dev/null

# Each request has its own time limit: a server that accepts connections but never answers (coolwsd waiting for a
# document process that cannot start) must fail the run, not hang it.
log "waiting for the candidate to answer"
answered=0
deadline=$((SECONDS + 180))
while [ "$SECONDS" -lt "$deadline" ]; do
  if curl -fsS --max-time 5 -o /dev/null "http://127.0.0.1:$office_port/hosting/discovery" 2>/dev/null; then
    answered=1
    break
  fi
  if [ "$(docker inspect -f '{{.State.Running}}' "$run_id-office")" != true ]; then
    docker logs "$run_id-office" 2>&1 | tail -20 >"$report_dir/office.log"
    die "the candidate exited at start; see ${report_dir#$ROOT/}/office.log"
  fi
  sleep 2
done
if [ "$answered" = 0 ]; then
  echo "  FAIL  the candidate did not answer /hosting/discovery within 180 s; see ${report_dir#$ROOT/}/office-problems.log"
  failed=1
fi

# The WOPI listener must stay private: published ports of the Drive are its web port only.
published="$(docker port "$run_id-drive" | cut -d/ -f1 | sort -u | tr '\n' ' ')"
if [ "$published" = "8080 " ]; then
  echo "  PASS  the Drive's WOPI listener (8081) is not published; only 8080 is"
else
  echo "  FAIL  the Drive publishes: $published"
  failed=1
fi

if [ "$answered" = 1 ]; then
  python3 -I "$ROOT/test/wopi_check.py" \
    --office-url "http://127.0.0.1:$office_port" \
    --drive-url "http://127.0.0.1:$drive_port" \
    --wopi-address http://drive:8081 \
    --member check-member --outsider check-outsider \
    --report "$report_dir/wopi-check.json" \
    --save-discovery "$report_dir/discovery.xml" || failed=1
fi

# Logs for diagnosis. The Drive and the candidate log no tokens at these levels; scrub anyway. coolwsd logs at trace
# level until its first document process is up, so the tail of a failed start is only its waiting: keep every
# warning, error and fatal line of the candidate as well.
for c in office drive; do
  docker logs "$run_id-$c" 2>&1 | sed -E 's/(access_token=)[^&" ]+/\1<redacted>/g' | tail -200 >"$report_dir/$c.log" || true
done
docker logs "$run_id-office" 2>&1 | sed -E 's/(access_token=)[^&" ]+/\1<redacted>/g' | grep -E ' (WRN|ERR|FTL) ' \
  >"$report_dir/office-problems.log" || true

result=pass
[ "$failed" = 0 ] || result=fail
# candidate.extra_params_added is empty for a run as deployed. make manifest reads it, with candidate.execution.
jq -n --arg image "$IMAGE" --arg id "$image_id" --arg platform "$image_platform" --arg extra "$extra" \
  --arg execution "$execution" --arg host_platform "$host_platform" \
  --arg drive "$drive_digest" --arg drive_rev "$drive_rev" --arg drive_unit "$drive_unit" --arg go "$go_where" \
  --arg result "$result" --arg when "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
  '{when: $when,
    candidate: {image: $image, id: $id, platform: $platform, extra_params_added: $extra,
                execution: $execution, host_platform: $host_platform},
    host: {image: $drive, checkout: $drive_rev, unit_tests: $drive_unit, unit_tests_go: $go}, result: $result}' \
  >"$report_dir/summary.json"
log "result: $result (record in ${report_dir#$ROOT/})"
[ "$failed" = 0 ]
