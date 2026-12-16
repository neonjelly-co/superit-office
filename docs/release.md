# First release plan

These are target interfaces and acceptance criteria for 0.1.0. The commands still need implementation.

## Local workflow

| Command | Expected result |
| --- | --- |
| `make build` | Validate locked inputs, apply patches and build a local image without publishing. |
| `make test` | Run existing WOPI communication checks against the local candidate. Surface failures. |
| `make release VERSION=0.1.0` | Explicitly publish verified artifacts and a versioned multi-platform image. Refuse an existing version. |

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

Integration checks cover WOPI communication only. They do not prove browser rendering, collaborative editing or a browser save and reopen. No browser suite, new memory benchmark, upgrade path or compatibility layer is part of 0.1.0. The existing Superit deployment budget stays at 1,024 MiB. This is a planning allocation, not a universal minimum.

## Publishing

The target is `ghcr.io/neonjelly-co/superit-office:0.1.0` with Git tag `v0.1.0`. Keep tags immutable and omit `latest`. Link the package to this repository, verify public visibility and publish the exact source and notices with the release. [GitHub's registry guide](https://docs.github.com/en/packages/working-with-a-github-packages-registry/working-with-the-container-registry) covers command-line pushes and first-publish visibility. Never commit registry credentials.

If a check fails, stop before publishing. If publication is interrupted, inspect the remote state before resuming. Never overwrite an existing version or point consumers at a partial release.
