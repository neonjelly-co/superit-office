# Maintaining Superit Office

How to build, check and update the distribution on a local machine. Nothing here runs on hosted runners or on a schedule. Only `make release` publishes, and only when asked for by name with a version.

## Prerequisites

| Need | Why | Check |
| --- | --- | --- |
| Docker Engine with Buildx | All compilation happens in containers, in a Buildx builder of its own (below) | `make check` |
| A builder that can **run** the target platform | Linux AMD64 natively, or with emulation. On Docker Desktop for Mac, turn on *Use Rosetta for x86_64/amd64 emulation* in *Settings > General* | `make check` runs a program for the platform and fails if it cannot |
| `git`, `jq`, `curl`, `python3`, `tar`, `sha256sum` or `shasum` | Fetching and verifying sources, checks | `make check` |
| Disk for Docker: at least 80 GiB free, on a Mac on the Mac's own disk | The builder's storage: the engine build tree, its third-party tarballs, the engine artifact sent back as a build context, ccache. One engine build adds 60 to 70 GB (AMD64: 67 GB the first time, 62 GB again with 44 languages), and the builder keeps it until it holds 150 GB. So a second platform, or a new engine key, needs as much again unless the old key's layers are removed ("The builder", below). On Docker Desktop for Mac the space comes from the Mac's disk, whatever the VM reports | `make check` warns below this. On Docker Desktop for Mac it measures the Mac's volume too |
| Memory for Docker: about 1.5 GiB plus 0.9 GiB per compile job | The engine's C++ compile. `SIO_JOBS` sets the jobs (default: every CPU Docker has). AMD64 under Rosetta peaked at 6.4 GiB with `SIO_JOBS=8`. Native ARM64 is heavier: with 8 jobs in 7.65 GiB the VM killed BuildKit and the build failed; with `SIO_JOBS=6` it peaked at 7.0 GiB | `make check` warns when `SIO_JOBS` needs more than Docker has, and names a value that fits |
| Host disk: at least 20 GiB under the checkout | `.cache` (sources, engine artifacts: about 12 GB for one platform) and `.work` (prepared trees). On Docker Desktop, Docker's own disk image is on the host disk too and grows with the builder's storage | `make check` warns below this |
| A `superit-drive` checkout with the Office code (`DRIVE_DIR`, default `../superit-drive`) | `make test` runs the Drive's own WOPI tests and uses its stand-in storage. Go on `PATH` is optional: without it the tests run in the `golang` image of the version the Drive's `go.mod` names | `make test` |
| For `make release` only: `gh` logged in, and `docker login ghcr.io` with a token that may write packages | Creating the release and pushing the images. gh's `read:packages` scope lets it tell a missing package from a private one | `make release VERSION=x.y.z DRY_RUN=1` |

The disk and memory figures were observed in the first AMD64 build, under Rosetta on Apple silicon (`docs/evidence/build-status.md`). Record the ARM64 figures the same way after its first build, and adjust `MIN_DOCKER_DISK_GIB`, `MIN_HOST_DISK_GIB` and the per-job memory in `scripts/check-prereqs.sh` if they differ. No registry login is read by any target except `make release`.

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
| `docs/` | Decisions, plans, the evidence records of builds and checks, and in `release-notes/` what a version's release notes add (`release.md`) |
| `.cache/` (ignored) | Verified downloads, the git cache, engine artifacts per platform and key |
| `.work/` (ignored) | Prepared trees, build logs, candidate records, test records |
| `dist/` (ignored) | Per version: source archives and evidence from `make sources`, `release-manifest.json` from `make manifest`, and `release/` from `make release` (the staged files, the journal, `record.json`) |

Secrets never go into the repository. The registry login for `make release` stays in Docker's credential store.

## Targets

`make help` lists them. In order:

1. `make check`: tools, Docker, platform, disk and memory.
2. `make fetch`: download and verify the online and translations archives, the Node.js tarball and the base image manifest for `PLATFORM`.
3. `make prepare`: unpack, put the translations at `engine/translations`, apply `patches/`, split the engine and online build contexts, compute the engine cache key.
4. `make build`: build the engine if no artifact exists for its key, then the server, client and image. The image is loaded into the local image store as `superit-office:candidate-<rev>-<platform>`. `BRANDING=none` builds the unbranded candidate.
5. `make test`: the WOPI checks against that image, and that its editor page and the page's scripts and stylesheets are served (`IMAGE=` checks another, such as the CODE baseline).
6. `make sources`: source archive, SBOM, notices and manifest in `dist/`.
7. `make compliance`: licence, asset and evidence checks on the image and `dist/`.
8. `make manifest`: ties the Linux AMD64 and ARM64 candidates of one version into `dist/<version>/release-manifest.json`, or refuses. Never pushes.
9. `make release VERSION=x.y.z`: publishes them. `DRY_RUN=1` runs every check and prints the publishing commands instead. See [release.md](release.md).

`make candidate` runs 4 to 7. Set `VERSION` for a candidate that may be released: the version is built into the image. `make clean` removes `.work`, including the candidate and check records `make manifest` reads. `make distclean` also removes `.cache` and `dist`, after which the next build compiles the engine again.

### AMD64 on Apple silicon

Docker Desktop runs AMD64 under Rosetta. The build works, slowly: about four hours of engine compile, most of it in the third-party libraries' configure scripts. Docker stops while the Mac sleeps, and a closed lid sends it to sleep: run `caffeinate -s make build ...` on mains power. The image cannot run as deployed there: Rosetta refuses seccomp filters, and the kit exits when it cannot install its own, so `make test` fails. `OFFICE_EXTRA_PARAMS=--o:security.seccomp=false make test` checks everything else and records the override and that the run was emulated; the check as deployed needs an AMD64 host (`docs/evidence/wopi-checks.md`).

`make manifest` never counts such a run as a pass as deployed. It accepts it for a platform only when the added options are exactly `--o:security.seccomp=false`, both the build and the WOPI run were emulated, and `SIO_ACCEPT_EMULATED_WOPI` names the platform (`SIO_ACCEPT_EMULATED_WOPI=linux/amd64`). The manifest then records the platform's WOPI result as `pass-with-override`, with the options and the acknowledgement. A native platform must pass with nothing added. See [release.md](release.md#wopi-checks-under-emulation).

## Records

Each step leaves a record that the next one checks, so `make manifest` copies facts rather than recomputing them:

| Record | Written by | Holds |
| --- | --- | --- |
| `.work/candidate-<platform>.env` | `make build` | Image tag and ID, platform, branding, version, upstream revision, lock digest, commit and whether the checkout was dirty, engine key and whether this build compiled it, build seconds and finish time, the Docker, Buildx and BuildKit versions, builder and driver, image store, host platform, native or emulated, memory, CPUs, jobs, the command |
| `.cache/engine/<platform>-<key>/build-record.env` | `make build`, when it compiles the engine | Compile seconds, time, native or emulated, builder, jobs, artifact size |
| `.work/test/<run>/summary.json` | `make test` | Result, image ID, host version, whether the Drive's unit tests passed and where they ran, the coolwsd options added to the deployment's (`OFFICE_EXTRA_PARAMS`), and whether the candidate ran natively or emulated |
| `dist/<version>/<platform>/` | `make sources` | `manifest.json` (image, commit, dirty flag, lock, upstream, engine key, archive), SBOM, components, notices, `SHA256SUMS` |
| `.work/compliance-<image id>.json` | `make compliance` | Each check's result, and under `checked` the image, the evidence directory and the digest of its `SHA256SUMS`, whether the upstream tree and the engine configuration were checked |
| `dist/<version>/release-manifest.json` | `make manifest` | Both platforms, from the records above |
| `dist/<version>/release/journal`, `record.json` | `make release` | What it published so far; the index digest and release URL once it is done |

`test/release/run.sh` checks `make manifest` and `make release` against generated candidates, with stand-ins for Docker, `gh` and the registry on `PATH` and a local bare repository as origin. It needs `git`, `jq`, `python3` and `make`, and touches no registry, GitHub repository or Docker daemon.

## The engine cache

The engine (the office core in `engine/`) takes hours to compile and changes rarely. `make build` exports it once per *engine key* to `.cache/engine/<platform>-<key>/` and reuses it after that. The key is a digest of:

- the platform
- the git tree of `engine/` at the locked revision, and the tree of the locked translations (both from the lock, which `make fetch` checks, so a build from the source archive without git gets the same key)
- `patches/engine/*` and `branding/engine/*`
- the base image, apt snapshot and Node.js entries of the lock
- the Dockerfile up to the line `# ---- end of engine inputs ----`

Anything else, such as the browser client, the server, `patches/online`, `branding/online` or the runtime stage, leaves the key unchanged and rebuilds only the server and the image. `make prepare` prints the key. The artifact holds:

- `tree.tar`: the engine build tree without its object and dependency files. Online builds its server with the engine's own build system (gbuild) against this tree: its configuration, `solenv/`, headers, the third-party libraries in `workdir/` and the installation in `instdir/`. The online stage unpacks it at `/build/engine`, where it was built, and links it to `online/engine`, upstream's layout. It is one tar file because the artifact is exported to the host and sent back as a build context. The tree has about 250,000 entries, and two of them differ only in case (`workdir/UnpackedTarball/python3/python`, the built interpreter, and the directory `python3/Python/`), which a case-insensitive disk such as macOS's default cannot hold side by side. The tar keeps names, modes, links and times exactly. As loose files, the first build's export also stopped after a few thousand of them.
- `externals/`: the third-party tarballs the build used, listed with their digests in `externals.sha256`, for the source archive.
- `engine-version` and `config_host.mk`.

### Resuming a failed engine build

The compile runs offline in two steps of several hours together: the third-party libraries (`make external.allbuild`, mostly autotools configure scripts), then everything else (`make build`). A finished first step stays in the layer cache, so a failure in the second does not repeat it. ccache keeps compiled objects in a BuildKit cache mount, one per architecture, outside every layer. A build that fails or is interrupted keeps what it compiled. Fix the cause and run `make build` again: the step that failed runs again on a fresh tree and takes from ccache each object it already compiled. ccache keys an object by the compiler, its arguments and every input file, so the cache cannot change the result, and it is not part of the engine key. `SIO_JOBS` sets the core's own parallelism (`PARALLELISM`); changing it changes the commands of both steps and runs them again.

### The builder

`make build` uses a Buildx builder of its own, `superit-office` (docker-container driver), and creates it on first use from `build/buildkitd.toml`. Docker Desktop's default builder keeps about 20 GB of build cache for every project on the machine. One engine build leaves more than that, so in the default builder garbage collection would delete the compile layer and the ccache mount soon after a build (the first attempt here lost a fresh layer within minutes), and other projects' cache along with them. Our builder keeps up to 150 GB and, as it sees the disk, leaves at least 50 GB free. On Docker Desktop for Mac it sees the VM's disk, a sparse file whose full size (hundreds of GB) has nothing to do with what the Mac has left. So neither rule stops it from filling the Mac's disk, and the VM's disk fails with it, under every project on that Docker. `make check` measures the Mac's volume as well and warns when it has less than a build needs. The builder keeps the cache of every engine key until it reaches 150 GB, so after an engine change the old key's layers stay until removed. `docker buildx prune --builder superit-office --filter until=<age>` removes them (ccache mounts used within that age stay). Its step logs are not clipped. `docker buildx du --builder superit-office` shows its cache. `docker buildx rm superit-office` removes it with its cache; the engine artifacts in `.cache/engine` stay. `SIO_BUILDER=<name>` uses another builder.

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
| `sources.engine.tree` | The git tree of `engine/` at that commit. `fetch` checks it when it has the git cache; the engine key names it |
| `sources.engine.externals.list_sha256` | Digest of `engine/download.lst`, which holds the SHA-256 of every third-party tarball the core may fetch. The core's own fetch step checks each download against it |
| `sources.translations` | The core's translations, a repository of their own: origin, `ref` (the release tag, not trusted), `revision`, `tree` and `archive.sha256` (of `git archive --format=tar --prefix=translations/ <revision>`), checked like Online's. `path` is where `prepare` puts them, `engine/translations`. Without them the core builds English only. `pairing` and `licence` say why this revision and what is known of its licence (`docs/evidence/source-pair.md`) |
| `sources.node` | Node.js for the browser build. Build only, not shipped. URL and SHA-256 per platform |
| `base_images.ubuntu` | Base image tag, index digest and per-platform manifest digests. `fetch` checks the registry still serves those manifests under that index |
| `apt.snapshot` | The snapshot.ubuntu.com date every apt install resolves against (AMD64 only, see `apt.note`) |
| `tools.syft` | The SBOM generator image, by digest |

### Updating to a new upstream release

This is manual. No job does it.

1. Find the new tag in `git ls-remote --tags https://gerrit.collaboraoffice.com/online 'cp-*'`. Upstream tags each release `cp-<version>-<build>`. A CODE image tag `A.B.C.D.E` is release `A.B.C-D`, and its `/hosting/capabilities` reports `productVersionHash`, the commit's first ten hex digits. Check that the hash matches the commit the tag resolves to.
2. Shallow-fetch it and read `configure.ac` and `engine/configure.ac`. Both `AC_INIT` versions must be the release version. That is the pairing evidence: one commit, both components.
   The translations carry the same tag: `git ls-remote --tags https://gerrit.collaboraoffice.com/translations '<tag>'`. Upstream's `scripts/make-source-tarball.sh` builds a release's source from the two at one tag. Check that the tag exists and was made with Online's (tagger and date of both tag objects), and compare the reference image's compiled catalogs (`program/resource/<lang>/LC_MESSAGES/*.mo`) with the tag's `.po` files as `docs/evidence/source-pair.md` did. If the tag is missing or the catalogs differ, stop: do not pick a revision by date.
3. Update `upstream.*`, `sources.online.ref`, `revision`, `tree` (`git rev-parse <rev>^{tree}`), `archive.sha256` (`git archive --format=tar --prefix=online/ <rev> | sha256sum`), `sources.engine.tree` (`git rev-parse <rev>:engine`) and `externals.list_sha256` (`sha256sum engine/download.lst`). Update `sources.translations` the same way, with `--prefix=translations/`.
4. For a new base image or Node.js, take digests from `docker buildx imagetools inspect --raw` and from Node's `SHASUMS256.txt`. Move `apt.snapshot` to a date after the base image.
5. `make prepare`. A patch that no longer applies stops it. Refresh the patch: apply it by hand in `.work/src/online`, then `git diff` into `patches/`. Keep each patch small, with its description and licence at the top.
6. Read upstream's changes to `coolwsd.xml.in` and `configure.ac` for new external services, update checks or branding switches. Write down what you found in `docs/evidence/<version>/`. configure must still take the server's version hash from `dist_git_hash`, which the online stage writes from the lock; the build stops if it does not, because the editor is served under that hash (`docs/evidence/editor-page.md`).
7. Build, test, check compliance, and record the evidence for the new pair before releasing it.

## Recording evidence

Each step of a release keeps its record in `docs/evidence/`: commands, versions, image IDs, results. Tokens and document contents never go into a record. `make test` writes its own record (`summary.json`, `wopi-check.json`, the discovery document, logs with tokens redacted) to `.work/test/<run>/`. Copy what a decision needs into `docs/evidence/`.
