# Compliance decisions and exceptions

Decisions about what the image ships, takes out or keeps despite a check, with reasons. `docs/compliance-exceptions.json` holds the machine-readable exceptions that `scripts/compliance.py` accepts. It is empty: nothing below needed one. Each entry names who decided and when. Items marked **open** wait for a person.

Automated checks passing is not a legal opinion. Commercial rollout needs legal review (see `docs/compliance.md`). Record that review here when it happens: date, reviewer, scope, outcome.

## Taken out of the image

| What | Why | Decided |
| --- | --- | --- |
| `/opt/collaboraoffice/EULA.odt`, `EULA_en-US.rtf` (from `engine/readlicense_oo/license/`) | Collabora's licence and subscription agreement for **Collabora Office**. It ties use to a Collabora subscription and excludes branding from the open licences. It is a contract for their product, not a licence notice of this distribution, and MPL-2.0 does not require shipping it. Shipping it would present their subscription terms as ours. The source archive keeps it unchanged | 2026-12-16, by the implementing agent. **Open: confirm in legal review** |
| Upstream themes `browser/branding/themes/*` and core `brand_cp` | Product marks, excluded by the trademark policy and ADR 0001. Never applied (`--disable-branding`, `--with-branding=superit-brand`). The source archive keeps them, because they are part of the upstream source | ADR 0001 |
| `user_interface.brandProductURL` default `https://www.collaboraonline.com` | A configured link to upstream's product site that overrides our branding's link. Shipped empty | 2026-12-16, by the implementing agent |
| Backstage header: Collabora Office's logo (`images/collabora-office-white.svg`) and the text `Collabora Office` | Upstream product mark in what a person sees. Replaced: `branding.css` sets the Superit mark, patch `0002` the branding's name. Found by inspecting the built image (`evidence/branding.md`); `make compliance` does not see marks among the client's default images | 2026-12-17, by the implementing agent |

## Kept, with reasons

| What | Why |
| --- | --- |
| Names "Collabora", "LibreOffice", "The Document Foundation" in licence files, `NOTICE`, `CREDITS.fodt`, source headers, executable and protocol names (`coolwsd`, `cool.html`, `/cool/`, `.uno:`) | Required attribution and technical identifiers (ADR 0001). The trademark policy allows descriptive references |
| About dialog: "built from Collabora Online and its LibreOffice-based core… not made or endorsed by…" | Attribution and the no-endorsement statement, as the trademark policy asks |
| Links (not fetches) to external sites in the client code, such as the forum and bug tracker in the Help menu, eID Easy for e-signatures, and Zotero | They are followed only when a person clicks or turns on a feature. The compliance check fails on anything the client *loads* from another host by itself. **Open: review whether the Help menu's upstream forum and issue links should point to Superit support instead; this needs a patch to `Control.Menubar.ts`** |
| Zotero integration (`zotero.enable=true`) | Inert until a user or the WOPI host supplies a Zotero API key. Then the browser calls `api.zotero.org` because the user asked for it. Part of the open-source feature set, which ADR 0001 keeps |
| AI assistant, LanguageTool, DeepL, LibreTranslate | Off unless an administrator configures an endpoint. Nothing is called by default |
| The files `images/collabora-office-white.svg` and `images/coda-collab-*.svg` in `browser/dist` | Upstream's default client images. After the backstage fix nothing a server build shows uses them: the second is for the desktop app's dialogs. Removing them would mean patching the client's build lists for no visible change |
| Translations of upstream's welcome page ("Enjoy the latest developments…", CODE's release notes, "Are you interested in contributing…") in `l10n/ui-*.json` | Generated from the client's whole message catalogue. The welcome page itself is not shipped and the client's code uses none of these strings, so they are never shown |
| The server's Content-Security-Policy allows images from `https://www.collaboraoffice.com/` (`wsd/FileServer.cpp`) | A permission, not a request: nothing shipped loads from there. Changing it needs a server patch for no visible effect |
| Calc's "Help on this error" opens `help.collaboraoffice.com`; server error messages and the admin console link `sdk.collaboraonline.com` | Links a person follows, to documentation of the software this is built from. **Open**, with the Help menu links above: point them at Superit documentation once it exists |
| The core's translations (`sources.translations`, 44 interface languages) | Upstream's feature set: CODE ships the same 44 languages from the same revision (`evidence/source-pair.md`). The repository has no licence file, and its Hosted Weblate components name no licence (the project's Online components say MPL-2.0). The strings translate the core's MPL-2.0 and LGPL-3.0-or-later sources, and Collabora distributes them in CODE and in its own release source. The source archive ships them unchanged. 2026-12-17, by the implementing agent. **Open: confirm the licence of the translations in legal review** |
| 65 spelling, hyphenation and thesaurus dictionaries, where CODE ships 36 | All come from `engine/dictionaries` of the locked commit, each with its own licence file in `share/dictionaries/dict-<lang>/`, and the source archive holds them. CODE's 36 are in the image byte for byte; the other 29 are there because this build installs the core's whole `instdir`, while upstream's packages install the dictionaries of its 44 interface languages. Removing them would be a choice of our own, not upstream's, so they stay. 2026-12-17, by the implementing agent. **Open: confirm, or trim to CODE's 36** |

## Requests the server makes by itself

Checked in the pinned source:
- **Update check.** `COOLWSD::processFetchUpdate` contacts `INFOBAR_URL` and does nothing when it is empty. It is empty unless built with `--with-infobar-url`, which this build never passes.
- **Welcome and feedback.** These are shown only when built with `--with-welcome-url` or `--with-feedback-url`. Neither is passed, so `ENABLE_WELCOME_MESSAGE=0`.
- **Help.** Hidden: `--with-help-url` is not passed, so `help_url` is empty.
- **Remote configuration, remote fonts, indirection endpoint.** Empty by default.

`make compliance` checks the shipped `coolwsd.xml` for any non-placeholder URL and the shipped browser assets for anything loaded from another host.

To repeat for each upstream update: read the diff of `coolwsd.xml.in`, `configure.ac` and `wsd/` for new outbound calls.
