# The editor page of 0.1.0

18 December 2026. A defect of the released 0.1.0, how it was found, its cause, and the fix in 0.1.1. Times are UTC.

**0.1.0 must not be deployed.** No browser can open a document in it, on either platform. Its tag, images and release files stay as published: a version is never republished or moved, and the fix is the next patch version (`../release.md`, Recovery). That is 0.1.1, released the same day (`release-0.1.1.md`). 0.1.0's release notes now open with a warning to use it.

## The defect

A WOPI host embeds the editor at the `urlsrc` that discovery advertises for the file's `edit` action. In 0.1.0 that is `http(s)://<server_name>/browser/26.04.6.2/cool.html?`, and the server answers it with 404:

| Request to 0.1.0 (linux/arm64, `1f008f2e…`, as published) | Answer |
| --- | --- |
| `/browser/26.04.6.2/cool.html`, the editor URL of every `edit` action in discovery | 404, `Invalid URI request (hash)` |
| `/browser/26.04.6.2/bundle.js`, and every other script, stylesheet and icon the page names | 404 |
| `/browser/dist/cool.html`, `/browser/38e5d6ebeb/cool.html` | 200 |
| `/hosting/capabilities` | `productVersionHash` `26.04.6.2` |
| The server's start | `Coolwsd version details: 26.04.6.2 - 26.04.6.2` |

A host cannot work around it by rewriting the URL: the page served from `/browser/dist/` names its scripts and stylesheets under `/browser/26.04.6.2/`, and each of those answers 404 too. Both platforms' images were built the same way, and both have the defect. The WOPI calls themselves work: the published images pass every check `make test` had at the time.

## How it was found

In the integration review before any deployment (#9), by fetching the editor URL discovery advertised from the published image, `ghcr.io/neonjelly-co/superit-office:0.1.0` on linux/arm64. No deployment had used 0.1.0.

The checks before the release missed it. `make test` spoke the editor's websocket protocol (`/cool/ws`), which does not go through the file server, and never fetched the page. The check after publication (`release-0.1.0.md`) read discovery's `urlsrc` `…/browser/26.04.6.2/cool.html?` without fetching it. The reference image names `/browser/38e5d6ebeb/` there, and nothing compared the two.

## Cause

Line numbers are those of the locked upstream revision `38e5d6eb`; no patch of ours touches these files.

- `wsd/ClientRequestDispatcher.cpp:3483`: every editor URL in discovery is `<server>/browser/<hash>/cool.html?`, with the server's version hash. `:3626` reports the same hash as `productVersionHash`.
- `wsd/FileServer.cpp:1273-1278`: the file server maps `/browser/<hash>/` to `/browser/dist/` only when `<hash>` matches `[0-9a-f]+`. Anything else stays as it is, is not among the files it read at start, and is answered 404 at `:650-653` (`Invalid URI request (hash)`).
- `wsd/FileServer.cpp:1624`: the page names its own scripts and stylesheets under the same hash.
- `configure.ac:81-84`: the hash defaults to the version string. configure replaces it with the contents of `dist_git_hash`, or with `git log -1 --format=%h --abbrev=10`.
- `Makefile.am:529`: upstream's release source (`make dist`) writes `dist_git_hash` the same way, the commit's first ten hex digits. The reference image `collabora/code:26.04.6.2.1` was built from such a source (its log names `rpmbuild/BUILD/coolwsd-26.04.6.2/`) and reports `38e5d6ebeb`.

This build unpacks `git archive` of the locked commit, which has neither a `.git` nor `dist_git_hash`. So configure fell back to `26.04.6.2`, whose dots the file server's pattern does not match.

## The fix, in 0.1.1

The online stage of `build/Dockerfile` writes `dist_git_hash` before configure, from the locked revision (`sources.online.revision`, which `scripts/build.sh` passes as `ONLINE_REVISION`): its first ten hex digits, `38e5d6ebeb`, as upstream's `make dist` writes them and as the reference image reports them. The build stops unless the revision is 40 hex digits and configure's `config_version.h` carries the hash. Nothing depends on git, so a build from the source archive gets the same hash. That build had stopped earlier, at `git rev-parse HEAD` in `scripts/build.sh`, because `distribution/` is not a checkout; the candidate record now names no commit there instead.

The change is below the Dockerfile's engine marker, so the engine keys stay `49d1e906144043dd` (linux/arm64) and `f07dbda876c4babe` (linux/amd64), and both engines come from the cache. Only the server, client and image are built again.

### The core's build ID, left as it is

The office core has the same kind of fallback: `engine/instsetoo_native/CustomTarget_setup.mk:86` and `:143` write `buildid=` from `git log -1 --format=%H` into `program/setuprc` and `program/versionrc`, and without git it is empty (the kit reports `"BuildId": ""`, `/hosting/capabilities` an empty `productKitVersionHash`). Nothing is served under it. Filling it at the engine build would change the engine key and compile both engines again, for hours each, so it stays empty. The reference image has no commit there either: `6040(Build:2)`, a packaging build number.

One effect of the fix: each document process compares the core's build ID with the server's hash (`kit/Kit.cpp:4910-4928`). With a version string for a hash it logged, at info level, that the server was built without git. Now it logs a warning: `Kit core is from commit [] but coolwsd is from commit [38e5d6ebeb].` The reference image logs the same warning with its own build ID: `Kit core is from commit [6040(Build:2)] but coolwsd is from commit [38e5d6ebeb].` It is harmless.

## The check that would have caught it

`make test` now loads the editor page as a browser's first request does (`wopi-checks.md`):

- `productVersionHash` must be hexadecimal.
- Each editor URL discovery advertises for the Drive's kinds of file gets the access token posted to it, as the Drive's page makes the browser do. It must answer 200 with an HTML page that carries the token.
- Every script, stylesheet and icon the page names must answer 200 with its type (`javascript`, `text/css`, `image/svg+xml`), and `bundle.js` and `bundle.css`, the client's code and style, must weigh at least 1,000,000 and 100,000 bytes.

These checks do not stop the WOPI checks after them, so a run shows both. It is an HTTP check, not a browser: rendering and editing in a browser stay untested.

| When | Image | Command | Result |
| --- | --- | --- | --- |
| 14:16 | `ghcr.io/neonjelly-co/superit-office:0.1.0-linux-arm64`, `sha256:1f008f2e…`, the published linux/arm64 manifest. Native, as deployed | `IMAGE=<image> PLATFORM=linux/arm64 make test` | **fail**: `productVersionHash` `'26.04.6.2'` is not hexadecimal; `/browser/26.04.6.2/cool.html` answers HTTP 404 (`text/plain`, 136 bytes). The 15 checks `make test` had before pass |
| 14:17 | `collabora/code:26.04.6.2.1`, the reference (repository digest `sha256:a2f5d4e8…`). Native | `IMAGE=<image> PLATFORM=linux/arm64 make test` | **pass**, all 18: `38e5d6ebeb`; the page 200, `text/html`, 11,662 bytes; 6 assets, `bundle.js` 4,616,831 bytes, `bundle.css` 601,685 bytes |
| 14:33 | `superit-office:candidate-38e5d6ebeb-linux-arm64`, `sha256:a3e9c6d4…`: the fix, built as 0.1.1 at `6f86dea` before these records were written. Native, as deployed, nothing added | `PLATFORM=linux/arm64 make test` | **pass**, all 18: `38e5d6ebeb`; the page 200, `text/html`, 11,620 bytes; 7 assets, `bundle.js` 4,616,854 bytes, `bundle.css` 601,685 bytes. The engine came from the cache, and so did the engine tree the server is built against. The kit installed its seccomp filter, and logged the warning above |

The page check run on its own against 0.1.0 at `/browser/dist/cool.html?WOPISrc=…` passed the page and failed the assets: the page names them all under `/browser/26.04.6.2/`, and the five the check reports (`images/favicon.svg`, `bundle.css`, `branding.css`, `global.js`, `templates/templates.js`) each answered 404, as did `bundle.js` fetched by hand.

At the release commit `21f348b` both 0.1.1 candidates passed all 18 checks, with the page and its 7 assets served as in the run at 14:33: ARM64 as deployed, the same image `a3e9c6d4…`, and AMD64 under Rosetta with `--o:security.seccomp=false`. Both engines came from the cache. After publication the published ARM64 image passed them again, as deployed (`release-0.1.1.md`).
