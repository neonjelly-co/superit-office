#!/usr/bin/env bash
# Shared helpers for the build scripts. Sourced, never run.
# This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
# If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LOCK="$ROOT/sources.lock.json"
CACHE="${SIO_CACHE:-$ROOT/.cache}"
WORK="${SIO_WORK:-$ROOT/.work}"
PLATFORM="${PLATFORM:-linux/amd64}"
PLATFORM_SLUG="${PLATFORM//\//-}"

log() { printf '\033[1m==>\033[0m %s\n' "$*" >&2; }
warn() { printf '\033[33mwarning:\033[0m %s\n' "$*" >&2; }
die() {
  printf '\033[31merror:\033[0m %s\n' "$*" >&2
  exit 1
}

# lock <jq filter>: read one value from sources.lock.json, failing on null.
lock() {
  local v
  v="$(jq -er "$1" "$LOCK")" || die "sources.lock.json has no value for $1"
  printf '%s' "$v"
}

sha256_of() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi
}

sha256_stdin() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum | cut -d' ' -f1; else shasum -a 256 | cut -d' ' -f1; fi
}

case "$PLATFORM" in
  linux/amd64 | linux/arm64) ;;
  *) die "PLATFORM must be linux/amd64 or linux/arm64, not $PLATFORM" ;;
esac

ONLINE_REV="$(lock .sources.online.revision)"
ONLINE_SHORT="${ONLINE_REV:0:10}"
ONLINE_TARBALL="$CACHE/sources/online-$ONLINE_REV.tar"
# The core's translations: a repository of their own, placed at engine/translations (sources.lock.json).
TRANSLATIONS_REV="$(lock .sources.translations.revision)"
TRANSLATIONS_TARBALL="$CACHE/sources/translations-$TRANSLATIONS_REV.tar"
CANDIDATE_TAG="superit-office:candidate-$ONLINE_SHORT-$PLATFORM_SLUG"
