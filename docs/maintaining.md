# Maintaining Superit Office

How to build, check and update the distribution on a local machine. Nothing here runs on hosted runners or on a schedule. Only `make release` publishes, and only when asked for by name with a version.

## Prerequisites

| Need | Why | Check |
| --- | --- | --- |
| Docker Engine with Buildx | All compilation happens in containers | `make check` |
| A builder that can **run** the target platform | Linux AMD64 natively, or with emulation. On Docker Desktop for Mac, turn on *Use Rosetta for x86_64/amd64 emulation* in *Settings > General* | `make check` runs a program for the platform and fails if it cannot |
| `git`, `jq`, `curl`, `python3`, `tar`, `sha256sum` or `shasum` | Fetching and verifying sources, checks | `make check` |
| Disk for Docker: at least 60 GiB free | The engine build tree, its third-party tarballs and the build cache | `make check` warns below this |
| Memory for Docker: at least 12 GiB | Linking the engine's merged library. With less, set `SIO_JOBS` lower | `make check` warns below this |
| Host disk: about 10 GiB under the checkout | `.cache` (sources, engine artifacts) and `.work` (prepared trees) | `make check` warns below this |
| Go and a `superit-drive` checkout beside this one (`DRIVE_DIR`) | `make test` runs the Drive's own WOPI tests and uses its stand-in storage | `make test` |
| For `make release` only: `gh` logged in, and `docker login ghcr.io` with a token that may write packages | Creating the release and pushing the images. gh's `read:packages` scope lets it tell a missing package from a private one | `make release VERSION=x.y.z DRY_RUN=1` |

The disk and memory floors are estimates, not observed figures: no engine build has completed on a Superit machine yet. Record the observed figures in `docs/evidence/` after the first full build of each platform, and adjust `MIN_DOCKER_DISK_GIB` and `MIN_DOCKER_MEM_GIB` in `scripts/check-prereqs.sh`. No registry login is read by any target except `make release`.

## Layout

| Path | What belongs there |
| --- | --- |
| `sources.lock.json` | Every build input, pinned (see below) |
| `patches/online/` | Changes to the server and browser client, applied in the order of `series`. Never under `engine/` |
| `patches/engine/` | Changes to the office core, in the order of `series`. Each one invalidates the engine cache |
| `branding/` | Original Superit assets: `online/` for the browser client, `engine/` for the core's brand images. Provenance in `branding/README.md` |
| `licenses/` | Our licence text, the notice and the legal page template. All shipped in the image |
| `build/Dockerfile` | The toolchain, engine, server and runtime stages |
| `scripts/` | What the make targets run |
| `test/` | The WOPI check, the compliance check fixtures, and the release tooling tests |
| `docs/` | Decisions, plans and the evidence records of builds and checks |
| `.cache/` (ignored) | Verified downloads, the git cache, engine artifacts per platform and key |
| `.work/` (ignored) | Prepared trees, build logs, candidate records, test records |
| `dist/` (ignored) | Per version: source archives and evidence from `make sources`, `release-manifest.json` from `make manifest`, and `release/` from `make release` (the staged files, the journal, `record.json`) |

Secrets never go into the repository. The registry login for `make release` stays in Docker's credential store.

## Targets

`make help` lists them. In order:

1. `make check`: tools, Docker, platform, disk and memory.
2. `make fetch`: download and verify the online archive, the Node.js tarball and the base image manifest for `PLATFORM`.
3. `make prepare`: unpack, apply `patches/`, split the engine and online build contexts, compute the engine cache key.
4. `make build`: build the engine if no artifact exists for its key, then the server, client and image. The image is loaded into the local image store as `superit-office:candidate-<rev>-<platform>`. `BRANDING=none` builds the unbranded candidate.
5. `make test`: the WOPI checks against that image (`IMAGE=` checks another, such as the CODE baseline).
6. `make sources`: source archive, SBOM, notices and manifest in `dist/`.
7. `make compliance`: licence, asset and evidence checks on the image and `dist/`.
8. `make manifest`: ties the Linux AMD64 and ARM64 candidates of one version into `dist/<version>/release-manifest.json`, or refuses. Never pushes.
9. `make release VERSION=x.y.z`: publishes them. `DRY_RUN=1` runs every check and prints the publishing commands instead. See [release.md](release.md).

`make candidate` runs 4 to 7. Set `VERSION` for a candidate that may be released: the version is built into the image. `make clean` removes `.work`, including the candidate and check records `make manifest` reads. `make distclean` also removes `.cache` and `dist`, after which the next build compiles the engine again.

## Records

Each step leaves a record that the next one checks, so `make manifest` copies facts rather than recomputing them:

| Record | Written by | Holds |
| --- | --- | --- |
| `.work/candidate-<platform>.env` | `make build` | Image tag and ID, platform, branding, version, upstream revision, lock digest, commit and whether the checkout was dirty, engine key and whether this build compiled it, build seconds and finish time, the Docker, Buildx and BuildKit versions, builder and driver, image store, host platform, native or emulated, memory, CPUs, jobs, the command |
| `.cache/engine/<platform>-<key>/build-record.env` | `make build`, when it compiles the engine | Compile seconds, time, native or emulated, builder, jobs, artifact size |
| `.work/test/<run>/summary.json` | `make test` | Result, image ID, host version, and whether the Drive's unit tests ran |
| `dist/<version>/<platform>/` | `make sources` | `manifest.json` (image, commit, dirty flag, lock, upstream, engine key, archive), SBOM, components, notices, `SHA256SUMS` |
| `.work/compliance-<image id>.json` | `make compliance` | Each check's result, and under `checked` the image, the evidence directory and the digest of its `SHA256SUMS`, whether the upstream tree and the engine configuration were checked |
| `dist/<version>/release-manifest.json` | `make manifest` | Both platforms, from the records above |
| `dist/<version>/release/journal`, `record.json` | `make release` | What it published so far; the index digest and release URL once it is done |

`test/release/run.sh` checks `make manifest` and `make release` against generated candidates, with stand-ins for Docker, `gh` and the registry on `PATH` and a local bare repository as origin. It needs `git`, `jq`, `python3` and `make`, and touches no registry, GitHub repository or Docker daemon.

## The engine cache

The engine (the office core in `engine/`) takes hours to compile and changes rarely. `make build` exports it once per *engine key* to `.cache/engine/<platform>-<key>/` and reuses it after that. The key is a digest of:

- the platform
- the git tree of `engine/` at the locked revision
- `patches/engine/*` and `branding/engine/*`
- the base image, apt snapshot and Node.js entries of the lock
- the Dockerfile up to the line `# ---- end of engine inputs ----`

Anything else, such as the browser client, the server, `patches/online`, `branding/online` or the runtime stage, leaves the key unchanged and rebuilds only the server and the image. `make prepare` prints the key. The artifact holds the installed core, its headers, the static libraries the server links, and the third-party tarballs the build used (`externals/`, listed in `externals.sha256`).

## The source lock

`sources.lock.json`, schema 1. Each field states an origin, an immutable identity and a licence.

| Field | Meaning |
| --- | --- |
| `upstream.version`, `upstream.tag`, `upstream.reference_image` | The upstream release this lock follows, and the CODE image it corresponds to |
| `sources.online.origin` | The git repository it is fetched from |
| `sources.online.ref` | The release tag, for people. Not trusted: `fetch` checks it resolves to `revision` |
| `sources.online.revision` | The commit. Immutable identity |
| `sources.online.tree` | The commit's tree, checked after fetching |
| `sources.online.archive.sha256` | Digest of `git archive --format=tar --prefix=online/ <revision>`, the exact file the build unpacks and the source archive ships |
| `sources.online.licence`, `sources.engine.licence` | The components' licences |
| `sources.engine` | The core: `engine/` of the same commit. No separate revision exists since upstream became a monorepo |
| `sources.engine.externals.list_sha256` | Digest of `engine/download.lst`, which holds the SHA-256 of every third-party tarball the core may fetch. The core's own fetch step checks each download against it |
| `sources.node` | Node.js for the browser build. Build only, not shipped. URL and SHA-256 per platform |
| `base_images.ubuntu` | Base image tag, index digest and per-platform manifest digests. `fetch` checks the registry still serves those manifests under that index |
| `apt.snapshot` | The snapshot.ubuntu.com date every apt install resolves against (AMD64 only, see `apt.note`) |
| `tools.syft` | The SBOM generator image, by digest |

### Updating to a new upstream release

This is manual. No job does it.

1. Find the new tag in `git ls-remote --tags https://gerrit.collaboraoffice.com/online 'cp-*'`. Upstream tags each release `cp-<version>-<build>`. A CODE image tag `A.B.C.D.E` is release `A.B.C-D`, and its `/hosting/capabilities` reports `productVersionHash`, the commit's first ten hex digits. Check that the hash matches the commit the tag resolves to.
2. Shallow-fetch it and read `configure.ac` and `engine/configure.ac`. Both `AC_INIT` versions must be the release version. That is the pairing evidence: one commit, both components.
3. Update `upstream.*`, `sources.online.ref`, `revision`, `tree` (`git rev-parse <rev>^{tree}`), `archive.sha256` (`git archive --format=tar --prefix=online/ <rev> | sha256sum`) and `externals.list_sha256` (`sha256sum engine/download.lst`).
4. For a new base image or Node.js, take digests from `docker buildx imagetools inspect --raw` and from Node's `SHASUMS256.txt`. Move `apt.snapshot` to a date after the base image.
5. `make prepare`. A patch that no longer applies stops it. Refresh the patch: apply it by hand in `.work/src/online`, then `git diff` into `patches/`. Keep each patch small, with its description and licence at the top.
6. Read upstream's changes to `coolwsd.xml.in` and `configure.ac` for new external services, update checks or branding switches. Write down what you found in `docs/evidence/<version>/`.
7. Build, test, check compliance, and record the evidence for the new pair before releasing it.

## Recording evidence

Each step of a release keeps its record in `docs/evidence/`: commands, versions, image IDs, results. Tokens and document contents never go into a record. `make test` writes its own record (`summary.json`, `wopi-check.json`, the discovery document, logs with tokens redacted) to `.work/test/<run>/`. Copy what a decision needs into `docs/evidence/`.
