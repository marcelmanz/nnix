import contextlib
import os
import re
import socket
import sys
import threading
import time
import urllib.error
import urllib.request
from collections import deque
from datetime import UTC, datetime
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from xml.etree import ElementTree

ORIGINS = {
    "/live-cdn": "https://adultswim-vodlive.cdn.turner.com",
    "/media-cdn": "https://media.cdn.adultswim.com",
}
IDLE_SECONDS = 600
MAX_FAILURES = 3
SYSTEMD_SOCKET_FD = 3

CHANNEL_ID = "adult-swim.tv"
SLOT_SECONDS = 1800
GUIDE_SLOTS = 144
MAX_OVERRUN_SECONDS = 600
LOOKAHEAD_SECONDS = 40
WINDOW_SEGMENTS = 12
EXPIRING_SEGMENTS = 3
SHOWS = {
    "rick-and-morty": "Rick and Morty",
    "robot-chicken": "Robot Chicken",
    "aqua-teen": "Aqua Teen Hunger Force",
    "samurai-jack": "Samurai Jack",
    "metalocalypse": "Metalocalypse",
    "venture-bros": "The Venture Bros",
    "primal": "Primal",
    "eric-andre": "The Eric Andre Show",
    "off-the-air": "Off The Air",
    "infomercials": "Infomercials",
    "channel-5": "Channel 5",
    "lsotl": "Last Stream On The Left",
    "DREAM-CORP-LLC": "Dream Corp LLC",
    "ypf": "Your Pretty Face Is Going To Hell",
    "black-jesus": "Black Jesus",
}
ROTATION = [
    "rick-and-morty",
    "robot-chicken",
    "aqua-teen",
    "venture-bros",
    "eric-andre",
    "samurai-jack",
    "metalocalypse",
    "off-the-air",
    "rick-and-morty",
    "primal",
    "robot-chicken",
    "ypf",
    "aqua-teen",
    "DREAM-CORP-LLC",
    "venture-bros",
    "infomercials",
    "rick-and-morty",
    "samurai-jack",
    "black-jesus",
    "metalocalypse",
    "eric-andre",
    "channel-5",
    "robot-chicken",
    "primal",
    "lsotl",
]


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
    best = max(
        variants, key=lambda variant: int(re.search(r"[:,]BANDWIDTH=(\d+)", variant)[1])
    )
    return f"#EXTM3U\n{best}\n"


def fetch(url):
    with urllib.request.urlopen(url, timeout=10) as upstream:
        return upstream.headers.get(
            "Content-Type", "application/octet-stream"
        ), upstream.read()


def slot_show(slot):
    return ROTATION[slot % len(ROTATION)]


def xmltv_time(timestamp):
    return datetime.fromtimestamp(timestamp, UTC).strftime("%Y%m%d%H%M%S +0000")


def guide_xml(now):
    root = ElementTree.Element("tv")
    channel = ElementTree.SubElement(root, "channel", id=CHANNEL_ID)
    ElementTree.SubElement(channel, "display-name").text = "Adult Swim"
    first_slot = int(now // SLOT_SECONDS)
    for slot in range(first_slot, first_slot + GUIDE_SLOTS):
        programme = ElementTree.SubElement(
            root,
            "programme",
            start=xmltv_time(slot * SLOT_SECONDS),
            stop=xmltv_time((slot + 1) * SLOT_SECONDS),
            channel=CHANNEL_ID,
        )
        ElementTree.SubElement(programme, "title").text = SHOWS[slot_show(slot)]
    return ElementTree.tostring(root, encoding="utf-8", xml_declaration=True)


def parse_segments(playlist):
    number = int(re.search(r"^#EXT-X-MEDIA-SEQUENCE:(\d+)", playlist, re.MULTILINE)[1])
    segments = []
    key = "#EXT-X-KEY:METHOD=NONE"
    segment = {"break_starts": False, "break_ends": False, "discontinuity": False}
    for line in playlist.splitlines():
        if line.startswith("#EXT-X-KEY:"):
            key = line
        elif line.startswith("#EXTINF:"):
            segment["duration"] = float(line[len("#EXTINF:") :].split(",")[0])
        elif line == "#EXT-X-DISCONTINUITY":
            segment["discontinuity"] = True
        elif re.match(r"#EXT-X-CUE-OUT(:|$)", line):
            segment["break_starts"] = True
        elif re.match(r"#EXT-X-CUE-IN(:|$)", line):
            segment["break_ends"] = True
        elif line and not line.startswith("#"):
            segments.append({**segment, "number": number, "key": key, "uri": line})
            number += 1
            segment = {
                "break_starts": False,
                "break_ends": False,
                "discontinuity": False,
            }
    return segments


def show_segments(show):
    _, body = fetch(f"{ORIGINS['/live-cdn']}/live/{show}/stream_7.m3u8")
    return parse_segments(through_relay(body.decode(), "/live-cdn"))


def joining_index(segments):
    for index in range(len(segments) - 1, EXPIRING_SEGMENTS - 1, -1):
        if segments[index]["break_ends"]:
            return index
    return max(0, len(segments) - LOOKAHEAD_SECONDS // 10 - 2)


class RotatingChannel:
    def __init__(self):
        self.lock = threading.Lock()
        self.window = deque()
        self.sequence = int(time.time()) // 5
        self.discontinuity_sequence = int(time.time()) // 5
        self.edge = 0
        self.show = None
        self.slot = None
        self.next_number = None

    def playlist(self):
        with self.lock:
            now = time.time()
            if self.edge < now:
                self.edge = now
                self.show = None
            sources = {}
            while self.edge < now + LOOKAHEAD_SECONDS:
                segment = self.next_segment(sources)
                if not segment:
                    break
                self.append(segment)
            return self.render()

    def next_segment(self, sources):
        slot = int(self.edge // SLOT_SECONDS)
        if not self.show:
            return self.join(slot, sources)
        if self.show not in sources:
            sources[self.show] = show_segments(self.show)
        upcoming = [s for s in sources[self.show] if s["number"] >= self.next_number]
        if slot != self.slot:
            overrun = self.edge - (self.slot + 1) * SLOT_SECONDS
            at_break = upcoming and upcoming[0]["break_starts"]
            if at_break or overrun > MAX_OVERRUN_SECONDS:
                return self.join(slot, sources)
        if not upcoming:
            return None
        self.next_number = upcoming[0]["number"] + 1
        return upcoming[0]

    def join(self, slot, sources):
        for offset in range(len(ROTATION)):
            show = slot_show(slot + offset)
            try:
                sources[show] = show_segments(show)
            except urllib.error.HTTPError as error:
                print(f"{show} is off air: {error}", file=sys.stderr, flush=True)
                continue
            if not sources[show]:
                continue
            segment = sources[show][joining_index(sources[show])]
            self.show = show
            self.slot = slot
            self.next_number = segment["number"] + 1
            return {**segment, "discontinuity": True}
        return None

    def append(self, segment):
        self.window.append(segment)
        self.edge += segment["duration"]
        while len(self.window) > WINDOW_SEGMENTS:
            self.sequence += 1
            self.discontinuity_sequence += self.window.popleft()["discontinuity"]

    def render(self):
        lines = [
            "#EXTM3U",
            "#EXT-X-VERSION:5",
            "#EXT-X-TARGETDURATION:11",
            f"#EXT-X-MEDIA-SEQUENCE:{self.sequence}",
            f"#EXT-X-DISCONTINUITY-SEQUENCE:{self.discontinuity_sequence}",
        ]
        for segment in self.window:
            if segment["discontinuity"]:
                lines.append("#EXT-X-DISCONTINUITY")
            lines += [
                segment["key"],
                f"#EXTINF:{segment['duration']:.3f},",
                segment["uri"],
            ]
        return "\n".join(lines) + "\n"


class Server(ThreadingHTTPServer):
    daemon_threads = True

    def __init__(self):
        super().__init__(("127.0.0.1", 0), Handler, bind_and_activate=False)
        self.socket.close()
        self.socket = socket.socket(fileno=SYSTEMD_SOCKET_FD)
        self.server_name = "127.0.0.1"
        self.last_request = time.monotonic()
        self.failures = 0
        self.rotating_channel = RotatingChannel()


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        self.server.last_request = time.monotonic()
        if self.path == "/guide.xml":
            self.reply("application/xml", guide_xml(time.time()))
            return
        try:
            if self.path == "/adult-swim.m3u8":
                content_type = "application/vnd.apple.mpegurl"
                body = self.server.rotating_channel.playlist().encode()
            else:
                content_type, body = self.relay()
        except urllib.error.HTTPError as error:
            self.send_error(error.code)
            return
        except OSError as error:
            self.server.failures += 1
            print(f"upstream unreachable: {error}", file=sys.stderr, flush=True)
            self.send_error(502)
            return
        self.server.failures = 0
        self.reply(content_type, body)

    def relay(self):
        url = upstream_url(self.path)
        if not url:
            raise urllib.error.HTTPError(self.path, 404, "Unknown origin", None, None)
        content_type, body = fetch(url)
        if self.path.split("?")[0].endswith(".m3u8"):
            prefix = "/" + self.path.split("/")[1]
            body = through_relay(best_variant_only(body.decode()), prefix).encode()
        return content_type, body

    def reply(self, content_type, body):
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
