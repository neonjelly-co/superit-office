# 0.1.1 release

18 December 2026. The fix for the editor page of 0.1.0 (`editor-page.md`). What was published, the candidates it was published from, the single pass of `make release`, the checks after publication, and what was checked without credentials. Times are UTC.

| | |
| --- | --- |
| Release | <https://github.com/neonjelly-co/superit-office/releases/tag/v0.1.1>, published 15:03:03 |
| Tag | `v0.1.1`, annotated, on commit `21f348bc9c4162118fc73eed2dea3793ed7443de` |
| Image | `ghcr.io/neonjelly-co/superit-office:0.1.1`, index `sha256:f29c3d689d2e436d4092f56d9d7e214c59a6f0ccc87f44b892929b460939ac6a`. The package now holds six tags: `0.1.0`, `0.1.0-linux-amd64`, `0.1.0-linux-arm64`, `0.1.1`, `0.1.1-linux-amd64`, `0.1.1-linux-arm64`. No `latest`. Public, connected to this repository |
| linux/amd64 | Manifest `sha256:fc83244cb2fadac2ab25ec1fadfc7e43bfbc133d7834e2790961acac72537f8c`, config `sha256:2b362a9a090c237764d5a65bf92b4a8015232cc3ca16a2458778f5346cf48b66`. Built under Rosetta. The WOPI checks passed only with `--o:security.seccomp=false`; not yet run as deployed (#10) |
| linux/arm64 | Manifest `sha256:a3e9c6d45da0ff3237055d0b8d537cb84dcb88f994b6952e9945122dac722b36`, config `sha256:deebdb3768c8b49d0ce5b7b8696af15703170e9b4e3c000bb1890c4c968618dc`. Built natively. The WOPI checks passed as deployed, before publication and again after it |
| Source archive | `superit-office-0.1.1-src.tar`, 4,648,975,872 bytes, sha256 `6dcbc1b99009c2d6718a51ea07a48b8ac278e32a8399a0f1ec1ff2728e748766`. Released in five parts: four of 1 GiB, one of 354,008,576 bytes |
| Release files | 18: the five parts; per platform the SBOM, components list, third-party notices and manifest; the release manifest (sha256 `b28f89b41175…`), the licence, the notice, the revisions file and `SHA256SUMS` |
| Upstream | Collabora Online `cp-26.04.6-2` (`38e5d6eb`), translations `24c6bad6`. The same lock as 0.1.0 |
| Command | `make release VERSION=0.1.1`, once, with `SIO_ACCEPT_EMULATED_WOPI=linux/amd64`, without which the manifest check refuses AMD64's override |
| Local records | `dist/0.1.1/release/journal` and `record.json`, the log `.work/logs/release-0.1.1-run1.log`, the check after publication `.work/test/sio-test-1797606674-30354`. Not in the repository |

## The candidates released

Built at `21f348b`, the commit the tag names, then checked and tied together by `make manifest` at 14:53:41. Both engines came from the cache, with the keys of 0.1.0 (`f07dbda876c4babe` for linux/amd64, `49d1e906144043dd` for linux/arm64): only the server, client and image were built again. The ARM64 build gave the image ID of the fix candidate built at `6f86dea` (`editor-page.md`, 14:33): nothing since had changed an image input.

| | linux/amd64 | linux/arm64 |
| --- | --- | --- |
| Build, as recorded | `make build PLATFORM=linux/amd64 BRANDING=superit VERSION=0.1.1 SIO_JOBS=8`, 707 s, done 14:47:21. Emulated | `make build PLATFORM=linux/arm64 BRANDING=superit VERSION=0.1.1 SIO_JOBS=6`, 99 s, done 14:52:01. Native |
| Image ID | `sha256:fc83244c…`, the manifest digest (containerd image store) | `sha256:a3e9c6d4…`, likewise |
| WOPI checks (`wopi-checks.md`) | 14:47:57, pass, all 18, with `--o:security.seccomp=false` added, emulated. The manifest records `pass-with-override`, accepted by `SIO_ACCEPT_EMULATED_WOPI=linux/amd64`, and no run as deployed | 14:52:24, pass, all 18, as deployed, native, nothing added. The kit logged `Install seccomp filter successfully.` |
| The editor page, in those runs | Hash `38e5d6ebeb`; `/browser/38e5d6ebeb/cool.html` 200, `text/html`, 11,620 bytes; 7 assets, `bundle.js` 4,616,854 bytes, `bundle.css` 601,685 bytes | The same |
| Compliance | Pass, 14 of 14, no exceptions, 14:49:23 | Pass, 14 of 14, no exceptions, 14:53:24 |

The manifest gives 16 checks for each platform: it counts those of `wopi-check.json`. With the Drive's unit tests and the listener check, `make test` runs 18, as `wopi-checks.md` counts them.

Builder for both, as for 0.1.0: Docker Desktop 4.46.0, engine 28.4.0, Buildx v0.28.0-desktop.1, BuildKit v0.35.2 in the `superit-office` builder, containerd image store, 14 CPUs and 7.65 GiB for containers.

## One pass

The run went through all ten steps in one pass (journal 14:56:36 to 15:08:54), as `../release.md` expects of a version after the first (Later versions):

- Before step 1 it found no tag, release or image of 0.1.1, and that the package could be read without credentials: no warning this time.
- Step 1 cut the source tar into five parts and checked that, joined, they have the tar's digest (10 s).
- Step 2 created the draft. As for 0.1.0, `gh release create` printed its address as `…/releases/tag/untagged-2674452603ca46d584e6`, and each `gh release upload v0.1.1` of step 3 found it by the name `v0.1.1`. The 16 uploads took five minutes (14:56:49 to 15:01:45).
- Step 4 pushed both platform images. `docker push` reported the manifest digests `sha256:fc83244c…` and `sha256:a3e9c6d4…`, the local image IDs. Each push found its first layer in the package already, the one 0.1.0's image of the same platform has (`973cd1c1…`, `db78941d…`), and pushed the other four.
- Step 5 created the index `sha256:f29c3d68…` of those two digests.
- Step 6 passed without credentials: the index, both platform manifests and their configurations, and the package connected to this repository.
- Steps 7 to 9 uploaded the revisions file and `SHA256SUMS`, pushed the annotated tag `v0.1.1` (15:03:01), and published the release (15:03:03).
- Step 10 downloaded all 18 files without credentials, each with the staged file's SHA-256, and the five downloaded parts joined into the tar with sha256 `6dcbc1b9…`. Then it wrote `record.json`.

## After publication

| When | Check | Result |
| --- | --- | --- |
| 15:11 | `make test` with `IMAGE=ghcr.io/neonjelly-co/superit-office:0.1.1`, the published index pulled on the build Mac: its linux/arm64 image, native, as deployed, nothing added. The record names the image by the index digest, `f29c3d68…`, as the containerd image store reports it | **pass**, all 18 checks: hash `38e5d6ebeb`; the editor page 200, `text/html`, 11,620 bytes; 7 assets, `bundle.js` 4,616,854 bytes, `bundle.css` 601,685 bytes; reads back 5462 bytes. The kit logged `Install seccomp filter successfully.` |
| Afterwards | The consuming deployment's settings, against the published image | The editor page answers 200 to a GET and to a POST, `bundle.js` and `bundle.css` 200, the admin console 403 |
| 15:34 | #9 closed as done with 0.1.1 | The consuming deployment now runs `ghcr.io/neonjelly-co/superit-office:0.1.1`. The issue's closing comment lists what changed and what was checked |
| 15:34 | 0.1.0's release notes | They now open with a warning not to deploy 0.1.0 and to use 0.1.1. Nothing else of 0.1.0 changed: the tag `v0.1.0` still names `c405cf4`, the tag `0.1.0` the index `sha256:1cadae6a…`, and each of its 18 files has the digest in its `SHA256SUMS` |

## Checked afterwards, without credentials

After the run, on the build Mac, for the README:

| Check | Result |
| --- | --- |
| An anonymous token from `https://ghcr.io/token?scope=repository:neonjelly-co/superit-office:pull`, then the index, both platform manifests and their configurations | The index `sha256:f29c3d68…` holds exactly the two manifests above, with the annotations source, version `0.1.1` and revision `21f348b…`. Each configuration has the digest the revisions file names, the platform, and the label version `0.1.1`. The tags are the six above. Every layer of both manifests answers `HEAD` with 200 |
| `docker pull ghcr.io/neonjelly-co/superit-office:0.1.1`, then `@sha256:f29c3d68…`, with an empty Docker configuration | Both pull, digest `sha256:f29c3d68…`. The layers were in the local image store already, so none was downloaded |
| GitHub's API for the release, without a token | Published, tag `v0.1.1` on `21f348b…`, the latest release, the notes as staged. 18 files whose digests equal `SHA256SUMS`. `SHA256SUMS`, the revisions file, the release manifest, the licence, the notice and both platform manifests were downloaded and pass `sha256sum -c --ignore-missing SHA256SUMS`. The release manifest and the revisions file both name the tar `6dcbc1b9…`, 4,648,975,872 bytes |
| The README's commands to download, join and check the source, run by `/bin/sh` in an empty directory, without downloading the parts again | `SHA256SUMS` downloads, and the loop names the five parts. Instead of downloading them, each part's URL was asked with `HEAD`: 200, with the part's size. The parts staged for the release pass `sha256sum -c --ignore-missing SHA256SUMS`, so they are the published ones, and `cat` of them has sha256 `6dcbc1b9…`. The README's last line, with that digest, passes on the tar `make sources` wrote, with `sha256sum` and with `shasum -a 256`. `BUILDING.md` is the tar's last entry |
| The README's `docker run`, linux/arm64, natively, nothing added | Discovery after 12 s: 292 actions, `edit` for docx, xlsx, pptx, odt, ods, odp and csv, `urlsrc` `http://127.0.0.1:9980/browser/38e5d6ebeb/cool.html?`. `/hosting/capabilities` names `Superit Office`, `productVersionHash` `38e5d6ebeb`. That editor URL, with a `WOPISrc`, answers 200 `text/html` to a GET, and to a form POST of a dummy access token with a page that carries it. The 7 scripts, stylesheets and icon the page names answer 200 with their types, `bundle.js` 4,616,854 bytes, `bundle.css` 601,685 bytes. The kit logged `Install seccomp filter successfully.`; the jail and proof-key errors of `wopi-checks.md` appeared as in every run. With `server_name=office.example.com` and `--o:ssl.termination=true`, discovery names `https://office.example.com/browser/38e5d6ebeb/…` |
| The legal page, served at `/browser/38e5d6ebeb/legal/index.html` | Links `https://github.com/neonjelly-co/superit-office/releases/tag/v0.1.1`, which answers |

Only the ARM64 image ran: on this Mac the AMD64 image runs under Rosetta, where it cannot start as deployed.

## Open

- #10: the AMD64 image has not run as deployed, with seccomp on, on an AMD64 host. The release notes and the release manifest say so.
- No browser has opened a document in either image, and there is no browser suite. The page checks fetch the editor page and what it names over HTTP and run none of its scripts (`wopi-checks.md`, coverage gaps).
- Commercial rollout waits for legal review. The open items are in `../compliance-exceptions.md`. The automated licence and asset checks are not a legal opinion.
