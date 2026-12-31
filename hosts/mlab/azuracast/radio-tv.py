"""Radio Marcel as a Jellyfin channel: one renderer shared by every viewer, stopped when nobody watches."""

import collections
import json
import os
import queue
import subprocess
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PORT = int(os.environ["PORT"])
RENDERER = os.environ["RENDERER"]

# Without a bandwidth Jellyfin measures one itself, and the start-up burst makes it far too high
MASTER_PLAYLIST = b"""#EXTM3U
#EXT-X-STREAM-INF:BANDWIDTH=16000000,RESOLUTION=1920x1080,FRAME-RATE=60,CODECS="avc1.64002a,mp4a.40.2"
stream.m3u8
"""
# Jellyfin only relays playlists: for a bare .ts it sends players to its own 127.0.0.1 address
# https://github.com/jellyfin/jellyfin/blob/master/src/Jellyfin.LiveTv/TunerHosts/M3UTunerHost.cs
STREAM_PLAYLIST = b"""#EXTM3U
#EXT-X-VERSION:3
#EXT-X-TARGETDURATION:86400
#EXTINF:86400,
radio.ts
#EXT-X-ENDLIST
"""
TS_PACKET_BYTES = 188
CHUNK_BYTES = TS_PACKET_BYTES * 64
HEAD_START_BYTES = 20_000_000
CLIENT_QUEUE_CHUNKS = 3 * HEAD_START_BYTES // CHUNK_BYTES
LINGER_SECONDS = 30


def log(message):
    print(message, file=sys.stderr, flush=True)


class Broadcast:
    def __init__(self):
        self.lock = threading.Lock()
        self.clients = set()
        self.recent = collections.deque(maxlen=HEAD_START_BYTES // CHUNK_BYTES)
        self.process = None
        self.unwatched_since = None

    def join(self):
        client = queue.Queue(CLIENT_QUEUE_CHUNKS)
        with self.lock:
            if not self.process:
                self.start()
            for chunk in self.recent:
                client.put_nowait(chunk)
            self.clients.add(client)
            self.unwatched_since = None
        return client

    def leave(self, client):
        with self.lock:
            self.clients.discard(client)
            if not self.clients:
                self.unwatched_since = time.monotonic()

    def start(self):
        self.recent.clear()
        self.process = subprocess.Popen(
            [RENDERER, "--file", "/dev/stdout"], stdout=subprocess.PIPE
        )
        threading.Thread(target=self.relay, args=(self.process,), daemon=True).start()
        log("renderer started")

    def relay(self, process):
        while chunk := process.stdout.read(CHUNK_BYTES):
            with self.lock:
                self.recent.append(chunk)
                for client in list(self.clients):
                    self.send(client, chunk)
                if self.is_abandoned():
                    self.process = None
                    process.terminate()
                    break
        with self.lock:
            if self.process is process:
                self.process = None
                for client in self.clients:
                    self.end(client)
                self.clients.clear()
        process.stdout.close()
        log(f"renderer stopped with code {process.wait()}")

    def is_abandoned(self):
        return (
            self.unwatched_since is not None
            and time.monotonic() - self.unwatched_since > LINGER_SECONDS
        )

    def send(self, client, chunk):
        try:
            client.put_nowait(chunk)
        except queue.Full:
            log("dropped a viewer that stopped reading")
            self.clients.discard(client)
            self.end(client)

    def end(self, client):
        with client.mutex:
            client.queue.clear()
        client.put_nowait(None)


class Handler(BaseHTTPRequestHandler):
    broadcast = Broadcast()

    def log_message(self, *args):
        pass

    def reply(self, content_type, body):
        self.send_response(200)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        if self.path == "/radio.ts":
            self.stream()
        elif self.path == "/radio.m3u8":
            self.reply("application/vnd.apple.mpegurl", MASTER_PLAYLIST)
        elif self.path == "/stream.m3u8":
            self.reply("application/vnd.apple.mpegurl", STREAM_PLAYLIST)
        elif self.path == "/health":
            health = {
                "viewers": len(self.broadcast.clients),
                "rendering": self.broadcast.process is not None,
            }
            self.reply("application/json", json.dumps(health).encode())
        else:
            self.send_error(404)

    def stream(self):
        self.connection.settimeout(30)
        client = self.broadcast.join()
        try:
            self.send_response(200)
            self.send_header("Content-Type", "video/mp2t")
            self.end_headers()
            while chunk := client.get(timeout=60):
                self.wfile.write(chunk)
        except (OSError, queue.Empty):
            pass
        finally:
            self.broadcast.leave(client)


ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
