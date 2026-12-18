# First release plan

These are the interfaces and acceptance criteria for 0.1.0. Every command below is implemented, and 0.1.0 was released with them on 18 December 2026: [release-0.1.0.md](evidence/release-0.1.0.md) records the publication, [build-status.md](evidence/build-status.md) the builds and checks before it. 0.1.0 turned out to serve no editor page, and must not be deployed ([editor-page.md](evidence/editor-page.md)); 0.1.1, released the same day, fixes it ([release-0.1.1.md](evidence/release-0.1.1.md)). What differs for a version after the first: [Later versions](#later-versions). `test/release/run.sh` exercises `make manifest` and `make release` against generated candidates and stand-ins for Docker, GitHub and the registry.

## Local workflow

| Command | Expected result |
| --- | --- |
| `make build` | Validate locked inputs, apply patches and build a local image without publishing. |
| `make test` | Run existing WOPI communication checks against the local candidate. Surface failures. |
| `make candidate VERSION=0.1.0` | Build, test, write the source archive and evidence, and check compliance, for one `PLATFORM`. |
| `make manifest VERSION=0.1.0` | Tie the Linux AMD64 and ARM64 candidates together in `dist/0.1.0/release-manifest.json`. Refuse a missing, failed, stale or mismatched platform. Never publishes. |
| `make release VERSION=0.1.0` | Explicitly publish verified artifacts and a versioned multi-platform image. Refuse an existing version. `DRY_RUN=1` runs every check and prints the publishing commands instead. |

Build locally using Docker Buildx. Start with Linux AMD64, then Linux ARM64. Document the builder, disk and memory requirements actually observed during compilation and whether each architecture ran natively or under emulation. [Docker's build guide](https://docs.docker.com/build/building/multi-platform/) explains the trade-offs. Keep hosted runners, scheduled updates and automatic publication out of the first release.

## Order of work

1. Set up the distribution tree, maintainer instructions and source lock format.
2. Resolve a matching released Online and core pair. Start with the upstream release corresponding to CODE image tag `26.04.6.2.1`. A Docker tag alone does not identify both source revisions. Document any gap and agree on a verifiable release before proceeding. Compile both components without proprietary branding.
3. Exercise discovery and authenticated file metadata, read and write calls with Superit Drive. Record the host version, candidate image ID, exact commands and results. Keep credentials, access tokens and document contents out of logs.
4. Apply Superit branding and review normal editing paths for external requests. Preserve the editing interface.
5. Produce the [compliance evidence](compliance.md) and review any exceptions.
6. Assemble both platforms locally. Verify startup, repeat the WOPI checks and inspect the artifacts for each platform. Capture the results before publication.
7. Publish the release from a clean checkout. Record the source tag, revisions, checksums and image index digest. Verify both platform manifests and public downloads without credentials.
8. Point the preproduction Drive integration and deployment examples directly at the published version. Validate WOPI again. There is no legacy installation to migrate.

## Integration boundaries

Configure the file host with a reachable Office URL. Office serves discovery at `/hosting/discovery` and calls the host's WOPI endpoint for the requested file. Keep the callback endpoint private. Retain the existing access rules and fail writes when permission is missing. Test the same contract before and after branding.

Integration checks cover WOPI communication and, since 0.1.1, that the editor page discovery advertises and the scripts and stylesheets it names are served over HTTP. They do not prove browser rendering, collaborative editing or a browser save and reopen. No browser suite, new memory benchmark, upgrade path or compatibility layer is part of 0.1.0. The existing Superit deployment budget stays at 1,024 MiB. This is a planning allocation, not a universal minimum.

## Release candidates

Build both platforms from one commit of `main`, as the version they will be released as:

```sh
make candidate PLATFORM=linux/amd64 VERSION=0.1.0
make candidate PLATFORM=linux/arm64 VERSION=0.1.0
make manifest VERSION=0.1.0
```

The version is part of the image: its label, the About dialog and the legal page. A candidate built as `0.0.0-candidate` cannot be released as 0.1.0. Commit nothing between the builds and the release. The release tags the commit the candidates were built from, and the source archive holds that commit. Record the results in `docs/evidence/` after the release. Otherwise, rebuild after the commit: the engine stays cached.

None of this publishes or needs a registry login. Inspect a candidate with `docker image inspect superit-office:candidate-<rev>-<platform>`, its evidence in `dist/0.1.0/<platform>/`, and its check records in `.work/test/` and `.work/compliance-*.json`.

`make manifest` copies each value from the record the step that produced it wrote, after checking the record against the local image store and the checkout:

| In the manifest, per platform | From |
| --- | --- |
| Image ID, tag, architecture, size | `.work/candidate-<platform>.env` (`make build`) and the local image store |
| Commit, lock digest, upstream revision, engine key | The candidate record, each compared with the checkout |
| Build command, seconds, Docker, Buildx, BuildKit, builder and driver, image store, native or emulated, memory, CPUs, jobs | The candidate record |
| Engine version, and the time and disk its compile took | `components.json`, and `.cache/engine/<platform>-<key>/build-record.env`. An engine compiled before `build.sh` wrote that record shows them as `null` |
| SHA-256 of `manifest.json`, `sbom.spdx.json`, `components.json`, `THIRD-PARTY-NOTICES.txt`, `SHA256SUMS` | `dist/<version>/<platform>/` (`make sources`) |
| WOPI result (`pass`, or `pass-with-override`, below), whether as deployed, the options added, native or emulated, run, time, host image, number of checks, the Drive's unit tests, and the latest run as deployed | The latest `.work/test/<run>/summary.json` of that image ID (`make test`) |
| Compliance result, time, checks, accepted exceptions | `.work/compliance-<image id>.json` (`make compliance`) |

For both platforms it records the version, commit, lock digest, upstream tag and revision, and the source archive's path, digest and size. It refuses, and writes nothing, when:

- a platform has no candidate, or its record predates these fields (run `make candidate` again; the engine stays cached)
- a candidate was built from another commit than `HEAD`, another lock, another upstream revision, a checkout with uncommitted changes, or as another version
- the image under a candidate's tag is gone or is a different image
- the evidence was written for another image, commit or lock, or a file no longer matches its `SHA256SUMS`
- the latest WOPI check of the image failed, or there is none, or it does not record whether options were added
- the latest WOPI check added options to the deployment's, unless the platform meets every condition below
- the compliance checks failed, ran before the evidence last changed, or ran without the evidence, the upstream tree or the candidate's engine configuration
- the platforms name different source archives, or the archive changed

`make release` runs the same checks again (`scripts/release-manifest.sh --check`) and refuses unless the manifest is still exactly what the records say.

### WOPI checks under emulation

On Apple silicon an AMD64 candidate runs under Rosetta, which refuses every seccomp filter. The kit cannot lock itself down and exits, so the candidate never answers and `make test` fails, as it must. `OFFICE_EXTRA_PARAMS=--o:security.seccomp=false make test` makes the failed lockdown non-fatal and checks the WOPI behaviour without it. Its summary records the added options and that the run was emulated. Such a run is not a pass as deployed, and `make manifest` never counts it as one.

`make manifest` accepts a WOPI run with options added only when all of these hold for the platform:

- the added options are exactly `--o:security.seccomp=false`
- the candidate record says the image was built emulated (`execution=emulated`), and the run's summary says it ran emulated
- `SIO_ACCEPT_EMULATED_WOPI` names the platform, for example `make manifest VERSION=0.1.0 SIO_ACCEPT_EMULATED_WOPI=linux/amd64`. A value that names no platform, such as `1`, accepts nothing

A native platform must pass with nothing added. The manifest then records the platform's WOPI result as `pass-with-override`, with `as_deployed: false`, the options, the acknowledgement and the latest run as deployed with its result (on Apple silicon, a failure). `make release` needs the same acknowledgement to find the manifest current, and its release notes say that this platform passed only under emulation and has not been checked as deployed on a host of its own architecture. A run as deployed on such a host replaces the override: it is then the latest run, and the acknowledgement is no longer needed.

## Publishing

The target is `ghcr.io/neonjelly-co/superit-office:0.1.0` with Git tag `v0.1.0`. Keep tags immutable and omit `latest`. Link the package to this repository, verify public visibility and publish the exact source and notices with the release. [GitHub's registry guide](https://docs.github.com/en/packages/working-with-a-github-packages-registry/working-with-the-container-registry) covers command-line pushes and first-publish visibility. Never commit registry credentials.

If a check fails, stop before publishing. If publication is interrupted, inspect the remote state before resuming. Never overwrite an existing version or point consumers at a partial release.

`make release VERSION=0.1.0` needs `gh` logged in, and a Docker login to `ghcr.io` with a token that may write packages (`docker login ghcr.io`). It publishes nothing until all of these hold:

- `VERSION` is given, as `MAJOR.MINOR.PATCH`
- the checkout is clean, and `HEAD` is on `origin/main` after a fetch
- `dist/0.1.0/release-manifest.json` is current for `HEAD` and the lock, and both platforms passed (above)
- both images carry the label `org.opencontainers.image.source=https://github.com/neonjelly-co/superit-office`, which links the package to this repository
- there is no tag `v0.1.0` in the clone or on origin, no GitHub release `v0.1.0` (draft or published), and no image `0.1.0`, `0.1.0-linux-amd64` or `0.1.0-linux-arm64`, unless the run resumes an interrupted one (below)

Then it publishes, in an order chosen so that a failure leaves as little public as possible:

| Step | Visible to |
| --- | --- |
| 1. Stage the release files in `dist/0.1.0/release/assets`. The source archive is cut into parts of 1 GiB: as one file it is over GitHub's 2 GiB limit per file (below) | This machine |
| 2. Create a draft release `v0.1.0` for the commit | Maintainers |
| 3. Upload the source archive's parts, both SBOMs, components lists, notices and platform manifests, the release manifest, the licence and the notice | Maintainers |
| 4. Push each platform image as `0.1.0-linux-amd64` and `0.1.0-linux-arm64` | Maintainers on a package's first push, everyone after |
| 5. Create the index `0.1.0` of those two manifests | As step 4 |
| 6. Pull the index and both platform manifests and configurations with an anonymous token. Stop if that fails | |
| 7. Write `superit-office-0.1.0-revisions.json` and `SHA256SUMS`, and upload them | Maintainers |
| 8. Create the annotated tag `v0.1.0` and push it | Everyone |
| 9. Publish the release, with notes that give the index digest | Everyone |
| 10. Download every release file without credentials and compare it with the staged one. Check that the downloaded parts join into the source archive | |

Then it writes `dist/0.1.0/release/record.json` with the index digest and the release URL, and prints them for `docs/evidence/` and the release issue.

The large uploads go to a draft first, so a failed upload leaves nothing public. Every file is attached before the release is published, which also suits GitHub's immutable releases. The tag and the release come last, after anyone can pull the image, so no release page points at an image that cannot be pulled.

A draft has no tag until it is published. For 0.1.0, `gh release create` gave the draft's address as `…/releases/tag/untagged-…`, and `gh release upload v0.1.0` and `gh release view v0.1.0` found it by the name `v0.1.0` all the same, also when the second pass resumed. gh lists each uploaded file's SHA-256, which the resume compares.

The release files are named `superit-office-0.1.0-src.tar.part001`, `.part002` and so on, `superit-office-0.1.0-<platform>.{sbom.spdx.json,components.json,THIRD-PARTY-NOTICES.txt,manifest.json}`, `superit-office-0.1.0-release-manifest.json`, `superit-office-0.1.0-MPL-2.0.txt`, `superit-office-0.1.0-NOTICE.md`, `superit-office-0.1.0-revisions.json` and `SHA256SUMS`. The revisions file holds the source tag and commit, the upstream tag and revision, the lock digest, the base image digests, the index digest, per platform the manifest and config digests and the candidate image ID, and the source archive's digest, size and parts. `SHA256SUMS` lists every release file, each part included.

### The source archive in parts

The source archive is the tar that `make sources` wrote and `make compliance` checked, whose SHA-256 each platform's `manifest.json` and `SHA256SUMS` and the release manifest name. For 0.1.0 it is about 4.65 GB: the upstream archive (1.78 GB), the core's translations (0.68 GB), the 121 third-party tarballs the core used (2.19 GB, one font archive alone 1.16 GB), and this repository. GitHub takes release files under 2 GiB.

`make release` cuts the tar into parts of 1 GiB, the last one shorter, named `superit-office-0.1.0-src.tar.part001` onwards. The number of parts follows from the tar's size in the release manifest: five for 0.1.0. A recipient joins them in order and checks the result against that digest, with standard tools only:

```sh
cat superit-office-0.1.0-src.tar.part* > superit-office-0.1.0-src.tar
echo "<sha256 from the release notes>  superit-office-0.1.0-src.tar" | sha256sum -c -   # shasum -a 256 -c - on macOS
```

The joined file is the tar itself, byte for byte, not a file that unpacks to it. The release notes give the commands with the digest filled in.

A cut is a pure function of the tar and the part size, so every run stages the same parts from the same tar, on any machine, also after `dist/0.1.0/release` is lost and a run resumes a draft holding parts already. Step 1 keeps the staged parts when, joined, they have the tar's digest, and otherwise writes them all again: for 0.1.0 on the build Mac, 9 s to cut, 4 s to check and keep. Step 10 downloads each part without credentials and checks that the downloads, joined, have the tar's digest.

`SIO_SOURCE_PART_BYTES` sets another part size, for tests. A release keeps the default: a run that resumes a draft holding parts of another cut is refused (Recovery, below).

Considered and not chosen:

- Compressing the tar. With xz at preset 6 it is still over the limit: 2,559,120,644 bytes after 32 minutes on one thread, 2,577,414,580 after 196 s on 14 (`xz -T0`). Compression saves about 2.1 GB of download, mostly in the upstream and translations archives, but a compressor's output depends on its version, threads and memory limit. A run that lost its staged file could not reproduce the bytes it had uploaded, and a recipient would need xz to get to the tar the evidence names.
- One archive per component (upstream, translations, third-party tarballs, distribution). The third-party tarballs alone are over the limit, and the upstream archive is close to it, so those would be cut too. The pieces would no longer be the one tar the evidence names.

### One index from two local images

Each candidate is built for one platform and loaded into the local image store (`--load`). The release publishes those images, the ones the WOPI and compliance checks ran on. It does not rebuild them.

`docker push` needs a tag. On ghcr.io a tag cannot be removed without deleting the manifest under it, which the index needs. So each platform is pushed under its own tag, `0.1.0-linux-amd64` and `0.1.0-linux-arm64`, and those tags stay. They are immutable like `0.1.0`. `docker buildx imagetools create` then makes the index `0.1.0` from the two pushed manifests, named by digest rather than by tag. The index carries the OCI annotations GitHub reads for multi-platform images: source, description, title, version, revision, licences and vendor.

The digests are stable:

- With Docker's containerd image store, the default of current Docker Desktop, an image ID is the image's manifest digest, and a push keeps it. The platform manifest in the registry has the digest of the image that was checked. With the classic store the ID is the image's config digest, and the pushed manifest's config has it. After each push `make release` checks one or the other. Failing both, the pushed image must have the candidate's layers, creation time and labels, or the run stops. For 0.1.0, built with the containerd store, `docker push` reported each local image ID as the pushed manifest's digest.
- The index is made from those two digests and fixed annotations, with no timestamp. A later run finds it and checks that it holds exactly those two manifests.

Considered and not chosen:

- Rebuilding with `push-by-digest` at release time would publish a rebuild, not the checked image.
- A private staging package, copied into the public one by `imagetools create`, would leave a second package and copy every layer between packages.
- `crane`, `regctl`, `oras` or a local registry can push without a tag, but need another tool and a `docker save` copy of each multi-gigabyte image.

### A package's first push

GitHub makes a package private when it is first pushed, and the API does not make it public with a normal token. `make release` therefore checks anonymous access at step 6, before the tag and the release. On the first release it stops there with exit 4 and prints the package's settings page. Check that the package says it is connected to `neonjelly-co/superit-office` (the images' source label does that), change its visibility to Public, and run `make release VERSION=0.1.0` again. It finds the images and continues. Later versions are pushed into the public package.

0.1.0 went exactly this way: the first pass pushed both images and the index, found the package connected, got no anonymous pull token (HTTP 401) and stopped with exit 4. Once the package was public, the second pass found everything it had published, passed step 6 and completed ([release-0.1.0.md](evidence/release-0.1.0.md)).

Whether ghcr.io answers "not found" for a tag in a package that does not exist yet depends on the login. When the registry will not say, `make release` asks the GitHub API for the package, which needs gh's `read:packages` scope (`gh auth refresh -s read:packages`). If neither answers, it refuses.

### Dry run

`make release VERSION=0.1.0 DRY_RUN=1` runs every check above, including the read-only queries of origin, GitHub and the registry. It stages the release files, and prints each publishing command (`gh release create`, `gh release upload`, `docker tag`, `docker push`, `docker buildx imagetools create`, `git tag`, `git push`, `gh release edit`) instead of running it. It writes no journal. Exit 0 means a real run would get past every check. The real run keeps the source archive's parts the dry run staged.

### Recovery from partial publication

Every step first reads what is published and skips what is there and identical. Nothing is ever overwritten, moved or deleted: no `--clobber`, no force push, no moved tag, no deleted asset or package version. A step that finds something published that differs from the candidates stops the run with exit 3.

A run that started publishing keeps a journal, `dist/0.1.0/release/journal`. Its first line names the commit and the digest of the release manifest, and each publishing step adds a line. When the journal matches the checkout and the manifest, the next run resumes. Without a journal, any tag, release or image of the version is refused as an existing version. After `record.json` is written, the version is refused for good.

| Situation | What to do |
| --- | --- |
| The run stopped: network, a failed push, Ctrl-C | Fix the cause and run `make release VERSION=0.1.0` again from the same checkout. `DRY_RUN=1` shows what is left |
| Exit 4 at step 6: the package is private | Make it public (above) and run again |
| Exit 4 at step 10: a release file does not download | Look at the file on the release page. Run again; it repeats only the checks |
| The journal is lost (another clone, `dist/` cleaned), the candidates are the same | Run with `SIO_RESUME=1`. Everything published must still match the local candidates exactly |
| An unfinished upload on the draft | `gh release delete-asset v0.1.0 <file>` on the draft, then run again |
| The draft holds files the run does not release, or parts with other digests: parts of another cut (`SIO_SOURCE_PART_BYTES`), or a file added by hand | Run with the part size of the run that uploaded them, the default unless it was set. Otherwise delete those files from the draft, which was never public, and run again |
| Something published differs from the candidates: another image under a tag, a release for another commit, a file with another digest | Stop. Find out who published it and from what. Do not overwrite or move it. If the version cannot be completed as it is, leave it and release the next patch version |
| The release is out, then found to be broken | Never republish a version. Release the next patch version |

A draft that will not be published can be deleted by hand; it was never public. Pushed images cannot be untagged on ghcr.io, so their version number is spent.

## Later versions

0.1.1 is the first version after the first. Everything above holds with the version changed, except:

- **The package exists and is public.** `make release` no longer warns before step 1 that the package cannot be read without credentials, and step 6 passes on the first pass. The stop at a package's first push applied to 0.1.0 only. If the warning or the stop comes back, the package's visibility has changed: find out why before going on.
- **The acknowledgement is given per run.** `SIO_ACCEPT_EMULATED_WOPI=linux/amd64` must be passed again to `make manifest` and `make release` for each version whose AMD64 candidate passed only under emulation (#10).
- **Release notes.** `docs/release-notes/<version>.md`, when the released commit has it, goes into the notes after their first paragraph. A fix release says there what it fixes and which version not to use.
- **Earlier versions stay.** `dist/<earlier version>/` is the local record of a published release. `make manifest` and `make release` read only `dist/<VERSION>/`, and nothing removes the earlier one. The candidate records in `.work/` are replaced by the new builds. A published version's tag, images and release files are never changed: if it is broken, the README and its evidence say so, and the next patch version replaces it. For 0.1.0, a warning that points to 0.1.1 was also put at the top of its release notes, after 0.1.1 was out.
- **The engine.** When no engine input changed, both candidates build from the engine cache: the build log says `cached` for each platform, and the candidate record `engine=cached`.
- **The source archive** is written again for the version, `dist/<version>/source/`, with this repository at the new commit: about 4.65 GB more on the host.
- **After publication**, point the README's Running section at the new version, and record the publication in `docs/evidence/`, as for 0.1.0.

0.1.1 went this way: no warning before step 1, step 6 passed on the first pass, and the run completed in one pass. AMD64's acknowledgement was given again, its notes carry `docs/release-notes/0.1.1.md`, and both engines came from the cache ([release-0.1.1.md](evidence/release-0.1.1.md)).
