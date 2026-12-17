# Source pair for CODE 26.04.6.2.1

16 December 2026 · Issue #3, first criterion. Locked in `sources.lock.json`.

**Online and the office core for CODE `26.04.6.2.1` are one public commit: `38e5d6ebeb1ee2ad93ee42a32942e0cc852b6262`, tag `cp-26.04.6-2` of `https://gerrit.collaboraoffice.com/online`.** Since 26.04 upstream keeps the core in the `engine/` directory of the Online repository, so the pair needs no second revision. Both halves come from the same verified tree.

## Evidence

| Claim | How it was established |
| --- | --- |
| The image was built from Online `cp-26.04.6-2` | The image label `commit.history.core` is `https://gerrit.collaboraoffice.com/plugins/gitiles/online/+log/cp-26.04.6-2` |
| …and from commit `38e5d6eb…` | `git ls-remote https://gerrit.collaboraoffice.com/online` gives `refs/tags/cp-26.04.6-2^{}` = `38e5d6ebeb1ee2ad93ee42a32942e0cc852b6262`. The running image reports `productVersionHash: 38e5d6ebeb` on `/hosting/capabilities`, and `Coolwsd version details: 26.04.6.2 - 38e5d6ebeb` at start |
| The server is version 26.04.6.2 | `configure.ac` at that commit: `AC_INIT([coolwsd], [26.04.6.2], …)`. The image reports `productVersion: 26.04.6.2` |
| The core at that commit is the image's core | `engine/configure.ac` at that commit: `AC_INIT([Collabora Office],[26.04.6.2],…)`. The image's kit reports `ProductVersion 26.04, ProductExtension .6.2` |
| The build recipe uses `engine/` of the same checkout | `docker/from-source/build.sh` at that commit clones the monorepo and runs `./autogen.sh --with-distro=CPLinux-LOKit` in `online/engine`, then builds Online against `online/engine/include` |
| Tree identity | `git rev-parse 38e5d6eb^{tree}` = `c0ade3135b1d716e10b5459c66135ca014a0152a`, which matches gitiles. Archive digest in the lock |

The inspected image was `collabora/code:26.04.6.2.1`, local `linux/arm64`, image ID `sha256:0bc5c1beb364…`, repository digest `sha256:a2f5d4e88addd46033d8440f7a13b82f7e6fe444bf8c6b5a3eadc789f0b5342b`.

## Gaps found and how they were resolved

- **The GitHub repository is not the source of record.** `github.com/CollaboraOnline/online` has tags only up to `cp-25.04.9-5`, with no 26.04 tag. Gerrit is the authoritative origin, and the lock uses it. Gerrit offers anonymous `git` over https.
- **The separate core repository does not identify this release.** `gerrit.collaboraoffice.com/core` has public tags only up to `co-26.04.2-2`. That tag is a version bump dated 6 December 2026, after Online 26.04.6 shipped. Its `distro/collabora/co-26.04` branch head still says `26.04.0.1`. It would not have been a verifiable pairing for 26.04.6. It is not needed, because the core comes from `engine/` of the Online commit.
- **The core's build ID carries no hash.** The kit reports `BuildId 6040(Build:2)`. The pairing therefore rests on the single-commit layout and the version strings, not on a core hash in the binary.

No baseline change was necessary.

## Differences from upstream's own build, by design

| Upstream CODE image | This distribution |
| --- | --- |
| `--with-branding=icon-themes/galaxy/brand_cp` (Collabora artwork in the core) | `--with-branding=superit-brand` (`branding/engine/`) |
| `--with-vendor=Collabora Productivity Limited` | `--with-vendor=Superit` |
| CODE theme and proprietary `online-branding` package applied to `browser/dist` | `--disable-branding`, then our `--with-app-branding` |
| Core `EULA.odt` and `EULA_en-US.rtf` installed | Left out of the image (see `docs/compliance-exceptions.md`) |
| Package-based (RPM) build, multiple languages | Same `CPLinux-LOKit` distro configuration, built in Ubuntu 24.04. **English (en-US) only for now**: the language list needs the `translations` repository checked out at `engine/translations`, which the Online commit does not contain and the lock does not pin. Configure says so (`--with-lang is not supported without the translations repo ... falling back to en-US`). The browser client's own translations are unaffected (46 languages in `browser/dist/l10n`). The core's UI strings and the client's names for office commands are English: the image has no core language packs, and `l10n/uno/*.json` are empty |
