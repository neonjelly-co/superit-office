# 0.1.0 build status

17 and 18 December 2026. Where each step of #1 stands, what has been run, and what is still open.

| Issue | Step | State |
| --- | --- | --- |
| #2 | Repository layout, lock format, make targets | **Done.** `make check`, `fetch` and `prepare` run from a clean checkout with no registry login. Hosted workflows: none |
| #3 | Build from pinned sources | **Built for both platforms**: the unbranded AMD64 candidate first (below), then branded AMD64 and ARM64 candidates from the same lock, with the core's translations (`source-pair.md`). The engine cache survives a change to the browser client. Open: a build from a fresh clone has not been repeated |
| #4 | WOPI checks with Superit Drive | **ARM64 passes as deployed**, natively, all 15 checks. AMD64 passes only under Rosetta with the kit's seccomp lockdown made non-fatal; the maintainer accepts that for 0.1.0 and defers the check as deployed to the first Superit-hosted AMD64 machine (`wopi-checks.md`) |
| #5 | Branding, external requests | **Inspected in the built images** (`branding.md`). Title, favicon, loading screen, header, About dialog and legal page are Superit's. The inspection found upstream's logo and name in the backstage header, which `make compliance` missed; fixed (patch `0002`, `branding.css`) and the check extended. No request to another host by default. WOPI checks repeated on both platforms |
| #6 | Source archive, notices, licence checks | **Run on the branded AMD64 candidate**: `make sources` wrote the archive (4.65 GB), SBOM, notices, manifest and checksums; `make compliance` passed. The fixture test now asserts each failing check by name. Licence of the core's translations open for legal review (`../compliance-exceptions.md`) |
| #7 | AMD64 and ARM64 candidates | **Both built**, AMD64 first under Rosetta, ARM64 second natively, from the same locked sources; both platforms' engines used the same 121 third-party tarballs. Builder versions, emulation, memory and disk below. Built again at the release commit `c405cf4` from the engine cache, with the same image IDs, checked, and tied together by `make manifest` (`release-0.1.0.md`) |
| #8 | Publish 0.1.0 | **Published** 18 December from `c405cf4`: tag `v0.1.0`, image index `sha256:1cadae6a…` for both platforms, 18 release files, the package public. `make release` ran in two passes: the first stopped, as designed, at the anonymous pull check, because a package's first push makes it private. Everything was then checked without credentials (`release-0.1.0.md`). Earlier, the first dry run had refused the source archive compressed with xz (2.56 GB, over GitHub's 2 GiB per file), so the release carries the tar itself in parts of 1 GiB (`../release.md`). Open: AMD64 as deployed (#10), legal review before commercial rollout |
| — | Publish 0.1.1, the fix | **Published** 18 December from `21f348b`, in one pass: tag `v0.1.1`, image index `sha256:f29c3d68…` for both platforms, 18 release files. The same lock and engines as 0.1.0, from the cache. ARM64 passes all 18 checks as deployed, AMD64 under Rosetta with the override; the editor page and its assets are served on both (`release-0.1.1.md`) |
| #9 | Switch Drive and deployments | **Done with 0.1.1**, closed 18 December. The integration review, before any deployment, found that 0.1.0 serves no editor page: every editor URL in its discovery answers 404 (`editor-page.md`). 0.1.0 was never deployed. After publication the published ARM64 image passed `make test` as deployed, 18 of 18, and the consuming deployment's settings were checked against it: the editor page 200 to GET and POST, `bundle.js` and `bundle.css` 200, the admin console 403. The consuming deployment now runs 0.1.1 (`release-0.1.1.md`) |

## Second compile: the core in 44 languages, and the branded AMD64 candidate

17 December 2026. The translations (`source-pair.md`) changed the engine key from `932acf8d9d1f29a0` to `f07dbda876c4babe`, and the toolchain gained `gettext`, so the engine was compiled again under Rosetta.

| | |
| --- | --- |
| Command | `caffeinate -s make build VERSION=0.1.0 SIO_JOBS=8` (`PLATFORM` defaults to `linux/amd64`, `BRANDING` to `superit`), 07:16 to 08:15 UTC |
| Image | `superit-office:candidate-38e5d6ebeb-linux-amd64`, ID `sha256:8bd33fc5fd2c0cc4cf334094f7d9daa25845fdfe10b3699bb4b40b73ffb3ff04`, `linux/amd64`, image store `containerd`. Loaded locally only; nothing pushed |
| Languages | configure took all 44 of `Langs.conf` (`languages: ar bg ca … zh-CN zh-TW`); the engine stage now fails if it does not. ARM64's configure took the same 44 |
| Time | 3,512 s in all. Engine 2,897 s: `make fetch` 716 s, the third-party step 1,131 s, the main step 582 s, the artifact about 100 s. Server, client and image about 615 s. Under Rosetta, with the Mac awake throughout |
| ccache | Third-party step: 8,990 of 8,998 cacheable compiles from the cache (99.91%). Main step: 8,189 of 8,191 (99.98%). Recorded in the artifact's `build-record.env` (`ccache_hits`) |
| Artifact | `.cache/engine/linux-amd64-f07dbda876c4babe/`: `tree.tar` 9.2 GB (276,680 entries, was 8.2 GB English only), 121 third-party tarballs, 10.7 GiB in all |
| Memory | Docker's VM at most 5,965 MiB of 7,836 MiB; swap at most 530 MiB; no OOM kills |
| Disk | The builder grew from 74 to 136 GB; the Mac's free space fell as low as 20.9 GiB during the image build. See "Disk on a Mac" below |

## The ARM64 candidate

17 December 2026. Native on Apple silicon: no emulation.

| | |
| --- | --- |
| Command | `caffeinate -s make build PLATFORM=linux/arm64 VERSION=0.1.0 SIO_JOBS=6`, 08:33 to 09:24 UTC. The first attempt, with `SIO_JOBS=8`, failed after 8 minutes (below) |
| Image | `superit-office:candidate-38e5d6ebeb-linux-arm64`, ID `sha256:1f008f2e5808e7b554ba02dc7c410571c1f89c67c6caf9b631dd2e42c0d94673`, `linux/arm64`. Loaded locally only; nothing pushed |
| Engine | Key `49d1e906144043dd`, the same locked sources and patches as AMD64. Artifact `.cache/engine/linux-arm64-49d1e906144043dd/`, 10.7 GiB, 121 third-party tarballs (the same as AMD64's) |
| Time | 3,028 s in all. Engine 2,705 s: the third-party step 310 s (7,471 of 8,931 compiles from the ccache the failed attempt left, 83.65%), the main step 2,209 s (no cache: 0 of 8,189), the artifact about 165 s. Server, client and image about 320 s. Configure and `make fetch` (689 s) had run beforehand, when the ARM64 externals were compared |
| Packages | The toolchain and runtime stages install from `ports.ubuntu.com`, the live archive: Ubuntu's snapshot service has no ARM64 ports. The SBOM records what was installed |
| Memory | `SIO_JOBS=8`: the VM reached 6,166 MiB used and 1,022 MiB swap within 30 s, during several large C++ compiles at once (pdfium), and the kernel killed a process: BuildKit lost the build (`rpc error: code = Unavailable`) and Docker restarted the builder. BuildKit itself held about 1 GB at the time. With `SIO_JOBS=6`: at most 7,002 MiB (third-party step) and 5,406 MiB (main step), swap at most 266 MiB, no OOM kill. Native compiles finish faster than under Rosetta, so more of the large ones overlap. `make check` now estimates 1.5 GiB plus 0.9 GiB per job, and names `SIO_JOBS=6` for this Mac |
| Disk | The builder grew from 72.8 to 119.9 GB. The Mac's free space fell from 94.3 to 37.8 GiB at the end of the image build |

The AMD64 engine's layers were removed afterwards (only by ID, the five records of the AMD64 engine and engine-artifact stages, 31.77 GB): its artifact in `.cache/engine` holds what they did, and was checked first (`tree.tar` lists to its end, every tarball matches its digest). Builder 119.9 to 88.2 GB; Docker's disk image on the Mac 200.2 to 170.6 GiB; the Mac 37.4 to 67.0 GiB free. Both ccache mounts stayed.

### Third-party tarballs per platform

The ARM64 engine's `make fetch` (configure for `linux/arm64`, run to that step only) fetched the same 121 tarballs as AMD64's: the same names and SHA-256 digests (`diff` of the two `externals.sha256` lists: empty). AMD64's list is also unchanged from the first compile. So the source archive, written from the first platform's engine, holds every tarball the second used. `scripts/source-archive.sh` now refuses with an accurate message should a later release's lists differ; before, it suggested a rewrite that would have dropped the other platform's tarballs again.

### Disk on a Mac

Docker Desktop's disk is a sparse file on the Mac's own disk. The VM saw about 700 GB free while the Mac had 68 GiB, so neither `make check` nor BuildKit's `minFreeSpace` rule (build/buildkitd.toml) could see the real limit. During this build the Mac's free space fell to 20.9 GiB; a second engine build would have filled it. A guard sampled the Mac's free space every 30 s (`.work/monitor-2/host-disk.tsv`) and would have stopped this project's build clients below 10 GiB (15 GiB during the ARM64 build). It never had to.

`make check` now measures the volume holding Docker Desktop's disk image too, and counts the smaller figure.

To make room for ARM64, with the maintainer's approval, only this project's builder was pruned, and only records unused for an hour that were not cache mounts:

```
docker buildx prune --builder superit-office --filter until=1h --filter type=regular --force
```

It removed 63.01 GB: the first compile's engine layers of key `932acf8d9d1f29a0` and earlier attempts. The AMD64 ccache mount (`wv22dypnvqzkebdbw3clwxino`) stayed. Before: builder 135.6 GB, Docker's disk image 210.8 GiB on the Mac, 46.5 GiB free. After: builder 72.6 GB, disk image 152.1 GiB, 105.2 GiB free, within a minute. The superseded AMD64 engine artifact of key `932acf8d9d1f29a0` (9.6 GB in `.cache/engine`) was deleted beforehand; its `externals.sha256`, `config_host.mk` and `engine-version` are kept in `.work/first-compile-engine/`.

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
| `caffeinate -s make build VERSION=0.1.0 SIO_JOBS=8`, 17 December | AMD64 engine with 44 languages, branded image `sha256:8bd33fc5…` (above) |
| `DRIVE_DIR=<drive checkout> OFFICE_EXTRA_PARAMS=--o:security.seccomp=false make test VERSION=0.1.0` | Pass, 15 of 15 (`8bd33fc5…`, then `d82a06df…`) |
| `make sources VERSION=0.1.0` (AMD64) | Archive 4.65 GB in 65 s, SBOM, components, notices, manifest, checksums |
| `make compliance VERSION=0.1.0` (AMD64, `8bd33fc5…`) | Pass, 13 of 13, before the logo check existed. The new check fails this image and passes the fixed ones |
| `caffeinate -s make build PLATFORM=linux/arm64 VERSION=0.1.0 SIO_JOBS=8` | Failed: out of memory (above) |
| `caffeinate -s make build PLATFORM=linux/arm64 VERSION=0.1.0 SIO_JOBS=6` | ARM64 engine and image `sha256:1f008f2e…` (above) |
| `DRIVE_DIR=<drive checkout> make test PLATFORM=linux/arm64 VERSION=0.1.0` | Pass, 15 of 15, as deployed (`wopi-checks.md`) |
| `caffeinate -s make build VERSION=0.1.0 SIO_JOBS=8`, with patch `0002` | AMD64 image `sha256:d82a06df…`, engine from cache. 16,812 s: the Mac was closed on battery at 10:27 local, where `caffeinate -s` does not hold, and the build ran only in maintenance wakes (loading the engine context 12,499 s, online configure 3,959 s; both take about two minutes awake) |
| `make release VERSION=0.1.0 DRY_RUN=1 SIO_ACCEPT_EMULATED_WOPI=linux/amd64`, 18 December, at `78eca91` | Every check passed. Step 1 compressed the 4,433 MiB source tar with xz (preset 6, one thread) for 32 minutes, to 2,559,120,644 bytes, and refused it: over GitHub's 2 GiB per release file. Nothing published. `xz -T0` takes 196 s and gives 2,577,414,580 bytes, also over. The release now cuts the tar into parts (`../release.md`) |
| `test/release/run.sh`, `test/compliance/run.sh` | Pass, after each change above |
| Both candidates built, checked and tied together by `make manifest` at `c405cf4`, 18 December | Same image IDs, engines from cache. AMD64 WOPI `pass-with-override`, ARM64 pass as deployed, compliance 14 of 14 on each (`release-0.1.0.md`) |
| `make release VERSION=0.1.0` with `SIO_ACCEPT_EMULATED_WOPI=linux/amd64`, 18 December, at `c405cf4` | First pass: steps 1 to 5, then exit 4 at step 6, the new package being private. After it was made public, the second pass resumed and published (`release-0.1.0.md`) |
| Both 0.1.1 candidates built, checked and tied together by `make manifest` at `21f348b`, 18 December | Engines from cache; ARM64 the image ID of the fix candidate built at `6f86dea`. AMD64 WOPI `pass-with-override`, ARM64 pass as deployed, all 18 checks each, compliance 14 of 14 on each (`release-0.1.1.md`) |
| `make release VERSION=0.1.1` with `SIO_ACCEPT_EMULATED_WOPI=linux/amd64`, 18 December, at `21f348b` | One pass, steps 1 to 10: the package was public already (`release-0.1.1.md`) |
| `make test` with `IMAGE=ghcr.io/neonjelly-co/superit-office:0.1.1`, after publication | Pass, 18 of 18, its linux/arm64 image as deployed (`release-0.1.1.md`) |

Next: the AMD64 WOPI checks as deployed on the first Superit-hosted AMD64 machine (#10, accepted as open for 0.1.0 and 0.1.1).
