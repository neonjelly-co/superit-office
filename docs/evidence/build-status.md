# 0.1.0 build status

17 December 2026. Where each step of #1 stands, what has been run, and what is still open.

| Issue | Step | State |
| --- | --- | --- |
| #2 | Repository layout, lock format, make targets | **Done.** `make check`, `fetch` and `prepare` run from a clean checkout with no registry login. Hosted workflows: none |
| #3 | Unbranded build from pinned sources | **Built for AMD64, under emulation** (below). `make build BRANDING=none` compiled the engine and the server from the locked sources into `superit-office:unbranded-38e5d6ebeb-linux-amd64`. The engine cache survives a change to the browser client. Open: the image runs as deployed only on an AMD64 host (Rosetta refuses seccomp filters, below), and the build has not been repeated from a fresh clone |
| #4 | WOPI checks with Superit Drive | **Candidate checked under emulation** (`wopi-checks.md`). With the kit's seccomp lockdown made non-fatal, the AMD64 candidate passes all 15 checks. As deployed it fails on Apple silicon, as it should. A run on an AMD64 host is still due |
| #5 | Branding, external requests | **Implemented, not built.** Branding assets, the favicon patch, the legal page, the About dialog links, EULA removal and the `brandProductURL` fix are in the build. External-request review: `../compliance-exceptions.md`. Needs a built image to inspect, and the WOPI checks repeated |
| #6 | Source archive, notices, licence checks | **Implemented.** The compliance check fails the bad fixture and the stock CODE image, and passes the good fixture (`test/compliance/run.sh`). `make sources` writes the archive, SBOM, notices, manifest and checksums. It needs a built candidate to run |
| #7 | AMD64 and ARM64 candidates | AMD64 unbranded built (#3). ARM64 not built. **Tooling implemented:** `make manifest` ties both candidates into `dist/<version>/release-manifest.json` and refuses missing, failed, stale or mismatched evidence (`test/release/run.sh`). Needs both candidates built as `VERSION=0.1.0` |
| #8 | Publish 0.1.0 | **Tooling implemented, nothing published.** `make release VERSION=0.1.0` and its dry run are tested against stand-ins for Docker, GitHub and the registry (`test/release/run.sh`). Needs the release manifest of #7 |
| #9 | Switch Drive and deployments | Not started: needs the published image |

## First compile: the unbranded AMD64 candidate

| | |
| --- | --- |
| Image | `superit-office:unbranded-38e5d6ebeb-linux-amd64`, ID `sha256:ccdbb122e1318c62bf898b8880ad9ac06b14669bbe85cf249f6fab377d02f0ce`, `linux/amd64`. 714 MB by `docker image inspect`, 2.4 GB unpacked. Loaded into the local image store only; nothing pushed |
| Sources | Online `38e5d6eb` with patch `0001`; the engine from `engine/` of the same commit. 121 third-party tarballs, each checked against `download.lst` by the core's own fetch step: 120 from `gerrit.collaboraoffice.com/src/`, and the OpenSymbol font (`opens___.ttf`) from its `/extern/`, as `engine/Makefile.fetch` names them. No CODE image, no prebuilt office binaries, no `online-branding` package; the core's brand images come from `branding/engine` |
| Engine | Key `932acf8d9d1f29a0`. Artifact `.cache/engine/linux-amd64-932acf8d9d1f29a0/`: `tree.tar` (8.2 GB, the build tree without objects), `externals/` with `externals.sha256`, `engine-version` (`AC_INIT([Collabora Office],[26.04.6.2]…)`), `config_host.mk`. English only (see `source-pair.md`) |
| Machine | Apple silicon. Docker Desktop, engine 28.4.0 `linux/arm64`, Buildx v0.28.0-desktop.1, 14 CPUs and 7.65 GiB memory (plus 1 GiB swap) for containers |
| Emulation | `linux/amd64` under Rosetta. Every program of the build ran translated. Rosetta did not crash anything; it is slow on autotools configure scripts, and it refuses seccomp filters at run time |
| Commands | `make build BRANDING=none SIO_JOBS=8` (`PLATFORM` defaults to `linux/amd64`). The last runs as `caffeinate -s make build BRANDING=none SIO_JOBS=8`, which keeps a Mac on mains power from sleeping until the build ends |
| Time | Engine: the third-party step took 15,545 s and the main step 22,292 s of wall time, but the Mac slept with its lid closed for most of the night, and Docker sleeps with it. Awake time by macOS's power log: about 109 and 64 minutes. The first includes 28 minutes in which make reads every makefile on one CPU. ccache supplied 5,302 of that step's 8,998 compiles from an interrupted earlier attempt (one hour at 6 jobs); the main step compiled 8,064 of 8,191 itself. A complete engine build on this Mac is about four hours awake. Server, client and image: 693 s (online configure 107 s, `make` 242 s, packing and moving the engine tree about 100 s) |
| Memory | Peak use in Docker's VM 6,571 MiB of 7,836 MiB, during the Impress (`sd/`) compiles; the largest compiler process 1.1 GB. The builder container's anonymous memory peaked at 5,164 MiB (`memory.peak` 6,702 MiB with page cache). Swap at most 406 MiB. OOM kills: none. While the merged library linked, the VM used under 2.3 GiB. Measured every 15 s by a container reading the VM's `/proc/meminfo` and `/proc/vmstat` and the builder's cgroup (`memory.stat`, `memory.peak`, `memory.events`) |
| Disk | The builder's storage: 69.3 GB (`docker buildx du --builder superit-office`); Docker's free space fell from 786.7 to 719.5 GiB. Host: `.cache/engine` 9.7 GB, `.cache/sources` 1.7 GB, `.work` 1.8 GB. Docker Desktop's disk image lives on the host disk, so the host lost about 80 GiB in all |
| Discovery | As deployed (`extra_params=--o:ssl.enable=false`): no answer. Every kit exits with `Failed to install seccomp syscall filter (EINVAL: Invalid argument)`, then `COKit seccomp security lockdown failed. Exiting.`, and coolwsd waits for one forever. With `--o:security.seccomp=false` added: HTTP 200 after 12 s, 292 actions, `edit` for docx, xlsx, pptx, odt, ods, odp and csv, `urlsrc` `…/browser/26.04.6.2/cool.html?` |

### Rosetta and seccomp

A static AMD64 program that installs an allow-everything seccomp filter fails under Rosetta with `EINVAL`; the same program built for ARM64 succeeds in the same Docker. So no AMD64 coolwsd can lock its kits down on Apple silicon, whatever the build. The kit treats that as fatal unless `security.seccomp` is false. `make test` therefore fails for this image here, and passes with `OFFICE_EXTRA_PARAMS=--o:security.seccomp=false` (`wopi-checks.md`). The image itself needs no change; the check as deployed needs an AMD64 host.

### The engine cache holds across a browser change

A temporary online patch added one CSS rule to `browser/css/btns.css`. `make build BRANDING=none SIO_JOBS=8` then:

```
==> applied patches/online/9999-engine-cache-probe.patch
==> engine cache key for linux/amd64: 932acf8d9d1f29a0
==> engine for linux/amd64: cached at .cache/engine/linux-amd64-932acf8d9d1f29a0 (key 932acf8d9d1f29a0), not rebuilding
```

The engine tree layer came from cache; the online stage ran again (configure 107 s, `make` 259 s; 451 s in all) and the rule is in the image's `browser/dist/bundle.css`. With the patch removed, the next build took 13 s and gave back image `sha256:ccdbb122…`.

### What failed on the way, and the fixes

- **`make build-nocheck` does not exist in this core.** The engine stage now runs `make external.allbuild`, then `make build`. `make -jN` did not bound the compile either: the top-level makefile starts gbuild with its own `PARALLELISM`, which configure sets to every CPU. `SIO_JOBS` now sets `PARALLELISM`.
- **The server build needs the engine's build tree**, not only its installation: online's configure reads the engine's `config_host.mk`, its server is built with the engine's gbuild (`solenv/`, the third-party libraries in `workdir/`), and the browser build generates `unocommands.js` from the engine sources at `online/engine`. The artifact carries the tree as `tree.tar`; the online stage unpacks it at `/build/engine` and links `online/engine` to it.
- **Exporting the tree as loose files did not work.** The export to `.cache/engine` stopped after about 7,300 entries and 26 files with content, with the client and BuildKit idle. The tree has about 250,000 entries, and two differ only in case (`workdir/UnpackedTarball/python3/python` and `python3/Python/`), which the Mac's disk cannot hold side by side. As one tar file it exports at about 145 MB/s.
- **The `coolwsd.xml` check always failed:** the file's opening comment links upstream's documentation on `sdk.collaboraonline.com`. The check now looks at setting values only, like `make compliance`.
- **apt did not install from the snapshot.** `apt-get update --snapshot` without CA certificates skipped the snapshot silently (`Ign: … snapshot.ubuntu.com … InRelease`) and took packages from the live archive. The sources now name the snapshot only.
- **Docker Desktop's default builder dropped the fresh `make fetch` layer within minutes**: its garbage collection keeps about 20 GB for every project on the machine. `make build` now uses a builder of its own (`build/buildkitd.toml`), whose step logs are not clipped at 2 MiB.
- **The lock named the wrong origin for the third-party tarballs** (`dev-www.libreoffice.org`). The core fetches from `gerrit.collaboraoffice.com/src/` and `/extern/`.
- **Slow configure under Rosetta.** The third-party libraries are now a step of their own, and ccache keeps compiled objects in a cache mount, so an interrupted build resumes (`../maintaining.md`).
- **The Mac's sleep paused the build.** With the lid closed Docker ran only in short maintenance wakes. `caffeinate -s` (mains power only) kept it running.
- **`make test` passed a Drive checkout without the Office code** (`no tests to run`), and hung when the candidate accepted connections but never answered. Both fail now.

## Commands run so far

| Command | Result |
| --- | --- |
| `make check` (AMD64), 16 December | Failed on the Docker setup of that day: no emulation for `linux/amd64`, 13 GiB free for Docker. Superseded by the run of 17 December below |
| `PLATFORM=linux/arm64 scripts/check-prereqs.sh` | Native platform, same warnings for disk and memory |
| `SIO_ONLINE_MIRROR=<local clone> scripts/fetch.sh` (AMD64 and ARM64) | Commit `38e5d6eb`, tree, archive `3dc5c2e0…`, `download.lst`, Node.js and base manifests verified |
| `make fetch` (AMD64), 16 December | Same, fetched from the locked origin (no local clone on the build machine): 1 min 39 s |
| `scripts/prepare.sh` | Patch `0001` applies. Engine key `6b27b58249173a50` (AMD64), `c9b6e7bb162ad007` (ARM64) at the time; the key moves with every change above the Dockerfile's engine marker, and is `932acf8d9d1f29a0` (AMD64) now |
| Engine key probe | A change to `branding/online` and to `patches/online/series` kept `6b27b582…`. A change to `branding/engine` moved it to `97d6ecf5…` |
| `docker buildx build --check` | No warnings |
| Toolchain stage, linux/arm64 | Built. Every apt package resolves; Node.js v22.24.0 checksum passes |
| `make check` (AMD64), 17 December | Ready: emulation works, 719 GiB free for Docker, 84 GiB on the host. Warns that 14 jobs need about 11 GiB; `SIO_JOBS=8` fits |
| `make build BRANDING=none SIO_JOBS=8` | Built `sha256:ccdbb122…` (above). Earlier attempts stopped on the problems listed above |
| `make build BRANDING=none SIO_JOBS=8` with a browser patch | Engine cached, online rebuilt (above) |
| `IMAGE=collabora/code:26.04.6.2.1 PLATFORM=linux/arm64 make test` | Pass, 15 of 15 |
| `DRIVE_DIR=<drive checkout> make test` | Fail, exit 2: the AMD64 candidate never answers under Rosetta (`wopi-checks.md`) |
| `DRIVE_DIR=<drive checkout> OFFICE_EXTRA_PARAMS=--o:security.seccomp=false make test` | Pass, 15 of 15 (`wopi-checks.md`) |
| `test/compliance/run.sh` | Bad fixture fails all 6 checks, good fixture passes all 6 |
| `IMAGE=collabora/code:26.04.6.2.1 make compliance` | Fails as expected: no Superit notices, EULA present, CODE name, upstream theme images by hash, upstream branding files. It loads nothing from other hosts by itself |

Next: the WOPI checks of this image on an AMD64 host without the seccomp override, then, from one commit:

```
make candidate VERSION=0.1.0                        # #5/#6: branded build, WOPI checks, sources, compliance
make candidate PLATFORM=linux/arm64 VERSION=0.1.0   # #7: same sources, second platform
make manifest VERSION=0.1.0                         # #7: both platforms in one release manifest
make release VERSION=0.1.0 DRY_RUN=1                # #8: every check, nothing published
```
