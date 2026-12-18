# Branding and external requests of the built candidate

17 December 2026 · Issue #5. What the branded AMD64 candidate shows and which hosts it names, read from the built image's files, not from the sources. No browser was used: the client's code and pages were read as shipped.

Inspected: `superit-office:candidate-38e5d6ebeb-linux-amd64`, `sha256:8bd33fc5fd2c…`, built from commit `2c76a02` with the translations change. `/usr/share/coolwsd`, `/etc/coolwsd` and `/usr/bin/coolwsd` were exported with `docker create` and `docker export`. The inspection found one upstream mark that `make compliance` does not see (the backstage, below). It is fixed in commit `77277d8`, and the rebuilt image was inspected again (end of this file).

## What a person sees

| Surface | In the built image | Criterion |
| --- | --- | --- |
| Application title | With a document open, the tab reads `<document> - Superit Office Writer` (Calc, Impress, Draw): `Map.WOPI.js` builds it from `brandProductName`, which `branding.js` sets to `Superit Office`. Before the document loads, the page's own title is upstream's generic `Online Editor` (`cool.html`). Discovery and `/hosting/capabilities` report `Superit Office 26.04.6.2` | Met. The generic loading title is not a product mark and stays |
| Favicon | `cool.html` links `images/favicon.svg` (patch `0001`), byte-identical to `branding/online/images/favicon.svg`, the Superit mark | Met |
| Loading screen | `branding.css` puts `images/superit-logo.svg` in the spinner and colours the progress bar `#3CC274`; the progress text names `brandProductName` | Met |
| Header logo | `branding.css` sets `images/superit-logo.svg`; `branding.js` sets its tooltip to `Superit Office` and its link to the local legal page | Met |
| About dialog | `cool.html` carries upstream's placeholder heading `Collabora Online`; the client replaces it with `brandProductName` when the dialog is built (`Control.AboutDialog.ts`). `branding.css` sets the logo and the name's colour `#1F2B36`. `branding.js` adds the attribution, the no-endorsement statement, and links to the licences and notices (local), the source of this version and the upstream revision | Met |
| Backstage (the full-page File view) | **Showed upstream's mark.** Its header had `images/collabora-office-white.svg` (Collabora Office's logo) and the literal text `Collabora Office` (`browser/src/control/backstage/Sidebar.tsx`). Now `branding.css` sets the Superit mark, as upstream's own brand themes set theirs, and patch `0002` takes the text from `brandProductName` | Met after the fix |
| Legal page `legal/index.html` | Served by the editor itself. Links: the complete source of this version (`github.com/neonjelly-co/superit-office/releases/tag/v0.1.0`, which exists once 0.1.0 is published), the upstream revision `38e5d6eb` on upstream's gerrit, `NOTICE.txt`, `COPYING.txt`, `MPL-2.0.txt`, the client's `THIRDPARTYLICENSES.txt` and the core's `core-LICENSE.html`, all local | Met |

Images whose names suggest an upstream mark: `images/collabora-office-white.svg` (the backstage logo above; it stays in the image, no longer referenced by what is shown) and `images/coda-collab-*.svg`, illustrations of collaborative editing in the desktop app's dialogs (`_showCollabJoinDialog`), which a server build never opens. No other shipped SVG contains the Collabora Office logo's outline.

## Welcome, feedback, update and promotional features

| Feature | State in the image |
| --- | --- |
| Welcome screen | Off: `welcome.enable` is `false` in `coolwsd.xml`, and the build has no welcome URL (`ENABLE_WELCOME_MESSAGE=0`). `welcome.css` ships, unused |
| Feedback prompt | Off: the client adds its feedback handler only when `feedbackUrl` is set, and the build's `FEEDBACK_URL` is empty |
| Update notification | The server fetches nothing: `processFetchUpdate` returns at once when `INFOBAR_URL` is empty, and it is (checked in the compiled `coolwsd`: no such URL in the binary). `fetch_update_check` (10 hours) and `allow_update_popup` (true) are upstream's defaults and stay; without version data the popup never appears |
| Product and FAQ links | `branding.js` sets `brandProductFAQURL` to empty, so the client's fallback to `www.collaboraoffice.org/post/faq/` is not used; `brandProductURL` is the local legal page, and `coolwsd.xml`'s `brandProductURL` ships empty |
| Telemetry | None found in the server binary or the client |

## Hosts named in the shipped client and server

Every `http(s)://` host in the served text files (`browser/dist`, 2,517 files) and in `/usr/bin/coolwsd`, sorted by what it is for:

| Kind | Hosts | Reached when |
| --- | --- | --- |
| XML namespaces, schema identifiers, licence texts | `www.w3.org`, `www.oasis-open.org`, `purl.org`, `creativecommons.org`, `www.inkscape.org`, `sodipodi.sourceforge.net`, `raw.githubusercontent.com` (the CSL citation schema's identifier), and the many project sites in `legal/core-LICENSE.html` | Never: identifiers and text |
| Help and documentation links | `help.collaboraoffice.com` (Calc's "Help on this error"), `sdk.collaboraonline.com` (in server error messages and the admin console), `wiki.documentfoundation.org` | When a person clicks |
| Features off by default | `api.zotero.org`, `www.zotero.org` (Zotero), `api.openai.com`, `api.groq.com`, `api.together.xyz`, `api.mistral.ai` (AI provider presets in the admin console) | Only after a user or administrator configures them |
| Library code | `twitter.com`, `www.facebook.com`, `instagram.com` (a link library's hashtag formats), `soundcloud.com`, `jquery*`, `hammerjs.github.io` | Never by default: patterns and comments |
| Our own | `github.com/neonjelly-co/superit-office` (source and info URL) | When a person clicks |
| Upstream product site in translations | `www.collaboraonline.com`, `www.collaboraonline.org`, `www.collaboraoffice.org`, `collaboraoffice.github.io` inside `l10n/ui-*.json` strings | Mostly never: the strings that promote CODE ("Enjoy the latest developments…", "Are you interested in contributing…", CODE's release notes) belong to upstream's welcome page, `browser/welcome/welcome.html`, which the image does not ship (no `welcome/` in `browser/dist`; the client's code contains none of them). The rest is the connection error's pointer to the proxy documentation, shown to a person when the connection fails |

The server's Content-Security-Policy allows images from `https://www.collaboraoffice.com/` (`FileServer.cpp`). That is a permission, not a request: nothing shipped loads from there. Left as upstream has it.

`make compliance` passed all 13 checks on this image before the fix: no upstream brand or theme file by hash, nothing loaded from another host by the shipped HTML and CSS, no external URL configured in `coolwsd.xml`. The backstage logo escaped it because it is one of the client's own default images, which the hash check exempts so as not to flag icons that themes merely repeat. `make compliance` now checks for this case: a stylesheet or page that shows one of upstream's logos among the client's own images (`UPSTREAM_LOGOS` in `scripts/compliance.py`, so far `collabora-office-white.svg`) fails unless `branding.css` replaces it for the same selector. On the image above it fails (`backstage.css` and `bundle.css`, `.backstage-header-title::before`); with the fixed `branding.css` it passes; the bad fixture of `test/compliance/run.sh` fails it.

## WOPI checks repeated

`DRIVE_DIR=<drive checkout> OFFICE_EXTRA_PARAMS=--o:security.seccomp=false make test VERSION=0.1.0` against `sha256:8bd33fc5…`: pass, 15 of 15, under Rosetta with the accepted emulation override (`wopi-checks.md`). Record `.work/test/sio-test-1797495670-78159`.

## After the fix

Patch `0002` and the `branding.css` rule are in both platforms' images: `superit-office:candidate-38e5d6ebeb-linux-amd64` `sha256:d82a06dfb8fd5ba9c69ae16fa69f56c305cbd94e65e1690bfd6fb67851270f2a` and `superit-office:candidate-38e5d6ebeb-linux-arm64` `sha256:1f008f2e5808e7b554ba02dc7c410571c1f89c67c6caf9b631dd2e42c0d94673`. Their served `cool.html`, `bundle.js`, `branding.js` and `branding.css` are byte-identical across the two.

- The backstage header now renders `window.brandProductName || "Collabora Office"`, so `Superit Office`, with the Superit mark from `branding.css`.
- `make compliance`'s new logo check passes on both, as do the hash, branding, external-load and configuration checks.
- The client's names for office commands are translated again (`l10n/uno`, 1.6 MB, the size of CODE's).
- WOPI checks repeated on both (`wopi-checks.md`): AMD64 `d82a06df…` passes all 15 with the accepted emulation override; ARM64 `1f008f2e…` passes all 15 as deployed.

