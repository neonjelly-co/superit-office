# Licensing and attribution checklist

This is a release checklist. The licence for each component follows its source and applicable distribution terms. Building from source and replacing branding cannot guarantee clearance for every included file.

## Source and assets

- Record the origin, exact revision, checksum and licence of each source input, including downloaded build dependencies. Verify that redistribution is permitted for shipped libraries, fonts, dictionaries, icons, translations, styles and base image packages.
- Use MPL 2.0 for applicable original code changes. Preserve other licences and all required copyright, warranty and attribution notices. Document the rights granted for Superit artwork and separate trademark use from code licensing.
- Exclude the proprietary brand package and its artwork and theme files. Use independently supplied Superit assets. Check titles, icons, splash screens, About, welcome screens and promotions. Distinguish product branding from required attribution, technical names and historical source references.
- Record unresolved rights or unknown provenance for human review. Omit unverified assets from published artifacts.

## Evidence for each version

- [ ] Lockfile identifying the source pair, patch set, base image digests and fetched inputs.
- [ ] Matching source archives, our changes, build instructions and scripts sufficient to meet the licences of shipped components. Verify the archive contents, including browser sources. A link to a moving upstream branch is insufficient.
- [ ] Per-platform software bill of materials (SBOM) covering built components and the runtime base. Reconcile it against source inputs and third-party notices. Include items that a package scanner misses.
- [ ] Licence texts, third-party notices, source links accessible from the application and release page, checksums and a manifest tying the artifacts to the image.
- [ ] Local checks for missing evidence, unexpected proprietary inputs and trademark use in product assets. Review exceptions and record the reason. Keep required notices intact.
- [ ] Verify public access to the release materials. Obtain legal review before commercial rollout, including licensing of the browser assets and the right to redistribute the complete image.

## References

- [Mozilla Public License 2.0, especially sections 2 and 3](https://www.mozilla.org/en-US/MPL/2.0/) and [Mozilla's FAQ on browser delivery and minified code](https://www.mozilla.org/en-US/MPL/2.0/FAQ/)
- [Upstream trademark policy](https://www.collaboraonline.com/trademark-policy/) and [executable licensing overview](https://www.collaboraoffice.com/terms/collabora-online-mplv2/)
- [Upstream build options and brand package](https://github.com/CollaboraOnline/online.mirror/blob/main/docker/README)
