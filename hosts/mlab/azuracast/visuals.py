"""Radio Marcel as video: projectM visuals of the broadcast with a card for the current song."""

import argparse
import base64
import html
import json
import os
import re
import signal
import string
import subprocess
import sys
import tempfile
import threading
import time
import unicodedata
import urllib.request
from pathlib import Path

import gi

gi.require_version("Gst", "1.0")
from gi.repository import GLib, GLibUnix, Gst

AZURACAST_URL = os.environ["AZURACAST_URL"]
STREAM_URL = f"{AZURACAST_URL}/listen/radio_marcel/radio-320.mp3"
NOW_PLAYING_URL = f"{AZURACAST_URL}/api/nowplaying/radio_marcel"
PRESETS = os.environ["PRESETS"]
TEXTURES = os.environ["TEXTURES"]
CARD_TEMPLATE = string.Template(Path(os.environ["CARD_TEMPLATE"]).read_text())
LOGO = os.environ["LOGO"]

WIDTH, HEIGHT, FPS = 1920, 1080, 60
CARD_HEIGHT = 380
LOGO_WIDTH = 260
LOGO_MARGIN = 90
PRESET_SECONDS = 30
BLEND_SECONDS = 3
CARD_FADE_SECONDS = 0.8
CARD_BRIGHT_SECONDS = 15
CARD_DIM_ALPHA = 0.7
LOOKUP_ATTEMPTS = 4
WARMUP_SECONDS = 15
MIN_LEAD_SECONDS = 5
MAX_PICTURE_LAG_SECONDS = 1
BENCHMARK_WARMUP_FRAMES = 5
BENCHMARK_FRAMES = 90
BENCHMARK_LOAD_SECONDS = 10


def log(message):
    print(message, file=sys.stderr, flush=True)


# AzuraCast redirects plain http API requests to https
def fetch(url):
    request = urllib.request.Request(url, headers={"X-Forwarded-Proto": "https"})
    with urllib.request.urlopen(request, timeout=10) as response:
        return response.read(), response.headers.get_content_type()


def shorten(text, columns):
    used = 0
    for index, character in enumerate(text):
        used += 2 if unicodedata.east_asian_width(character) in "WF" else 1
        if used > columns:
            return text[: index - 1].rstrip() + "…"
    return text


def is_same_song(icy_title, song):
    return icy_title in (f"{song['artist']} - {song['title']}", song["text"])


def song_from_icy(icy_title):
    artist, separator, title = icy_title.partition(" - ")
    if not separator:
        artist, title = "", icy_title
    return {"title": title, "artist": artist, "album": "", "art": None}


def find_song(icy_title):
    streamer = None
    for attempt in range(LOOKUP_ATTEMPTS):
        if attempt:
            time.sleep(1)
        try:
            now_playing = json.loads(fetch(NOW_PLAYING_URL)[0])
        except (OSError, ValueError) as error:
            log(f"now playing lookup failed: {error}")
            continue
        if now_playing["live"]["is_live"]:
            streamer = now_playing["live"]["streamer_name"]
            break
        entries = [now_playing["now_playing"], now_playing["playing_next"]]
        entries += now_playing["song_history"][:2]
        for entry in entries:
            if entry and is_same_song(icy_title, entry["song"]):
                return entry["song"], None
    song = song_from_icy(icy_title)
    if streamer and not song["title"]:
        song["title"] = streamer
    return song, streamer


def cover_image(art_url):
    if art_url:
        path = re.sub(r"^https?://[^/]+", "", art_url)
        try:
            return fetch(f"{AZURACAST_URL}{path}")
        except OSError as error:
            log(f"cover unavailable: {error}")
    return b"", ""


def rasterize(svg, output, *options):
    subprocess.run(["rsvg-convert", *options, "-o", str(output)], input=svg, check=True)


def render_card(song, streamer, output):
    cover, cover_type = cover_image(song["art"])
    fields = {
        "title": shorten(song["title"] or "", 56),
        "artist": shorten(song["artist"] or "", 76),
        "album": shorten(song["album"] or "", 100),
        "badge": f"● LIVE · {streamer}" if streamer else "",
        "badge_display": "inline" if streamer else "none",
        "cover_type": cover_type,
        "cover_display": "inline" if cover else "none",
        "text_shift": "0" if cover else "-192",
    }
    escaped = {name: html.escape(value) for name, value in fields.items()}
    svg = CARD_TEMPLATE.substitute(escaped, cover=base64.b64encode(cover).decode())
    rasterize(svg.encode(), output)


class SongCard:
    """Shows each song when its title arrives in the audio, not when the API announces it."""

    def __init__(self, overlay, directory):
        self.overlay = overlay
        self.directory = Path(directory)
        self.changed = threading.Condition()
        self.icy_title = None
        self.ready = None
        self.shown_at = None
        self.count = 0
        threading.Thread(target=self.render_forever, daemon=True).start()

    def on_audio_event(self, _pad, info):
        event = info.get_event()
        if event.type == Gst.EventType.TAG:
            found, title = event.parse_tag().get_string(Gst.TAG_TITLE)
            with self.changed:
                if found and title != self.icy_title:
                    self.icy_title = title
                    self.changed.notify()
        return Gst.PadProbeReturn.OK

    def render_forever(self):
        rendered = None
        while True:
            with self.changed:
                self.changed.wait_for(lambda: self.icy_title != rendered)
                icy_title = self.icy_title
            rendered = icy_title
            try:
                song, streamer = find_song(icy_title)
                self.count += 1
                path = self.directory / f"card-{self.count}.png"
                render_card(song, streamer, path)
                (self.directory / f"card-{self.count - 2}.png").unlink(missing_ok=True)
            except Exception as error:
                log(f"card for {icy_title!r} failed: {error!r}")
                continue
            log(f"now playing: {icy_title}")
            self.ready = str(path)

    def on_video_frame(self, _pad, info):
        now = info.get_buffer().pts / Gst.SECOND
        ready, self.ready = self.ready, None
        if ready:
            self.overlay.set_property("location", ready)
            self.shown_at = now
        if self.shown_at is not None:
            self.overlay.set_property("alpha", self.alpha(now - self.shown_at))
        return Gst.PadProbeReturn.OK

    def alpha(self, age):
        if age < CARD_BRIGHT_SECONDS:
            return min(1.0, max(0.0, age / CARD_FADE_SECONDS))
        faded = min(1.0, (age - CARD_BRIGHT_SECONDS) / CARD_FADE_SECONDS)
        return 1.0 - (1.0 - CARD_DIM_ALPHA) * faded


class SoundFirst:
    """Skips frames when the visuals fall behind, so the sound never waits for them."""

    def __init__(self):
        self.started = None
        self.sound = 0
        self.catching_up_until = 0

    def on_audio(self, _pad, info):
        self.started = self.started or time.monotonic()
        self.sound = info.get_buffer().pts / Gst.SECOND
        return Gst.PadProbeReturn.OK

    def on_video_frame(self, pad, info):
        pts = info.get_buffer().pts
        picture = pts / Gst.SECOND
        elapsed = time.monotonic() - self.started
        behind = min(elapsed + MIN_LEAD_SECONDS, self.sound) - picture
        if (
            elapsed > WARMUP_SECONDS
            and behind > MAX_PICTURE_LAG_SECONDS
            and picture >= self.catching_up_until
        ):
            log(f"visuals {behind:.1f}s behind, skipping frames")
            self.catching_up_until = picture + behind
            # The visualizer skips twice the reported delay
            delay = int(behind * Gst.SECOND / 2)
            late = Gst.Event.new_qos(Gst.QOSType.UNDERFLOW, 1.0, delay, pts)
            pad.push_event(late)
        return Gst.PadProbeReturn.OK


def projectm(preset, seconds):
    return (
        f'projectm name=visuals preset="{preset}" texture-dir="{TEXTURES}"'
        f" preset-duration={seconds} soft-cut-duration={BLEND_SECONDS} mesh-size=64,36"
        f" ! video/x-raw(memory:GLMemory),format=RGBA,width={WIDTH},height={HEIGHT}"
        f",framerate={FPS}/1"
    )


AUDIO = "audioconvert ! audioresample ! audio/x-raw,format=F32LE,rate=44100,channels=2"
VIDEO_ENCODER = (
    f"vapostproc ! queue ! vah264lpenc bitrate=15000 key-int-max={FPS} b-frames=0"
)
QUEUE = "queue max-size-buffers=0 max-size-bytes=0 max-size-time=20000000000"


def broadcast_pipeline(directory, sink):
    logo = Path(directory) / "logo.png"
    rasterize(Path(LOGO).read_bytes(), logo, "-w", str(LOGO_WIDTH))
    # gloverlay keeps the size of its first image
    blank = Path(directory) / "blank.png"
    blank_svg = f'<svg xmlns="http://www.w3.org/2000/svg" width="{WIDTH}" height="{CARD_HEIGHT}"/>'
    rasterize(blank_svg.encode(), blank)
    return Gst.parse_launch(f"""
        souphttpsrc location="{STREAM_URL}" ! decodebin ! {AUDIO} ! tee name=audio
        audio. ! {QUEUE} ! {projectm(PRESETS, PRESET_SECONDS)}
            ! gloverlay name=card location="{blank}" offset-y={HEIGHT - CARD_HEIGHT} alpha=0
            ! gloverlay location="{logo}" offset-x={WIDTH - LOGO_WIDTH - LOGO_MARGIN} offset-y=54
            ! glcolorconvert ! video/x-raw(memory:GLMemory),format=NV12
            ! gldownload ! video/x-raw,format=NV12 ! queue ! {VIDEO_ENCODER}
            ! h264parse ! queue ! sink.
        audio. ! {QUEUE} ! audioconvert ! avenc_aac bitrate=320000 ! aacparse ! queue ! sink.
        {sink}
    """)


def run_until_finished(pipeline, seconds=None):
    loop = GLib.MainLoop()
    failures = []

    def on_message(_bus, message):
        if message.type == Gst.MessageType.ERROR:
            error, details = message.parse_error()
            failures.append(f"{error.message} ({details})")
            loop.quit()
        elif message.type == Gst.MessageType.EOS:
            loop.quit()

    bus = pipeline.get_bus()
    bus.add_signal_watch()
    bus.connect("message", on_message)
    if seconds:
        GLib.timeout_add_seconds(
            seconds, lambda: pipeline.send_event(Gst.Event.new_eos()) and False
        )
    for stop_signal in (signal.SIGINT, signal.SIGTERM):
        GLibUnix.signal_add(GLib.PRIORITY_HIGH, stop_signal, loop.quit)
    pipeline.set_state(Gst.State.PLAYING)
    loop.run()
    pipeline.set_state(Gst.State.NULL)
    if failures:
        sys.exit(failures[0])


def broadcast(sink, seconds):
    with tempfile.TemporaryDirectory(prefix="visuals-") as directory:
        pipeline = broadcast_pipeline(directory, sink)
        overlay = pipeline.get_by_name("card")
        card = SongCard(overlay, directory)
        pipeline.get_by_name("visuals").get_static_pad("sink").add_probe(
            Gst.PadProbeType.EVENT_DOWNSTREAM, card.on_audio_event
        )
        overlay.get_static_pad("sink").add_probe(
            Gst.PadProbeType.BUFFER, card.on_video_frame
        )
        sound_first = SoundFirst()
        pipeline.get_by_name("audio").get_static_pad("sink").add_probe(
            Gst.PadProbeType.BUFFER, sound_first.on_audio
        )
        overlay.get_static_pad("sink").add_probe(
            Gst.PadProbeType.BUFFER, sound_first.on_video_frame
        )
        run_until_finished(pipeline, seconds)


def benchmark_preset(preset):
    pipeline = Gst.parse_launch(
        f"audiotestsrc wave=ticks tick-interval=400000000 ! {AUDIO}"
        f" ! {projectm(preset, 0)} ! glcolorconvert"
        " ! video/x-raw(memory:GLMemory),format=NV12"
        " ! gldownload ! video/x-raw,format=NV12"
        " ! tee name=frame ! queue ! appsink name=frames sync=false max-buffers=2"
        f" frame. ! queue ! {VIDEO_ENCODER} ! fakesink sync=false"
    )
    frames = pipeline.get_by_name("frames")
    pipeline.set_state(Gst.State.PLAYING)
    try:
        for _ in range(BENCHMARK_WARMUP_FRAMES):
            if not frames.emit("try-pull-sample", BENCHMARK_LOAD_SECONDS * Gst.SECOND):
                return None
        started = time.monotonic()
        for _ in range(BENCHMARK_FRAMES):
            sample = frames.emit("try-pull-sample", 2 * Gst.SECOND)
            if not sample:
                return None
        fps = BENCHMARK_FRAMES / (time.monotonic() - started)
    finally:
        pipeline.set_state(Gst.State.NULL)
    buffer = sample.get_buffer()
    luma = buffer.extract_dup(0, WIDTH * HEIGHT)[::997]
    mean = sum(luma) / len(luma)
    contrast = (sum((value - mean) ** 2 for value in luma) / len(luma)) ** 0.5
    return fps, mean, contrast


def benchmark(preset_list):
    root = Path(PRESETS)
    for name in Path(preset_list).read_text().splitlines():
        result = benchmark_preset(root / name)
        fps, mean, contrast = result or (0, 0, 0)
        print(f"{fps:.0f}\t{mean:.0f}\t{contrast:.0f}\t{name}", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--file", help="record to this MPEG-TS file")
    parser.add_argument("--seconds", type=int, help="stop after this long")
    parser.add_argument("--benchmark", help="measure the presets named in this file")
    arguments = parser.parse_args()
    Gst.init(None)
    if arguments.benchmark:
        benchmark(arguments.benchmark)
    elif arguments.file:
        sink = f'mpegtsmux name=sink ! filesink location="{arguments.file}"'
        broadcast(sink, arguments.seconds)
    else:
        parser.error("choose --file or --benchmark")


main()
