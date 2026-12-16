# Superit Office: notices

Superit Office is an independent distribution of [Collabora Online](https://github.com/CollaboraOnline/online) and its LibreOffice-based office core, built from source by Superit. Collabora Productivity and The Document Foundation did not make or endorse this distribution. Their names identify the projects it is derived from. Collabora, Collabora Online and LibreOffice are trademarks of their owners.

## What is whose

| Part | Origin | Licence |
| --- | --- | --- |
| Online server, browser client (`/usr/bin/cool*`, `/usr/share/coolwsd`) | Collabora Online, revision recorded in the image label `co.superit.office.upstream-revision` | MPL-2.0. Bundled browser libraries keep their own licences, listed in `THIRDPARTYLICENSES` next to this file |
| Office core (`/opt/collaboraoffice`) | The `engine/` directory of the same revision | MPL-2.0, parts LGPL-3.0-or-later. Its own notices are in `/opt/collaboraoffice/LICENSE*` and `/opt/collaboraoffice/NOTICE` |
| Third-party libraries built into the core | Tarballs listed in `engine/download.lst`, checked by SHA-256 | Their own licences, in the core's licence file |
| Operating system packages | Ubuntu 24.04 | Their own licences, in `/usr/share/doc/*/copyright` |
| Superit changes: patches, build scripts, branding scripts and stylesheets | Superit | MPL-2.0, see `MPL-2.0.txt` |
| Superit name, mark and colours | Superit | Not licensed for reuse. See `branding/README.md` in the source repository |

## Source

The complete corresponding source of each version is published with its release at <https://github.com/neonjelly-co/superit-office/releases>. It contains the exact upstream source, every third-party tarball the build used, our patches, branding and build scripts. The editor's About dialog links to the release that matches the running version.
