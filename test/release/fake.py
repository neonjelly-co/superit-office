#!/usr/bin/env python3
"""Stand-ins for docker, gh and curl, for test/release/run.sh. Nothing here opens a network connection.

  fake.py docker|gh|curl <arguments>

They keep their state in $FAKE_STATE: a local image store (images.json), a registry (registry.json, with a flag for
whether anonymous pulls are allowed), GitHub releases (github.json, files under releases/). An image ID is its
manifest digest, as in Docker's containerd image store, and a push keeps it. Every call is appended to
$FAKE_STATE/calls.log; a tag that changes digest or an asset upload with --clobber is logged as OVERWRITE.

FAKE_FAIL='<words>' makes a call whose arguments start with those words fail, to interrupt a release midway.
FAKE_SOURCE_URL is the org.opencontainers.image.source label the fake build gives an image.
Standard library only.
This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
"""
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

STATE = Path(os.environ["FAKE_STATE"])
INDEX = "application/vnd.oci.image.index.v1+json"
MANIFEST = "application/vnd.oci.image.manifest.v1+json"
TOKEN = "anonymous-pull-token"


def sha(data):
    return hashlib.sha256(data.encode() if isinstance(data, str) else data).hexdigest()


def load(name, default):
    p = STATE / name
    return json.loads(p.read_text()) if p.exists() else default


def save(name, value):
    (STATE / name).write_text(json.dumps(value, indent=1, sort_keys=True))


def log(line):
    with open(STATE / "calls.log", "a") as f:
        f.write(line + "\n")


def err(msg, code=1):
    print(msg, file=sys.stderr)
    return code


def render(fmt, obj):
    """The few Go templates the scripts use: {{.A.B}}, {{json .A}}, {{index .A.B "key"}}."""
    def get(path):
        cur = obj
        for part in path.split(".")[1:]:
            if part:
                cur = cur[part]
        return cur

    def repl(m):
        expr = m.group(1).strip()
        if expr.startswith("json "):
            return json.dumps(get(expr[5:].strip()))
        im = re.fullmatch(r'index (\S+) "([^"]*)"', expr)
        if im:
            return str(get(im.group(1)).get(im.group(2), "<no value>"))
        return str(get(expr))
    return re.sub(r"\{\{(.*?)\}\}", repl, fmt)


def options(args, with_value):
    """Split arguments into {option: [values]} and positionals."""
    opts, pos, i = {}, [], 0
    while i < len(args):
        a = args[i]
        if a.startswith("--") and "=" in a:
            k, v = a.split("=", 1)
            opts.setdefault(k, []).append(v)
        elif a in with_value:
            opts.setdefault(a, []).append(args[i + 1])
            i += 1
        elif a.startswith("-"):
            opts.setdefault(a, []).append(True)
        else:
            pos.append(a)
        i += 1
    return opts, pos


# --- docker ------------------------------------------------------------------------------------------------------
def images():
    return load("images.json", {"tags": {}, "images": {}})


def registry():
    return load("registry.json", {"public": False, "blobs": {}, "tags": {}})


def find_image(ref):
    st = images()
    iid = st["tags"].get(ref, ref if ref in st["images"] else None)
    return (iid, st["images"][iid]) if iid else (None, None)


def docker(args):
    if args[:2] == ["image", "inspect"]:
        opts, pos = options(args[2:], {"--format", "-f"})
        iid, img = find_image(pos[0])
        if not img:
            return err(f"Error response from daemon: No such image: {pos[0]}")
        obj = {"Id": iid, "Os": img["os"], "Architecture": img["arch"], "Size": img["size"], "Created": img["created"],
               "RootFS": {"Type": "layers", "Layers": img["layers"]}, "Config": {"Labels": img["labels"]}}
        fmt = (opts.get("--format") or opts.get("-f") or [None])[0]
        print(render(fmt, obj) if fmt else json.dumps([obj], indent=4))
        return 0
    if args[:2] == ["buildx", "build"]:
        opts, _ = options(args[2:], {"--platform", "--file", "--build-arg", "--build-context", "--target", "--tag",
                                      "--output", "--provenance"})
        if "--load" not in opts:
            return err("fake docker: only image builds with --load are faked (the engine is cached in the fixture)")
        bargs = dict(a.split("=", 1) for a in opts.get("--build-arg", []))
        os_, arch = opts["--platform"][0].split("/")
        salt = os.environ.get("FAKE_BUILD_SALT", "")
        labels = {
            "org.opencontainers.image.title": "Superit Office",
            "org.opencontainers.image.description": "Browser editor for documents, spreadsheets and presentations, served over WOPI.",
            "org.opencontainers.image.version": bargs.get("VERSION", "0.0.0-candidate"),
            "org.opencontainers.image.source": os.environ.get("FAKE_SOURCE_URL", "https://github.com/neonjelly-co/superit-office"),
            "org.opencontainers.image.licenses": "MPL-2.0 AND LGPL-3.0-or-later AND OTHER",
            "org.opencontainers.image.vendor": "Superit",
            "co.superit.office.upstream-revision": bargs.get("ONLINE_REVISION", ""),
        }
        layers = ["sha256:" + sha(f"layer {i} {os_}/{arch} {salt}") for i in range(3)]
        created = "2026-12-16T12:00:00Z"
        config = json.dumps({"architecture": arch, "os": os_, "created": created, "config": {"Labels": labels},
                             "rootfs": {"type": "layers", "diff_ids": layers}}, sort_keys=True)
        manifest = json.dumps({"schemaVersion": 2, "mediaType": MANIFEST,
                               "config": {"mediaType": "application/vnd.oci.image.config.v1+json",
                                          "digest": "sha256:" + sha(config), "size": len(config)},
                               "layers": [{"mediaType": "application/vnd.oci.image.layer.v1.tar+gzip", "digest": d,
                                           "size": 1000} for d in layers]}, sort_keys=True)
        iid = "sha256:" + sha(manifest)
        st = images()
        st["images"][iid] = {"os": os_, "arch": arch, "size": 1234567, "created": created, "layers": layers,
                             "labels": labels, "config": config, "manifest": manifest}
        st["tags"][opts["--tag"][0]] = iid
        save("images.json", st)
        print(f"fake build: {opts['--tag'][0]} is {iid}")
        return 0
    if args[:2] == ["buildx", "version"]:
        print("github.com/docker/buildx v0.28.0 fake")
        return 0
    if args[:2] == ["buildx", "inspect"]:
        print("Name:          fake-builder\nDriver:        docker\n\nNodes:\nName:             fake-builder\n"
              "BuildKit version: v0.24.0\nPlatforms:        linux/arm64, linux/amd64")
        return 0
    if args[:1] == ["version"]:
        _, pos = options(args[1:], {"--format", "-f"})
        obj = {"Server": {"Version": "28.4.0", "Arch": "arm64", "Platform": {"Name": "Fake Docker Engine"}},
               "Client": {"Version": "28.4.0"}}
        fmt = args[args.index("--format") + 1]
        print(render(fmt, obj))
        return 0
    if args[:1] == ["info"]:
        obj = {"MemTotal": 8 * 1024 ** 3, "NCPU": 8, "Driver": "overlayfs",
               "DriverStatus": [["driver-type", "io.containerd.snapshotter.v1"]]}
        print(render(args[args.index("--format") + 1], obj))
        return 0
    if args[:2] == ["image", "save"]:
        Path(args[args.index("-o") + 1]).write_text("fake image archive\n")
        return 0
    if args[:1] == ["run"] and any("syft" in a for a in args):
        print(json.dumps({"spdxVersion": "SPDX-2.3", "name": "fake SBOM", "packages": []}))
        return 0
    if args[:3] == ["buildx", "imagetools", "inspect"]:
        opts, pos = options(args[3:], {"--format"})
        reg = registry()
        ref = pos[0]
        digest = ref.split("@", 1)[1] if "@" in ref else reg["tags"].get(ref)
        if not digest or digest not in reg["blobs"]:
            return err(f"ERROR: {ref}: not found")
        raw = reg["blobs"][digest]
        if "--format" in opts:
            print(render(opts["--format"][0], {"Image": json.loads(reg["blobs"][json.loads(raw)["config"]["digest"]])}))
        else:
            sys.stdout.write(raw)
        return 0
    if args[:3] == ["buildx", "imagetools", "create"]:
        if "--help" in args:
            print("Usage:  docker buildx imagetools create [OPTIONS] [SOURCE...]\n      --annotation stringArray   Add annotation to the image\n"
                  "  -t, --tag stringArray          Set reference for new image")
            return 0
        opts, sources = options(args[3:], {"--tag", "-t", "--annotation"})
        reg = registry()
        manifests = []
        for s in sources:
            d = s.split("@", 1)[1]
            raw = reg["blobs"].get(d)
            if raw is None:
                return err(f"ERROR: {s}: not found")
            cfg = json.loads(reg["blobs"][json.loads(raw)["config"]["digest"]])
            manifests.append({"mediaType": MANIFEST, "digest": d, "size": len(raw),
                              "platform": {"architecture": cfg["architecture"], "os": cfg["os"]}})
        ann = {}
        for a in opts.get("--annotation", []):
            k, v = a.split("=", 1)
            ann[k.split(":", 1)[1]] = v
        index = json.dumps({"schemaVersion": 2, "mediaType": INDEX, "manifests": manifests, "annotations": ann}, indent=2)
        digest = "sha256:" + sha(index)
        reg["blobs"][digest] = index
        for t in opts.get("--tag", []) + opts.get("-t", []):
            if reg["tags"].get(t, digest) != digest:
                log(f"OVERWRITE {t}")
            reg["tags"][t] = digest
        save("registry.json", reg)
        print(f"fake index {digest}")
        return 0
    if args[:1] == ["tag"]:
        st = images()
        iid, img = find_image(args[1])
        if not img:
            return err(f"Error response from daemon: No such image: {args[1]}")
        st["tags"][args[2]] = iid
        save("images.json", st)
        return 0
    if args[:1] == ["push"]:
        iid, img = find_image(args[1])
        if not img:
            return err(f"An image does not exist locally with the tag: {args[1]}")
        reg = registry()
        reg["blobs"][json.loads(img["manifest"])["config"]["digest"]] = img["config"]
        reg["blobs"][iid] = img["manifest"]
        if reg["tags"].get(args[1], iid) != iid:
            log(f"OVERWRITE {args[1]}")
        reg["tags"][args[1]] = iid
        save("registry.json", reg)
        print(f"{args[1].rsplit(':', 1)[1]}: digest: {iid} size: {len(img['manifest'])}")
        return 0
    return err(f"fake docker: not faked: docker {' '.join(args)}", 99)


# --- gh ----------------------------------------------------------------------------------------------------------
def github():
    return load("github.json", {"releases": {}})


def gh(args):
    if args[:2] == ["auth", "status"]:
        print("Logged in to github.com as fake-maintainer")
        return 0
    if args[:1] == ["api"]:
        opts, pos = options(args[1:], {"--jq", "-q", "--method", "-X"})
        path = pos[0]
        if re.fullmatch(r"users/[^/]+", path):
            out = {"login": path.split("/")[1], "type": "Organization"}
        elif m := re.fullmatch(r"(orgs|users)/([^/]+)/packages/container/([^/]+)", path):
            reg = registry()
            name = f"{m.group(2)}/{m.group(3)}"
            if not any(t.split("/", 1)[1].rsplit(":", 1)[0] == name for t in reg["tags"]):
                return err("gh: Package not found. (HTTP 404)")
            out = {"name": m.group(3), "visibility": "public" if reg["public"] else "private",
                   "repository": {"full_name": os.environ.get("SIO_GITHUB_REPO", "")}}
        else:
            return err(f"gh: Not Found (HTTP 404): {path}")
        jq = (opts.get("--jq") or opts.get("-q") or [None])[0]
        if jq:
            return subprocess.run(["jq", "-r", jq], input=json.dumps(out), text=True).returncode
        print(json.dumps(out))
        return 0
    if args[:1] != ["release"] or len(args) < 3:
        return err(f"fake gh: not faked: gh {' '.join(args)}", 99)
    verb, tag = args[1], args[2]
    opts, pos = options(args[3:], {"-R", "--repo", "--json", "--target", "--title", "--notes-file", "--jq"})
    repo = (opts.get("-R") or opts.get("--repo"))[0]
    st = github()
    rels = st["releases"].setdefault(repo, {})
    rel = rels.get(tag)
    if verb == "view":
        if not rel:
            return err("release not found")
        print(json.dumps(rel))
        return 0
    if verb == "create":
        if rel:
            return err(f"a release with the same tag name already exists: {tag}")
        rel = {"tagName": tag, "isDraft": "--draft" in opts, "targetCommitish": opts["--target"][0],
               "name": opts["--title"][0], "body": Path(opts["--notes-file"][0]).read_text(), "assets": [],
               "url": f"https://github.com/{repo}/releases/tag/untagged-{sha(tag)[:20]}"}
        if not rel["isDraft"]:
            rel["url"] = f"https://github.com/{repo}/releases/tag/{tag}"
        rels[tag] = rel
        save("github.json", st)
        print(rel["url"])
        return 0
    if not rel:
        return err("release not found")
    if verb == "upload":
        if "--clobber" in opts:
            log(f"OVERWRITE gh release upload --clobber {tag}")
        for f in pos:
            p = Path(f)
            if any(a["name"] == p.name for a in rel["assets"]) and "--clobber" not in opts:
                return err(f"asset under the same name already exists: [{p.name}]")
            dest = STATE / "releases" / repo.replace("/", "_") / tag / p.name
            dest.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(p, dest)
            rel["assets"] = [a for a in rel["assets"] if a["name"] != p.name] + [{
                "name": p.name, "size": p.stat().st_size, "digest": "sha256:" + sha(p.read_bytes()),
                "state": "uploaded", "url": f"https://github.com/{repo}/releases/download/{tag}/{p.name}"}]
        save("github.json", st)
        return 0
    if verb == "edit":
        if "--verify-tag" in opts:
            have = subprocess.run(["git", "--git-dir", os.environ["FAKE_ORIGIN"], "rev-parse", "-q", "--verify",
                                   f"refs/tags/{tag}"], capture_output=True).returncode == 0
            if not have:
                return err(f"tag {tag} doesn't exist in the repo {repo}, aborting due to --verify-tag flag")
        if "--notes-file" in opts:
            rel["body"] = Path(opts["--notes-file"][0]).read_text()
        if opts.get("--draft") == ["false"]:
            if not rel["isDraft"]:
                log(f"OVERWRITE gh release edit of the published {tag}")
            rel["isDraft"] = False
            rel["url"] = f"https://github.com/{repo}/releases/tag/{tag}"
        save("github.json", st)
        print(rel["url"])
        return 0
    return err(f"fake gh: not faked: gh {' '.join(args)}", 99)


# --- curl: anonymous reads of the fake registry and of published releases ----------------------------------------
def curl(args):
    opts, pos = options(args, {"-o", "-w", "-H", "--max-time"})
    url = pos[-1]
    headers = opts.get("-H", [])
    code, body = 404, b"not found"
    reg = registry()
    if m := re.fullmatch(r"https://([^/]+)/token\?scope=repository:(.+):pull&service=([^&]+)", url):
        name = m.group(2)
        exists = any(t.startswith(f"{m.group(1)}/{name}:") for t in reg["tags"])
        code, body = (200, json.dumps({"token": TOKEN})) if exists and reg["public"] else (403, '{"errors":[{"code":"DENIED"}]}')
    elif m := re.fullmatch(r"https://([^/]+)/v2/(.+)/(manifests|blobs)/([^/]+)", url):
        if f"Authorization: Bearer {TOKEN}" not in headers or not reg["public"]:
            code, body = 401, '{"errors":[{"code":"UNAUTHORIZED"}]}'
        else:
            ref = m.group(4)
            digest = ref if ref.startswith("sha256:") else reg["tags"].get(f"{m.group(1)}/{m.group(2)}:{ref}")
            if digest in reg["blobs"]:
                code, body = 200, reg["blobs"][digest]
    elif m := re.fullmatch(r"https://api\.github\.com/repos/([^/]+/[^/]+)/releases/tags/([^/]+)", url):
        rel = github()["releases"].get(m.group(1), {}).get(m.group(2))
        if rel and not rel["isDraft"]:
            code, body = 200, json.dumps({"tag_name": rel["tagName"], "draft": False, "html_url": rel["url"],
                                          "assets": [{"name": a["name"], "browser_download_url": a["url"]} for a in rel["assets"]]})
    elif m := re.fullmatch(r"https://github\.com/([^/]+/[^/]+)/releases/download/([^/]+)/([^/]+)", url):
        rel = github()["releases"].get(m.group(1), {}).get(m.group(2))
        f = STATE / "releases" / m.group(1).replace("/", "_") / m.group(2) / m.group(3)
        if rel and not rel["isDraft"] and f.exists():
            code, body = 200, f.read_bytes()
    else:
        code, body = 0, b""
    if "-o" in opts:
        Path(opts["-o"][0]).write_bytes(body.encode() if isinstance(body, str) else body)
    if "-w" in opts:
        sys.stdout.write(opts["-w"][0].replace("%{http_code}", f"{code:03d}"))
    return 0


def main():
    tool, args = sys.argv[1], sys.argv[2:]
    log(f"{tool} {' '.join(args)}")
    fail = os.environ.get("FAKE_FAIL", "").split()
    if fail and [tool] + args[:len(fail) - 1] == fail and "--help" not in args:
        log(f"FAILED (FAKE_FAIL) {tool} {' '.join(args)}")
        return err(f"fake {tool}: simulated failure of: {' '.join(fail)}", 1)
    return {"docker": docker, "gh": gh, "curl": curl}[tool](args)


if __name__ == "__main__":
    sys.exit(main())
