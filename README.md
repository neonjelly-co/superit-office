# Superit Office

Superit Office is a self-hosted editor for documents, spreadsheets and presentations in a browser. It runs as a separate service alongside a WOPI host such as Superit Drive. The host owns the files and decides who can read or change them.

**Status** · **0.1.1 is released** (18 December 2026) for Linux AMD64 and ARM64, and is the version to deploy. **Do not deploy 0.1.0**, released earlier the same day: it opens no document in a browser, because the editor page its discovery advertises answers 404, on both platforms ([the defect](docs/evidence/editor-page.md)). 0.1.1 fixes it. Each version's WOPI calls are checked with Superit Drive; from 0.1.1 the checks also load the editor page and its scripts and stylesheets over HTTP. No version has been tested in a browser, and no AMD64 image has run as deployed ([below](#what-has-been-checked)).

- [Release 0.1.1](https://github.com/neonjelly-co/superit-office/releases/tag/v0.1.1): source, notices, SBOMs, checksums. [All releases](https://github.com/neonjelly-co/superit-office/releases)
- [Implementation tickets](https://github.com/neonjelly-co/superit-office/issues)
- [Why we build from source](docs/adr/0001-build-from-source.md)
- [Build, integration and release plan](docs/release.md)
- [Licensing and attribution checklist](docs/compliance.md)
- [Maintaining: prerequisites, layout, the source lock, updating upstream](docs/maintaining.md)
- [Build status](docs/evidence/build-status.md), how [0.1.1](docs/evidence/release-0.1.1.md) and [0.1.0](docs/evidence/release-0.1.0.md) were released, [the editor page defect of 0.1.0](docs/evidence/editor-page.md)

## Running

Use 0.1.1. Never 0.1.0.

```sh
docker pull ghcr.io/neonjelly-co/superit-office:0.1.1
docker pull ghcr.io/neonjelly-co/superit-office@sha256:f29c3d689d2e436d4092f56d9d7e214c59a6f0ccc87f44b892929b460939ac6a
```

The tag is one image index for `linux/amd64` (`sha256:fc83244c…`) and `linux/arm64` (`sha256:a3e9c6d4…`), public, no login needed. Each version's release notes give its index digest, to pull by. Tags are never moved, and there is no `latest`.

A minimal start, on port 9980:

```sh
docker run -d --name superit-office -p 127.0.0.1:9980:9980 \
  -e aliasgroup1=https://wopi.example.com \
  -e server_name=127.0.0.1:9980 \
  -e DONT_GEN_SSL_CERT=true \
  -e extra_params=--o:ssl.enable=false \
  ghcr.io/neonjelly-co/superit-office:0.1.1
```

About ten seconds later it answers discovery, which lists what it can view and edit:

```sh
curl -fsS -o discovery.xml http://127.0.0.1:9980/hosting/discovery
```

That is all it does alone. To open a document you need a WOPI host, which serves the file, checks access and embeds the editor in its pages.

- `aliasgroup1`: the WOPI host the editor may load files from and save to, at the address the editor reaches it on. For Superit Drive that is its private WOPI listener.
- `server_name`: the host, and port if any, that browsers use to reach the editor. Discovery's URLs are built from it.
- `extra_params`: options for the server, `coolwsd`. `--o:ssl.enable=false` serves plain http.
- `DONT_GEN_SSL_CERT=true`: the server generates no self-signed certificate.

Behind a proxy that terminates TLS, set `server_name` to the public host name and add `--o:ssl.termination=true` to `extra_params`: discovery then names `https://` URLs. The WOPI checks run plain http, with the options in [`scripts/test.sh`](scripts/test.sh). Under Docker's default seccomp profile the server logs errors about user namespaces and bind mounts, then builds its document jails by copying, as in every check so far. The image has no WOPI proof key, so it signs no requests to the host ([wopi-checks.md](docs/evidence/wopi-checks.md)).

## What has been checked

Each version's candidates pass these checks before it is published.

- **WOPI with Superit Drive** ([wopi-checks.md](docs/evidence/wopi-checks.md)): discovery, loading a file (CheckFileInfo, GetFile), an edit and save (PutFile) that the Drive reads back, and no editor token for a member without access. The ARM64 image must pass as deployed, natively, with the document processes' seccomp lockdown in force. 0.1.1's published ARM64 image passed them again after publication ([release-0.1.1.md](docs/evidence/release-0.1.1.md)).
- **The editor page, over HTTP**, since 0.1.1: the server's version hash, the editor page each editor URL in discovery leads to, posted the access token as the Drive's page posts it, and the scripts, stylesheets and icon the page names. 0.1.0 passed every other check and fails this one ([editor-page.md](docs/evidence/editor-page.md)).
- **AMD64 only under emulation.** The AMD64 images are built and checked on Apple silicon under Rosetta, which refuses seccomp filters, so their checks pass only with `--o:security.seccomp=false`. None has run as deployed on an AMD64 host with seccomp on ([#10](https://github.com/neonjelly-co/superit-office/issues/10)).
- **No browser.** No version has been tested in a browser, and there is no browser suite. The page check fetches over HTTP and runs none of the page's scripts. Rendering, collaborative editing, and saving and reopening from a browser are untested.
- **Licences and assets.** `make compliance` on both images. These are automated checks, not a legal opinion. Commercial rollout remains subject to legal review; the open items are in [compliance-exceptions.md](docs/compliance-exceptions.md).

## Source, notices and SBOM

Each [release](https://github.com/neonjelly-co/superit-office/releases) carries:

- the complete source as one tar in parts of up to 1 GiB, `superit-office-<version>-src.tar.part001` onwards (five for 0.1.1, and for 0.1.0): the upstream source and the office core's translations, every third-party tarball the core used, and this repository at `v<version>`. `BUILDING.md` inside says how to rebuild the image.
- per platform, an SPDX SBOM, the components built from source, the third-party notices and a manifest of what was built and checked
- the release manifest, the revisions file with every source revision and image digest, this distribution's licence (MPL-2.0) and [notice](licenses/NOTICE.md), and `SHA256SUMS` of every file

To get the source of 0.1.1, download its parts, join them and check the tar against the digest its release notes give:

```sh
v=0.1.1
base=https://github.com/neonjelly-co/superit-office/releases/download/v$v
curl -fLO "$base/SHA256SUMS"
for f in $(grep -o "superit-office-$v-src.tar.part[0-9]*" SHA256SUMS); do curl -fLO "$base/$f"; done
sha256sum -c --ignore-missing SHA256SUMS
cat superit-office-$v-src.tar.part* > superit-office-$v-src.tar
echo "6dcbc1b99009c2d6718a51ea07a48b8ac278e32a8399a0f1ec1ff2728e748766  superit-office-$v-src.tar" | sha256sum -c -
```

For another version, set `v` and take the digest from its release notes (for 0.1.0, `4ee9295daaf6f28ae74184e4a334685cb1b10bf10d39cc4ae6f495a0187796fa`). Where there is no `sha256sum`, `shasum -a 256` takes the same arguments. The image carries the licence and notice in `/usr/share/doc/superit-office/`, and the editor's legal page links to the release of its version. What the image ships, leaves out or keeps, and why: [compliance.md](docs/compliance.md), [compliance-exceptions.md](docs/compliance-exceptions.md).

## Building locally

```sh
make check                      # tools, Docker, platform, disk and memory; no registry login needed
make build BRANDING=none        # the unbranded candidate for linux/amd64, from sources.lock.json
make test                       # WOPI and editor page checks against Superit Drive (needs ../superit-drive)
make candidate                  # branded build, WOPI checks, source archive, compliance checks
```

Builds stay local. Only `make release VERSION=x.y.z` publishes. The first engine build takes hours. After that it is cached until an engine input changes.

Upstream: Collabora Online `cp-26.04.6-2` (`38e5d6eb`), the release behind CODE `26.04.6.2.1`. Its office core is the `engine/` directory of the same commit, with the core's translations from the same tag of upstream's translations repository (`24c6bad6`).

This is an independent distribution based on [Collabora Online](https://github.com/CollaboraOnline/online) and its LibreOffice-based engine. Superit maintains this distribution. Upstream names identify the projects from which the software is derived.
