#!/usr/bin/env python3
"""Licence, asset and source checks for one exported image filesystem and its release evidence.

  compliance.py --root <exported image root> [--upstream-tree .work/tree] [--evidence dist/<version>/<platform>]
                [--exceptions docs/compliance-exceptions.json] [--report out.json]

Exit 0 when every check passes (accepted exceptions count as passes, and are listed), 1 otherwise. A pass means the
automated checks found nothing; it is not a legal opinion. Standard library only.
This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
"""
import argparse
import hashlib
import json
import re
import sys
from pathlib import Path

DIST = "usr/share/coolwsd/browser/dist"
CORE = "opt/collaboraoffice"

# Files that must be in the image: our notices, the server's and the core's licences, the served legal page.
REQUIRED = [
    "usr/share/doc/superit-office/MPL-2.0.txt",
    "usr/share/doc/superit-office/NOTICE.md",
    "usr/share/doc/superit-office/THIRDPARTYLICENSES",
    f"{DIST}/legal/index.html",
    f"{DIST}/legal/NOTICE.txt",
    f"{DIST}/legal/MPL-2.0.txt",
    f"{DIST}/legal/COPYING.txt",
    f"{DIST}/legal/THIRDPARTYLICENSES.txt",
    f"{DIST}/legal/core-LICENSE.html",
    f"{CORE}/LICENSE.html",
    f"{CORE}/NOTICE",
    f"{CORE}/CREDITS.fodt",
]

# Never shipped: upstream's commercial agreement, which names Collabora Office.
FORBIDDEN = [f"{CORE}/EULA.odt", f"{CORE}/EULA_en-US.rtf"]

# Text that marks upstream product branding (not attribution) in the browser client's branding files.
BRAND_MARKERS = [
    re.compile(r"brandProductName\s*=\s*['\"][^'\"]*(Collabora|CODE\b)", re.I),
    re.compile(r"Collabora Productivity[^\n]{0,80}(All rights reserved|rights reserved)", re.I),
    re.compile(r"https?://(www\.)?collaboraonline\.com/code", re.I),
]

# Upstream product logos among the client's own default images (browser/images), which the hash check exempts because
# they are not brand theme files. A stylesheet or page that shows one must have it replaced by branding.css. In 26.04
# the backstage header (the full-page File view) shows the first.
UPSTREAM_LOGOS = ["collabora-office-white.svg"]

# In shipped browser assets, a reference that makes the browser fetch from another host by itself (not a link a
# person clicks). Hosts allowed to appear in such references: none.
FETCHING = {
    ".html": [
        re.compile(r"""<script[^>]+src=["'](https?:)?//""", re.I),
        re.compile(r"""<link[^>]+href=["'](https?:)?//[^"']+["'][^>]*rel=["']?(stylesheet|preload|icon)""", re.I),
        re.compile(r"""<link[^>]+rel=["']?(stylesheet|preload|icon)["']?[^>]+href=["'](https?:)?//""", re.I),
        re.compile(r"""<img[^>]+src=["'](https?:)?//""", re.I),
    ],
    ".css": [
        re.compile(r"""url\(\s*["']?(https?:)?//""", re.I),
        re.compile(r"""@import\s+(url\()?["']?(https?:)?//""", re.I),
    ],
}

results = []


def check(name, ok, detail="", exception=None):
    results.append({"check": name, "ok": bool(ok), "detail": detail, "exception": exception})
    mark = "PASS" if ok else "FAIL"
    if exception and ok:
        mark = "PASS*"
    print(f"  {mark:5} {name}" + (f": {detail}" if detail else ""))


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def css_rules(text):
    """(selectors, body) of each innermost CSS rule; good enough for finding which selector shows an image."""
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.S)
    for m in re.finditer(r"([^{}]+)\{([^{}]*)\}", text):
        yield [" ".join(s.split()) for s in m.group(1).split(",") if s.strip()], m.group(2)


def upstream_brand_hashes(tree):
    """sha256 -> origin, for every image of upstream's brand themes and core brand sets."""
    out = {}
    if not tree:
        return out
    for pattern in ("online/browser/branding/themes/**/*", "engine/icon-themes/galaxy/brand_cp*/**/*"):
        for p in Path(tree).glob(pattern):
            if p.is_file() and p.suffix.lower() in (".svg", ".png", ".jpg", ".ico", ".css", ".js"):
                out[sha256(p)] = str(p.relative_to(tree))
    # A theme file identical to one of the client's own default images is not a brand asset.
    for p in (Path(tree) / "online/browser/images").rglob("*"):
        if p.is_file():
            out.pop(sha256(p), None)
    return out


def main(a):
    root = Path(a.root)
    exceptions = {}
    if a.exceptions and Path(a.exceptions).exists():
        for e in json.loads(Path(a.exceptions).read_text())["exceptions"]:
            exceptions[(e["check"], e["path"])] = e
    print(f"Compliance checks on {root}")

    # 1. Required notices present
    missing = [p for p in REQUIRED if not (root / p).is_file()]
    check("licence texts, notices and the legal page are in the image", not missing, ", ".join(missing))

    # 2. Forbidden inputs absent
    present = [p for p in FORBIDDEN if (root / p).exists()]
    check("no upstream commercial agreement (EULA) in the image", not present, ", ".join(present))

    # 3. Branding: our name, no upstream brand assets
    dist = root / DIST
    bjs = dist / "branding.js"
    named = bjs.is_file() and re.search(r"brandProductName\s*=\s*'Superit Office'", bjs.read_text(errors="replace"))
    check("the client names the product Superit Office (branding.js)", named, "" if named else "branding.js missing or names another product")

    hashes = upstream_brand_hashes(a.upstream_tree)
    found = []
    marked = []
    for p in dist.rglob("*") if dist.is_dir() else []:
        if not p.is_file():
            continue
        rel = str(p.relative_to(root))
        if hashes and p.suffix.lower() in (".svg", ".png", ".jpg", ".ico", ".css", ".js") and p.stat().st_size < 5_000_000:
            origin = hashes.get(sha256(p))
            if origin:
                found.append(f"{rel} (= {origin})")
        if p.name.startswith("branding") and p.suffix in (".js", ".css"):
            text = p.read_text(errors="replace")
            if any(m.search(text) for m in BRAND_MARKERS):
                marked.append(rel)
    if a.upstream_tree:
        check("no upstream brand image or theme file is shipped (by hash)", not found, "; ".join(found[:10]))
    check("no upstream product branding in the shipped branding files", not marked, ", ".join(marked))

    # 3b. No upstream logo among the client's own images is shown: each selector that shows one is replaced by
    #     branding.css, and no page or script names one
    replaced = set()
    if (dist / "branding.css").is_file():
        for sels, body in css_rules((dist / "branding.css").read_text(errors="replace")):
            if re.search(r"background(-image)?\s*:[^;]*url\(", body):
                replaced.update(sels)
    shown = []
    for p in sorted(dist.rglob("*")) if dist.is_dir() else []:
        if not p.is_file() or p.name.startswith("branding") or p.suffix not in (".css", ".html", ".js"):
            continue
        rel = str(p.relative_to(root))
        text = p.read_text(errors="replace")
        if not any(logo in text for logo in UPSTREAM_LOGOS):
            continue
        if p.suffix == ".css":
            for sels, body in css_rules(text):
                for logo in UPSTREAM_LOGOS:
                    if logo in body:
                        shown += [f"{rel}: {s} shows {logo}" for s in sels if s not in replaced]
        else:
            shown += [f"{rel} names {logo}" for logo in UPSTREAM_LOGOS if logo in text]
    check("no upstream logo among the client's own images is shown", not shown, "; ".join(shown[:5]))

    # 4. Shipped browser assets fetch nothing from other hosts by themselves
    fetching = []
    for p in dist.rglob("*") if dist.is_dir() else []:
        if p.is_file() and p.suffix in FETCHING and p.stat().st_size < 30_000_000:
            text = p.read_text(errors="replace")
            for rx in FETCHING[p.suffix]:
                for m in rx.finditer(text):
                    rel = str(p.relative_to(root))
                    if ("external-fetch", rel) in exceptions:
                        continue
                    fetching.append(f"{rel}: {m.group(0)[:80]}")
    check("browser assets load nothing from other hosts", not fetching, "; ".join(fetching[:5]))

    # 5. The shipped default configuration names no external service (a URL there is something the server calls or
    #    the interface links to without an administrator choosing it)
    conf = root / "etc/coolwsd/coolwsd.xml"
    if conf.is_file():
        urls = []
        for m in re.finditer(r"<(\w+)\b[^>]*>\s*(https?://[^<\s]+)\s*</\1>", conf.read_text(errors="replace")):
            if re.match(r"https?://([\w.-]+\.)?(example\.(com|org|net)|localhost)(:\d+)?(/|$)", m.group(2)):
                continue  # documentation placeholders (RFC 2606), not services
            urls.append(f"{m.group(1)}={m.group(2)}")
        check("the default coolwsd.xml configures no external URL", not urls, "; ".join(urls[:8]))
    else:
        check("the default coolwsd.xml configures no external URL", False, "etc/coolwsd/coolwsd.xml missing")

    # 6. Build configuration: no upstream branding enabled, our core branding and vendor
    if a.engine_config:
        text = Path(a.engine_config).read_text(errors="replace")
        brand_ok = "brand_cp" not in text and re.search(r"CUSTOM_BRAND_DIR=.*superit-brand", text)
        vendor = re.search(r"OOO_VENDOR=(.*)", text)
        check("core built with Superit brand images, not brand_cp", bool(brand_ok))
        check("core vendor is Superit", vendor and vendor.group(1).strip().strip("'\"") == "Superit", vendor.group(1) if vendor else "not recorded")

    # 7. Release evidence for this platform
    if a.evidence:
        ev = Path(a.evidence)
        need = ["sbom.spdx.json", "THIRD-PARTY-NOTICES.txt", "manifest.json", "SHA256SUMS"]
        gone = [n for n in need if not (ev / n).is_file()]
        check("release evidence present (SBOM, notices, manifest, checksums)", not gone, ", ".join(gone))
        sums = ev / "SHA256SUMS"
        bad = []
        if sums.is_file():
            for line in sums.read_text().splitlines():
                digest, name = line.split(None, 1)
                f = (ev / name.lstrip("*")).resolve()
                if not f.is_file() or sha256(f) != digest:
                    bad.append(name)
        check("evidence matches its checksums", sums.is_file() and not bad, ", ".join(bad))
        man = ev / "manifest.json"
        if man.is_file():
            m = json.loads(man.read_text())
            src = m.get("source_archive", {})
            sp = (ev / src.get("path", "")).resolve() if src.get("path") else None
            ok = sp and sp.is_file() and sha256(sp) == src.get("sha256")
            check("the manifest's source archive exists and matches", ok, src.get("path", "not named"))
            inside = set(m.get("source_archive", {}).get("contains", []))
            want = {"online", "translations", "engine-externals", "distribution", "BUILDING.md"}
            check("the source archive holds upstream source, third-party tarballs, our changes and instructions",
                  want <= inside, ", ".join(sorted(want - inside)))

    # Accepted exceptions are reported so a reviewer sees them
    for (chk, path), e in exceptions.items():
        print(f"  NOTE  accepted exception [{chk}] {path}: {e['reason']} (decided {e['decided']} by {e['by']})")

    failed = [r for r in results if not r["ok"]]
    if a.report:
        Path(a.report).write_text(json.dumps({"ok": not failed, "checks": results,
                                              "exceptions": list(exceptions.values())}, indent=2))
    print(f"{'FAILED' if failed else 'passed'}: {len(results) - len(failed)} of {len(results)} checks pass."
          " This is an automated check, not a legal opinion.")
    return 1 if failed else 0


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    p.add_argument("--root", required=True)
    p.add_argument("--upstream-tree")
    p.add_argument("--engine-config", help="config_host.mk from the engine artifact")
    p.add_argument("--evidence")
    p.add_argument("--exceptions")
    p.add_argument("--report")
    sys.exit(main(p.parse_args()))
