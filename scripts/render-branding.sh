#!/usr/bin/env bash
# Write the build's branding context: branding/online with this version's values filled in.
#   render-branding.sh <destination> <version>
# This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
# If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
source "$(dirname "$0")/lib.sh"
dest="$1"
version="$2"
[[ "$version" =~ ^[0-9A-Za-z.+-]+$ ]] || die "unsafe version string: $version"
mkdir -p "$dest/online"
cp -R "$ROOT/branding/online/images" "$dest/online/images"
cp "$ROOT/branding/online/branding.css" "$dest/online/branding.css"
sed -e "s|@VERSION@|$version|g" \
    -e "s|@SOURCE_URL@|https://github.com/neonjelly-co/superit-office|g" \
    -e "s|@UPSTREAM_REVISION@|$ONLINE_REV|g" \
    "$ROOT/branding/online/branding.js.in" >"$dest/online/branding.js"
mkdir -p "$dest/legal"
sed -e "s|@VERSION@|$version|g" \
    -e "s|@UPSTREAM_REVISION@|$ONLINE_REV|g" \
    -e "s|@UPSTREAM_SHORT@|$ONLINE_SHORT|g" \
    "$ROOT/licenses/legal.html.in" >"$dest/legal/index.html"
! grep -q '@[A-Z_]*@' "$dest/online/branding.js" "$dest/legal/index.html" || die "the branding has an unfilled value"
