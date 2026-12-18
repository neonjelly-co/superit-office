# syntax=docker/dockerfile:1
# Superit Office: the office core (engine), the Online server and the browser client, compiled from the sources in
# sources.lock.json. scripts/build.sh drives it; it is not meant to be built by hand.
#
#   target engine-artifact  the compiled engine and what the server build needs from it, exported to
#                           .cache/engine/<key> and reused until an engine input changes
#   target runtime          the image: engine + server + client, no compiler, no build inputs
#
# Named build contexts (passed by scripts/build.sh):
#   engine-src   .work/tree/engine      online-src   .work/tree/online
#   engine       .cache/engine/<key>    branding     branding/ (or an empty directory for the unbranded candidate)
#   node         the verified Node.js tarball directory
#
# This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
# If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.

# Must equal base_images.ubuntu in sources.lock.json (make check compares them); scripts/build.sh passes it as well.
ARG UBUNTU_IMAGE=ubuntu:24.04@sha256:b70dd3c4c01054b2d52f59986b17a9b070612a0a8eee1bc8a8dde885bd120e18

# ---- toolchain: compilers and libraries for both the engine and the server ----------------------------------------
FROM ${UBUNTU_IMAGE} AS toolchain
ARG APT_SNAPSHOT
ARG NODE_TARBALL
ARG NODE_SHA256
ENV DEBIAN_FRONTEND=noninteractive LANG=C.UTF-8
# amd64 resolves every package from the dated snapshot: the sources point at it and nowhere else, so a snapshot that
# cannot be read stops the build. (`apt-get update --snapshot` did not do this: it read the snapshot's InRelease but
# took the package lists from the live archive, and without CA certificates it skipped the snapshot silently.) The
# base image has no CA certificates, so TLS peer verification is off for this one host. That leaves integrity where
# Ubuntu's default plain-http sources keep it: apt checks InRelease against the archive keyring (Signed-By) and every
# list and package against InRelease. ports.ubuntu.com (arm64) has no snapshot: the patterns do not match there, apt
# uses the live archive and the SBOM records what was installed.
RUN snapshot="https://snapshot.ubuntu.com/ubuntu/${APT_SNAPSHOT}/" \
 && sed -i -e "s|http://archive.ubuntu.com/ubuntu/|$snapshot|" -e "s|http://security.ubuntu.com/ubuntu/|$snapshot|" \
      /etc/apt/sources.list.d/ubuntu.sources \
 && apt="apt-get -o Acquire::https::snapshot.ubuntu.com::Verify-Peer=false" \
 && $apt update \
 && $apt install -y --no-install-recommends \
      build-essential autoconf automake libtool pkg-config m4 gperf nasm flex bison \
      git ca-certificates curl wget zip unzip rsync xz-utils file ccache \
      python3 python3-dev python3-lxml python3-polib python3-setuptools gettext \
      libxslt1-dev xsltproc libxml2-utils \
      libx11-dev libxrender-dev libxext-dev libxrandr-dev libxinerama-dev libxt-dev libsm-dev libice-dev \
      libfontconfig-dev libfreetype-dev libpng-dev zlib1g-dev uuid-dev libnss3-dev libkrb5-dev \
      libssl-dev libzstd-dev libcap-dev libcap2-bin libpam0g-dev libcppunit-dev \
      meson ninja-build cmake \
 && rm -rf /var/lib/apt/lists/*
COPY --from=node ${NODE_TARBALL} /tmp/node.tar.xz
RUN echo "${NODE_SHA256}  /tmp/node.tar.xz" | sha256sum -c - \
 && tar -xJf /tmp/node.tar.xz -C /usr/local --strip-components=1 --exclude CHANGELOG.md --exclude README.md \
 && rm /tmp/node.tar.xz && node --version && npm --version
# The engine refuses to build as root.
RUN useradd --create-home --uid 1500 builder && mkdir -p /build && chown builder: /build

# ---- engine: the office core, built once per engine input -------------------------------------------------------
FROM toolchain AS engine-configured
USER builder
WORKDIR /build/engine
COPY --from=engine-src --chown=builder . /build/engine
# Upstream's own configuration for its server builds (docker/from-source/build.sh): the CPLinux-LOKit distro file,
# no packaging, no symbols. The later options override the distro file: our own core images instead of
# icon-themes/galaxy/brand_cp, and our vendor name.
# The distro file includes upstream's language list (distro-configs/Langs.conf). configure builds it only with the
# translations at engine/translations (scripts/prepare.sh puts them there) and otherwise falls back to English with a
# warning, so the configured list is checked against Langs.conf.
RUN ./autogen.sh --with-distro=CPLinux-LOKit --disable-epm --without-package-format --disable-symbols \
      --with-branding=superit-brand --with-vendor=Superit \
      --with-external-tar=/build/external \
 && want="$(sed -n 's/^--with-lang=//p' distro-configs/Langs.conf | tr ' ' '\n' | LC_ALL=C sort | xargs)" \
 && got="$(sed -n 's/^WITH_LANG=//p' config_host_lang.mk | tr ' ' '\n' | LC_ALL=C sort | xargs)" \
 && echo "languages: $got" \
 && test -n "$want" && test "$want" = "$got"
# Downloads every tarball the configuration needs, each checked against download.lst.
RUN make fetch

FROM engine-configured AS engine
ARG TARGETARCH
# The compile takes hours, in two steps so that a failure in the second does not repeat the first: the third-party
# libraries (the external module, slow to configure under emulation), then everything else. ccache keeps what both
# compiled in a BuildKit cache mount, outside every layer, so a step that fails or is interrupted loses only the files
# it was compiling: the next attempt runs the same step on the same tree and takes each object it already compiled
# from the cache. ccache keys an object by the compiler, its arguments and every input file, so a hit is the object
# the compiler would produce; the cache changes no output and is not an input of the engine key. One cache per
# architecture. Neither step has network: everything they use was fetched and checked above.
# SIO_JOBS sets the engine's own PARALLELISM. `make -jN` on the top-level Makefile would not: it starts gbuild with
# -j$(PARALLELISM), which configure sets to every CPU.
ENV CCACHE_DIR=/home/builder/.cache/ccache CCACHE_MAXSIZE=30G
ARG SIO_JOBS
RUN --network=none \
    --mount=type=cache,id=superit-office-engine-ccache-${TARGETARCH},target=/home/builder/.cache/ccache,uid=1500,gid=1500,sharing=locked \
    ccache --zero-stats >/dev/null \
 && make PARALLELISM="${SIO_JOBS:-$(nproc)}" external.allbuild \
 && ccache --show-stats
RUN --network=none \
    --mount=type=cache,id=superit-office-engine-ccache-${TARGETARCH},target=/home/builder/.cache/ccache,uid=1500,gid=1500,sharing=locked \
    ccache --zero-stats >/dev/null \
 && make PARALLELISM="${SIO_JOBS:-$(nproc)}" build \
 && ccache --show-stats
# The artifact: the engine build tree as online's build uses it (below), the third-party tarballs this build used
# (externals/, listed with their digests in externals.sha256) for the source archive, and the engine's version and
# configuration. fetch.log is the download log, not a source.
RUN mkdir -p /build/out/externals \
 && find /build/external -maxdepth 1 -type f ! -name '*.part' ! -name fetch.log -exec cp {} /build/out/externals/ \; \
 && (cd /build/out/externals && find . -type f -printf '%f\n' | LC_ALL=C sort | xargs -r sha256sum) \
      > /build/out/externals.sha256 \
 && grep -m1 '^AC_INIT' configure.ac > /build/out/engine-version \
 && cp config_host.mk /build/out/config_host.mk
# Online builds its server with the engine's gbuild, against this build tree: its configuration, solenv, headers, the
# third-party libraries in workdir and the installation in instdir. The object and dependency files only serve an
# incremental rebuild of the engine itself, and stay out. The tree goes into the artifact as one tar file: the artifact
# is exported to the host and sent back as a build context, and the host's disk may be case-insensitive (macOS), where
# workdir/UnpackedTarball/python3/python and python3/Python/ cannot both exist. A tar keeps names, modes, links and
# times exactly, and moves as one file instead of about 250,000.
RUN tar -C /build/engine -cf /build/out/tree.tar \
      --exclude=./workdir/CObject --exclude=./workdir/CxxObject --exclude=./workdir/GenCObject \
      --exclude=./workdir/GenCxxObject --exclude=./workdir/Dep . \
 && ls -l /build/out/tree.tar

FROM scratch AS engine-artifact
COPY --from=engine /build/out /

# ---- end of engine inputs ----
# Everything above this line feeds the engine cache key (scripts/prepare.sh). Change below it freely.

# ---- online: the server and the browser client ----------------------------------------------------------------
FROM toolchain AS online
ARG SIO_JOBS
ARG ONLINE_CONFIGURE
USER builder
# The engine build tree, unpacked where the engine was built (/build/engine) and writable: online's gbuild part reads
# the engine's configuration and solenv from it and writes its own static libraries into its workdir.
RUN --mount=type=bind,from=engine,source=tree.tar,target=/tmp/engine-tree.tar \
    mkdir -p /build/engine && tar -C /build/engine -xf /tmp/engine-tree.tar
COPY --from=online-src --chown=builder . /build/online
COPY --from=branding --chown=builder . /build/branding
WORKDIR /build/online
# Upstream's layout has the engine at online/engine. The browser build reads the engine's UI command descriptions and
# languages from there to generate src/unocommands.js and its l10n maps, which the release tree does not ship; without
# the engine there it skips them. The engine stays where it was built, because its configuration names that path.
RUN ln -s /build/engine /build/online/engine
# The server's version hash. The browser client is served under /browser/<hash>/ and discovery's editor URLs name it,
# but the file server maps only a hexadecimal <hash> to browser/dist (wsd/FileServer.cpp, getRequestPathname) and
# answers anything else with 404. configure takes the hash from dist_git_hash, which upstream's release source carries
# (Makefile.am, dist-hook: `git log -1 --format=%h --abbrev=10`), or from git, and with neither falls back to the
# version string, 26.04.6.2. This tree is a git archive without either, so in 0.1.0 every editor URL answered 404
# (docs/evidence/editor-page.md). dist_git_hash is written here from the locked revision, which scripts/build.sh passes
# from sources.lock.json: the commit's first ten hex digits, as the reference image reports them, with or without a
# git checkout (a build from the source archive has none). Declared here, not with the stage's other arguments: every
# step after an ARG is built again when its value changes, and the engine tree above must stay cached.
ARG ONLINE_REVISION
RUN echo "$ONLINE_REVISION" | grep -Eqx '[0-9a-f]{40}' \
 && printf '%.10s\n' "$ONLINE_REVISION" >dist_git_hash
# --disable-branding keeps upstream's CODE and Collabora Online themes out of browser/dist. ONLINE_CONFIGURE adds the
# Superit identity (see scripts/build.sh); for the unbranded candidate it is empty. The build stops unless configure
# took the hash above.
RUN ./autogen.sh \
 && eval ./configure --prefix=/usr --sysconfdir=/etc --localstatedir=/var \
      --disable-tests --disable-werror --disable-branding \
      --with-lo-builddir=/build/engine --with-lokit-path=/build/engine/include --with-lo-path=/opt/collaboraoffice \
      ${ONLINE_CONFIGURE} \
 && grep -Fqx "#define COOLWSD_VERSION_HASH \"$(cat dist_git_hash)\"" config_version.h \
 && echo "version hash: $(cat dist_git_hash)"
RUN make -j"${SIO_JOBS:-$(nproc)}"
COPY --chown=builder licenses/ /build/licenses/
# The legal page and the licence texts it links to are served by this server under /browser/<version>/legal/, so they
# stay reachable without internet access. The same files go to /usr/share/doc/superit-office.
# The core installs Collabora's commercial subscription agreement (readlicense_oo/license/EULA*). It is a contract for
# Collabora Office, not a licence notice of this distribution, so the image leaves it out; the source archive keeps it.
# Recorded for legal review in docs/compliance-exceptions.md.
RUN make install DESTDIR=/build/instdir \
 && mkdir -p /build/instdir/opt && cp -a /build/engine/instdir /build/instdir/opt/collaboraoffice \
 && legal=/build/instdir/usr/share/coolwsd/browser/dist/legal doc=/build/instdir/usr/share/doc/superit-office \
 && mkdir -p "$legal" "$doc" \
 && cp /build/licenses/MPL-2.0.txt "$legal/MPL-2.0.txt" \
 && cp /build/licenses/NOTICE.md "$legal/NOTICE.txt" \
 && cp /build/online/COPYING "$legal/COPYING.txt" \
 && cp /build/online/THIRDPARTYLICENSES "$legal/THIRDPARTYLICENSES.txt" \
 && cp /build/online/THIRDPARTYLICENSES "$doc/THIRDPARTYLICENSES" \
 && cp /build/engine/instdir/LICENSE.html "$legal/core-LICENSE.html" \
 && rm -f /build/instdir/opt/collaboraoffice/EULA.odt /build/instdir/opt/collaboraoffice/EULA_en-US.rtf \
 && if [ -f /build/branding/legal/index.html ]; then cp /build/branding/legal/index.html "$legal/index.html"; fi
# configure writes upstream's product site as the default user_interface.brandProductURL, which the client prefers to
# the branding's own link. Ship it empty. Fail if upstream changed the line, so this gets reviewed, or if any other
# setting names an upstream site. (The file's opening comment links upstream's configuration documentation; a
# comment configures nothing, and make compliance checks values the same way.)
RUN conf=/build/instdir/etc/coolwsd/coolwsd.xml \
 && test "$(grep -c '>https://www.collaboraonline.com</brandProductURL>' "$conf")" = 1 \
 && sed -i 's|>https://www.collaboraonline.com</brandProductURL>|></brandProductURL>|' "$conf" \
 && ! grep -E '>[[:space:]]*https?://[^<]*collabora[^<]*</' "$conf"

# ---- runtime: what ships ---------------------------------------------------------------------------------------
FROM ${UBUNTU_IMAGE} AS runtime
ARG APT_SNAPSHOT
ARG VERSION=0.0.0-candidate
ARG ONLINE_REVISION
ARG SOURCE_URL=https://github.com/neonjelly-co/superit-office
ENV DEBIAN_FRONTEND=noninteractive LC_CTYPE=C.UTF-8
# Upstream's runtime list (docker/from-source/Ubuntu), minus nano and openssh-client, which the editor does not use.
# Installed from the snapshot as in the toolchain stage. The image keeps Ubuntu's own sources, so apt inside it sees
# the live archive, as in the base image.
RUN cp /etc/apt/sources.list.d/ubuntu.sources /tmp/ubuntu.sources \
 && snapshot="https://snapshot.ubuntu.com/ubuntu/${APT_SNAPSHOT}/" \
 && sed -i -e "s|http://archive.ubuntu.com/ubuntu/|$snapshot|" -e "s|http://security.ubuntu.com/ubuntu/|$snapshot|" \
      /etc/apt/sources.list.d/ubuntu.sources \
 && apt="apt-get -o Acquire::https::snapshot.ubuntu.com::Verify-Peer=false" \
 && $apt update \
 && $apt install -y --no-install-recommends \
      libpng16-16t64 fontconfig adduser cpio tzdata findutils libcap2-bin openssl ca-certificates \
      libxcb-shm0 libxcb-render0 libxrender1 libxext6 \
      fonts-wqy-zenhei fonts-wqy-microhei fonts-droid-fallback fonts-noto-cjk \
 && mv /tmp/ubuntu.sources /etc/apt/sources.list.d/ubuntu.sources \
 && rm -rf /var/lib/apt/lists/*
COPY --from=online /build/instdir /
COPY licenses/ /usr/share/doc/superit-office/
# Set up as upstream's package post-install script does.
RUN setcap cap_fowner,cap_chown,cap_sys_chroot=ep /usr/bin/coolforkit-caps \
 && setcap cap_sys_admin=ep /usr/bin/coolmount \
 && adduser --quiet --system --group --home /opt/cool cool \
 && rm -rf /opt/cool && mkdir -p /opt/cool/child-roots /opt/cool/cache \
 && coolwsd-systemplate-setup /opt/cool/systemplate /opt/collaboraoffice >/dev/null 2>&1 \
 && touch /var/log/coolwsd.log && chown cool:cool /var/log/coolwsd.log \
 && chown -R cool:cool /opt/cool /etc/coolwsd \
 && rm -f /etc/coolwsd/proof_key* \
 && chmod g+w /etc/passwd
LABEL org.opencontainers.image.title="Superit Office" \
      org.opencontainers.image.description="Browser editor for documents, spreadsheets and presentations, served over WOPI. Built from Collabora Online and its LibreOffice-based core." \
      org.opencontainers.image.version="${VERSION}" \
      org.opencontainers.image.source="${SOURCE_URL}" \
      org.opencontainers.image.licenses="MPL-2.0 AND LGPL-3.0-or-later AND Apache-2.0 AND MIT AND BSD-3-Clause AND OTHER" \
      org.opencontainers.image.vendor="Superit" \
      co.superit.office.upstream-revision="${ONLINE_REVISION}"
EXPOSE 9980
USER cool
# The same entry point as upstream: the environment (aliasgroupN, server_name, extra_params, DONT_GEN_SSL_CERT)
# configures it exactly as it configures the CODE image.
ENTRYPOINT ["/usr/bin/coolwsd", \
            "--use-env-vars", \
            "--o:sys_template_path=/opt/cool/systemplate", \
            "--o:child_root_path=/opt/cool/child-roots", \
            "--o:file_server_root_path=/usr/share/coolwsd", \
            "--o:cache_files.path=/opt/cool/cache", \
            "--o:logging.color=false", \
            "--o:stop_on_config_change=true"]
