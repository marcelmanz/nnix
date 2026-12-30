"""Endless TV channel of Chaos Communication Congress talks, live when CCC is on air."""

import json
import os
import queue
import random
import re
import subprocess
import sys
import threading
import time
import urllib.error
import urllib.request
from datetime import UTC, datetime
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from xml.etree import ElementTree

MEDIA_API = "https://api.media.ccc.de/public"
LIVE_URL = os.environ.get("LIVE_URL", "https://streaming.media.ccc.de/streams/v2.json")
STATE_DIR = Path(os.environ["STATE_DIRECTORY"])
CATALOGUE_FILE = STATE_DIR / "catalogue.json"
SCHEDULE_FILE = STATE_DIR / "schedule.json"
SUBTITLES_DIR = STATE_DIR / "subtitles"
PORT = int(os.environ.get("PORT", "8298"))
VAAPI_DEVICE = os.environ.get("VAAPI_DEVICE", "/dev/dri/renderD128")

CHANNEL_ID = "ccc.tv"
# Jellyfin only relays playlists: for a bare .ts it sends players to its own 127.0.0.1 address
# https://github.com/jellyfin/jellyfin/blob/master/src/Jellyfin.LiveTv/TunerHosts/M3UTunerHost.cs
PLAYLIST = b"""#EXTM3U
#EXT-X-VERSION:3
#EXT-X-TARGETDURATION:86400
#EXTINF:86400,
ccc.ts
#EXT-X-ENDLIST
"""
OLDEST_CONGRESS = 30
TALKS_PER_CONGRESS = 25
MIN_TALK_SECONDS = 20 * 60
MAX_TALK_SECONDS = 90 * 60
NEWEST_CONGRESS_EVERY = 4
MIN_CUES_PER_MINUTE = 3
MIN_SUBTITLE_COVERAGE = 0.85
GUIDE_SECONDS = 3 * 86400
LIVE_CHECK_SECONDS = 60
BURST_SECONDS = 8
MAX_LEAD_SECONDS = 4
RETRY_SECONDS = 5
JOIN_GAP_SECONDS = 0.1
TS_PACKET_BYTES = 188
CHUNK_BYTES = TS_PACKET_BYTES * 64
PTS_WRAP = 2**33
# ffmpeg starts every MPEG-TS stream this late
MUXER_DELAY_SECONDS = 1.4
CLIENT_QUEUE_CHUNKS = 2048


def log(message):
    print(message, file=sys.stderr, flush=True)


def fetch_json(url, timeout=60):
    with urllib.request.urlopen(url, timeout=timeout) as response:
        return json.load(response)


def read_json(path, default):
    try:
        return json.loads(path.read_text())
    except (FileNotFoundError, ValueError):
        return default


def write_json(path, value):
    partial = path.with_name(path.name + ".partial")
    partial.write_text(json.dumps(value, ensure_ascii=False))
    partial.replace(path)


def original_video_url(event):
    for recording in event["recordings"]:
        if (
            recording["mime_type"] == "video/mp4"
            and recording["language"] == event["original_language"]
            and recording["height"] == 1080
            and "slides" not in recording["recording_url"]
        ):
            return recording["recording_url"]
    return None


# CCC lists subtitle files that are missing or hold only a few lines
def is_complete(srt, duration):
    starts = [
        int(hours) * 3600 + int(minutes) * 60 + int(seconds)
        for hours, minutes, seconds in re.findall(
            r"^(\d+):(\d\d):(\d\d),\d+ -->", srt, re.MULTILINE
        )
    ]
    inside = [start for start in starts if start <= duration]
    return (
        len(inside) >= MIN_CUES_PER_MINUTE * duration / 60
        and max(inside) >= MIN_SUBTITLE_COVERAGE * duration
    )


def subtitles_file(guid):
    return SUBTITLES_DIR / f"{guid}.srt"


def save_english_subtitles(event):
    path = subtitles_file(event["guid"])
    if path.exists():
        return True
    for recording in event["recordings"]:
        if recording["language"] != "eng" or recording["mime_type"] not in (
            "application/x-subrip",
            "text/vtt",
        ):
            continue
        try:
            with urllib.request.urlopen(
                recording["recording_url"], timeout=60
            ) as response:
                source = response.read()
        except urllib.error.HTTPError:
            continue
        converted = subprocess.run(
            ["ffmpeg", "-v", "error", "-i", "-", "-f", "srt", "-"],
            input=source,
            capture_output=True,
            check=False,
        )
        srt = converted.stdout.decode(errors="replace")
        if converted.returncode == 0 and is_complete(srt, event["duration"]):
            partial = path.with_suffix(".partial")
            partial.write_text(srt)
            partial.replace(path)
            return True
    return False


def talk_from_event(congress, event):
    video_url = original_video_url(event)
    if not video_url or not save_english_subtitles(event):
        return None
    return {
        "guid": event["guid"],
        "congress": congress,
        "title": event["title"],
        "description": event["description"] or "",
        "duration": event["duration"],
        "thumbnail": event["thumb_url"],
        "video_url": video_url,
    }


def build_catalogue():
    congresses = sorted(
        int(match[1])
        for conference in fetch_json(f"{MEDIA_API}/conferences")["conferences"]
        if (match := re.fullmatch(r"(\d+)c3", conference["acronym"]))
        and int(match[1]) >= OLDEST_CONGRESS
    )
    talks = []
    for congress in congresses:
        events = [
            event
            for event in fetch_json(f"{MEDIA_API}/conferences/{congress}c3")["events"]
            if MIN_TALK_SECONDS <= (event["duration"] or 0) <= MAX_TALK_SECONDS
        ]
        events.sort(key=lambda event: event["view_count"] or 0, reverse=True)
        picked = []
        for event in events:
            if len(picked) == TALKS_PER_CONGRESS:
                break
            details = fetch_json(f"{MEDIA_API}/events/{event['guid']}")
            talk = talk_from_event(congress, details)
            if talk:
                picked.append(talk)
        talks += picked
    if not talks:
        raise ValueError("no talks found")
    return talks


def catalogue_max_age():
    today = datetime.now(UTC)
    congress_season = today.month == 1 or (today.month == 12 and today.day >= 27)
    return (1 if congress_season else 7) * 86400


def refresh_catalogue_forever():
    while True:
        try:
            age = time.time() - CATALOGUE_FILE.stat().st_mtime
        except FileNotFoundError:
            age = float("inf")
        if age >= catalogue_max_age():
            try:
                talks = build_catalogue()
                write_json(CATALOGUE_FILE, talks)
                log(f"catalogue refreshed, {len(talks)} talks")
            except Exception as error:
                log(f"catalogue refresh failed: {error!r}")
        time.sleep(3600)


class Schedule:
    """Saved to disk, so the guide stays true when talks are added or the service restarts."""

    def __init__(self):
        self.lock = threading.Lock()
        saved = read_json(SCHEDULE_FILE, {})
        self.slots = saved.get("slots", [])
        self.last_aired = saved.get("last_aired", {})
        self.slot_count = saved.get("slot_count", 0)

    def pick(self, talks):
        newest = max(talk["congress"] for talk in talks)
        want_newest = self.slot_count % NEWEST_CONGRESS_EVERY == 0
        pool = [
            talk for talk in talks if (talk["congress"] == newest) == want_newest
        ] or talks
        random.shuffle(pool)
        pool.sort(key=lambda talk: self.last_aired.get(talk["guid"], 0))
        return random.choice(pool[: max(1, len(pool) // 2)])

    def extend(self):
        now = time.time()
        with self.lock:
            covered_until = self.slots[-1]["end"] if self.slots else 0
            if covered_until >= now + GUIDE_SECONDS:
                return
            talks = read_json(CATALOGUE_FILE, [])
            if not talks:
                return
            slots = [slot for slot in self.slots if slot["end"] > now - 86400]
            start = max(covered_until, now)
            while start < now + GUIDE_SECONDS:
                talk = self.pick(talks)
                end = start + talk["duration"]
                slots.append({"start": start, "end": end, "talk": talk})
                self.last_aired[talk["guid"]] = start
                self.slot_count += 1
                start = end
            self.slots = slots
            write_json(
                SCHEDULE_FILE,
                {
                    "slots": self.slots,
                    "last_aired": self.last_aired,
                    "slot_count": self.slot_count,
                },
            )

    def extend_forever(self):
        while True:
            try:
                self.extend()
            except Exception as error:
                log(f"schedule update failed: {error!r}")
            time.sleep(60)

    def slot_at(self, moment):
        for slot in self.slots:
            if slot["start"] <= moment < slot["end"]:
                return slot
        return None

    def upcoming(self):
        now = time.time()
        return [slot for slot in self.slots if slot["end"] > now]


# https://github.com/voc/streaming-website/blob/master/view/streams-json-v2.php
def live_rooms():
    rooms = []
    for conference in fetch_json(LIVE_URL, timeout=10):
        if not conference["isCurrentlyStreaming"]:
            continue
        for group in conference["groups"]:
            for room in group["rooms"]:
                talk = room["talks"]["current"]
                if not talk or talk.get("special"):
                    continue
                for stream in room["streams"]:
                    if (
                        stream["type"] == "video"
                        and not stream["isTranslated"]
                        and stream["videoSize"] == [1920, 1080]
                        and "hls" in stream["urls"]
                    ):
                        title = f"{conference['conference']}: {talk['title']}"
                        rooms.append((stream["urls"]["hls"]["url"], title))
                        break
    return rooms


def is_reachable(url):
    try:
        with urllib.request.urlopen(url, timeout=10):
            return True
    except OSError:
        return False


def live_stream(current_url=None):
    try:
        rooms = live_rooms()
    except Exception as error:
        log(f"live check failed: {error!r}")
        return None
    rooms.sort(key=lambda room: room[0] != current_url)
    return next((room for room in rooms if is_reachable(room[0])), None)


def ffmpeg_command(input_args, video_filter, audio_filter, timestamp_offset):
    return [
        "ffmpeg",
        *["-nostdin", "-v", "error"],
        *["-vaapi_device", VAAPI_DEVICE],
        *input_args,
        *["-map", "0:v:0", "-map", "0:a:0"],
        *["-vf", f"{video_filter},format=nv12,hwupload"],
        *["-af", f"{audio_filter},aresample=48000:async=1"],
        *["-c:v", "h264_vaapi", "-b:v", "4M", "-maxrate", "6M", "-g", "50"],
        *["-bf", "0", "-c:a", "aac", "-b:a", "160k", "-ac", "2"],
        *["-output_ts_offset", f"{timestamp_offset + JOIN_GAP_SECONDS:.3f}"],
        *["-mpegts_flags", "+initial_discontinuity", "-f", "mpegts", "-"],
    ]


NETWORK_ARGS = [
    *["-reconnect", "1", "-reconnect_streamed", "1"],
    *["-reconnect_on_network_error", "1", "-reconnect_delay_max", "10"],
    *["-rw_timeout", "15000000"],
]
FRAME = "fps=25,scale=1920:1080:force_original_aspect_ratio=decrease,pad=1920:1080:-1:-1,setsar=1"


def talk_command(slot, position, timestamp_offset):
    talk = slot["talk"]
    offset = position - slot["start"]
    subtitles = subtitles_file(talk["guid"])
    style = "FontName=DejaVu Sans,FontSize=16,Outline=1.5,MarginV=16"
    return ffmpeg_command(
        [
            *["-readrate", "1", "-readrate_initial_burst", str(BURST_SECONDS)],
            *NETWORK_ARGS,
            *["-copyts", "-ss", f"{offset:.3f}", "-t", f"{slot['end'] - position:.3f}"],
            *["-i", talk["video_url"]],
        ],
        f"subtitles={subtitles}:force_style='{style}',setpts=PTS-{offset:.3f}/TB,{FRAME}",
        f"asetpts=PTS-{offset:.3f}/TB",
        timestamp_offset,
    )


def live_command(url, timestamp_offset):
    return ffmpeg_command(
        [*["-rw_timeout", "15000000"], "-i", url],
        FRAME,
        "anull",
        timestamp_offset,
    )


# ISO/IEC 13818-1, sections 2.4.3.2 and 2.4.3.6
def presentation_times(chunk):
    for start in range(0, len(chunk) - TS_PACKET_BYTES + 1, TS_PACKET_BYTES):
        packet = chunk[start : start + TS_PACKET_BYTES]
        starts_payload = packet[1] & 0x40
        if not starts_payload:
            continue
        payload = 5 + packet[4] if packet[3] & 0x20 else 4
        pes = packet[payload : payload + 14]
        if len(pes) == 14 and pes[:3] == b"\x00\x00\x01" and pes[7] & 0x80:
            yield (
                (pes[9] >> 1 & 0x07) << 30
                | pes[10] << 22
                | (pes[11] >> 1) << 15
                | pes[12] << 7
                | pes[13] >> 1
            )


class Broadcast:
    """One ffmpeg at a time, shared by every viewer and stopped when the last one leaves."""

    def __init__(self, schedule):
        self.schedule = schedule
        self.lock = threading.Lock()
        self.clients = set()
        self.running = False
        self.process = None
        self.live = None
        self.sent_seconds = 0.0

    def join(self):
        client = queue.Queue(CLIENT_QUEUE_CHUNKS)
        with self.lock:
            self.clients.add(client)
            if not self.running:
                self.running = True
                threading.Thread(target=self.run, daemon=True).start()
        return client

    def leave(self, client):
        with self.lock:
            self.clients.discard(client)
            if not self.clients and self.process:
                self.process.terminate()

    def send(self, chunk):
        with self.lock:
            for client in list(self.clients):
                try:
                    client.put_nowait(chunk)
                except queue.Full:
                    self.clients.discard(client)
                    with client.mutex:
                        client.queue.clear()
                    client.put_nowait(None)

    def play(self, command):
        with self.lock:
            if not self.clients:
                return None
            process = subprocess.Popen(command, stdout=subprocess.PIPE)
            self.process = process
        while chunk := process.stdout.read(CHUNK_BYTES):
            self.send(chunk)
            for pts in presentation_times(chunk):
                sent = pts / 90000 - MUXER_DELAY_SECONDS
                wraps = round((self.sent_seconds - sent) * 90000 / PTS_WRAP)
                sent += wraps * PTS_WRAP / 90000
                self.sent_seconds = max(self.sent_seconds, sent)
        with self.lock:
            self.process = None
        return process.wait()

    def watch_live(self, stopped):
        while not stopped.is_set():
            live = live_stream(self.live and self.live[0])
            with self.lock:
                changed = (live and live[0]) != (self.live and self.live[0])
                self.live = live
                if changed and self.process:
                    self.process.terminate()
            if changed:
                log(f"live: {live[1] if live else 'off'}")
            stopped.wait(LIVE_CHECK_SECONDS)

    def run(self):
        stopped = threading.Event()
        self.live = live_stream()
        threading.Thread(target=self.watch_live, args=(stopped,), daemon=True).start()
        self.sent_seconds = 0.0
        position = time.time()
        while True:
            with self.lock:
                if not self.clients:
                    self.running = False
                    stopped.set()
                    return
            live = self.live
            if live:
                log(f"playing live {live[1]}")
                self.play(live_command(live[0], self.sent_seconds))
                with self.lock:
                    if self.live == live:
                        self.live = None
                position = time.time()
                continue
            slot = self.schedule.slot_at(position)
            if not slot:
                time.sleep(RETRY_SECONDS)
                position = time.time()
                continue
            time.sleep(max(0, position - time.time() - MAX_LEAD_SECONDS))
            log(f"playing {slot['talk']['title']}")
            sent_before = self.sent_seconds
            code = self.play(talk_command(slot, position, sent_before))
            played = self.sent_seconds - sent_before
            if code == 0 and position + played >= slot["end"] - 30:
                position = slot["end"]
            else:
                position = max(time.time(), position + played)
                if code and played < RETRY_SECONDS and not self.live:
                    time.sleep(RETRY_SECONDS)


def xmltv_time(moment):
    return datetime.fromtimestamp(moment, UTC).strftime("%Y%m%d%H%M%S +0000")


def guide_xml(slots):
    root = ElementTree.Element("tv")
    channel = ElementTree.SubElement(root, "channel", id=CHANNEL_ID)
    ElementTree.SubElement(channel, "display-name").text = "CCC"
    for slot in slots:
        talk = slot["talk"]
        programme = ElementTree.SubElement(
            root,
            "programme",
            start=xmltv_time(slot["start"]),
            stop=xmltv_time(slot["end"]),
            channel=CHANNEL_ID,
        )
        ElementTree.SubElement(programme, "title").text = talk["title"]
        ElementTree.SubElement(programme, "sub-title").text = f"{talk['congress']}C3"
        ElementTree.SubElement(programme, "desc").text = talk["description"]
        ElementTree.SubElement(programme, "icon", src=talk["thumbnail"])
    return ElementTree.tostring(root, encoding="utf-8", xml_declaration=True)


class Handler(BaseHTTPRequestHandler):
    schedule: Schedule
    broadcast: Broadcast

    def log_message(self, *args):
        pass

    def reply(self, content_type, body):
        self.send_response(200)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        if self.path == "/ccc.ts":
            self.stream()
        elif self.path == "/ccc.m3u8":
            self.reply("application/vnd.apple.mpegurl", PLAYLIST)
        elif self.path == "/guide.xml":
            self.reply("application/xml", guide_xml(self.schedule.upcoming()))
        elif self.path == "/health":
            health = {
                "talks": len(read_json(CATALOGUE_FILE, [])),
                "live": live_stream() is not None,
                "viewers": len(self.broadcast.clients),
            }
            self.reply("application/json", json.dumps(health).encode())
        else:
            self.send_error(404)

    def stream(self):
        if not self.schedule.slot_at(time.time()):
            self.send_error(503, "No talks are ready yet")
            return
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


def main():
    SUBTITLES_DIR.mkdir(exist_ok=True)
    schedule = Schedule()
    Handler.schedule = schedule
    Handler.broadcast = Broadcast(schedule)
    threading.Thread(target=refresh_catalogue_forever, daemon=True).start()
    threading.Thread(target=schedule.extend_forever, daemon=True).start()
    ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()


if __name__ == "__main__":
    main()
