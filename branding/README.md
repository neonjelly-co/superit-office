# Superit branding

Everything here is original Superit material. No file here is derived from upstream artwork. Upstream themes (`browser/branding/themes`, `engine/icon-themes/galaxy/brand_cp`) are never applied: the server is configured with `--disable-branding` and the core with `--with-branding=superit-brand`.

| File | What it is | Where it shows |
| --- | --- | --- |
| `mark.svg` | The Superit mark: a rounded square in `#1F2B36` with a circle in `#3CC274` | Source for everything below |
| `online/images/superit-logo.svg` | The mark | Loading screen, header logo, About dialog |
| `online/images/favicon.svg` | The mark | Browser tab icon (patch `0001-serve-favicon-from-branding`) |
| `online/images/toolbar-bg-logo.svg` | The mark | Required by `--with-app-branding`, which copies it to `images/toolbar-bg.svg`. The default stylesheet does not use it |
| `online/branding.css` | Colours and logo placement | Server pages, loaded by coolwsd from `browser/dist` |
| `online/branding.js.in` | Product name, About dialog attribution, legal and source links | Server pages. `scripts/render-branding.sh` fills in the version and revision |
| `engine/*.svg`, `engine/intro*.png` | The mark, and the mark above a green rule | The office core's brand images. The core is headless in Online, so these do not appear in the editor. They replace upstream's `brand_cp` |
| `generate.py` | Draws `engine/intro*.png` from the mark with Pillow, with no font involved | Run it after changing the mark |

## Provenance and allowed use

- **Mark and colours.** These come from the Superit favicon, first committed to the Superit application repository in commit `16a065f` on 30 October 2026, and identical to Superit Drive's `web/public/favicon.svg`. Superit owns them.
- **Licensing.** The code in this directory is MPL-2.0 (`branding.css`, `branding.js.in`, `generate.py`). The Superit name, mark and colours are trademarks, not licensed for reuse. Someone building their own distribution from this repository must replace them. That follows the same rule upstream applies to its marks.
- **Text.** `engine/about*.svg` name "Superit Office" in the viewer's generic `sans-serif` font. They embed no font. The PNGs contain no text.
- **Open question for legal review.** Registered trademark status of the Superit name and mark has not been recorded here. Track it with the commercial rollout review (see `docs/compliance.md`).
