#!/usr/bin/env python3
"""WOPI communication check between a Superit Office candidate and a running Superit Drive.

Drives the editor's own protocol over its websocket, the way the browser client does, so the candidate makes the
real WOPI calls to the Drive: discovery, CheckFileInfo, GetFile and PutFile. Before that it loads the editor page
over HTTP as a browser's first request does, and the scripts and stylesheets the page names. It does not run that
code, render anything or test the browser interface.

  1. Read the candidate's discovery and check it offers editing for every kind of file the Drive opens, and that
     the server's version hash is one its file server serves pages under.
  2. Wait until the Drive has read that discovery, upload a disposable blank document as a member, and open it in
     the editor through the Drive (the Drive issues the access token and WOPISrc).
  3. Post the access token to the editor URL, as the Drive's page makes the browser do, and fetch the page's
     scripts, stylesheets and icon.
  4. Load the document in the candidate (CheckFileInfo + GetFile), type a random marker, save (PutFile).
  5. Download the file through the Drive and check that the marker is in the bytes the Drive now holds.
  6. Check that a member without access is refused an editor token.

A failed page check does not stop the WOPI checks after it; the run fails either way. Access tokens and document
contents are never printed. Run by scripts/test.sh, which starts the containers. Standard library only.
This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
"""
import argparse
import base64
import gzip
import html.parser
import io
import json
import os
import re
import secrets
import socket
import struct
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET
import zipfile

DRIVE_EXTENSIONS = ["docx", "xlsx", "pptx", "odt", "ods", "odp", "csv"]
# What a browser sends with its first request. gzip, so the server's compressed path is the one checked.
BROWSER = {
    "User-Agent": "Mozilla/5.0 (X11; Linux x86_64) superit-office-wopi-check",
    "Accept": "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
    "Accept-Language": "en-US",
    "Accept-Encoding": "gzip",
}
# The Content-Type each kind of asset must be served with: a browser refuses a script or stylesheet of another type
# (the server sends X-Content-Type-Options: nosniff).
ASSET_TYPES = {".js": "javascript", ".css": "text/css", ".svg": "image/svg+xml", ".png": "image/png"}
# The client's code and style, without which the page stays blank, and the least each must weigh: far below what
# upstream's build makes (26.04.6: 4.6 MB and 0.6 MB), far above any error page.
MAIN_ASSETS = {"bundle.js": 1_000_000, "bundle.css": 100_000}
results = []
SECRETS = []


def scrub(text):
    """Remove every access token and the header secret from text that is about to be printed or recorded."""
    for secret in SECRETS:
        if secret:
            text = text.replace(secret, "<redacted>").replace(urllib.parse.quote(secret, safe=""), "<redacted>")
    return text


def step(name, ok, detail="", fatal=True):
    """Record a check. A failed check stops the run unless fatal is False: then the checks after it still run, and
    the run fails at the end."""
    detail = scrub(detail)
    results.append({"check": name, "ok": bool(ok), "detail": detail})
    print(f"  {'PASS' if ok else 'FAIL'}  {name}" + (f": {detail}" if detail else ""), flush=True)
    if not ok and fatal:
        raise SystemExit(finish(1))


def finish(code):
    if ARGS.report:
        with open(ARGS.report, "w") as f:
            json.dump({"ok": code == 0, "checks": results}, f, indent=2)
    return code


# --- HTTP to the Drive, signed in as the reverse proxy would sign a member in -------------------------------------
def drive(method, path, user, body=None, headers=None, raw=False):
    h = {
        "Drive-Secret": ARGS.header_secret,
        "Remote-User-Id": user,
        "Remote-Role": "member",
        "Origin": ARGS.drive_url,
    }
    h.update(headers or {})
    req = urllib.request.Request(ARGS.drive_url + path, data=body, method=method, headers=h)
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            data = r.read()
            return r.status, (data if raw else (json.loads(data) if data else None))
    except urllib.error.HTTPError as e:
        return e.code, None


# --- The editor page over HTTP, as a browser fetches it ----------------------------------------------------------
def fetch(url, form=None, headers=None):
    """GET url, or POST form (a dict) to it as an HTML form does. Returns the status, the headers and the body,
    decoded if it came gzipped. An HTTP error status is returned, not raised."""
    h = dict(BROWSER)
    h.update(headers or {})
    body = None
    if form is not None:
        body = urllib.parse.urlencode(form).encode()
        h["Content-Type"] = "application/x-www-form-urlencoded"
    req = urllib.request.Request(url, data=body, method="GET" if form is None else "POST", headers=h)
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            status, hdrs, data = r.status, r.headers, r.read()
    except urllib.error.HTTPError as e:
        status, hdrs, data = e.code, e.headers, e.read()
    if (hdrs.get("Content-Encoding") or "").lower() == "gzip":
        data = gzip.decompress(data)
    return status, hdrs, data


class PageAssets(html.parser.HTMLParser):
    """The scripts, stylesheets and icons a page makes a browser fetch as it loads."""

    def __init__(self):
        super().__init__()
        self.urls = []

    def handle_starttag(self, tag, attrs):
        a = dict(attrs)
        rel = set((a.get("rel") or "").lower().split())
        if tag == "script" and a.get("src"):
            self.urls.append(a["src"])
        elif tag == "link" and a.get("href") and rel & {"stylesheet", "icon"}:
            self.urls.append(a["href"])


def with_wopi_src(urlsrc, wopi_src):
    """An editor URL from discovery's urlsrc, as a WOPI host makes it: the WOPISrc added to its query."""
    sep = "" if urlsrc.endswith(("?", "&")) else ("&" if "?" in urlsrc else "?")
    return urlsrc + sep + urllib.parse.urlencode({"WOPISrc": wopi_src})


def check_editor_page(url, token, ttl):
    """Load the editor page as the Drive's page makes a browser load it, a form POST of the access token to the
    editor URL, then every script, stylesheet and icon the page names. Neither failure stops the run."""
    where = urllib.parse.urlsplit(url).path
    name = f"the editor page discovery advertises loads ({where})"
    try:
        status, hdrs, page = fetch(url, form={"access_token": token, "access_token_ttl": str(ttl)},
                                   headers={"Origin": ARGS.drive_url, "Referer": ARGS.drive_url + "/"})
    except OSError as e:
        step(name, False, f"{type(e).__name__}: {e}", fatal=False)
        return
    ctype = hdrs.get("Content-Type") or "no type"
    # The page carries the token it was posted, for its websocket: the form reached the server.
    carries = token.encode() in page or urllib.parse.quote(token, safe="").encode() in page
    ok = status == 200 and ctype.startswith("text/html") and b"<html" in page.lower() and carries
    detail = f"HTTP {status}, {ctype}, {len(page)} bytes"
    if status == 200 and not carries:
        detail += ", without the posted token"
    step(name, ok, detail, fatal=False)
    if not ok:
        return

    parser = PageAssets()
    parser.feed(page.decode("utf-8", "replace"))
    assets = list(dict.fromkeys(urllib.parse.urljoin(url, u) for u in parser.urls))
    bad, sizes = [], {}
    for asset in assets:
        path = urllib.parse.urlsplit(asset).path
        base = path.rsplit("/", 1)[-1]
        try:
            st, h, body = fetch(asset, headers={"Accept": "*/*", "Referer": url})
        except OSError as e:
            bad.append(f"{path}: {type(e).__name__}")
            continue
        ct = h.get("Content-Type") or ""
        want = ASSET_TYPES.get(os.path.splitext(base)[1].lower())
        if st != 200 or not body or (want and want not in ct) or len(body) < MAIN_ASSETS.get(base, 1):
            bad.append(f"{path}: HTTP {st}, {ct or 'no type'}, {len(body)} bytes")
        if base in MAIN_ASSETS:
            sizes[base] = len(body)
    missing = [n for n in MAIN_ASSETS if n not in sizes]
    if bad or missing:
        detail = "; ".join(bad[:5] + [f"the page names no {n}" for n in missing])
    else:
        detail = f"{len(assets)} assets, " + ", ".join(f"{n} {sizes[n]} bytes" for n in MAIN_ASSETS)
    step("the scripts, stylesheets and icon the page names are served", assets and not bad and not missing, detail,
         fatal=False)


# --- A small RFC 6455 websocket client, enough for the editor's protocol -------------------------------------------
class WebSocket:
    def __init__(self, url, origin):
        u = urllib.parse.urlsplit(url)
        self.sock = socket.create_connection((u.hostname, u.port or 80), timeout=30)
        key = base64.b64encode(os.urandom(16)).decode()
        target = u.path + ("?" + u.query if u.query else "")
        self.sock.sendall(
            (
                f"GET {target} HTTP/1.1\r\nHost: {u.netloc}\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
                f"Sec-WebSocket-Key: {key}\r\nSec-WebSocket-Version: 13\r\nOrigin: {origin}\r\n\r\n"
            ).encode()
        )
        head = b""
        while b"\r\n\r\n" not in head:
            chunk = self.sock.recv(4096)
            if not chunk:
                raise ConnectionError("websocket handshake: connection closed")
            head += chunk
        status, _, self.buf = head.partition(b"\r\n\r\n")
        if b" 101 " not in status.split(b"\r\n")[0]:
            raise ConnectionError("websocket handshake refused: " + status.split(b"\r\n")[0].decode(errors="replace"))

    def send(self, text):
        payload = text.encode()
        mask = os.urandom(4)
        n = len(payload)
        header = bytes([0x81])
        if n < 126:
            header += bytes([0x80 | n])
        elif n < 65536:
            header += bytes([0x80 | 126]) + struct.pack("!H", n)
        else:
            header += bytes([0x80 | 127]) + struct.pack("!Q", n)
        self.sock.sendall(header + mask + bytes(b ^ mask[i % 4] for i, b in enumerate(payload)))

    def _read(self, n):
        while len(self.buf) < n:
            chunk = self.sock.recv(65536)
            if not chunk:
                raise ConnectionError("websocket closed by the server")
            self.buf += chunk
        out, self.buf = self.buf[:n], self.buf[n:]
        return out

    def recv(self):
        """The next whole message's first line, as text."""
        message = b""
        while True:
            b1, b2 = self._read(2)
            n = b2 & 0x7F
            if n == 126:
                n = struct.unpack("!H", self._read(2))[0]
            elif n == 127:
                n = struct.unpack("!Q", self._read(8))[0]
            mask = self._read(4) if b2 & 0x80 else None
            data = self._read(n)
            if mask:
                data = bytes(b ^ mask[i % 4] for i, b in enumerate(data))
            op = b1 & 0x0F
            if op == 0x8:
                raise ConnectionError("websocket closed by the server")
            if op == 0x9:  # ping
                self.sock.sendall(bytes([0x8A, 0x80 | len(data)]) + b"\0\0\0\0" + data)
                continue
            if op == 0xA:
                continue
            message += data
            if b1 & 0x80:
                return message.split(b"\n", 1)[0].decode(errors="replace")

    def wait_for(self, predicate, what, timeout):
        end = time.time() + timeout
        self.sock.settimeout(5)
        while time.time() < end:
            try:
                line = self.recv()
            except socket.timeout:
                continue
            if line.startswith("error:"):
                return False, line[:200]
            if predicate(line):
                return True, line
        return False, f"no {what} within {timeout} s"


def main():
    print(f"WOPI check: office {ARGS.office_url}, drive {ARGS.drive_url}", flush=True)

    # 1. Discovery, as the Drive reads it
    with urllib.request.urlopen(ARGS.office_url + "/hosting/discovery", timeout=60) as r:
        discovery = r.read()
    if ARGS.save_discovery:
        with open(ARGS.save_discovery, "wb") as f:
            f.write(discovery)
    root = ET.fromstring(discovery)
    edit = {a.get("ext") for a in root.iter("action") if a.get("name") == "edit"}
    missing = [e for e in DRIVE_EXTENSIONS if e not in edit]
    step("discovery offers edit for " + " ".join(DRIVE_EXTENSIONS), not missing, "missing " + ", ".join(missing) if missing else "")
    # Every editor URL discovery advertises for these kinds; step 3 loads each.
    edit_urls = sorted({a.get("urlsrc") for a in root.iter("action")
                        if a.get("name") == "edit" and a.get("ext") in DRIVE_EXTENSIONS and a.get("urlsrc")})
    with urllib.request.urlopen(ARGS.office_url + "/hosting/capabilities", timeout=30) as r:
        caps = json.load(r)
    print(f"        candidate reports {caps.get('productName')} {caps.get('productVersion')} ({caps.get('productVersionHash')})")
    # Discovery's editor URLs are /browser/<hash>/cool.html. The file server maps <hash> to its files only when it is
    # hexadecimal, and answers 404 for anything else (0.1.0 had its version string here: docs/evidence/editor-page.md).
    version_hash = caps.get("productVersionHash") or ""
    step("productVersionHash is hexadecimal, as the file server needs to serve /browser/<hash>/",
         re.fullmatch(r"[0-9a-f]+", version_hash), repr(version_hash), fatal=False)

    # 2. The Drive has read it, and opens a disposable file for a member
    end = time.time() + 120
    status = None
    while time.time() < end:
        code, status = drive("GET", "/api/office", ARGS.member)
        if code == 200 and status and status.get("available"):
            break
        time.sleep(3)
    step("the Drive read the candidate's discovery", status and status.get("available"), "offers " + " ".join(status.get("extensions", [])) if status else "")

    code, places = drive("GET", "/api/places", ARGS.member)
    step("member lists their places", code == 200, f"HTTP {code}")
    place = next((p for p in places.get("places", places) if isinstance(p, dict) and p.get("kind") in ("my-files", "myFiles", "mine")), None)
    if place is None:
        place = (places.get("places", places) or [None])[0]
    step("member has a place to upload into", place is not None)
    place_id = place.get("id") or place.get("placeId")

    code, blank = drive("GET", "/templates/blank.docx", ARGS.member, raw=True)
    step("the Drive serves its blank document template", code == 200 and blank[:2] == b"PK", f"{len(blank or b'')} bytes")
    name = f"wopi-check-{secrets.token_hex(4)}.docx"
    code, item = drive("POST", f"/api/places/{place_id}/files?name={urllib.parse.quote(name)}", ARGS.member, body=blank,
                       headers={"Content-Type": "application/octet-stream", "Content-Length": str(len(blank))})
    step("upload a disposable document", code == 201, f"HTTP {code}")
    item_id = item.get("id") or item.get("itemId")

    code, opened = drive("POST", f"/api/places/{place_id}/items/{item_id}/office", ARGS.member)
    step("the Drive opens it in the editor with write access", code == 200 and opened.get("canWrite"), f"HTTP {code}")
    editor = urllib.parse.urlsplit(opened["editorUrl"])
    wopi_src = urllib.parse.parse_qs(editor.query)["WOPISrc"][0]
    step("WOPISrc points at the Drive's private WOPI address", wopi_src.startswith(ARGS.wopi_address + "/wopi/files/"), urllib.parse.urlsplit(wopi_src).netloc)
    token = opened["accessToken"]
    SECRETS.append(token)

    # 3. The editor page, as the browser loads it before it opens the websocket: the URL the Drive made from
    #    discovery, and any other editor URL discovery advertises for the Drive's kinds of file
    pages = [opened["editorUrl"]]
    pages += [with_wopi_src(u, wopi_src) for u in edit_urls if not opened["editorUrl"].startswith(u)]
    for page in pages:
        check_editor_page(page, token, opened.get("accessTokenTtl", 0))

    # 4. Load (CheckFileInfo + GetFile), change, save (PutFile)
    ws_base = ARGS.office_url.replace("http://", "ws://").replace("https://", "wss://")
    query = urllib.parse.urlencode({"WOPISrc": wopi_src, "access_token": token, "access_token_ttl": "0"}) + "&compat="
    ws = WebSocket(f"{ws_base}/cool/ws?{query}", ARGS.drive_url)
    now = int(time.time() * 1000)
    ws.send(f"coolclient 0.1 {now} 0")
    ws.send(f"load url={urllib.parse.quote(wopi_src, safe='')} lang=en-US timezone=UTC")
    ok, detail = ws.wait_for(lambda l: l.startswith("status:"), "document status", ARGS.timeout)
    step("candidate loads the file from the Drive (CheckFileInfo, GetFile)", ok, detail if not ok else "")

    marker = "SuperitWopiCheck" + secrets.token_hex(6)
    ws.send(f"textinput id=0 text={urllib.parse.quote(marker)}")
    ok, detail = ws.wait_for(lambda l: ".uno:ModifiedStatus=true" in l, "modified status", 60)
    step("the document changes", ok, detail if not ok else "")
    ws.send("save dontTerminateEdit=0 dontSaveIfUnmodified=0")
    ok, detail = ws.wait_for(lambda l: l.startswith("unocommandresult:") and ".uno:Save" in l, "save result", ARGS.timeout)
    saved = False
    if ok:
        try:
            saved = json.loads(detail.split(":", 1)[1]).get("success") is True
        except ValueError:
            pass
    step("candidate saves", saved, "" if saved else scrub(detail)[:200])

    # 5. Read back through the Drive
    end = time.time() + 60
    found = False
    while time.time() < end and not found:
        code, body = drive("GET", f"/api/places/{place_id}/items/{item_id}/download", ARGS.member, raw=True)
        if code == 200 and body and body != blank:
            try:
                with zipfile.ZipFile(io.BytesIO(body)) as z:
                    found = marker.encode() in z.read("word/document.xml")
            except (zipfile.BadZipFile, KeyError):
                pass
        if not found:
            time.sleep(2)
    step("the Drive reads back what the candidate wrote (PutFile)", found, f"{len(body or b'')} bytes" if found else "marker not in the stored file")

    # 6. Access stays the Drive's
    code, _ = drive("POST", f"/api/places/{place_id}/items/{item_id}/office", ARGS.outsider)
    step("a member without access gets no editor token", code in (403, 404), f"HTTP {code}")
    return finish(0 if all(r["ok"] for r in results) else 1)


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    p.add_argument("--office-url", required=True)
    p.add_argument("--drive-url", required=True)
    p.add_argument("--wopi-address", required=True)
    p.add_argument("--member", required=True)
    p.add_argument("--outsider", required=True)
    p.add_argument("--timeout", type=int, default=180)
    p.add_argument("--report")
    p.add_argument("--save-discovery")
    ARGS = p.parse_args()
    ARGS.header_secret = os.environ["DRIVE_HEADER_SECRET"]
    SECRETS.append(ARGS.header_secret)
    try:
        sys.exit(main())
    except SystemExit:
        raise
    except Exception as e:  # an unexpected failure is a failed check, reported without secrets
        detail = scrub(type(e).__name__ + ": " + str(e))[:300]
        results.append({"check": "unexpected error", "ok": False, "detail": detail})
        print(f"  FAIL  unexpected error: {detail}", flush=True)
        sys.exit(finish(1))
