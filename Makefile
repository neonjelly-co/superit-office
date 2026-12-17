# Superit Office distribution. `make help` lists the targets.
# Nothing here pushes, tags or publishes, except `make release`, which must be asked for by name with a VERSION.
#
#   PLATFORM=linux/amd64 (default) or linux/arm64
#   BRANDING=superit (default) or none, for the unbranded candidate
#   VERSION=x.y.z the version a candidate is built as, and the one make manifest and make release work on
#   IMAGE=<image> for make test, to check another image (the CODE baseline, for example)
#   DRY_RUN=1 for make release: every check, and the publishing commands printed instead of run
#   SIO_ACCEPT_EMULATED_WOPI=linux/amd64 for make manifest and make release: accept that platform's WOPI pass under
#   emulation with --o:security.seccomp=false (docs/release.md). Never needed for a platform checked as deployed

PLATFORM ?= linux/amd64
BRANDING ?= superit
export PLATFORM BRANDING VERSION DRY_RUN SIO_ACCEPT_EMULATED_WOPI

.PHONY: help check fetch prepare build test sources compliance candidate manifest release clean distclean

help:
	@grep -E '^[a-z-]+:.*## ' Makefile | sed 's/:.*## /\t/'

check: ## Check tools, Docker, Buildx, memory and disk (needs no registry login)
	@scripts/check-prereqs.sh

fetch: check ## Download the locked sources for PLATFORM and verify them against sources.lock.json
	@scripts/fetch.sh

prepare: fetch ## Unpack, apply patches/ and split the engine and online build contexts
	@scripts/prepare.sh

build: prepare ## Build a local candidate image for PLATFORM (engine cached in .cache/engine). Never pushes
	@scripts/build.sh

test: ## Run the WOPI checks against the local candidate (or IMAGE=...) and a Superit Drive; fails on any failure
	@scripts/test.sh

sources: ## Write the source archive, notices and SBOM for the local candidate into dist/
	@scripts/source-archive.sh

compliance: ## Check the candidate and dist/ for missing source, licences and upstream product marks
	@scripts/check-compliance.sh

candidate: build test sources compliance ## Everything a platform's release candidate needs, in order (set VERSION)

manifest: ## Tie the linux/amd64 and linux/arm64 candidates into dist/<version>/release-manifest.json. Never pushes
	@scripts/release-manifest.sh

release: ## Publish VERSION, explicit only: make release VERSION=x.y.z (DRY_RUN=1 prints what it would publish)
	@scripts/release.sh "$(VERSION)"

clean: ## Remove prepared trees, logs and test records (.work)
	rm -rf .work

distclean: clean ## Also remove downloads and the engine cache (.cache, dist). The next build takes hours again
	rm -rf .cache dist
