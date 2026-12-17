# Superit Office

Superit Office is a planned self-hosted office suite for collaborative editing of documents, spreadsheets and presentations in a browser. It will run as a separate service alongside a WOPI host such as Superit Drive. The host owns the files and decides who can read or change them.

**Status** · Planning for 0.1.0. This repository contains the design and implementation plan. There is no installable release yet.

- [Implementation tickets](https://github.com/neonjelly-co/superit-office/issues)
- [Why we build from source](docs/adr/0001-build-from-source.md)
- [Build, integration and release plan](docs/release.md)
- [Licensing and attribution checklist](docs/compliance.md)
- [Maintaining: prerequisites, layout, the source lock, updating upstream](docs/maintaining.md)
- [Where 0.1.0 stands](docs/evidence/build-status.md)

## Building locally

```sh
make check                      # tools, Docker, platform, disk and memory; no registry login needed
make build BRANDING=none        # the unbranded candidate for linux/amd64, from sources.lock.json
make test                       # WOPI checks against Superit Drive (needs ../superit-drive)
make candidate                  # branded build, WOPI checks, source archive, compliance checks
```

Builds stay local. Only `make release VERSION=x.y.z` publishes, and nothing has been published yet. The first engine build takes hours. After that it is cached until an engine input changes.

Upstream: Collabora Online `cp-26.04.6-2` (`38e5d6eb`), the release behind CODE `26.04.6.2.1`. Its office core is the `engine/` directory of the same commit, with the core's translations from the same tag of upstream's translations repository (`24c6bad6`).

This is an independent distribution based on [Collabora Online](https://github.com/CollaboraOnline/online) and its LibreOffice-based engine. Superit maintains this distribution. Upstream names identify the projects from which the software is derived.
