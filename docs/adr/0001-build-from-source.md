# Build Superit Office from source

The official CODE image contains a separate branding package. To control the software and assets we distribute, compile both the Online server and browser client and the matching LibreOffice-based core from verified open-source revisions. Keep one distribution repository with a lockfile, small patches, original Superit assets and build scripts. Publish matching source archives for each release.

## Consequences

- Track a released pair of revisions manually. Keep the engine close to upstream and cache its build separately. This reduces the cost of branding changes. We own the work of reviewing upstream fixes, licences and changes to build inputs.
- Keep Office independent of the file host. Preserve standard WOPI discovery and file operations. A host should be able to select a different compatible suite.
- Retain the editing interface and open-source feature set. Limit changes to branding, integration and compliance. Preserve internal executable names, protocol identifiers, licence notices and required attribution.
- Serve ordinary editing assets locally. Disable automatic update requests, telemetry, promotional content and unnecessary external calls. A deployment with a reachable local file host must be usable without internet access. This requirement concerns runtime. Fetching build inputs and publishing releases require connectivity.

## Alternatives considered

Repackaging the branded image would leave uncertainty about executable and asset rights. The [upstream package build](https://github.com/CollaboraOnline/online.mirror/blob/main/docker/README) can omit the brand package but still consumes precompiled components. Maintaining two full source forks would add work each time upstream changes. Pinned sources and small patches let reviewers inspect our changes separately.
