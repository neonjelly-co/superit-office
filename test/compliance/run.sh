#!/usr/bin/env bash
# Prove that scripts/compliance.py fails a bad image and passes a good one, on two small generated filesystems.
# This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
# If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

make_root() { # make_root <dir>: every required file, with our branding
  local r="$1" d="$1/usr/share/coolwsd/browser/dist"
  mkdir -p "$d/legal" "$d/images" "$r/usr/share/doc/superit-office" "$r/opt/collaboraoffice" "$r/etc/coolwsd"
  printf '<config><host desc="example">https://cloud.example.com:443</host><brandProductURL></brandProductURL></config>\n' >"$r/etc/coolwsd/coolwsd.xml"
  for f in MPL-2.0.txt NOTICE.md THIRDPARTYLICENSES; do echo x >"$r/usr/share/doc/superit-office/$f"; done
  for f in index.html NOTICE.txt MPL-2.0.txt COPYING.txt THIRDPARTYLICENSES.txt core-LICENSE.html; do echo x >"$d/legal/$f"; done
  for f in LICENSE.html NOTICE CREDITS.fodt; do echo x >"$r/opt/collaboraoffice/$f"; done
  echo "var brandProductName = 'Superit Office';" >"$d/branding.js"
  echo ".x { background: url(images/superit-logo.svg); }" >"$d/branding.css"
  # Upstream's backstage header shows its logo; the branding replaces it.
  echo ".backstage-header-title::before { background-image: url('images/collabora-office-white.svg'); }" >"$d/backstage.css"
  echo ".backstage-header-title::before { background-image: url(images/superit-logo.svg) !important; }" >>"$d/branding.css"
  echo '<html><head><link rel="icon" href="/browser/1/images/favicon.svg"></head><body><a href="https://example.org">link</a></body></html>' >"$d/cool.html"
}

make_root "$tmp/good"
make_root "$tmp/bad"
# What the bad one gets wrong: the vendor agreement, upstream's product name, a missing notice, a remote stylesheet,
# upstream's product site as the configured product link, upstream's logo in the backstage header.
echo x >"$tmp/bad/opt/collaboraoffice/EULA_en-US.rtf"
echo "var brandProductName = 'Collabora Online Development Edition (CODE)';" >"$tmp/bad/usr/share/coolwsd/browser/dist/branding.js"
rm "$tmp/bad/usr/share/coolwsd/browser/dist/legal/core-LICENSE.html"
echo '@import url("https://fonts.example.com/x.css");' >>"$tmp/bad/usr/share/coolwsd/browser/dist/branding.css"
sed -i.bak '/backstage-header-title/d' "$tmp/bad/usr/share/coolwsd/browser/dist/branding.css"
sed -i.bak 's|<brandProductURL></brandProductURL>|<brandProductURL>https://www.collaboraonline.com</brandProductURL>|' "$tmp/bad/etc/coolwsd/coolwsd.xml"

echo "== bad fixture (must fail)"
if python3 -I "$root/scripts/compliance.py" --root "$tmp/bad" --report "$tmp/bad.json"; then
  echo "error: the bad fixture passed" >&2
  exit 1
fi
# Every check the bad fixture breaks must be among the failures, not only one of them.
for want in "no upstream commercial agreement (EULA) in the image" \
  "the client names the product Superit Office (branding.js)" \
  "licence texts, notices and the legal page are in the image" \
  "browser assets load nothing from other hosts" \
  "the default coolwsd.xml configures no external URL" \
  "no upstream logo among the client's own images is shown"; do
  jq -e --arg c "$want" '.checks[] | select(.check == $c) | .ok == false' "$tmp/bad.json" >/dev/null ||
    { echo "error: the bad fixture did not fail: $want" >&2; exit 1; }
done
echo "== good fixture (must pass)"
python3 -I "$root/scripts/compliance.py" --root "$tmp/good"
echo "compliance check fixtures: OK"
