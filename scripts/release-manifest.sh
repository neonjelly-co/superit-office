#!/usr/bin/env bash
# Tie the linux/amd64 and linux/arm64 candidates of one version together in dist/<version>/release-manifest.json:
# for each platform the image, what it was built from and on, the digests of its notices, SBOM and checksums, and
# its WOPI and compliance results; for both, the source archive. Every value comes from a record make candidate
# wrote, and is checked against the image store and the checkout before it is copied:
#
#   .work/candidate-<platform>.env      make build: image ID, commit, lock, engine key, builder, native or emulated
#   .work/test/<run>/summary.json       make test: the WOPI checks of that image ID (the latest run counts)
#   dist/<version>/<platform>/          make sources: manifest.json, SBOM, components, notices, SHA256SUMS
#   .work/compliance-<image id>.json    make compliance: the result, and the evidence and engine build it checked
#
# Refuses when a platform is missing or failed a check, when a record is stale (the image, the evidence or the
# checkout moved on after it was written), or when the platforms come from different sources. Reads the local image
# store. Never pushes, and needs no registry login.
#
#   VERSION   the version to tie together (default: the version both candidates were built as)
#   --check   write nothing; fail unless dist/<version>/release-manifest.json is what the records say now
#
# This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
# If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
source "$(dirname "$0")/lib.sh"

PLATFORMS="linux/amd64 linux/arm64"
check=0
case "${1:-}" in
  --check) check=1 ;;
  "") ;;
  *) die "usage: scripts/release-manifest.sh [--check]" ;;
esac

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
commit="$(git -C "$ROOT" rev-parse HEAD)"
lock_sha="$(sha256_of "$LOCK")"

# rec <file> <key>: one value from a key=value record, empty when the key is absent.
rec() { sed -n "s/^$2=//p" "$1" | tail -n 1; }

# --- Which version ----------------------------------------------------------------------------------------------
version="${VERSION:-}"
if [ -z "$version" ]; then
  for p in $PLATFORMS; do
    f="$WORK/candidate-${p//\//-}.env"
    [ -f "$f" ] || continue
    v="$(rec "$f" version)"
    [ -n "$v" ] || continue
    [ -z "$version" ] || [ "$v" = "$version" ] || die "the candidates were built as different versions ($version and $v). Rebuild one with the other's VERSION."
    version="$v"
  done
  [ -n "$version" ] || die "no candidate records in .work: run make candidate VERSION=x.y.z for linux/amd64, then for linux/arm64"
fi
dist="$ROOT/dist/$version"
log "release manifest for $version: checking both platforms against the checkout ($commit)"

# --- One platform: every record present, passing, current and from this checkout. Runs in a subshell -----------
bad() {
  printf '  \033[31m%-12s\033[0m %s\n' "$p" "$*" >&2
  exit 1
}

check_platform() {
  p="$1"
  slug="${p//\//-}"
  env_file="$WORK/candidate-$slug.env"
  rebuild="make candidate PLATFORM=$p VERSION=$version"
  [ -f "$env_file" ] || bad "no candidate (.work/candidate-$slug.env). Run $rebuild"
  for k in tag id platform branding version online_revision lock_sha256 distribution_commit distribution_dirty \
    engine_key engine seconds built_at execution host_platform image_store docker buildx builder command; do
    [ -n "$(rec "$env_file" "$k")" ] ||
      bad "the candidate record has no $k: an older make build wrote it. Run $rebuild (the engine stays cached)"
  done
  r() { rec "$env_file" "$1"; }

  # Built from what this checkout says
  [ "$(r platform)" = "$p" ] || bad "the candidate record is for $(r platform)"
  [ "$(r branding)" = superit ] || bad "the candidate is not branded (BRANDING=$(r branding))"
  [ "$(r version)" = "$version" ] || bad "built as version $(r version), not $version. Run $rebuild"
  [ "$(r online_revision)" = "$ONLINE_REV" ] || bad "built from upstream $(r online_revision), but sources.lock.json locks $ONLINE_REV"
  [ "$(r lock_sha256)" = "$lock_sha" ] || bad "built from another sources.lock.json (sha256 $(r lock_sha256)), not the checkout's ($lock_sha)"
  [ "$(r distribution_commit)" = "$commit" ] ||
    bad "built from commit $(r distribution_commit), but the checkout is at $commit. Check that commit out, or run $rebuild"
  [ "$(r distribution_dirty)" = false ] || bad "built from a checkout with uncommitted changes. Commit them and run $rebuild"

  # The image is still the one that was built and checked
  tag="$(r tag)"
  id="$(r id)"
  now="$(docker image inspect --format '{{.Id}}' "$tag" 2>/dev/null)" || bad "$tag is gone from the local image store. Run $rebuild"
  [ "$now" = "$id" ] || bad "$tag is now image $now, not the candidate $id. Run $rebuild"
  label() { docker image inspect --format "{{index .Config.Labels \"$1\"}}" "$tag"; }
  arch="$(docker image inspect --format '{{.Os}}/{{.Architecture}}' "$tag")"
  [ "$arch" = "$p" ] || bad "the image is $arch"
  [ "$(label org.opencontainers.image.version)" = "$version" ] || bad "the image's version label is $(label org.opencontainers.image.version), not $version"
  [ "$(label co.superit.office.upstream-revision)" = "$ONLINE_REV" ] || bad "the image's upstream revision label is not $ONLINE_REV"
  bytes="$(docker image inspect --format '{{.Size}}' "$tag")"

  # Its evidence (make sources) is for this image and unchanged since
  ev="$dist/$slug"
  evrel="dist/$version/$slug"
  sources="make sources compliance PLATFORM=$p"
  [ -f "$ev/manifest.json" ] || bad "no $evrel/manifest.json. Run $sources"
  m() { jq -r "$1 | tostring" "$ev/manifest.json"; }
  [ "$(m .image.id)" = "$id" ] || bad "$evrel was written for image $(m .image.id), not $id. Run $sources"
  [ "$(m .image.tag)" = "$tag" ] || bad "$evrel names $(m .image.tag), not $tag"
  [ "$(m .version)" = "$version" ] && [ "$(m .platform)" = "$p" ] || bad "$evrel/manifest.json is for $(m .platform) $(m .version)"
  [ "$(m .distribution_commit)" = "$commit" ] || bad "$evrel was written at commit $(m .distribution_commit), not $commit. Run $sources"
  [ "$(m .distribution_dirty)" = false ] || bad "$evrel was not written from a clean checkout (or by an older make sources). Run $sources"
  [ "$(m .lock_sha256)" = "$lock_sha" ] || bad "$evrel was written for another sources.lock.json. Run $sources"
  [ "$(m .upstream_revision)" = "$ONLINE_REV" ] || bad "$evrel is for upstream $(m .upstream_revision)"
  [ "$(m .engine_key)" = "$(r engine_key)" ] || bad "$evrel names engine key $(m .engine_key); the candidate has $(r engine_key)"
  [ -f "$ev/SHA256SUMS" ] || bad "no $evrel/SHA256SUMS. Run $sources"
  for f in sbom.spdx.json components.json THIRD-PARTY-NOTICES.txt manifest.json; do
    want="$(awk -v f="$f" '$2 == f {print $1}' "$ev/SHA256SUMS")"
    [ -n "$want" ] || bad "$evrel/SHA256SUMS does not list $f. Run $sources"
    [ -f "$ev/$f" ] && [ "$(sha256_of "$ev/$f")" = "$want" ] || bad "$evrel/$f does not match SHA256SUMS: it changed after make sources. Run $sources"
  done
  archive_rel="$(m .source_archive.path)"
  [ "$(awk -v f="$archive_rel" '$2 == f {print $1}' "$ev/SHA256SUMS")" = "$(m .source_archive.sha256)" ] ||
    bad "$evrel/SHA256SUMS and manifest.json name different source archives. Run $sources"
  [ -f "$ev/$archive_rel" ] || bad "the source archive $archive_rel is missing. Run make sources for both platforms"

  # The latest WOPI check of this image passed. Also the latest run as deployed (nothing added), if it was not that
  run_file=""
  run_when=""
  deployed_file=""
  deployed_when=""
  for s in "$WORK"/test/*/summary.json; do
    [ -f "$s" ] || continue
    [ "$(jq -r .candidate.id "$s")" = "$id" ] || continue
    w="$(jq -r .when "$s")"
    if [ -z "$run_file" ] || ! [[ "$w" < "$run_when" ]]; then
      run_file="$s"
      run_when="$w"
    fi
    if [ "$(jq -r '.candidate.extra_params_added // "unrecorded"' "$s")" = "" ] &&
      { [ -z "$deployed_file" ] || ! [[ "$w" < "$deployed_when" ]]; }; then
      deployed_file="$s"
      deployed_when="$w"
    fi
  done
  [ -n "$run_file" ] || bad "no WOPI check of image $id in .work/test. Run make test PLATFORM=$p"
  [ "$(jq -r .result "$run_file")" = pass ] || bad "the latest WOPI check of $id failed (${run_file#$ROOT/}). Run make test PLATFORM=$p once it is fixed"
  wopi_checks=""
  [ ! -f "$(dirname "$run_file")/wopi-check.json" ] || wopi_checks="$(jq '.checks | length' "$(dirname "$run_file")/wopi-check.json")"

  # As deployed, or with options added to the deployment's (make test's OFFICE_EXTRA_PARAMS). An added option is never
  # counted as a pass as deployed. Only one is accepted at all: --o:security.seccomp=false, which an emulated AMD64
  # image needs on Apple silicon because Rosetta refuses every seccomp filter. It is accepted when the candidate was
  # built emulated, the run itself was emulated, and SIO_ACCEPT_EMULATED_WOPI names the platform. A native platform
  # must pass with nothing added. The manifest then says pass-with-override and keeps the options.
  jq -e '.candidate | has("extra_params_added")' "$run_file" >/dev/null ||
    bad "the latest WOPI check of $id (${run_file#$ROOT/}) does not record whether options were added to the deployment's (an older make test wrote it). Run make test PLATFORM=$p"
  added="$(jq -r .candidate.extra_params_added "$run_file" | awk '{$1 = $1; print}')"
  run_exec="$(jq -r '.candidate.execution // ""' "$run_file")"
  wopi_result=pass
  accepted_by=""
  if [ -n "$added" ]; then
    [ "$(r execution)" = emulated ] ||
      bad "the latest WOPI check of $id added '$added' to the deployment's options, but $p was built natively. A native platform must pass as deployed: run make test PLATFORM=$p without OFFICE_EXTRA_PARAMS"
    [ "$run_exec" = emulated ] ||
      bad "the latest WOPI check of $id added '$added' to the deployment's options and ran ${run_exec:-without saying whether it was emulated}. Only an emulated run may add an option: run make test PLATFORM=$p without OFFICE_EXTRA_PARAMS"
    [ "$added" = "--o:security.seccomp=false" ] ||
      bad "the latest WOPI check of $id added '$added' to the deployment's options. Only --o:security.seccomp=false, which emulation needs, can be acknowledged: run make test PLATFORM=$p as deployed, or with that option alone"
    case " ${SIO_ACCEPT_EMULATED_WOPI//,/ } " in
      *" $p "*) accepted_by="SIO_ACCEPT_EMULATED_WOPI=$p" ;;
      *) bad "the latest WOPI check of $id passed only with --o:security.seccomp=false, under emulation, which is not a pass as deployed. Check it as deployed on a $p host (make test PLATFORM=$p), or accept the emulated run for this release with SIO_ACCEPT_EMULATED_WOPI=$p" ;;
    esac
    wopi_result=pass-with-override
  fi
  d_result=""
  d_run=""
  d_when=""
  d_exec=""
  if [ -n "$deployed_file" ]; then
    d_result="$(jq -r .result "$deployed_file")"
    d_run="${deployed_file#$ROOT/}"
    d_when="$deployed_when"
    d_exec="$(jq -r '.candidate.execution // ""' "$deployed_file")"
  fi

  # The compliance checks passed on this image, this evidence as it is now, the upstream tree and this engine build
  rep="$WORK/compliance-${id:7:12}.json"
  again="make compliance PLATFORM=$p"
  [ -f "$rep" ] || bad "no compliance report for image $id. Run $again"
  c() { jq -r "$1 | tostring" "$rep"; }
  [ "$(c .checked.image_id)" = "$id" ] || bad "${rep#$ROOT/} does not say it checked $id (an older make compliance wrote it). Run $again"
  [ "$(c .ok)" = true ] || bad "the compliance checks failed (${rep#$ROOT/}). Run $again once they are fixed"
  [ "$(c .checked.evidence)" = "$evrel" ] || bad "the compliance checks did not include $evrel. Run $again"
  [ "$(c .checked.evidence_sha256sums)" = "$(sha256_of "$ev/SHA256SUMS")" ] || bad "$evrel changed after the compliance checks. Run $again"
  [ "$(c .checked.upstream_tree)" = true ] || bad "the compliance checks ran without the upstream tree, so upstream brand images were not compared. Run make prepare compliance PLATFORM=$p"
  [ "$(c .checked.engine_key)" = "$(r engine_key)" ] || bad "the compliance checks did not read this candidate's engine build configuration. Run $again"

  # The engine: its version from the evidence, and what compiling it took if build.sh recorded that
  key="$(r engine_key)"
  engine_version="$(jq -r '[.source_built[] | select(.paths | index("/opt/collaboraoffice"))][0].version // empty' "$ev/components.json")"
  engine_record="$CACHE/engine/$slug-${key:0:16}/build-record.env"
  e_seconds=""
  e_at=""
  e_exec=""
  e_kib=""
  if [ -f "$engine_record" ]; then
    e_seconds="$(rec "$engine_record" seconds)"
    e_at="$(rec "$engine_record" built_at)"
    e_exec="$(rec "$engine_record" execution)"
    e_kib="$(rec "$engine_record" artifact_kib)"
  fi

  jq -n --arg tag "$tag" --arg id "$id" --arg arch "$arch" --arg bytes "$bytes" --arg store "$(r image_store)" \
    --arg rev "$(r online_revision)" --arg key "$key" --arg e_version "$engine_version" --arg e_this "$(r engine)" \
    --arg e_seconds "$e_seconds" --arg e_at "$e_at" --arg e_exec "$e_exec" --arg e_kib "$e_kib" \
    --arg command "$(r command)" --arg seconds "$(r seconds)" --arg built_at "$(r built_at)" \
    --arg execution "$(r execution)" --arg host "$(r host_platform)" --arg docker "$(r docker)" \
    --arg docker_platform "$(r docker_platform)" --arg buildx "$(r buildx)" --arg builder "$(r builder)" \
    --arg buildkit "$(r buildkit)" --arg mem "$(r docker_memory_bytes)" --arg cpus "$(r docker_cpus)" --arg jobs "$(r jobs)" \
    --arg evrel "$evrel" --arg s_manifest "$(sha256_of "$ev/manifest.json")" --arg s_sbom "$(sha256_of "$ev/sbom.spdx.json")" \
    --arg s_components "$(sha256_of "$ev/components.json")" --arg s_notices "$(sha256_of "$ev/THIRD-PARTY-NOTICES.txt")" \
    --arg s_sums "$(sha256_of "$ev/SHA256SUMS")" \
    --arg w_run "${run_file#$ROOT/}" --arg w_when "$run_when" --arg w_host "$(jq -r .host.image "$run_file")" \
    --arg w_unit "$(jq -r '.host.unit_tests // ""' "$run_file")" --arg w_checks "$wopi_checks" \
    --arg w_result "$wopi_result" --arg w_added "$added" --arg w_exec "$run_exec" --arg w_accepted "$accepted_by" \
    --arg d_result "$d_result" --arg d_run "$d_run" --arg d_when "$d_when" --arg d_exec "$d_exec" \
    --arg c_report "${rep#$ROOT/}" --arg c_when "$(c .checked.when)" --argjson c_checks "$(jq '.checks | length' "$rep")" \
    --argjson c_exceptions "$(jq '.exceptions | length' "$rep")" \
    'def num: if . == "" then null else tonumber end;
     def opt: if . == "" then null else . end;
     {image: {tag: $tag, id: $id,
              id_is: (if $store == "containerd" then "manifest digest (containerd image store)" else "config digest (classic image store)" end),
              architecture: $arch, bytes: ($bytes | num)},
      online_revision: $rev,
      engine: {key: $key, version: ($e_version | opt), this_build: $e_this,
               build_seconds: ($e_seconds | num), built_at: ($e_at | opt), execution: ($e_exec | opt), artifact_kib: ($e_kib | num)},
      build: {command: $command, seconds: ($seconds | num), finished_at: $built_at, execution: $execution,
              host_platform: $host, docker: $docker, docker_platform: ($docker_platform | opt), buildx: $buildx,
              builder: $builder, buildkit: ($buildkit | opt), docker_memory_bytes: ($mem | num),
              docker_cpus: ($cpus | num), jobs: $jobs, image_store: $store},
      evidence: {dir: $evrel, sha256: {"manifest.json": $s_manifest, "sbom.spdx.json": $s_sbom,
                 "components.json": $s_components, "THIRD-PARTY-NOTICES.txt": $s_notices, "SHA256SUMS": $s_sums}},
      wopi: {result: $w_result, as_deployed: ($w_added == ""), run: $w_run, when: $w_when,
             execution: ($w_exec | opt), host: $w_host, checks: ($w_checks | num), drive_unit_tests: ($w_unit | opt),
             extra_params_added: ($w_added | split(" ") | map(select(length > 0))),
             accepted_by: ($w_accepted | opt),
             latest_as_deployed: (if $d_run == "" then null
                                  else {result: $d_result, run: $d_run, when: $d_when, execution: ($d_exec | opt)} end)},
      compliance: {result: "pass", report: $c_report, when: $c_when, checks: $c_checks,
                   accepted_exceptions: $c_exceptions}}'
}

failed=0
for p in $PLATFORMS; do
  set +e
  (
    set -e
    check_platform "$p"
  ) >"$tmp/${p//\//-}.json"
  rc=$?
  set -e
  if [ "$rc" = 0 ]; then
    printf '  \033[32m%-12s\033[0m candidate, WOPI checks, evidence and compliance are current\n' "$p" >&2
  else
    failed=1
  fi
done
[ "$failed" = 0 ] || die "refused: no release manifest for $version until both platforms pass (see above). Nothing was written."

# --- Both platforms: one source archive, intact ------------------------------------------------------------------
a="$dist/linux-amd64/manifest.json"
b="$dist/linux-arm64/manifest.json"
archive_rel="$(jq -r .source_archive.path "$a")"
archive_sha="$(jq -r .source_archive.sha256 "$a")"
[ "$(jq -r .source_archive.path "$b")" = "$archive_rel" ] && [ "$(jq -r .source_archive.sha256 "$b")" = "$archive_sha" ] ||
  die "refused: the platforms name different source archives. Run make sources compliance for both platforms."
archive="$dist/source/$(basename "$archive_rel")"
log "checking the source archive's digest"
[ "$(sha256_of "$archive")" = "$archive_sha" ] ||
  die "refused: $(basename "$archive") changed after make sources. Run make sources compliance for both platforms."
archive_bytes="$(wc -c <"$archive" | tr -d ' ')"

jq -n --arg version "$version" --arg when "$(date -u +%Y-%m-%dT%H:%M:%SZ)" --arg commit "$commit" --arg lock_sha "$lock_sha" \
  --arg up_tag "$(lock .upstream.tag)" --arg up_rev "$ONLINE_REV" --arg up_origin "$(lock .sources.online.origin)" \
  --arg tr_ref "$(lock .sources.translations.ref)" --arg tr_rev "$TRANSLATIONS_REV" \
  --arg tr_origin "$(lock .sources.translations.origin)" \
  --arg archive "source/$(basename "$archive")" --arg archive_sha "$archive_sha" --arg archive_bytes "$archive_bytes" \
  --slurpfile amd64 "$tmp/linux-amd64.json" --slurpfile arm64 "$tmp/linux-arm64.json" \
  '{schema: 1, version: $version, written_at: $when,
    distribution: {commit: $commit, lock_sha256: $lock_sha},
    upstream: {tag: $up_tag, revision: $up_rev, origin: $up_origin,
               translations: {ref: $tr_ref, revision: $tr_rev, origin: $tr_origin}},
    source_archive: {path: $archive, sha256: $archive_sha, bytes: ($archive_bytes | tonumber)},
    platforms: {"linux/amd64": $amd64[0], "linux/arm64": $arm64[0]}}' >"$tmp/release-manifest.json"

target="$dist/release-manifest.json"
if [ "$check" = 1 ]; then
  [ -f "$target" ] || die "no dist/$version/release-manifest.json: run make manifest VERSION=$version"
  if ! diff -u <(jq -S 'del(.written_at)' "$target") <(jq -S 'del(.written_at)' "$tmp/release-manifest.json") >"$tmp/diff"; then
    sed 's/^/    /' "$tmp/diff" >&2
    die "dist/$version/release-manifest.json is not what the records say now (diff above). Run make manifest VERSION=$version"
  fi
  log "dist/$version/release-manifest.json is current"
  exit 0
fi

cp "$tmp/release-manifest.json" "$target.part"
mv "$target.part" "$target"
log "wrote dist/$version/release-manifest.json: Superit Office $version, commit ${commit:0:12}, upstream $(lock .upstream.tag)"
for p in $PLATFORMS; do
  jq -r --arg p "$p" '.platforms[$p] | "  \($p)  \(.image.id[0:19])  \(.build.execution) on \(.build.host_platform), \(.build.seconds) s; WOPI \(.wopi.result), compliance \(.compliance.result) (\(.compliance.checks) checks)"' "$target" >&2
done
log "nothing was pushed. Next: make release VERSION=$version DRY_RUN=1"
