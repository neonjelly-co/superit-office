#!/usr/bin/env bash
# make release VERSION=x.y.z: the only command that publishes. Not implemented yet (issue #8).
# Until it is, it refuses, and it never pushes anything.
# This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
# If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
set -euo pipefail
version="${1:-}"
if [ -z "$version" ]; then
  echo "error: make release needs an explicit version: make release VERSION=0.1.0" >&2
  exit 2
fi
if ! [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "error: VERSION must be MAJOR.MINOR.PATCH, not $version" >&2
  exit 2
fi
echo "error: make release is not implemented yet (neonjelly-co/superit-office#8). Nothing was published." >&2
exit 3
