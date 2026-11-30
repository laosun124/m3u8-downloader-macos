#!/usr/bin/env python3
"""Local fixtures exercise the actual downloaded binary through our Swift engine."""
import http.server
import pathlib
import subprocess
import sys
import threading
import time

ROOT = pathlib.Path(__file__).resolve().parent.parent
PACKET = bytes([0x47, 0x40, 0x00, 0x10]) + bytes(184)
FIXTURES = ROOT / ".build/fixtures"
RESOURCES = ROOT / "dist/M3U8 Downloader.app/Contents/Resources"
FFMPEG = RESOURCES / "FFmpeg/ffmpeg"
DOWNLOADER = RESOURCES / "m3u8-darwin-arm64"


def make_fixtures():
    FIXTURES.mkdir(exist_ok=True)
    subprocess.run([
        "xcrun", "swiftc", "-target", "arm64-apple-macosx11.0",
        "-module-cache-path", str(ROOT / ".build/module-cache"),
        str(ROOT / "Tests/MakeFixture.swift"), "-o", str(ROOT / ".build/MakeFixture"),
    ], check=True)
    subprocess.run([str(ROOT / ".build/MakeFixture"), str(FIXTURES / "video.mov")], check=True, timeout=30)
    subprocess.run([
        str(FFMPEG), "-hide_banner", "-v", "error", "-y", "-i", str(FIXTURES / "video.mov"),
        "-c", "copy", "-f", "mpegts", str(FIXTURES / "whole.ts"),
    ], check=True)
    # Split one continuous stream: separately muxed files reset TS continuity counters.
    data = (FIXTURES / "whole.ts").read_bytes()
    chunk = (len(data) // 188 // 3) * 188
    for number in range(1, 4):
        end = number * chunk if number < 3 else len(data)
        (FIXTURES / (str(number) + ".ts")).write_bytes(data[(number - 1) * chunk:end])


class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def do_GET(self):
        path = self.path.split("?", 1)[0]
        status = 200
        if path.endswith("index.m3u8"):
            kind = path.split("/")[1]
            lines = {
                "ok": ["1.ts", "2.ts", "3.ts"],
                "missing": ["1.ts", "404.ts", "3.ts"],
                "empty": [],
                "nested": ["child.m3u8"],
                "html": ["bad.ts"],
                "slow": ["1.ts", "slow.ts", "3.ts"],
                "fake": ["fake.ts"],
            }.get(kind, [])
            body = ("#EXTM3U\n" + "\n".join(lines) + "\n").encode()
        elif path.endswith("404.ts"):
            status, body = 404, b"Not found"
        elif path.endswith("child.m3u8"):
            body = b"#EXTM3U\n#EXTINF:3,\n1.ts\n"
        elif path.endswith("bad.ts"):
            body = b"<html>Expired login</html>" * 50
        elif path.endswith("fake.ts"):
            body = PACKET * 3
        else:
            if path.endswith("slow.ts"):
                time.sleep(3)
            filename = "2.ts" if path.endswith("slow.ts") else path.rsplit("/", 1)[-1]
            body = (FIXTURES / filename).read_bytes()
        self.send_response(status)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        try:
            self.wfile.write(body)
        except (BrokenPipeError, ConnectionResetError):
            pass


if __name__ == "__main__":
    make_fixtures()
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    address = "http://127.0.0.1:" + str(server.server_port)
    if "--serve" in sys.argv:
        print(address, flush=True)
        try:
            threading.Event().wait()
        except KeyboardInterrupt:
            pass
    else:
        try:
            subprocess.run([
                "xcrun", "swiftc", "-target", "arm64-apple-macosx11.0",
                "-module-cache-path", str(ROOT / ".build/module-cache"),
                str(ROOT / "Sources/DownloadEngine.swift"), str(ROOT / "Tests/main.swift"),
                "-o", str(ROOT / ".build/EngineTests"),
            ], check=True, cwd=ROOT)
            subprocess.run([
                str(ROOT / ".build/EngineTests"), str(DOWNLOADER), address, str(FFMPEG),
                str(FIXTURES / "whole.ts"),
            ], check=True, timeout=45, cwd=ROOT)
        finally:
            server.shutdown()
