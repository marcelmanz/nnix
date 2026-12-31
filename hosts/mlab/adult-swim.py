import contextlib
import os
import re
import socket
import sys
import threading
import time
import urllib.error
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

ORIGINS = {
    "/live-cdn": "https://adultswim-vodlive.cdn.turner.com",
    "/media-cdn": "https://media.cdn.adultswim.com",
}
IDLE_SECONDS = 600
MAX_FAILURES = 3
SYSTEMD_SOCKET_FD = 3


def upstream_url(path):
    prefix, slash, rest = path[1:].partition("/")
    origin = ORIGINS.get(f"/{prefix}")
    return origin and origin + slash + rest


def through_relay(playlist, prefix):
    playlist = re.sub(r"^/", f"{prefix}/", playlist, flags=re.MULTILINE)
    playlist = playlist.replace('URI="/', f'URI="{prefix}/')
    for origin_prefix, origin in ORIGINS.items():
        playlist = playlist.replace(origin, origin_prefix)
    return playlist


def best_variant_only(playlist):
    variants = re.findall(r"^#EXT-X-STREAM-INF:.*\n.+$", playlist, re.MULTILINE)
    if not variants:
        return playlist
    best = max(variants, key=lambda variant: int(re.search(r"[:,]BANDWIDTH=(\d+)", variant)[1]))
    return f"#EXTM3U\n{best}\n"


class Server(ThreadingHTTPServer):
    daemon_threads = True

    def __init__(self):
        super().__init__(("127.0.0.1", 0), Handler, bind_and_activate=False)
        self.socket.close()
        self.socket = socket.socket(fileno=SYSTEMD_SOCKET_FD)
        self.server_name = "127.0.0.1"
        self.last_request = time.monotonic()
        self.failures = 0


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        self.server.last_request = time.monotonic()
        url = upstream_url(self.path)
        if not url:
            self.send_error(404)
            return
        try:
            with urllib.request.urlopen(url, timeout=10) as upstream:
                content_type = upstream.headers.get("Content-Type", "application/octet-stream")
                body = upstream.read()
        except urllib.error.HTTPError as error:
            self.send_error(error.code)
            return
        except OSError as error:
            self.server.failures += 1
            print(f"upstream unreachable: {error}", file=sys.stderr, flush=True)
            self.send_error(502)
            return
        self.server.failures = 0
        if self.path.split("?")[0].endswith(".m3u8"):
            prefix = "/" + self.path.split("/")[1]
            body = through_relay(best_variant_only(body.decode()), prefix).encode()
        self.send_response(200)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        with contextlib.suppress(ConnectionError):
            self.wfile.write(body)


def main():
    server = Server()
    threading.Thread(target=server.serve_forever, daemon=True).start()
    while time.monotonic() - server.last_request < IDLE_SECONDS:
        if server.failures >= MAX_FAILURES:
            sys.exit("tunnel looks dead, exiting so the next request opens a new one")
        time.sleep(1)
    os._exit(0)


if __name__ == "__main__":
    main()
