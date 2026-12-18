# WOPI checks

Issue #4. What `make test` checks, what it does not, and the runs so far.

## What runs

`make test` (`scripts/test.sh`) fails on any failed check and exits non-zero.

1. **The Drive's own WOPI tests**, from the `superit-drive` checkout at `DRIVE_DIR`: `go test -run 'TestOfficeEditing|TestDiscovery' ./internal/server ./internal/office`. These are the existing in-process contract tests: CheckFileInfo, GetFile and PutFile with tokens; viewer, editor and removed-member access; an expired token and a token for another file; the conflict answer `1010`; the WOPI routes absent from the members' listener; discovery parsing. They use a fixed discovery and talk to no editor.
2. **The candidate against the published Drive image**, on one fresh Docker network:
   - `office`, the candidate, configured with the environment the Superit daemon gives `superit-office-1` (`aliasgroup1=http://drive:8081`, `server_name`, `DONT_GEN_SSL_CERT`, the same `extra_params`)
   - `drive`, the Drive release (`DRIVE_IMAGE`, default `ghcr.io/neonjelly-co/superit-drive:0.6.0`), with `DRIVE_WOPI_LISTEN=:8081` and `DRIVE_WOPI_ADDRESS=http://drive:8081`
   - `storage`, the Drive's stand-in WebDAV server from `test/webdav`

   `test/wopi_check.py` then:
   - reads the candidate's discovery and requires `edit` for `docx xlsx pptx odt ods odp csv`
   - requires a hexadecimal `productVersionHash` (`/hosting/capabilities`): the file server serves the editor under `/browser/<hash>/` only then (`editor-page.md`)
   - waits until the Drive has read that discovery
   - uploads a disposable blank document as a member, and opens it through the Drive's `/office` endpoint
   - checks that the WOPISrc names the private address
   - loads the editor page as a browser's first request does: posts the access token to the editor URL the Drive made from discovery, as the Drive's page makes the browser do, and to any other editor URL discovery advertises for these kinds of file. Each must answer 200 with an HTML page that carries the token. Then it fetches every script, stylesheet and icon the page names: each must answer 200 with its type, and `bundle.js` and `bundle.css` must weigh at least 1,000,000 and 100,000 bytes. A failure here does not stop the checks below; the run fails either way
   - speaks the editor's websocket protocol: load (CheckFileInfo, GetFile), type a random marker, save (PutFile)
   - downloads the file through the Drive and requires the marker in `word/document.xml`
   - checks that a member without access gets no editor token
   - checks that the Drive publishes 8080 only, never the WOPI listener

The run's record goes to `.work/test/<run>/`: `summary.json` (candidate image ID and platform, Drive digest and checkout, result), `wopi-check.json`, `discovery.xml`, and both containers' logs with `access_token` values redacted. The check never prints tokens or the header secret, and never records the editor page, which carries the token. The only document content is the generated marker.

The page checks were added for 0.1.1, after 0.1.0 had passed every other check here with an editor page that answered 404 (`editor-page.md`). Runs before 18 December 2026, 14:16, had 15 checks; a passing run now has 18.

### Options

The candidate gets the options of the deployment's Office container. The deployment no longer passes `--o:home_mode.enable=false`, and from 18 December 2026 neither does the harness: this build has no such setting (configure adds it only to builds with a welcome URL, and this one has none), so it changed nothing. The runs before that passed it.

### Selecting the local candidate

`make test` checks the last local candidate for `PLATFORM` (`.work/candidate-<platform>.env`, written by `make build`). `IMAGE=<image> make test` checks any local image. This leaves the published defaults of Drive and the Superit daemon untouched. In a Drive Compose setup, replace `image: collabora/code:26.04.6.2.1` with the candidate tag on the local machine only. Never commit a candidate tag: the switch to the published image is issue #9.

`DRIVE_DIR` must be a Drive checkout that has the Office code (`internal/office`). The runs below used `f422c39b2eda`, the commit of the baseline run. A checkout without it used to pass the unit-test step with "no tests to run"; that now fails.

### Under emulation

On Apple silicon, Docker Desktop runs an AMD64 image under Rosetta, which refuses every seccomp filter: `prctl(PR_SET_SECCOMP, SECCOMP_MODE_FILTER)` returns `EINVAL` even for a filter that allows everything (a static AMD64 probe fails, the same probe built for ARM64 succeeds). The document process (kit) locks itself down with such a filter and, as configured by default, exits when it cannot (`COKit seccomp security lockdown failed. Exiting.`). coolwsd then waits for a kit forever and never answers. `make test` fails, as it must; it now gives up after 180 s and keeps every warning and error of the candidate in `office-problems.log`.

`OFFICE_EXTRA_PARAMS=--o:security.seccomp=false make test` runs the same checks with upstream's switch that makes the failed lockdown non-fatal. The summary records the added options (`candidate.extra_params_added`) and whether the candidate ran natively or emulated (`candidate.execution`). Such a run checks the WOPI behaviour of the build, not the kit's syscall filter. An AMD64 image passes as deployed only on an AMD64 host; that run is still due (#10). `make manifest` records such a run as `pass-with-override`, never as a pass as deployed, and accepts it only under the conditions in [release.md](../release.md#wopi-checks-under-emulation).

### As deployed on ARM64

The ARM64 run is the one check as deployed: native, `security.seccomp` at its default, no `OFFICE_EXTRA_PARAMS`. What its record (`.work/test/sio-test-1797499508-58382`) shows:

- Each kit installed its syscall filter (`Install seccomp filter successfully.`, `common/Seccomp.cpp:271`) and dropped its capabilities to none before loading the document. The 15 checks passed with that lockdown in force.
- coolwsd could not build jails with a user namespace and bind mounts: under Docker's default seccomp profile, without `CAP_SYS_ADMIN`, `unshare` fails with `EPERM` and `coolmount` cannot run. It logs this as errors and builds the jails with the `coolforkit-caps` helper instead, by copying. Every run here logs the same, the unbranded AMD64 candidate's included, so it comes from how `make test` runs the container, not from the image. Production should check its own container options (the error names upstream's `cool-seccomp-profile.json`).

## Coverage gaps (reported, not filled, as #4 asks)

- **No browser.** Rendering, the interface, collaborative editing between two people, and a browser save and reopen are not tested. The websocket client stands in for the browser's protocol only. The page checks fetch the editor page and the scripts, stylesheets and icon it names over HTTP, and check status, type and size. That is an HTTP check, not a browser suite: nothing runs the page's scripts, so whether the editor renders and edits in a browser stays untested, as do the requests the client makes once its scripts run (translations, images, fonts).
- **TLS termination differs.** Production runs `ssl.termination=true` behind Caddy with an `https` `server_name`. The check runs plain http. The WOPI calls themselves are identical.
- **Only `.docx` is round-tripped.** The other six kinds are checked through discovery only.
- **Conflict handling against a real editor** (`1010` when the storage changed meanwhile) is covered only by the Drive's in-process test, not with the candidate.
- **Isolation of the callback network** is checked as "not published to the host". The network is an ordinary Compose-style network, not `--internal`, as in production.
- **The kit's seccomp lockdown** is not exercised for AMD64 on Apple silicon (see "Under emulation"). The AMD64 candidate has passed only with it made non-fatal.
- **Open: AMD64 as deployed (#10).** Maintainer decision of 17 December 2026: for 0.1.0, the AMD64 WOPI evidence taken under emulation with `--o:security.seccomp=false` is accepted (`SIO_ACCEPT_EMULATED_WOPI=linux/amd64`). The check as deployed is deferred to the first Superit-hosted AMD64 machine: `make test PLATFORM=linux/amd64` there, against the published image, with no `OFFICE_EXTRA_PARAMS`. The 0.1.0 and 0.1.1 release manifests record AMD64 as `pass-with-override` (`as_deployed: false`), each accepted by `SIO_ACCEPT_EMULATED_WOPI=linux/amd64` given for that version's run, and both versions' release notes say it has not been checked as deployed. ARM64 gets no such acceptance: it must pass as deployed.
- **WOPI proof keys.** The image ships no proof key (the runtime stage removes it, as upstream's Alpine image does), so discovery has no `proof-key` and the candidate signs no requests. The passing run shows the Drive does not require proofs; whether it should is not checked here.

## Runs

| When (UTC) | Candidate | Platform | Host | Command | Result |
| --- | --- | --- | --- | --- | --- |
| 2026-12-16 15:06 | `collabora/code:26.04.6.2.1`, image `sha256:0bc5c1beb364…` (the baseline, not a candidate) | linux/arm64, native | `ghcr.io/neonjelly-co/superit-drive@sha256:63ddf0bc00ad…`; Drive checkout `f422c39b2eda` for its unit tests | `IMAGE=collabora/code:26.04.6.2.1 PLATFORM=linux/arm64 make test` | **pass**, all 15 checks |
| 2026-12-16 15:07 | `superit-drive-test-webdav` (deliberately not an editor) | linux/arm64 | same | `IMAGE=superit-drive-test-webdav PLATFORM=linux/arm64 scripts/test.sh` | **fail**, exit 1 (shows that failures propagate) |
| 2026-12-17 06:39 | `superit-office:unbranded-38e5d6ebeb-linux-amd64`, image `sha256:ccdbb122e131…` (unbranded, built from source, `build-status.md`) | linux/amd64, under Rosetta | same Drive image; Drive checkout `f422c39b2eda` | `DRIVE_DIR=<drive checkout> make test` | **fail**, exit 2: the Drive's unit tests and the listener check pass, the candidate never answers discovery because every kit exits on the seccomp lockdown (emulation, see above). Took 3 min 11 s |
| 2026-12-17 06:42 | same image | linux/amd64, under Rosetta | same | `DRIVE_DIR=<drive checkout> OFFICE_EXTRA_PARAMS=--o:security.seccomp=false make test` | **pass**, all 15 checks: discovery offers `edit` for all seven kinds, CheckFileInfo, GetFile, PutFile; the Drive reads back 5461 bytes with the marker; the outsider gets 404; WOPI listener not published. Took 17 s |
| 2026-12-17 08:21 | `superit-office:candidate-38e5d6ebeb-linux-amd64`, image `sha256:8bd33fc5fd2c…` (branded, 44 languages, before the backstage fix) | linux/amd64, under Rosetta | same Drive image; Drive checkout `f422c39b2eda` | `DRIVE_DIR=<drive checkout> OFFICE_EXTRA_PARAMS=--o:security.seccomp=false make test VERSION=0.1.0` | **pass**, all 15 checks; reads back 5462 bytes |
| 2026-12-17 09:25 | `superit-office:candidate-38e5d6ebeb-linux-arm64`, image `sha256:1f008f2e5808…` (branded, with the backstage fix) | linux/arm64, **native, as deployed** | same | `DRIVE_DIR=<drive checkout> make test PLATFORM=linux/arm64 VERSION=0.1.0` | **pass**, all 15 checks, nothing added to the deployment's options; reads back 5465 bytes |
| 2026-12-18 09:22 | `superit-office:candidate-38e5d6ebeb-linux-amd64`, image `sha256:d82a06dfb8fd…` (branded, with the backstage fix) | linux/amd64, under Rosetta | same | `DRIVE_DIR=<drive checkout> OFFICE_EXTRA_PARAMS=--o:security.seccomp=false make test VERSION=0.1.0` | **pass**, all 15 checks; reads back 5463 bytes |
| 2026-12-18 13:01 | the same image, built again at the release commit `c405cf4` (`release-0.1.0.md`) | linux/amd64, under Rosetta | same | `OFFICE_EXTRA_PARAMS=--o:security.seccomp=false`, for the release | **pass**, all 15 checks; reads back 5461 bytes. Released as `pass-with-override` |
| 2026-12-18 13:07 | `superit-office:candidate-38e5d6ebeb-linux-arm64`, image `sha256:1f008f2e5808…`, built again at `c405cf4` | linux/arm64, **native, as deployed** | same | nothing added, for the release | **pass**, all 15 checks; reads back 5465 bytes. Released as a pass as deployed |
| 2026-12-18 14:16 | `ghcr.io/neonjelly-co/superit-office:0.1.0-linux-arm64`, image `sha256:1f008f2e5808…`, the published 0.1.0 (`editor-page.md`) | linux/arm64, **native, as deployed** | same | `IMAGE=<image> PLATFORM=linux/arm64 DRIVE_DIR=<drive checkout> make test`, with the page checks | **fail**, exit 1: `productVersionHash` `26.04.6.2` is not hexadecimal, and the editor page `/browser/26.04.6.2/cool.html` answers 404. The 15 checks `make test` had before pass |
| 2026-12-18 14:17 | `collabora/code:26.04.6.2.1` (the baseline), recorded as image `sha256:a2f5d4e88add…`, its repository digest, by today's containerd image store | linux/arm64, native | same | `IMAGE=collabora/code:26.04.6.2.1 PLATFORM=linux/arm64 make test`, with the page checks | **pass**, all 18 checks: hash `38e5d6ebeb`, the page and its 6 assets served |
| 2026-12-18 14:33 | `superit-office:candidate-38e5d6ebeb-linux-arm64`, image `sha256:a3e9c6d45da0…`: the editor page fix, built as 0.1.1 at `6f86dea` | linux/arm64, **native, as deployed** | same | `DRIVE_DIR=<drive checkout> make test PLATFORM=linux/arm64` | **pass**, all 18 checks, nothing added: hash `38e5d6ebeb`, the page and its 7 assets served; reads back 5464 bytes |
| 2026-12-18 14:47 | `superit-office:candidate-38e5d6ebeb-linux-amd64`, image `sha256:fc83244cb2fa…`, built as 0.1.1 at the release commit `21f348b` (`release-0.1.1.md`) | linux/amd64, under Rosetta | same | `OFFICE_EXTRA_PARAMS=--o:security.seccomp=false`, for the release | **pass**, all 18 checks: hash `38e5d6ebeb`, the page and its 7 assets served; reads back 5463 bytes. Released as `pass-with-override` |
| 2026-12-18 14:52 | `superit-office:candidate-38e5d6ebeb-linux-arm64`, image `sha256:a3e9c6d45da0…`, built again at `21f348b`: the image of 14:33 | linux/arm64, **native, as deployed** | same | nothing added, for the release | **pass**, all 18 checks: the page and its 7 assets served; reads back 5464 bytes. Released as a pass as deployed |
| 2026-12-18 15:11 | `ghcr.io/neonjelly-co/superit-office:0.1.1`, the published index, recorded as image `sha256:f29c3d689d2e…`; its linux/arm64 image ran (`release-0.1.1.md`) | linux/arm64, **native, as deployed** | same | `IMAGE=ghcr.io/neonjelly-co/superit-office:0.1.1`, nothing added, after publication | **pass**, all 18 checks: hash `38e5d6ebeb`, the page and its 7 assets served; reads back 5462 bytes |

The baseline run proves the harness and the host contract before any change to the product. The unbranded candidate has to pass the same command before branding is accepted (#4), and the branded one again afterwards (#5).
