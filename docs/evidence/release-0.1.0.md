# 0.1.0 release

> **Defect, found after publication: 0.1.0 must not be deployed.** The editor URLs its discovery advertises (`/browser/26.04.6.2/cool.html`) answer 404 on both platforms, so no browser can open a document. Every check below passed, because none of them fetched the editor page. Cause, how it was found, and the fix in 0.1.1: [editor-page.md](editor-page.md). 0.1.1 was released the same day: [release-0.1.1.md](release-0.1.1.md). The rest of this record is as written at publication.

18 December 2026. Issue #8. What was published, the candidates it was published from, the two passes of `make release`, and what was checked without credentials. Times are UTC.

| | |
| --- | --- |
| Release | <https://github.com/neonjelly-co/superit-office/releases/tag/v0.1.0>, published 13:36:41 |
| Tag | `v0.1.0`, annotated, on commit `c405cf4b0e7a6ec2ec35c4256cc17c4fd86fec8b` |
| Image | `ghcr.io/neonjelly-co/superit-office:0.1.0`, index `sha256:1cadae6a92de7168a9f134fc2d76e938a877034e048f4a4f99e83550d642030d`. The package holds three tags: `0.1.0`, `0.1.0-linux-amd64`, `0.1.0-linux-arm64`. No `latest`. Public, connected to this repository |
| linux/amd64 | Manifest `sha256:d82a06dfb8fd5ba9c69ae16fa69f56c305cbd94e65e1690bfd6fb67851270f2a`, config `sha256:e54facfc4e0385ba5fe4b3749041bcef8267a4e8b0ec5ebbacc0b4f8b10b44bb`. Built under Rosetta. The WOPI checks passed only with `--o:security.seccomp=false`; not yet run as deployed (#10) |
| linux/arm64 | Manifest `sha256:1f008f2e5808e7b554ba02dc7c410571c1f89c67c6caf9b631dd2e42c0d94673`, config `sha256:21b45ee5378be8f2bb50100a578ce2bb106bc67c671f37048115aaf13db4e593`. Built natively. The WOPI checks passed as deployed |
| Source archive | `superit-office-0.1.0-src.tar`, 4,648,923,648 bytes, sha256 `4ee9295daaf6f28ae74184e4a334685cb1b10bf10d39cc4ae6f495a0187796fa`. Released in five parts: four of 1 GiB, one of 353,956,352 bytes |
| Release files | 18: the five parts; per platform the SBOM, components list, third-party notices and manifest; the release manifest (sha256 `f9c83cfd8f48…`), the licence, the notice, the revisions file and `SHA256SUMS` |
| Upstream | Collabora Online `cp-26.04.6-2` (`38e5d6eb`), translations `24c6bad6` |
| Command | `make release VERSION=0.1.0`, twice, with `SIO_ACCEPT_EMULATED_WOPI=linux/amd64`, without which the manifest check refuses AMD64's override |
| Local records | `dist/0.1.0/release/journal` and `record.json`, the logs `.work/logs/release-0.1.0-run1.log` and `-run2.log`. Not in the repository |

## The candidates released

Built again at `c405cf4`, the commit the tag names, as `../release.md` asks, then checked and tied together by `make manifest` at 13:10:53. Both engines came from the cache. Both builds gave the image IDs of 17 December (`build-status.md`): nothing since had changed an image input.

| | linux/amd64 | linux/arm64 |
| --- | --- | --- |
| Build, as recorded | `make build PLATFORM=linux/amd64 BRANDING=superit VERSION=0.1.0 SIO_JOBS=8`, 135 s, done 13:01:04. Emulated | `make build PLATFORM=linux/arm64 BRANDING=superit VERSION=0.1.0 SIO_JOBS=6`, 120 s, done 13:07:38. Native |
| Image ID | `sha256:d82a06df…`, the manifest digest (containerd image store) | `sha256:1f008f2e…`, likewise |
| WOPI checks (`wopi-checks.md`) | 13:01:27, pass with `--o:security.seccomp=false` added, emulated. The manifest records `pass-with-override`, accepted by `SIO_ACCEPT_EMULATED_WOPI=linux/amd64`, and no run as deployed | 13:07:58, pass as deployed, native, nothing added. The kit logged `Install seccomp filter successfully.` |
| Compliance | Pass, 14 of 14, no exceptions, 13:02:31 | Pass, 14 of 14, no exceptions, 13:08:39 |

Builder for both: Docker Desktop 4.46.0, engine 28.4.0, Buildx v0.28.0-desktop.1, BuildKit v0.35.2 in the `superit-office` builder, containerd image store, 14 CPUs and 7.65 GiB for containers.

## Two passes

The first pass ran steps 1 to 5 (journal 13:24:49 to 13:31:50) and stopped at step 6, as designed for a package's first push (`../release.md`):

- Before step 1 it warned that the package could not be read without credentials (HTTP 403). It did not exist yet.
- Step 1 found the five parts staged already and kept them: joined, they have the tar's digest (checked in 4 s).
- Step 2 created the draft. `gh release create` printed its address as `…/releases/tag/untagged-19d33da284420ae24057`: a draft has no tag until it is published. Each `gh release upload v0.1.0` of step 3 found it by the name `v0.1.0` all the same. The 16 uploads took six minutes.
- Step 4 pushed both platform images. `docker push` reported the manifest digests `sha256:d82a06df…` and `sha256:1f008f2e…`, the local image IDs, and the read-back took each for the candidate without falling back to a comparison of layers.
- Step 5 created the index `sha256:1cadae6a…` of those two digests.
- Step 6 failed: ghcr.io gave no anonymous pull token (HTTP 401), because GitHub creates a package private. The package was connected to this repository (pass). The run printed the package's settings page and stopped with exit 4. Nothing announced the images: no tag, no published release.

The package's visibility was then changed to Public by hand.

The second pass resumed from the journal (journal 13:36:33 to 13:44:50):

- It found the draft for `c405cf4` (`gh release view v0.1.0`), both platform images and the index, each matching, and that the package could now be read without credentials.
- Steps 1 to 5 published nothing: each of the 16 files was on the draft already, identical, and each image was the candidate already.
- Step 6 passed without credentials: the index, both platform manifests and their configurations.
- Steps 7 to 9 uploaded the revisions file and `SHA256SUMS`, pushed the annotated tag `v0.1.0`, and published the release (`gh release edit --draft=false --verify-tag`).
- Step 10 downloaded all 18 files without credentials, each identical to the staged one, and the five downloaded parts joined into the tar with sha256 `4ee9295d…`. Then it wrote `record.json`.

gh 2.100.0 lists a SHA-256 `digest` for every file of the release; asked after the run, each equals the journal's and the one in `SHA256SUMS`. Where gh lists a digest, `make release` compares digests, not sizes. The log's "identical" does not say which comparison it made.

## Checked afterwards, without credentials

After the run, on the build Mac, for the README:

| Check | Result |
| --- | --- |
| An anonymous token from `https://ghcr.io/token?scope=repository:neonjelly-co/superit-office:pull`, then the index and both platform manifests | The index `sha256:1cadae6a…` holds exactly the two manifests above, with the annotations source, version `0.1.0` and revision `c405cf4…`. The tags are `0.1.0-linux-amd64`, `0.1.0-linux-arm64` and `0.1.0`. Every layer of both manifests answers `HEAD` with 200 |
| `docker pull ghcr.io/neonjelly-co/superit-office:0.1.0`, then `@sha256:1cadae6a…`, with an empty Docker configuration | Both pull, digest `sha256:1cadae6a…`. The layers were in the local image store already, so none was downloaded |
| GitHub's API for the release, without a token | Published, tag `v0.1.0` on `c405cf4…`, 18 files whose digests equal `SHA256SUMS`. Each part's download URL answers 200 with the part's size. `SHA256SUMS`, the revisions file, the licence, the notice and the ARM64 manifest were downloaded and pass `sha256sum -c --ignore-missing SHA256SUMS` |
| The README's commands to download, join and check the source, run by `/bin/sh` in an empty directory | 67 s in all. All five parts downloaded, each passes `sha256sum -c --ignore-missing SHA256SUMS`, and the joined tar passes the check against `4ee9295d…`. `shasum -a 256` takes the same arguments. `BUILDING.md` is the tar's last entry |
| The README's `docker run`, linux/arm64, natively, nothing added | Discovery after 11 s: 292 actions, `edit` for docx, xlsx, pptx, odt, ods, odp and csv, `urlsrc` `http://127.0.0.1:9980/browser/26.04.6.2/cool.html?`. `/hosting/capabilities` names `Superit Office`. The kit logged `Install seccomp filter successfully.`; the jail and proof-key errors of `wopi-checks.md` appeared as in every run. With `server_name=office.example.com` and `--o:ssl.termination=true`, discovery names `https://office.example.com/browser/…` |
| The legal page in the image, `/usr/share/coolwsd/browser/dist/legal/index.html` | Links `https://github.com/neonjelly-co/superit-office/releases/tag/v0.1.0`, which now answers |

Only the ARM64 image ran: on this Mac the AMD64 image runs under Rosetta, where it cannot start as deployed.

## Open

- #10: the AMD64 image has not run as deployed, with seccomp on, on an AMD64 host. The release notes and the release manifest say so.
- No browser has opened a document in either image, and there is no browser suite (`wopi-checks.md`, coverage gaps).
- Commercial rollout waits for legal review. The open items are in `../compliance-exceptions.md`. The automated licence and asset checks are not a legal opinion.
- #9: point Drive and the deployments at the published image.
