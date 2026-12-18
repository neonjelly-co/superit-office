#!/usr/bin/env bash
# Drive scripts/release-manifest.sh and scripts/release.sh against generated candidates, with docker, gh and curl
# replaced on PATH by test/release/fake.py, and origin a local bare repository. Nothing here reaches a registry,
# GitHub or Docker: the image names end in .invalid, gh and Docker get empty configurations, and the run stops if
# a fake is not the first docker, gh or curl on PATH.
#
# Each platform's candidate goes through the real build.sh, source-archive.sh and check-compliance.sh (with the
# image build, the SBOM and the image export faked); only the WOPI run's summary is written by hand, as test.sh
# writes it. Then it shows the manifest and the release refusing what they must refuse, a dry run, and a release
# against the fakes that is interrupted, stopped by a private package, resumed and completed. From the second dry run
# on, the source archive is larger than the part size (SIO_SOURCE_PART_BYTES, a tenth of the tar instead of 1 GiB),
# so the release cuts it into parts, uploads, checks and downloads them, and they must join into the tar again.
#
# This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
# If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
src="$(cd "$here/../.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
esc="$(printf '\033')"

# --- Isolation -----------------------------------------------------------------------------------------------------
export FAKE_STATE="$tmp/state" FAKE_ORIGIN="$tmp/origin.git"
mkdir -p "$FAKE_STATE" "$tmp/bin" "$tmp/gh" "$tmp/docker"
for t in docker gh curl; do
  printf '#!/bin/sh\nexec python3 -I "%s" %s "$@"\n' "$here/fake.py" "$t" >"$tmp/bin/$t"
  chmod +x "$tmp/bin/$t"
done
export PATH="$tmp/bin:$PATH"
for t in docker gh curl; do
  [ "$(command -v "$t")" = "$tmp/bin/$t" ] || { echo "error: the fake $t is not first on PATH; stopping" >&2; exit 1; }
done
unset GH_TOKEN GITHUB_TOKEN GH_ENTERPRISE_TOKEN GITHUB_ENTERPRISE_TOKEN GH_HOST SIO_CACHE SIO_WORK SIO_RESUME DRY_RUN \
  VERSION PLATFORM BRANDING IMAGE EVIDENCE SIO_ALLOW_DIRTY SIO_JOBS FAKE_FAIL FAKE_BUILD_SALT SIO_ACCEPT_EMULATED_WOPI \
  SIO_SOURCE_PART_BYTES
export GH_CONFIG_DIR="$tmp/gh" DOCKER_CONFIG="$tmp/docker"
export SIO_IMAGE_REPO=ghcr.invalid/example-org/superit-office SIO_GITHUB_REPO=example-org/superit-office
export FAKE_SOURCE_URL="https://github.com/$SIO_GITHUB_REPO"
echo '{"auths": {"ghcr.invalid": {}}}' >"$DOCKER_CONFIG/config.json"
printf '[user]\n\tname = Release Test\n\temail = release-test@example.com\n[init]\n\tdefaultBranch = main\n' >"$tmp/gitconfig"
export GIT_CONFIG_GLOBAL="$tmp/gitconfig" GIT_CONFIG_NOSYSTEM=1

# --- Helpers -------------------------------------------------------------------------------------------------------
plain() { sed "s/$esc\[[0-9;]*m//g"; }
section() { printf '\n== %s\n' "$*"; }
# expect <exit code> <text the output must hold> <command...>
expect() {
  local want="$1" text="$2" got=0
  shift 2
  "$@" >"$tmp/out" 2>&1 || got=$?
  plain <"$tmp/out" >"$tmp/out.txt"
  if [ "$got" != "$want" ] || ! grep -qF -- "$text" "$tmp/out.txt"; then
    printf 'FAIL: %s\n  exit %s (wanted %s); output (wanted it to hold "%s"):\n' "$*" "$got" "$want" "$text"
    sed 's/^/    | /' "$tmp/out.txt"
    exit 1
  fi
  printf '  ok   exit %s  %s\n' "$got" "$(grep -F -- "$text" "$tmp/out.txt" | head -n 1 | sed 's/^ *//' | cut -c1-140)"
}
in_repo() { (cd "$fx" && "$@"); }
release() { in_repo scripts/release.sh "$@"; }
manifest() { in_repo env VERSION=0.1.0 scripts/release-manifest.sh "$@"; }
publishing_calls() { grep -E '^(docker (push|tag|login)|docker buildx imagetools create --tag|gh release (create|upload|edit|delete))' "$FAKE_STATE/calls.log" || true; }
snapshot() { rm -rf "$tmp/snap" && cp -R "$FAKE_STATE" "$tmp/snap"; }
restore() { rm -rf "$FAKE_STATE" && cp -R "$tmp/snap" "$FAKE_STATE"; }
env_get() { sed -n "s/^$2=//p" "$fx/.work/candidate-$1.env"; }

# --- A copy of this checkout as its own repository, origin a local bare one ---------------------------------------
fx="$tmp/repo"
mkdir -p "$fx"
(cd "$src" && git ls-files -co --exclude-standard) | while IFS= read -r f; do [ ! -f "$src/$f" ] || echo "$f"; done >"$tmp/files"
(cd "$src" && tar -cf - -T "$tmp/files") | tar -xf - -C "$fx"
# Stand-ins for the upstream and translations archives (what make fetch leaves in .cache/sources). The fixture's lock
# names their digests, as the real lock names the real archives', because make sources checks them.
rev="$(jq -r .sources.online.revision "$fx/sources.lock.json")"
trev="$(jq -r .sources.translations.revision "$fx/sources.lock.json")"
mkdir -p "$fx/.cache/sources"
tar -cf "$fx/.cache/sources/online-$rev.tar" -C "$fx" README.md
tar -cf "$fx/.cache/sources/translations-$trev.tar" -C "$fx" Makefile
jq --arg o "$(shasum -a 256 "$fx/.cache/sources/online-$rev.tar" | cut -d' ' -f1)" \
  --arg t "$(shasum -a 256 "$fx/.cache/sources/translations-$trev.tar" | cut -d' ' -f1)" \
  '.sources.online.archive.sha256 = $o | .sources.translations.archive.sha256 = $t' \
  "$fx/sources.lock.json" >"$tmp/lock.json" && mv "$tmp/lock.json" "$fx/sources.lock.json"
# The version's own paragraph for its release notes.
mkdir -p "$fx/docs/release-notes"
echo "Fixture note: what 0.1.0 fixes." >"$fx/docs/release-notes/0.1.0.md"
git -C "$fx" init -q
git -C "$fx" add -A
git -C "$fx" commit -q -m "release test fixture"
git init -q --bare "$FAKE_ORIGIN"
git -C "$fx" remote add origin "$FAKE_ORIGIN"
git -C "$fx" push -q origin HEAD:refs/heads/main
commit="$(git -C "$fx" rev-parse HEAD)"

# --- What make fetch and make prepare would have left, and an engine artifact per platform --------------------------
mkdir -p "$fx/.work/tree/engine" "$fx/.work/tree/online/browser/images"
for slug in linux-amd64 linux-arm64; do
  key="$(printf 'engine inputs %s' "$slug" | shasum -a 256 | cut -d' ' -f1)"
  echo "$key" >"$fx/.work/engine-key-$slug"
  e="$fx/.cache/engine/$slug-${key:0:16}"
  mkdir -p "$e/externals"
  echo "26.04.6.2" >"$e/engine-version"
  echo "a third-party tarball" >"$e/externals/libexample-1.0.tar.gz"
  echo "another one" >"$e/externals/fontexample-2.1.tar.xz"
  (cd "$e/externals" && shasum -a 256 -- *) >"$e/externals.sha256"
  printf 'export CUSTOM_BRAND_DIR=/build/engine/superit-brand\nexport OOO_VENDOR=Superit\n' >"$e/config_host.mk"
done
# The amd64 engine was compiled by a build.sh that records it; the arm64 one by an older one that did not.
printf 'seconds=15120\nbuilt_at=2026-12-16T10:00:00Z\nexecution=emulated\nbuilder=fake-builder (docker)\njobs=all\nartifact_kib=4\n' \
  >"$fx/.cache/engine/linux-amd64-$(cut -c1-16 "$fx/.work/engine-key-linux-amd64")/build-record.env"

# The exported image filesystem that source-archive.sh and check-compliance.sh read (instead of docker export).
make_rootfs() {
  local r="$1" d="$1/usr/share/coolwsd/browser/dist" f
  mkdir -p "$d/legal" "$r/usr/share/doc/superit-office" "$r/opt/collaboraoffice/share/registry/res" "$r/etc/coolwsd"
  for f in de en-US; do echo "fixture" >"$r/opt/collaboraoffice/share/registry/res/fcfg_langpack_$f.xcd"; done
  printf '<config><host desc="example">https://cloud.example.com:443</host></config>\n' >"$r/etc/coolwsd/coolwsd.xml"
  for f in MPL-2.0.txt NOTICE.md THIRDPARTYLICENSES; do echo "fixture $f" >"$r/usr/share/doc/superit-office/$f"; done
  for f in index.html NOTICE.txt MPL-2.0.txt COPYING.txt THIRDPARTYLICENSES.txt core-LICENSE.html; do echo "fixture $f" >"$d/legal/$f"; done
  for f in NOTICE CREDITS.fodt; do echo "fixture $f" >"$r/opt/collaboraoffice/$f"; done
  echo '<html><body><p>Office core licence</p></body></html>' >"$r/opt/collaboraoffice/LICENSE.html"
  echo "var brandProductName = 'Superit Office';" >"$d/branding.js"
}

wopi_runs=0
# fake_wopi_run <platform> <pass|fail> [options added] [native|emulated]: the record make test writes, without the
# containers it starts. The fake Docker host is linux/arm64, so by default amd64 runs emulated and arm64 natively.
fake_wopi_run() {
  local slug="${1//\//-}" dir exec="${4:-}"
  [ -n "$exec" ] || { [ "$1" = linux/arm64 ] && exec=native || exec=emulated; }
  wopi_runs=$((wopi_runs + 1))
  dir="$fx/.work/test/sio-test-17660000$(printf '%02d' "$wopi_runs")-1"
  mkdir -p "$dir"
  jq -n --arg image "$(env_get "$slug" tag)" --arg id "$(env_get "$slug" id)" --arg platform "$1" --arg result "$2" \
    --arg extra "${3:-}" --arg exec "$exec" --arg when "2026-12-16T12:$(printf '%02d' "$wopi_runs"):00Z" \
    '{when: $when, candidate: {image: $image, id: $id, platform: $platform, extra_params_added: $extra,
                               execution: $exec, host_platform: "linux/arm64"},
      host: {image: "ghcr.io/neonjelly-co/superit-drive@sha256:63ddf0bc00ad4f79892a85c9548e7018d0a93f4e0b4301d5d5368e11abd4dee8",
             checkout: "fixture", unit_tests: "pass", unit_tests_go: "go1.27.4"}, result: $result}' >"$dir/summary.json"
  jq -n '{ok: true, checks: [range(15) | {check: "check \(.)", ok: true, detail: ""}]}' >"$dir/wopi-check.json"
  echo "$dir"
}

# candidate <platform>: make candidate VERSION=0.1.0 for one platform (build, test, sources, compliance).
candidate() {
  local p="$1" slug="${1//\//-}"
  in_repo env PLATFORM="$p" VERSION=0.1.0 scripts/build.sh >"$tmp/build.log" 2>&1 || { cat "$tmp/build.log"; exit 1; }
  make_rootfs "$fx/.work/rootfs/$(env_get "$slug" id | cut -c8-19)"
  fake_wopi_run "$p" pass >/dev/null
  in_repo env PLATFORM="$p" scripts/source-archive.sh >"$tmp/sources.log" 2>&1 || { cat "$tmp/sources.log"; exit 1; }
  in_repo env PLATFORM="$p" scripts/check-compliance.sh >"$tmp/compliance.log" 2>&1 || { cat "$tmp/compliance.log"; exit 1; }
  echo "  $p: candidate $(env_get "$slug" id | cut -c1-19)…, WOPI pass, $(grep -c PASS "$tmp/compliance.log") compliance checks pass"
}

# ==================================================================================================================
section "make candidate for linux/amd64 (fakes for docker build, SBOM and export; real build.sh, sources, compliance)"
candidate linux/amd64
echo "  candidate record: $(grep -E '^(execution|host_platform|image_store|builder|buildx|docker|command)=' "$fx/.work/candidate-linux-amd64.env" | tr '\n' ' ')"

section "make manifest refuses a missing platform"
expect 1 "linux/arm64  no candidate" manifest

section "make candidate for linux/arm64"
candidate linux/arm64

section "make manifest refuses mismatched, failed and stale evidence"
cp "$fx/.work/candidate-linux-arm64.env" "$tmp/arm64.env"
sed -i.bak "s/^lock_sha256=.*/lock_sha256=$(printf 'another lock' | shasum -a 256 | cut -d' ' -f1)/" "$fx/.work/candidate-linux-arm64.env"
expect 1 "built from another sources.lock.json" manifest
cp "$tmp/arm64.env" "$fx/.work/candidate-linux-arm64.env"
sed -i.bak "s/^online_revision=.*/online_revision=0000000000000000000000000000000000000000/" "$fx/.work/candidate-linux-arm64.env"
expect 1 "built from upstream 0000000000000000000000000000000000000000" manifest
cp "$tmp/arm64.env" "$fx/.work/candidate-linux-arm64.env"
failed_run="$(fake_wopi_run linux/arm64 fail)"
expect 1 "the latest WOPI check of" manifest
rm -rf "$failed_run"
notices="$fx/dist/0.1.0/linux-arm64/THIRD-PARTY-NOTICES.txt"
cp "$notices" "$tmp/notices"
echo "edited after make sources" >>"$notices"
expect 1 "THIRD-PARTY-NOTICES.txt does not match SHA256SUMS" manifest
cp "$tmp/notices" "$notices"
arm64_tag="$(env_get linux-arm64 tag)"
in_repo env FAKE_BUILD_SALT=rebuilt docker buildx build --platform linux/arm64 --build-arg VERSION=0.1.0 --build-arg "ONLINE_REVISION=$rev" --tag "$arm64_tag" --load . >/dev/null
expect 1 "is now image" manifest
docker tag "$(env_get linux-arm64 id)" "$arm64_tag"
git -C "$fx" commit -q --allow-empty -m "a commit after the build"
expect 1 "but the checkout is at" manifest
git -C "$fx" reset -q --hard HEAD~1

section "make manifest never counts a WOPI run with options added as a pass as deployed"
seccomp_off=--o:security.seccomp=false
accept() { in_repo env VERSION=0.1.0 SIO_ACCEPT_EMULATED_WOPI="$1" scripts/release-manifest.sh "${@:2}"; }
# The amd64 candidate checked under emulation with the kit's seccomp lockdown made non-fatal, as on Apple silicon.
fake_wopi_run linux/amd64 pass "$seccomp_off" >/dev/null
expect 1 "accept the emulated run for this release with SIO_ACCEPT_EMULATED_WOPI=linux/amd64" manifest
expect 1 "accept the emulated run for this release with SIO_ACCEPT_EMULATED_WOPI=linux/amd64" accept linux/arm64
expect 1 "accept the emulated run for this release with SIO_ACCEPT_EMULATED_WOPI=linux/amd64" accept 1
other_option="$(fake_wopi_run linux/amd64 pass "$seccomp_off --o:security.capabilities=false")"
expect 1 "Only --o:security.seccomp=false, which emulation needs, can be acknowledged" accept linux/amd64
rm -rf "$other_option"
native_run="$(fake_wopi_run linux/amd64 pass "$seccomp_off" native)"
expect 1 "Only an emulated run may add an option" accept linux/amd64
rm -rf "$native_run"
arm64_override="$(fake_wopi_run linux/arm64 pass "$seccomp_off")"
expect 1 "but linux/arm64 was built natively. A native platform must pass as deployed" accept "linux/amd64 linux/arm64"
rm -rf "$arm64_override"
old_record="$(fake_wopi_run linux/arm64 pass)"
jq 'del(.candidate.extra_params_added)' "$old_record/summary.json" >"$tmp/summary.json" && mv "$tmp/summary.json" "$old_record/summary.json"
expect 1 "does not record whether options were added" accept linux/amd64
rm -rf "$old_record"
expect 0 "wrote dist/0.1.0/release-manifest.json" accept linux/amd64
jq -e '.platforms["linux/amd64"].wopi | .result == "pass-with-override" and .as_deployed == false
    and .extra_params_added == ["--o:security.seccomp=false"] and .execution == "emulated"
    and .accepted_by == "SIO_ACCEPT_EMULATED_WOPI=linux/amd64" and .latest_as_deployed.result == "pass"' \
  "$fx/dist/0.1.0/release-manifest.json" >/dev/null || { echo "FAIL: the amd64 WOPI record"; jq '.platforms["linux/amd64"].wopi' "$fx/dist/0.1.0/release-manifest.json"; exit 1; }
jq -e '.platforms["linux/arm64"].wopi | .result == "pass" and .as_deployed == true and .extra_params_added == [] and .accepted_by == null' \
  "$fx/dist/0.1.0/release-manifest.json" >/dev/null || { echo "FAIL: the arm64 WOPI record"; jq '.platforms["linux/arm64"].wopi' "$fx/dist/0.1.0/release-manifest.json"; exit 1; }
echo "  ok   linux/amd64 WOPI pass-with-override (--o:security.seccomp=false, emulated, accepted), linux/arm64 pass as deployed"
expect 1 "accept the emulated run for this release" manifest --check
# From here on the release goes ahead as this machine's would: amd64 accepted under emulation, arm64 as deployed.
export SIO_ACCEPT_EMULATED_WOPI=linux/amd64

section "make manifest ties both platforms together"
expect 0 "wrote dist/0.1.0/release-manifest.json" in_repo make -s manifest VERSION=0.1.0
jq -r '.platforms | to_entries[] | "  \(.key): \(.value.image.id[0:19])… \(.value.build.execution) on \(.value.build.host_platform), engine \(.value.engine.this_build) (\(if .value.engine.build_seconds then "compiled in \(.value.engine.build_seconds) s" else "compile time not recorded" end)), WOPI \(.value.wopi.result) (\(.value.wopi.checks) checks), compliance \(.value.compliance.result) (\(.value.compliance.checks) checks), SBOM \(.value.evidence.sha256["sbom.spdx.json"][0:12])…"' \
  "$fx/dist/0.1.0/release-manifest.json"
jq -r '"  source archive \(.source_archive.path) \(.source_archive.sha256[0:12])…, commit \(.distribution.commit[0:12]), lock \(.distribution.lock_sha256[0:12])…"' "$fx/dist/0.1.0/release-manifest.json"
expect 0 "is current" manifest --check

# ==================================================================================================================
section "make release refuses"
expect 2 "needs an explicit version" in_repo make -s release
expect 2 "VERSION must be MAJOR.MINOR.PATCH" release 0.1
expect 2 "VERSION must be MAJOR.MINOR.PATCH" release v0.1.0
touch "$fx/stray-file"
expect 3 "uncommitted or untracked changes" release 0.1.0
rm "$fx/stray-file"
git -C "$fx" commit -q --allow-empty -m "not pushed"
expect 3 "is not on origin/main" release 0.1.0
git -C "$fx" reset -q --hard HEAD~1
expect 3 "no dist/0.1.1/release-manifest.json" release 0.1.1
mv "$fx/.work/candidate-linux-arm64.env" "$tmp/arm64.env"
expect 3 "linux/arm64  no candidate" release 0.1.0
mv "$tmp/arm64.env" "$fx/.work/candidate-linux-arm64.env"
newer_run="$(fake_wopi_run linux/arm64 pass)"
expect 3 "is not what the records say now" release 0.1.0
rm -rf "$newer_run"

section "make release refuses a version that exists: a tag, a release or an image"
snapshot
other="$(git -C "$fx" commit-tree -m "another commit" "HEAD^{tree}")"
git -C "$fx" tag -a v0.1.0 -m "someone else's" "$other"
git -C "$fx" push -q origin refs/tags/v0.1.0
expect 3 "git tag v0.1.0 on origin, at $other" release 0.1.0
git -C "$fx" push -q origin :refs/tags/v0.1.0
git -C "$fx" tag -d v0.1.0 >/dev/null
echo "notes" >"$tmp/notes"
gh release create v0.1.0 -R "$SIO_GITHUB_REPO" --target "$commit" --title "0.1.0" --notes-file "$tmp/notes" >/dev/null
expect 3 "GitHub release v0.1.0 (published" release 0.1.0
restore
docker tag "$(env_get linux-amd64 tag)" "$SIO_IMAGE_REPO:0.1.0"
docker push "$SIO_IMAGE_REPO:0.1.0" >/dev/null
expect 3 "image $SIO_IMAGE_REPO:0.1.0 (sha256:" release 0.1.0
restore

# ==================================================================================================================
section "make release VERSION=0.1.0 DRY_RUN=1"
: >"$FAKE_STATE/calls.log"
expect 0 "dry run: nothing was published" in_repo make -s release VERSION=0.1.0 DRY_RUN=1
grep -F 'DRY RUN' "$tmp/out.txt" | sed 's/^ */    /' | cut -c1-200
[ -z "$(publishing_calls)" ] || { echo "FAIL: the dry run published:"; publishing_calls; exit 1; }
[ -z "$(git -C "$fx" tag)" ] && [ -z "$(git --git-dir "$FAKE_ORIGIN" tag)" ] || { echo "FAIL: the dry run made a tag"; exit 1; }
[ ! -f "$fx/dist/0.1.0/release/journal" ] || { echo "FAIL: the dry run wrote a journal"; exit 1; }
echo "  ok   no publishing command ran, no tag, no journal"
tar_file="$fx/dist/0.1.0/source/superit-office-0.1.0-src.tar"
tar_sha="$(jq -r .source_archive.sha256 "$fx/dist/0.1.0/release-manifest.json")"
tar_bytes="$(jq -r .source_archive.bytes "$fx/dist/0.1.0/release-manifest.json")"
staged="$fx/dist/0.1.0/release/assets"
src_parts() { (cd "$1" && ls | grep '^superit-office-0\.1\.0-src\.tar\.' || true); }
[ "$(src_parts "$staged")" = superit-office-0.1.0-src.tar.part001 ] && cmp -s "$tar_file" "$staged/superit-office-0.1.0-src.tar.part001" ||
  { echo "FAIL: a source archive under the part size is not staged as one part, the tar itself:"; src_parts "$staged"; exit 1; }
echo "  ok   the source archive ($tar_bytes bytes), under the part size of 1 GiB, is staged as one part: the tar itself"

# ==================================================================================================================
section "a source archive larger than the part size is cut into parts that join into it"
expect 1 "SIO_SOURCE_PART_BYTES must be a number of bytes under GitHub's limit" in_repo env SIO_SOURCE_PART_BYTES=2147483648 scripts/release.sh 0.1.0
expect 1 "SIO_SOURCE_PART_BYTES must be a number of bytes under GitHub's limit" in_repo env SIO_SOURCE_PART_BYTES=1G scripts/release.sh 0.1.0
expect 1 "SIO_SOURCE_PART_BYTES must be a number of bytes under GitHub's limit" in_repo env SIO_SOURCE_PART_BYTES=0 scripts/release.sh 0.1.0
# From here on, as if the tar were over GitHub's limit: at least ten parts, so the order of part010 counts too.
export SIO_SOURCE_PART_BYTES=$((tar_bytes / 11 + 1))
parts=$(((tar_bytes + SIO_SOURCE_PART_BYTES - 1) / SIO_SOURCE_PART_BYTES))
[ "$parts" -ge 10 ] || { echo "FAIL: the fixture's archive makes $parts parts, not at least 10"; exit 1; }
expect 0 "cut into $parts part(s) of at most $SIO_SOURCE_PART_BYTES bytes" in_repo env DRY_RUN=1 scripts/release.sh 0.1.0
[ "$(src_parts "$staged" | wc -l | tr -d ' ')" = "$parts" ] && [ "$(src_parts "$staged" | tail -n 1)" = "$(printf 'superit-office-0.1.0-src.tar.part%03d' "$parts")" ] ||
  { echo "FAIL: not $parts parts staged:"; src_parts "$staged"; exit 1; }
[ "$(cd "$staged" && cat superit-office-0.1.0-src.tar.part* | shasum -a 256 | cut -d' ' -f1)" = "$tar_sha" ] ||
  { echo "FAIL: the staged parts do not join into the tar"; exit 1; }
for f in $(src_parts "$staged" | sed '$d'); do
  [ "$(wc -c <"$staged/$f" | tr -d ' ')" = "$SIO_SOURCE_PART_BYTES" ] || { echo "FAIL: $f is not $SIO_SOURCE_PART_BYTES bytes"; exit 1; }
done
[ "$(grep -c 'DRY RUN gh release upload v0.1.0 .*src\.tar\.part' "$tmp/out.txt")" = "$parts" ] ||
  { echo "FAIL: the dry run does not upload each part"; grep 'DRY RUN gh release upload' "$tmp/out.txt"; exit 1; }
echo "  ok   $parts parts of $SIO_SOURCE_PART_BYTES bytes, the last one shorter, each uploaded; cat …part* gives back the tar ($tar_sha)"
expect 0 "staged already in $parts part(s) that join into it" in_repo env DRY_RUN=1 scripts/release.sh 0.1.0
printf 'X' | dd of="$staged/superit-office-0.1.0-src.tar.part004" bs=1 seek=100 conv=notrunc 2>/dev/null
expect 0 "cut into $parts part(s)" in_repo env DRY_RUN=1 scripts/release.sh 0.1.0
[ "$(cd "$staged" && cat superit-office-0.1.0-src.tar.part* | shasum -a 256 | cut -d' ' -f1)" = "$tar_sha" ] ||
  { echo "FAIL: a changed part was kept"; exit 1; }
echo "  ok   a staged part changed by one byte is not kept: the tar is cut again"

# ==================================================================================================================
section "make release against the fakes, interrupted while creating the index"
expect 1 "simulated failure" in_repo env FAKE_FAIL="docker buildx imagetools create" scripts/release.sh 0.1.0
sed 's/^/    journal: /' "$fx/dist/0.1.0/release/journal" | cut -c1-150
[ "$(grep -c ' done upload superit-office-0.1.0-src.tar.part' "$fx/dist/0.1.0/release/journal")" = "$parts" ] ||
  { echo "FAIL: the journal does not record $parts parts uploaded"; exit 1; }

section "without its journal the interrupted release is refused as an existing version"
mv "$fx/dist/0.1.0/release/journal" "$tmp/journal"
expect 3 "SIO_RESUME=1 continues it" release 0.1.0
mv "$tmp/journal" "$fx/dist/0.1.0/release/journal"

section "resuming refuses parts of another cut on the draft, and replaces none"
uploaded="$(gh release view v0.1.0 -R "$SIO_GITHUB_REPO" --json assets | jq -c '[.assets[] | [.name, .digest]]')"
expect 3 "which this run does not release: parts of the source archive cut at another SIO_SOURCE_PART_BYTES" \
  in_repo env SIO_SOURCE_PART_BYTES=$((tar_bytes / 2 + 1)) scripts/release.sh 0.1.0
expect 3 "superit-office-0.1.0-src.tar.part001 on v0.1.0 is sha256:" \
  in_repo env SIO_SOURCE_PART_BYTES=$((tar_bytes / 13 + 1)) scripts/release.sh 0.1.0
[ "$(gh release view v0.1.0 -R "$SIO_GITHUB_REPO" --json assets | jq -c '[.assets[] | [.name, .digest]]')" = "$uploaded" ] ||
  { echo "FAIL: the draft's files changed"; exit 1; }
echo "  ok   the draft still holds the same $parts parts and files"

section "resuming refuses an image that is not the candidate"
snapshot
docker tag "$(env_get linux-amd64 id)" "$SIO_IMAGE_REPO:0.1.0-linux-arm64"
docker push "$SIO_IMAGE_REPO:0.1.0-linux-arm64" >/dev/null
expect 3 "which is not the linux/arm64 candidate. Never overwritten" release 0.1.0
restore

section "resuming as a dry run skips what is done, with the staged files lost: the same tar stages the same parts"
rm -rf "$staged"
: >"$FAKE_STATE/calls.log"
expect 0 "is the candidate already" in_repo env DRY_RUN=1 scripts/release.sh 0.1.0
grep -E 'DRY RUN|already|cut into' "$tmp/out.txt" | sed 's/^ */    /' | cut -c1-200
[ -z "$(publishing_calls)" ] || { echo "FAIL: the dry run published:"; publishing_calls; exit 1; }
[ "$(grep -c 'src\.tar\.part[0-9]*: on v0.1.0 already, identical' "$tmp/out.txt")" = "$parts" ] ||
  { echo "FAIL: the parts staged again are not the ones on the draft"; exit 1; }
echo "  ok   all $parts parts staged again are identical to those on the draft"

section "resuming with the package still private stops before the tag and the release"
expect 4 "change the visibility to Public" release 0.1.0
grep -E 'FAIL|PASS|stopped' "$tmp/out.txt" | sed 's/^ */    /'
[ -z "$(git --git-dir "$FAKE_ORIGIN" tag)" ] || { echo "FAIL: the tag was pushed"; exit 1; }
[ "$(gh release view v0.1.0 -R "$SIO_GITHUB_REPO" --json isDraft | jq .isDraft)" = true ] || { echo "FAIL: the release is not a draft"; exit 1; }
echo "  ok   no tag on origin, the release is still a draft"

section "the package made public by hand; resuming completes the release"
jq '.public = true' "$FAKE_STATE/registry.json" >"$tmp/registry.json" && mv "$tmp/registry.json" "$FAKE_STATE/registry.json"
expect 0 "released Superit Office 0.1.0" release 0.1.0
grep -E 'PASS|already|^  (index|digest|release|record) ' "$tmp/out.txt" | sed 's/^ */    /' | cut -c1-160
idx="$(jq -r '.tags["ghcr.invalid/example-org/superit-office:0.1.0"]' "$FAKE_STATE/registry.json")"
jq -e --arg idx "$idx" --arg a "$(env_get linux-amd64 id)" --arg b "$(env_get linux-arm64 id)" --arg src "$FAKE_SOURCE_URL" \
  '.blobs[$idx] | fromjson | (.manifests | map(.digest)) == [$a, $b] and .annotations["org.opencontainers.image.source"] == $src' \
  "$FAKE_STATE/registry.json" >/dev/null || { echo "FAIL: the index is not the two candidates"; exit 1; }
echo "  ok   the index $idx holds exactly the two candidate image IDs, and names the source repository"
[ "$(git --git-dir "$FAKE_ORIGIN" rev-parse 'refs/tags/v0.1.0^{commit}')" = "$commit" ] || { echo "FAIL: tag"; exit 1; }
echo "  ok   v0.1.0 on origin is $commit"
files=$((13 + parts))
jq -e --argjson n "$files" '.releases["example-org/superit-office"]["v0.1.0"] | (.isDraft | not) and (.assets | length) == $n' "$FAKE_STATE/github.json" >/dev/null ||
  { echo "FAIL: the release is not published with $files files"; exit 1; }
echo "  ok   the release is published with $files files: $parts parts of the source archive and 13 others"
published="$FAKE_STATE/releases/example-org_superit-office/v0.1.0"
grep -qF "PASS  the downloaded parts join into superit-office-0.1.0-src.tar, sha256 $tar_sha" "$tmp/out.txt" ||
  { echo "FAIL: the download check did not join the parts"; exit 1; }
(cd "$published" && shasum -a 256 -c --quiet SHA256SUMS) &&
  [ "$(awk '{print $2}' "$published/SHA256SUMS" | LC_ALL=C sort)" = "$(ls "$published" | grep -vx SHA256SUMS | LC_ALL=C sort)" ] ||
  { echo "FAIL: SHA256SUMS does not check every published file"; cat "$published/SHA256SUMS"; exit 1; }
[ "$(cd "$published" && cat superit-office-0.1.0-src.tar.part* | shasum -a 256 | cut -d' ' -f1)" = "$tar_sha" ] ||
  { echo "FAIL: the published parts do not join into the tar"; exit 1; }
jq -e --arg sha "$tar_sha" --argjson bytes "$tar_bytes" --argjson n "$parts" '.source_archive |
    .file == "superit-office-0.1.0-src.tar" and .sha256 == $sha and .bytes == $bytes and (.parts | length) == $n
    and ([.parts[].bytes] | add) == $bytes and .parts[0].file == "superit-office-0.1.0-src.tar.part001"
    and .join == "cat superit-office-0.1.0-src.tar.part* > superit-office-0.1.0-src.tar"' \
  "$published/superit-office-0.1.0-revisions.json" >/dev/null ||
  { echo "FAIL: revisions.json does not describe the parts"; jq .source_archive "$published/superit-office-0.1.0-revisions.json"; exit 1; }
echo "  ok   as a recipient: SHA256SUMS checks every file, cat …part* gives back the tar, revisions.json lists the $parts parts"
jq -e --arg idx "$idx" '.image.digest == $idx and (.release_url | test("/releases/tag/v0.1.0$"))' "$fx/dist/0.1.0/release/record.json" >/dev/null ||
  { echo "FAIL: the record"; exit 1; }
echo "  ok   dist/0.1.0/release/record.json: $(jq -c '{digest: .image.digest[0:19], release_url}' "$fx/dist/0.1.0/release/record.json")"
! grep -q '^OVERWRITE' "$FAKE_STATE/calls.log" || { echo "FAIL: something was overwritten"; grep '^OVERWRITE' "$FAKE_STATE/calls.log"; exit 1; }
echo "  ok   no tag, image or release file was ever overwritten"

grep -qF -- "- linux/amd64: passed only under emulation, with \`--o:security.seccomp=false\` added" "$fx/dist/0.1.0/release/notes.md" &&
  grep -qF -- "It has not been checked as deployed on a linux/amd64 host." "$fx/dist/0.1.0/release/notes.md" &&
  grep -qF -- "- linux/arm64: passed as deployed (native)" "$fx/dist/0.1.0/release/notes.md" ||
  { echo "FAIL: the release notes do not say how each platform passed"; cat "$fx/dist/0.1.0/release/notes.md"; exit 1; }
echo "  ok   the release notes say linux/amd64 passed only under emulation with the option, linux/arm64 as deployed"
grep -qF -- "\`superit-office-0.1.0-src.tar.part001\` to \`$(printf 'superit-office-0.1.0-src.tar.part%03d' "$parts")\`, $parts files" "$fx/dist/0.1.0/release/notes.md" &&
  grep -qxF -- "  cat superit-office-0.1.0-src.tar.part* > superit-office-0.1.0-src.tar" "$fx/dist/0.1.0/release/notes.md" &&
  grep -qxF -- "  echo \"$tar_sha  superit-office-0.1.0-src.tar\" | sha256sum -c -" "$fx/dist/0.1.0/release/notes.md" ||
  { echo "FAIL: the release notes do not say how to join the parts"; cat "$fx/dist/0.1.0/release/notes.md"; exit 1; }
echo "  ok   the release notes name the parts and how to join and check them"
[ "$(sed -n 3p "$fx/dist/0.1.0/release/notes.md")" = "Fixture note: what 0.1.0 fixes." ] &&
  [ "$(sed -n 4p "$fx/dist/0.1.0/release/notes.md")" = "" ] && [ "$(sed -n 5p "$fx/dist/0.1.0/release/notes.md")" = '```' ] ||
  { echo "FAIL: the release notes do not carry docs/release-notes/0.1.0.md after their first paragraph"; cat "$fx/dist/0.1.0/release/notes.md"; exit 1; }
echo "  ok   the release notes carry the version's own paragraph (docs/release-notes/0.1.0.md) after the first"

section "a released version is never published again"
expect 3 "is released already" release 0.1.0

printf '\nrelease tests: OK\n'