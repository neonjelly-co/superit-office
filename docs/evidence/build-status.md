# 0.1.0 build status

16 December 2026. Where each step of #1 stands, what has been run, and what blocks the rest.

| Issue | Step | State |
| --- | --- | --- |
| #2 | Repository layout, lock format, make targets | **Done.** `make check`, `fetch` and `prepare` run from a clean checkout with no registry login. Hosted workflows: none |
| #3 | Unbranded build from pinned sources | **Sources verified, compile not run.** The pair is resolved and locked (`source-pair.md`). Fetch verifies commit, tree, archive digest, `download.lst`, Node.js and base image manifests. The patch applies. The engine cache key moves only with engine inputs. The toolchain stage builds for linux/arm64 against the locked base image and Node.js. **Blocked on a build machine** (below) |
| #4 | WOPI checks with Superit Drive | **Harness done and proven on the CODE baseline** (`wopi-checks.md`). Waiting for the #3 candidate |
| #5 | Branding, external requests | **Implemented, not built.** Branding assets, the favicon patch, the legal page, the About dialog links, EULA removal and the `brandProductURL` fix are in the build. External-request review: `../compliance-exceptions.md`. Needs a built image to inspect, and the WOPI checks repeated |
| #6 | Source archive, notices, licence checks | **Implemented.** The compliance check fails the bad fixture and the stock CODE image, and passes the good fixture (`test/compliance/run.sh`). `make sources` writes the archive, SBOM, notices, manifest and checksums. It needs a built candidate to run |
| #7 | AMD64 and ARM64 candidates | **Tooling implemented, not run.** `make manifest` ties both candidates into `dist/<version>/release-manifest.json` and refuses missing, failed, stale or mismatched evidence (`test/release/run.sh`). Needs both candidates built as `VERSION=0.1.0` |
| #8 | Publish 0.1.0 | **Tooling implemented, nothing published.** `make release VERSION=0.1.0` and its dry run are tested against stand-ins for Docker, GitHub and the registry (`test/release/run.sh`). Needs the release manifest of #7 |
| #9 | Switch Drive and deployments | Not started: needs the published image |

## What blocks the compile on the current machine

`make check` on the maintainer's Mac (Apple silicon, Docker Desktop 29.10.1, Buildx v0.39.0):

```
target  linux/amd64: error: this Docker cannot run linux/amd64 programs (no emulation for it on linux/arm64)
memory  7 GiB, 11 CPUs available to containers      (floor 12 GiB)
disk    13 GiB free for Docker                       (floor 60 GiB)
host    36 GiB free under the checkout
```

- **AMD64.** No binfmt handler is registered in Docker Desktop's VM (`exec format error`). Turning on Rosetta in Docker Desktop, or building on an AMD64 Linux machine, fixes it. The release plan asks for AMD64 first.
- **Disk and memory.** The engine is a full LibreOffice-sized build. 13 GiB free is not enough, and filling Docker's disk would also stop the other containers on this machine, so the compile was not started. Raise Docker Desktop's disk limit to 100 GiB and its memory to 12 GiB or more, or use a dedicated Linux builder.
- The floors in `make check` are estimates. Replace them with observed figures after the first build.

Once a machine passes `make check`:

```
make build BRANDING=none          # #3: unbranded candidate, linux/amd64
make test                         # #4: WOPI checks against it
make candidate VERSION=0.1.0      # #5/#6: branded build, WOPI checks, sources, compliance
make candidate PLATFORM=linux/arm64 VERSION=0.1.0   # #7: same sources, second platform
make manifest VERSION=0.1.0       # #7: both platforms in one release manifest
make release VERSION=0.1.0 DRY_RUN=1   # #8: every check, nothing published
```

Record the image IDs, the time taken, disk and memory used, and the results here.

## Commands run so far

| Command | Result |
| --- | --- |
| `make check` (AMD64) | Fails as described above |
| `PLATFORM=linux/arm64 scripts/check-prereqs.sh` | Native platform, same warnings for disk and memory |
| `SIO_ONLINE_MIRROR=<local clone> scripts/fetch.sh` (AMD64 and ARM64) | Commit `38e5d6eb`, tree, archive `3dc5c2e0…`, `download.lst`, Node.js and base manifests verified |
| `scripts/prepare.sh` | Patch `0001` applies. Engine key `6b27b58249173a50` (AMD64), `c9b6e7bb162ad007` (ARM64) |
| Engine key probe | A change to `branding/online` and to `patches/online/series` kept `6b27b582…`. A change to `branding/engine` moved it to `97d6ecf5…` |
| `docker buildx build --check` | No warnings |
| Toolchain stage, linux/arm64 | Built. Every apt package resolves; Node.js v22.24.0 checksum passes |
| Toolchain stage, linux/amd64 | `exec format error` (no emulation) |
| `IMAGE=collabora/code:26.04.6.2.1 PLATFORM=linux/arm64 make test` | Pass, 15 of 15 |
| `test/compliance/run.sh` | Bad fixture fails all 6 checks, good fixture passes all 6 |
| `IMAGE=collabora/code:26.04.6.2.1 make compliance` | Fails as expected: no Superit notices, EULA present, CODE name, upstream theme images by hash, upstream branding files. It loads nothing from other hosts by itself |
