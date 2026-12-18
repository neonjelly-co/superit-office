# Superit Office

Superit Office is a self-hosted editor for documents, spreadsheets and presentations in a browser. It runs as a separate service alongside a WOPI host such as Superit Drive. The host owns the files and decides who can read or change them.

**Status** · 0.1.0, released 18 December 2026, for Linux AMD64 and ARM64. Its WOPI calls have been checked with Superit Drive. It has not been tested in a browser, and the AMD64 image has not run as deployed ([below](#what-has-been-checked)).

- [Release 0.1.0](https://github.com/neonjelly-co/superit-office/releases/tag/v0.1.0): source, notices, SBOMs, checksums
- [Implementation tickets](https://github.com/neonjelly-co/superit-office/issues)
- [Why we build from source](docs/adr/0001-build-from-source.md)
- [Build, integration and release plan](docs/release.md)
- [Licensing and attribution checklist](docs/compliance.md)
- [Maintaining: prerequisites, layout, the source lock, updating upstream](docs/maintaining.md)
- [Where 0.1.0 stands](docs/evidence/build-status.md), [how it was released](docs/evidence/release-0.1.0.md)

## Running 0.1.0

```sh
docker pull ghcr.io/neonjelly-co/superit-office:0.1.0
docker pull ghcr.io/neonjelly-co/superit-office@sha256:1cadae6a92de7168a9f134fc2d76e938a877034e048f4a4f99e83550d642030d
```

The tag is one image index for `linux/amd64` (`sha256:d82a06df…`) and `linux/arm64` (`sha256:1f008f2e…`), public, no login needed. Tags are never moved, and there is no `latest`.

A minimal start, on port 9980:

```sh
docker run -d --name superit-office -p 127.0.0.1:9980:9980 \
  -e aliasgroup1=https://wopi.example.com \
  -e server_name=127.0.0.1:9980 \
  -e DONT_GEN_SSL_CERT=true \
  -e extra_params=--o:ssl.enable=false \
  ghcr.io/neonjelly-co/superit-office:0.1.0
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

- **WOPI with Superit Drive** ([wopi-checks.md](docs/evidence/wopi-checks.md)): discovery, loading a file (CheckFileInfo, GetFile), an edit and save (PutFile) that the Drive reads back, and no editor token for a member without access. ARM64 passed as deployed, natively, with the document processes' seccomp lockdown in force.
- **AMD64 only under emulation.** The AMD64 image was built and checked on Apple silicon under Rosetta, which refuses seccomp filters, so its checks passed only with `--o:security.seccomp=false`. It has not run as deployed on an AMD64 host with seccomp on ([#10](https://github.com/neonjelly-co/superit-office/issues/10)).
- **No browser.** It has not been tested in a browser, and there is no browser suite. Rendering, collaborative editing, and saving and reopening from a browser are untested.
- **Licences and assets.** `make compliance` passed on both images. These are automated checks, not a legal opinion. Commercial rollout remains subject to legal review; the open items are in [compliance-exceptions.md](docs/compliance-exceptions.md).

## Source, notices and SBOM

The [release](https://github.com/neonjelly-co/superit-office/releases/tag/v0.1.0) carries:

- the complete source as one tar in five parts of up to 1 GiB, `superit-office-0.1.0-src.tar.part001` to `.part005`: the upstream source and the office core's translations, every third-party tarball the core used, and this repository at `v0.1.0`. `BUILDING.md` inside says how to rebuild the image.
- per platform, an SPDX SBOM, the components built from source, the third-party notices and a manifest of what was built and checked
- the release manifest, the revisions file with every source revision and image digest, this distribution's licence (MPL-2.0) and [notice](licenses/NOTICE.md), and `SHA256SUMS` of every file

To get the source, download the parts, join them and check the tar against the digest the release manifest names:

```sh
base=https://github.com/neonjelly-co/superit-office/releases/download/v0.1.0
curl -fLO "$base/SHA256SUMS"
for n in 1 2 3 4 5; do curl -fLO "$base/superit-office-0.1.0-src.tar.part00$n"; done
sha256sum -c --ignore-missing SHA256SUMS
cat superit-office-0.1.0-src.tar.part* > superit-office-0.1.0-src.tar
echo "4ee9295daaf6f28ae74184e4a334685cb1b10bf10d39cc4ae6f495a0187796fa  superit-office-0.1.0-src.tar" | sha256sum -c -
```

Where there is no `sha256sum`, `shasum -a 256` takes the same arguments. The image carries the licence and notice in `/usr/share/doc/superit-office/`, and the editor's legal page links to this release. What the image ships, leaves out or keeps, and why: [compliance.md](docs/compliance.md), [compliance-exceptions.md](docs/compliance-exceptions.md).

## Building locally

```sh
make check                      # tools, Docker, platform, disk and memory; no registry login needed
make build BRANDING=none        # the unbranded candidate for linux/amd64, from sources.lock.json
make test                       # WOPI checks against Superit Drive (needs ../superit-drive)
make candidate                  # branded build, WOPI checks, source archive, compliance checks
```

Builds stay local. Only `make release VERSION=x.y.z` publishes. The first engine build takes hours. After that it is cached until an engine input changes.

Upstream: Collabora Online `cp-26.04.6-2` (`38e5d6eb`), the release behind CODE `26.04.6.2.1`. Its office core is the `engine/` directory of the same commit, with the core's translations from the same tag of upstream's translations repository (`24c6bad6`).

This is an independent distribution based on [Collabora Online](https://github.com/CollaboraOnline/online) and its LibreOffice-based engine. Superit maintains this distribution. Upstream names identify the projects from which the software is derived.
