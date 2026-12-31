"""Terra Mater WILD with machine-translated English subtitles burned into the picture."""

import json
import os
import re
import shutil
import subprocess
import sys
import threading
import time
import urllib.parse
import urllib.request
import wave
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from io import BytesIO
from pathlib import Path

SOURCE_URL = os.environ["SOURCE_URL"]
WHISPER_MODEL = os.environ["WHISPER_MODEL"]
VAD_MODEL = os.environ["VAD_MODEL"]
WHISPER_PORT = os.environ["WHISPER_PORT"]
TRANSLATOR_URL = os.environ["TRANSLATOR_URL"]
TRANSLATOR_MODEL = os.environ["TRANSLATOR_MODEL"]
TRANSLATOR_KEY = Path(os.environ["TRANSLATOR_KEY_FILE"]).read_text().strip()
PORT = int(os.environ["PORT"])
WORK_DIR = Path(os.environ["RUNTIME_DIRECTORY"])
VAAPI_DEVICE = os.environ.get("VAAPI_DEVICE", "/dev/dri/renderD128")

PLAYLIST_PATH = "/terra-mater-wild.m3u8"
SAMPLE_RATE = 16000
BYTES_PER_SECOND = SAMPLE_RATE * 2
WINDOW_SECONDS = 18
MAX_WINDOW_SECONDS = 28
SENTENCE_GAP_SECONDS = 0.6
SEGMENT_SECONDS = 6
START_SEGMENTS = 3
PLAYLIST_SEGMENTS = 8
KEPT_SEGMENTS = 20
IDLE_SECONDS = 60
START_TIMEOUT_SECONDS = 90
MAX_SUBTITLE_LAG_SECONDS = 45
READING_CHARACTERS_PER_SECOND = 13
MIN_CUE_SECONDS = 1.5
CONTEXT_LINES = 5
# ffmpeg starts every MPEG-TS stream this late
MUXER_DELAY_SECONDS = 1.4
NOT_SPEECH = re.compile(r"^[\W_]*(musik|applaus|untertitel.*)?[\W_]*$", re.IGNORECASE)
SUBTITLE_STYLE = "FontName=DejaVu Sans,FontSize=16,Outline=1.5,MarginV=16"
TRANSLATOR_PROMPT = (
    "You translate German subtitles of a wildlife documentary into natural English. "
    "Speech recognition may have misspelled words, so use the context. "
    'Reply only with a JSON array of strings, one translation for each entry of "lines", '
    'in the same order. "earlier" is context, do not translate it.'
)


def log(message):
    print(message, file=sys.stderr, flush=True)


def post(url, body, headers, timeout):
    request = urllib.request.Request(url, body, headers)
    with urllib.request.urlopen(request, timeout=timeout) as response:
        return json.load(response)


def best_variant_url():
    with urllib.request.urlopen(SOURCE_URL, timeout=15) as response:
        master_url = response.url
        master = response.read().decode()
    variants = re.findall(
        r"^#EXT-X-STREAM-INF:.*?\bBANDWIDTH=(\d+).*\n(.+)$", master, re.MULTILINE
    )
    if not variants:
        return master_url
    _, path = max(variants, key=lambda variant: int(variant[0]))
    return urllib.parse.urljoin(master_url, path.strip())


def transcribe(pcm):
    audio = BytesIO()
    with wave.open(audio, "wb") as wav:
        wav.setnchannels(1)
        wav.setsampwidth(2)
        wav.setframerate(SAMPLE_RATE)
        wav.writeframes(pcm)
    boundary = "terra-mater-audio"
    body = (
        f"--{boundary}\r\n"
        'Content-Disposition: form-data; name="response_format"\r\n\r\n'
        f"verbose_json\r\n--{boundary}\r\n"
        'Content-Disposition: form-data; name="file"; filename="audio.wav"\r\n'
        "Content-Type: audio/wav\r\n\r\n"
    ).encode()
    result = post(
        f"http://127.0.0.1:{WHISPER_PORT}/inference",
        body + audio.getvalue() + f"\r\n--{boundary}--\r\n".encode(),
        {"Content-Type": f"multipart/form-data; boundary={boundary}"},
        timeout=30,
    )
    return [
        (segment["start"], segment["end"], segment["text"].strip())
        for segment in result.get("segments", [])
        if not NOT_SPEECH.match(segment["text"])
    ]


def translate(lines, context):
    request = {
        "model": TRANSLATOR_MODEL,
        "temperature": 0,
        "max_tokens": 3000,
        "messages": [
            {"role": "system", "content": TRANSLATOR_PROMPT},
            {
                "role": "user",
                "content": json.dumps(
                    {"earlier": context, "lines": lines}, ensure_ascii=False
                ),
            },
        ],
    }
    try:
        reply = post(
            f"{TRANSLATOR_URL}/chat/completions",
            json.dumps(request).encode(),
            {
                "Authorization": f"Bearer {TRANSLATOR_KEY}",
                "Content-Type": "application/json",
                "User-Agent": "terra-mater",
            },
            timeout=15,
        )["choices"][0]["message"]["content"]
        english = json.loads(reply[reply.index("[") : reply.rindex("]") + 1])
        if len(english) != len(lines):
            raise ValueError(f"{len(lines)} lines became {len(english)}")
        return [" ".join(str(line).split()) for line in english]
    except (OSError, ValueError, LookupError, TypeError, AttributeError) as error:
        log(f"translation failed, showing German: {error!r}")
        return lines


def srt_time(seconds):
    milliseconds = round(max(0, seconds) * 1000)
    hours, milliseconds = divmod(milliseconds, 3600000)
    minutes, milliseconds = divmod(milliseconds, 60000)
    return f"{hours:02}:{minutes:02}:{milliseconds // 1000:02},{milliseconds % 1000:03}"


class Session:
    """Records, transcribes and renders the channel until its viewers leave."""

    def __init__(self, channel):
        self.channel = channel
        self.dir = WORK_DIR / f"session-{time.monotonic_ns()}"
        self.changed = threading.Condition()
        self.pcm = bytearray()
        self.pcm_start = 0.0
        self.cues = []
        self.heard_until = 0.0
        self.stopped = False
        self.processes = []

    def spawn(self, command, **options):
        process = subprocess.Popen(command, **options)
        self.processes.append(process)
        return process

    def stop(self):
        with self.changed:
            self.stopped = True
            self.changed.notify_all()
        for process in self.processes:
            process.terminate()

    def run(self):
        self.dir.mkdir()
        try:
            self.spawn(
                [
                    "whisper-server",
                    *["--host", "127.0.0.1", "--port", WHISPER_PORT],
                    *["-m", WHISPER_MODEL, "-l", "de", "-t", "4", "-sns"],
                    *["-ml", "200", "-sow"],
                    *["--vad", "-vm", VAD_MODEL],
                ],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )
            recorder = self.spawn(
                [
                    *["ffmpeg", "-nostdin", "-v", "error", "-rw_timeout", "15000000"],
                    *["-live_start_index", "0", "-i", best_variant_url()],
                    *["-map", "0:v:0", "-map", "0:a:0", "-c", "copy"],
                    *["-f", "segment", "-segment_time", str(SEGMENT_SECONDS)],
                    *["-segment_format", "mpegts", "-segment_list_type", "csv"],
                    *["-segment_list_size", "0"],
                    *["-segment_list", str(self.dir / "recorded.csv")],
                    str(self.dir / "source-%d.ts"),
                    *["-map", "0:a:0", "-af", "aresample=async=1:first_pts=0"],
                    *["-ar", str(SAMPLE_RATE), "-ac", "1", "-f", "s16le", "pipe:1"],
                ],
                stdout=subprocess.PIPE,
            )
            threading.Thread(target=self.listen, args=(recorder,), daemon=True).start()
            threading.Thread(target=self.subtitle, daemon=True).start()
            self.render_recorded(recorder)
        finally:
            self.stop()
            for process in self.processes:
                process.wait()

    def listen(self, recorder):
        while chunk := recorder.stdout.read(BYTES_PER_SECOND // 2):
            with self.changed:
                self.pcm += chunk
                self.changed.notify_all()

    def wait_for_whisper(self):
        while not self.stopped:
            try:
                urllib.request.urlopen(f"http://127.0.0.1:{WHISPER_PORT}/", timeout=5)
                return
            except OSError:
                time.sleep(0.2)

    def subtitle(self):
        self.wait_for_whisper()
        context = []
        wanted = WINDOW_SECONDS
        while True:
            with self.changed:
                self.changed.wait_for(
                    lambda wanted=wanted: (
                        self.stopped or len(self.pcm) >= wanted * BYTES_PER_SECOND
                    )
                )
                if self.stopped:
                    return
                pcm = bytes(self.pcm[: MAX_WINDOW_SECONDS * BYTES_PER_SECOND])
            length = len(pcm) / BYTES_PER_SECOND
            try:
                lines = transcribe(pcm)
            except (OSError, ValueError) as error:
                if self.stopped:
                    return
                log(f"transcription failed: {error!r}")
                lines = []
            cut = length
            if lines and lines[-1][1] > length - SENTENCE_GAP_SECONDS:
                if len(lines) > 1:
                    cut = max(lines[-2][1], lines[-1][0] - 0.2)
                    lines.pop()
                elif length < MAX_WINDOW_SECONDS:
                    wanted = min(length + SEGMENT_SECONDS, MAX_WINDOW_SECONDS)
                    continue
            wanted = WINDOW_SECONDS
            german_lines = [german for _, _, german in lines]
            english_lines = translate(german_lines, context) if lines else []
            context = [*context, *german_lines][-CONTEXT_LINES:]
            for (start, end, german), english in zip(lines, english_lines, strict=True):
                # Whisper often starts a line during the music before it
                reading_seconds = len(german) / READING_CHARACTERS_PER_SECOND
                start = max(start, end - max(MIN_CUE_SECONDS, reading_seconds))
                end = max(end + 0.4, start + MIN_CUE_SECONDS)
                self.add_cue(self.pcm_start + start, self.pcm_start + end, english)
            with self.changed:
                used = int(cut * SAMPLE_RATE) * 2
                del self.pcm[:used]
                self.pcm_start += used / BYTES_PER_SECOND
                self.heard_until = self.pcm_start
                self.changed.notify_all()

    def add_cue(self, start, end, text):
        with self.changed:
            if self.cues and self.cues[-1][1] > start:
                self.cues[-1] = (self.cues[-1][0], start, self.cues[-1][2])
            self.cues.append((start, end, text))
            self.cues = [cue for cue in self.cues if cue[1] > start - 120]

    def recorded(self):
        try:
            rows = (self.dir / "recorded.csv").read_text().splitlines(keepends=True)
        except FileNotFoundError:
            return []
        return [row.strip().split(",") for row in rows if row.endswith("\n")]

    def render_recorded(self, recorder):
        rendered = 0
        while not self.stopped:
            rows = self.recorded()
            if rendered == len(rows):
                if recorder.poll() is not None:
                    log("the source stream ended")
                    return
                time.sleep(0.3)
                continue
            name, start, end = rows[rendered]
            start, end = float(start), float(end)
            with self.changed:
                self.changed.wait_for(
                    lambda end=end: self.stopped or self.heard_until >= end,
                    timeout=MAX_SUBTITLE_LAG_SECONDS,
                )
                if self.stopped:
                    return
                cues = [cue for cue in self.cues if cue[1] > start and cue[0] < end]
            source = self.dir / name
            output = self.dir / f"subtitled-{rendered}.ts"
            self.render(source, output, cues)
            source.unlink()
            self.channel.publish(output, end - start, first=rendered == 0)
            rendered += 1

    def render(self, source, output, cues):
        subtitles = self.dir / "cues.srt"
        subtitles.write_text(
            "".join(
                f"{number}\n{srt_time(begin + MUXER_DELAY_SECONDS)}"
                f" --> {srt_time(end + MUXER_DELAY_SECONDS)}\n{text}\n\n"
                for number, (begin, end, text) in enumerate(cues, 1)
            )
        )
        burn = f"subtitles={subtitles}:force_style='{SUBTITLE_STYLE}'," if cues else ""
        subprocess.run(
            [
                *["ffmpeg", "-nostdin", "-y", "-v", "error"],
                *["-vaapi_device", VAAPI_DEVICE, "-copyts", "-i", str(source)],
                *["-map", "0:v:0", "-map", "0:a:0"],
                *["-vf", f"{burn}format=nv12,hwupload"],
                *["-c:v", "h264_vaapi", "-b:v", "5M", "-maxrate", "7M", "-bf", "0"],
                *["-fps_mode", "passthrough", "-c:a", "copy"],
                *["-muxdelay", "0", "-muxpreload", "0"],
                *["-mpegts_flags", "+initial_discontinuity"],
                *["-f", "mpegts", str(output)],
            ],
            check=True,
            timeout=60,
        )


class Channel:
    """The playlist viewers poll; a session runs only while someone does."""

    def __init__(self):
        self.changed = threading.Condition()
        self.segments = []
        self.next_number = 0
        self.dropped_discontinuities = 0
        self.last_request = 0.0
        self.waiting = 0
        self.running = False

    def publish(self, path, duration, first):
        with self.changed:
            now = time.monotonic()
            if first:
                self.session_start = None
                self.session_seconds = 0.0
                self.session_segments = 0
            self.session_segments += 1
            if self.session_segments == START_SEGMENTS:
                self.session_start = now
                self.lead_seconds = self.session_seconds + duration
            self.session_seconds += duration
            self.segments.append(
                {
                    "number": self.next_number,
                    "path": path,
                    "duration": duration,
                    "ends_at": self.session_seconds,
                    "session": path.parent,
                    "discontinuity": first and self.next_number > 0,
                }
            )
            self.next_number += 1
            while len(self.segments) > KEPT_SEGMENTS:
                dropped = self.segments.pop(0)
                self.dropped_discontinuities += dropped["discontinuity"]
                dropped["path"].unlink(missing_ok=True)
            self.changed.notify_all()

    def is_on_air(self, segment):
        if segment["session"] != self.segments[-1]["session"]:
            return True
        if self.session_start is None:
            return False
        elapsed = time.monotonic() - self.session_start
        return segment["ends_at"] <= self.lead_seconds + elapsed + 0.5

    def on_air(self):
        return [segment for segment in self.segments if self.is_on_air(segment)]

    def request(self):
        with self.changed:
            self.last_request = time.monotonic()
            if not self.running:
                self.running = True
                self.forget_segments()
                threading.Thread(target=self.run, daemon=True).start()
            self.waiting += 1
            self.changed.wait_for(self.on_air, timeout=START_TIMEOUT_SECONDS)
            self.waiting -= 1
            self.last_request = time.monotonic()
            return self.on_air()

    def forget_segments(self):
        for segment in self.segments:
            self.dropped_discontinuities += segment["discontinuity"]
        self.segments = []
        for directory in WORK_DIR.glob("session-*"):
            shutil.rmtree(directory, ignore_errors=True)

    def is_idle(self):
        silence = time.monotonic() - self.last_request
        return not self.waiting and silence > IDLE_SECONDS

    def watch(self, session):
        while not session.stopped:
            if self.is_idle():
                session.stop()
            time.sleep(2)

    def run(self):
        while True:
            with self.changed:
                if self.is_idle():
                    self.running = False
                    log("off air")
                    return
            log("on air")
            session = Session(self)
            threading.Thread(target=self.watch, args=(session,), daemon=True).start()
            try:
                session.run()
            except (OSError, ValueError, subprocess.SubprocessError) as error:
                log(f"session failed: {error!r}")
            if not self.is_idle():
                time.sleep(3)

    def playlist(self, segments):
        shown = segments[-PLAYLIST_SEGMENTS:]
        discontinuities = self.dropped_discontinuities + sum(
            segment["discontinuity"] for segment in segments[:-PLAYLIST_SEGMENTS]
        )
        target = max(round(segment["duration"] + 0.5) for segment in shown)
        lines = [
            "#EXTM3U",
            "#EXT-X-VERSION:3",
            f"#EXT-X-TARGETDURATION:{target}",
            f"#EXT-X-MEDIA-SEQUENCE:{shown[0]['number']}",
            f"#EXT-X-DISCONTINUITY-SEQUENCE:{discontinuities}",
        ]
        for segment in shown:
            if segment["discontinuity"]:
                lines.append("#EXT-X-DISCONTINUITY")
            lines += [f"#EXTINF:{segment['duration']:.3f},", f"{segment['number']}.ts"]
        return "\n".join(lines) + "\n"

    def segment_path(self, number):
        with self.changed:
            self.last_request = time.monotonic()
            for segment in self.segments:
                if segment["number"] == number:
                    return segment["path"]
        return None


class Handler(BaseHTTPRequestHandler):
    channel: Channel

    def log_message(self, *args):
        pass

    def reply(self, content_type, body):
        self.send_response(200)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        try:
            self.end_headers()
            self.wfile.write(body)
        except ConnectionError:
            self.close_connection = True

    def do_GET(self):
        path = urllib.parse.urlsplit(self.path).path
        if path == PLAYLIST_PATH:
            segments = self.channel.request()
            if not segments:
                self.send_error(503, "The channel could not start")
                return
            playlist = self.channel.playlist(segments)
            self.reply("application/vnd.apple.mpegurl", playlist.encode())
        elif match := re.fullmatch(r"/(\d+)\.ts", path):
            segment = self.channel.segment_path(int(match[1]))
            try:
                body = segment.read_bytes() if segment else None
            except FileNotFoundError:
                body = None
            if body is None:
                self.send_error(404)
            else:
                self.reply("video/mp2t", body)
        else:
            self.send_error(404)


def main():
    Handler.channel = Channel()
    ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()


if __name__ == "__main__":
    main()
