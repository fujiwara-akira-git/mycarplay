#!/usr/bin/env python3
"""ER20 の模擬サーバー(車に行かずに Mac でアプリを試すため)。

AIT 系 CGI(MiVue 866 と同じと推測している方式)を真似る。--kind novatek で Novatek 系も真似る。
ER20 の実機の応答が er20_check.sh で取れたら、それに合わせて直す。

使い方:
  python3 tools/mock_er20.py                      # 127.0.0.1:8080 で起動、ダミーのファイル
  python3 tools/mock_er20.py --videos ~/Movies/x  # そのフォルダの MP4/JPG を一覧に出す
  python3 tools/mock_er20.py --kind novatek

iPhone シミュレーターのアプリの設定で、接続先を 127.0.0.1:8080 にする。
(実機の iPhone から使うときは --bind 0.0.0.0 にして Mac の IP:8080 を指定)
"""
import argparse
import os
import re
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, unquote, urlparse
from xml.sax.saxutils import escape

FILES = {}  # path -> (category, time, size, real_file_or_None)


def build_files(videos_dir):
    if videos_dir:
        names = sorted(
            n for n in os.listdir(videos_dir)
            if n.upper().endswith((".MP4", ".MOV", ".JPG"))
        )
        for i, n in enumerate(names):
            cat = "Photo" if n.upper().endswith(".JPG") else "Normal"
            full = os.path.join(videos_dir, n)
            FILES[f"/SD/{cat}/F/{n}"] = (cat, f"2026-12-16 12:{i:02d}:00", os.path.getsize(full), full)
        return
    # ダミー: Normal 10 件、Event 3 件、Parking 0 件、Photo 2 件
    for i in range(10):
        FILES[f"/SD/Normal/F/FILE261216-12{i:02d}00F.MP4"] = (
            "Normal", f"2026-12-16 12:{i:02d}:00", 200_000 + i * 1000, None)
    for i in range(3):
        FILES[f"/SD/Event/F/EVNT261216-13{i:02d}00F.MP4"] = (
            "Event", f"2026-12-16 13:{i:02d}:00", 150_000, None)
    for i in range(2):
        FILES[f"/SD/Photo/F/IMG261216-14{i:02d}00F.JPG"] = (
            "Photo", f"2026-12-16 14:{i:02d}:00", 50_000, None)


def novatek_path(path):
    # /SD/Normal/F/x.MP4 → A:\CARDV\MOVIE\x.MP4 (Event は MOVIE\RO、Photo は PHOTO)
    cat = FILES[path][0]
    folder = {"Normal": "MOVIE", "Event": "MOVIE\\RO", "Parking": "MOVIE\\PARK", "Photo": "PHOTO"}[cat]
    return f"A:\\CARDV\\{folder}\\{path.rsplit('/', 1)[1]}"


def novatek_to_ait(path):
    for p in FILES:
        if novatek_path(p).replace("A:", "").replace("\\", "/") == path:
            return p
    return None


class Handler(BaseHTTPRequestHandler):
    server_version = "mock-er20/1.0"
    kind = "ait"

    def send(self, code, body, ctype="text/plain"):
        data = body.encode() if isinstance(body, str) else body
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(data)

    def do_HEAD(self):
        self.do_GET()

    def do_GET(self):
        u = urlparse(self.path)
        q = {k: v[0] for k, v in parse_qs(u.query).items()}
        if self.kind == "ait" and u.path == "/cgi-bin/Config.cgi":
            return self.ait_cgi(q)
        if self.kind == "novatek" and u.path == "/" and q.get("custom") == "1":
            return self.novatek_cmd(q.get("cmd"))
        path = unquote(u.path)
        if self.kind == "novatek":
            path = novatek_to_ait(path) or path
        if path in FILES:
            return self.send_file(path)
        if u.path == "/":
            return self.send(200, "<html>mock</html>", "text/html")
        self.send(404, "Not Found")

    def ait_cgi(self, q):
        action = q.get("action")
        if action == "get":
            prop = q.get("property", "")
            if prop == "status":
                return self.send(200, "0\nOK\nCamera.Preview.MJPEG.status.record=Recording\n")
            if prop == "Vendor.DeviceInfo.Version.Firmware":
                return self.send(200, f"0\nOK\n{prop}=MOCK-1.0\n")
            return self.send(200, "723\nUnknown property\n")
        if action == "dir":
            cat = q.get("property", "Normal")
            count = int(q.get("count", "16"))
            start = int(q.get("from", "0"))
            items = sorted(p for p, v in FILES.items() if v[0] == cat)
            page = items[start:start + count]
            parts = ['<?xml version="1.0" encoding="UTF-8"?>\n<DCIM>\n']
            for p in page:
                _, t, size, _ = FILES[p]
                parts.append(
                    f"<file>\n<name>{escape(p)}</name>\n<format>mov</format>\n"
                    f"<size>{size}</size>\n<attr>RW</attr>\n<time>{t}</time>\n</file>\n")
            parts.append(f"<amount>{len(page)}</amount>\n</DCIM>\n")
            return self.send(200, "".join(parts), "text/xml")
        # set / del など、書き込み系は真似しない(アプリは使わない)
        self.send(200, "703\nNot supported by mock\n")

    def novatek_cmd(self, cmd):
        if cmd == "3012":
            return self.send(200, '<?xml version="1.0" encoding="UTF-8" ?>\n<Function>\n'
                             "<Cmd>3012</Cmd>\n<Status>0</Status>\n<String>MOCK-NVT-1.0</String>\n"
                             "</Function>\n", "text/xml")
        if cmd == "3015":
            parts = ['<?xml version="1.0" encoding="UTF-8" ?>\n<LIST>\n']
            for p in sorted(FILES):
                _, t, size, _ = FILES[p]
                parts.append(
                    f"<ALLFile><File>\n<NAME>{escape(p.rsplit('/', 1)[1])}</NAME>\n"
                    f"<FPATH>{escape(novatek_path(p))}</FPATH>\n<SIZE>{size}</SIZE>\n"
                    f"<TIMECODE>0</TIMECODE>\n<TIME>{t.replace('-', '/')}</TIME>\n"
                    "<ATTR>32</ATTR></File>\n</ALLFile>\n")
            parts.append("</LIST>\n")
            return self.send(200, "".join(parts), "text/xml")
        self.send(200, "<Function><Status>-256</Status></Function>", "text/xml")

    def send_file(self, path):
        _, _, size, real = FILES[path]
        ctype = "image/jpeg" if path.upper().endswith(".JPG") else "video/mp4"
        if real:
            with open(real, "rb") as f:
                data = f.read()
        else:
            data = bytes((i * 31 + len(path)) & 0xFF for i in range(size))
        m = re.match(r"bytes=(\d+)-(\d*)", self.headers.get("Range", ""))
        if m:
            a = int(m.group(1))
            b = int(m.group(2)) if m.group(2) else len(data) - 1
            chunk = data[a:b + 1]
            self.send_response(206)
            self.send_header("Content-Range", f"bytes {a}-{a + len(chunk) - 1}/{len(data)}")
            self.send_header("Content-Type", ctype)
            self.send_header("Content-Length", str(len(chunk)))
            self.end_headers()
            if self.command != "HEAD":
                self.wfile.write(chunk)
            return
        self.send(200, data, ctype)

    def log_message(self, fmt, *args):
        print("[mock]", self.address_string(), fmt % args, flush=True)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--bind", default="127.0.0.1")
    ap.add_argument("--port", type=int, default=8080)
    ap.add_argument("--kind", choices=["ait", "novatek"], default="ait")
    ap.add_argument("--videos", help="一覧に出す MP4/JPG のフォルダ")
    a = ap.parse_args()
    build_files(a.videos)
    Handler.kind = a.kind
    print(f"mock ER20 ({a.kind}) on http://{a.bind}:{a.port}  files={len(FILES)}", flush=True)
    ThreadingHTTPServer((a.bind, a.port), Handler).serve_forever()


if __name__ == "__main__":
    main()
