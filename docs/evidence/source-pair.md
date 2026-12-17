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
| Package-based (RPM) build, 44 languages | Same `CPLinux-LOKit` distro configuration, built in Ubuntu 24.04, with the same 44 languages from the same translations revision (below). Until 17 December the core was English only, because the translations were not pinned |

## The core's translations

17 December 2026. **The core's translations for CODE `26.04.6.2.1` are commit `24c6bad678fc564e96a881763e250e2f0b469843`, tag `cp-26.04.6-2` of `https://gerrit.collaboraoffice.com/translations`.** They are a repository of their own, not part of the Online commit. Locked as `sources.translations`; `make prepare` puts them at `engine/translations`.

### What the reference image ships, and what we shipped before

Compared from the images' files (`/opt/collaboraoffice`, `/usr/share/coolwsd/browser/dist/l10n`):

| | `collabora/code:26.04.6.2.1` (linux/arm64) | Unbranded candidate `sha256:ccdbb122…`, before this change |
| --- | --- | --- |
| Core interface languages (`program/resource/<lang>`, `share/registry/res/fcfg_langpack_<lang>.xcd`) | 44: `ar bg ca cs cy da de el en-GB en-US eo es eu fi fr ga gl he hr hu hy id is it ja kk ko lo lt nb nl nn oc pl pt pt-BR ro ru sk sl sq sv tr uk vi zh-CN zh-TW`, exactly the list in `engine/distro-configs/Langs.conf` | en-US only |
| Browser client's names for office commands (`l10n/uno/*.json`) | 46 files, 1.6 MB | 46 files, all empty |
| Browser client's own interface (`l10n/ui-*.json`, `help-*.json`) | 46 languages | the same 46 |
| Spelling, hyphenation and thesaurus dictionaries (`share/dictionaries`) | 36 | 65: the same 36, byte-identical, and 29 more |
| Help (`/opt/collaboraoffice/help`) | none (`--without-help` in the distro file) | none |

The dictionaries come from `engine/dictionaries` of the Online commit itself; nothing is missing there. The core's interface languages and the command names in the client need the translations.

### How upstream builds them

- The CODE distro file `CPLinux-LOKit.conf` includes `Langs.conf`: `--with-lang=` the 44 languages above.
- `engine/configure.ac` builds those languages only if `engine/translations/README` exists, and otherwise falls back to en-US with a warning. The first compile here showed that warning.
- `scripts/make-source-tarball.sh` at the locked Online commit defines upstream's release source: "the monorepo tree at that tag with the translations repository, which carries the same tag, placed at engine/translations". It refuses a tag that one of the two repositories lacks.
- The browser build (`browser/Makefile.am`) generates `l10n/uno/*.json` from `engine/translations/source/*/officecfg/registry/data/org/openoffice/Office/UI.po`.

### Pairing evidence

| Claim | How it was established |
| --- | --- |
| The translations repository has this release's tag | `git ls-remote https://gerrit.collaboraoffice.com/translations` gives `refs/tags/cp-26.04.6-2` = tag object `1e162bb3…`, `^{}` = `24c6bad678fc564e96a881763e250e2f0b469843`. Tree `709d98fa44c08073485647b9b4bd8a63d6cf6bca` |
| It was made with the Online tag, as one release | Online's tag `cp-26.04.6-2` (object `4140d595…`): tagger Andras Timar, 2026-11-18 22:42:52 +01:00. The translations tag: the same tagger, 22:48:49 +01:00, six minutes later. Both tag messages are `cp-26.04.6-2`. The tagged translations commit was committed 22:48:37, twelve seconds before its tag |
| Upstream's release source is the two at one tag | `scripts/make-source-tarball.sh` at `38e5d6eb` (above) |
| The reference image was built from exactly this revision | The image's compiled catalogs (`program/resource/<lang>/LC_MESSAGES/*.mo`, read with Python's `gettext`) compared with the `.po` files of three tags, every entry with a translation, plural forms aside (the comparison script keys them differently). Entries whose translation differs from the tag's: |

| Language | `cp-26.04.6-1` (31724bb2, 4 Nov) | **`cp-26.04.6-2`** (24c6bad6, 18 Nov) | `cp-26.04.6-3` (bf099c8b, 1 Dec) |
| --- | --- | --- | --- |
| pt-BR (25,636 entries) | 156 | **0** | 13 |
| de (26,405) | 44 | **0** | 8 |
| fr (25,970) | 0 | **0** | 90 |
| ja (23,223) | 0 | **0** | 0 |
| ar (18,760) | 0 | **0** | 0 |
| zh-TW (25,408) | 0 | **0** | 0 |

All 29 modules of each language were compared. Only `cp-26.04.6-2` matches every one; each neighbouring tag differs in at least one language. The tagged commit itself changed only pt-BR `editeng` and `filter`: against its parent, 17 of the image's pt-BR entries have no translation, against the tag none. So the image has the tagged commit, and nothing of the next tag's changes.

### Licence

The translations repository has no licence file, and its components on Hosted Weblate (`collabora-online`, the `*messages` components fed from `gerrit.collaboraoffice.com/translations`) name no licence; the project's Online components say MPL-2.0. The strings translate the core's MPL-2.0 (parts LGPL-3.0-or-later) sources, and upstream itself distributes them in CODE and in its release source. Recorded as open for legal review in `docs/compliance-exceptions.md`. The source archive ships the translations unchanged (`upstream/translations-<rev>.tar`).

### The build

`--with-distro=CPLinux-LOKit` brings the language list. The engine stage now checks that configure took the whole list from `Langs.conf` and fails if it fell back. The toolchain gained `gettext` (`msgfmt`, `msguniq`), which configure requires once languages are on. The engine key includes the translations tree. See `build-status.md` for the rebuild.

