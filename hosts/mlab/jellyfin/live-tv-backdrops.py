"""Give Jellyfin's live TV channels an opaque backdrop, shown while a channel loads."""

import base64
import json
import os
import subprocess
import sys
import urllib.parse
import urllib.request
from pathlib import Path

URL = os.environ["JELLYFIN_URL"]
API_KEY = Path(os.environ["JELLYFIN_API_KEY_FILE"]).read_text().strip()
STATE = Path(os.environ["STATE_DIRECTORY"]) / "backdrops.json"
ARTWORK = json.loads(Path(os.environ["ARTWORK_FILE"]).read_text())
BACKGROUND = "#101010"


def jellyfin(method, path, data=None, content_type="application/json", **query):
    request = urllib.request.Request(
        f"{URL}{path}?{urllib.parse.urlencode(query)}",
        method=method,
        data=data,
        headers={
            "Authorization": f'MediaBrowser Token="{API_KEY}"',
            "Content-Type": content_type,
        },
    )
    with urllib.request.urlopen(request, timeout=60) as response:
        return response.read()


def download(url):
    request = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0"})
    with urllib.request.urlopen(request, timeout=60) as response:
        return response.read()


def render(image, *resize):
    return subprocess.run(
        ["magick", "-[0]", *resize, "-background", BACKGROUND, "-gravity", "center"]
        + ["-extent", "1920x1080", "-quality", "90", "jpg:-"],
        input=image,
        capture_output=True,
        check=True,
    ).stdout


def render_logo(channel):
    logo = jellyfin("GET", f"/Items/{channel['Id']}/Images/Primary", format="Png")
    return render(logo, "-resize", "640x360")


def render_artwork(url):
    return render(download(url), "-resize", "1920x1080^")


def set_backdrop(channel, backdrop):
    images = f"/Items/{channel['Id']}/Images"
    for _ in channel.get("BackdropImageTags", []):
        jellyfin("DELETE", f"{images}/Backdrop/0")
    jellyfin("POST", f"{images}/Backdrop", base64.b64encode(backdrop), "image/jpeg")


def main():
    dry_run = "--dry-run" in sys.argv
    rendered = json.loads(STATE.read_text()) if STATE.exists() else {}
    current = {}
    failed = False
    for channel in json.loads(jellyfin("GET", "/LiveTv/Channels"))["Items"]:
        channel_id = channel["Id"]
        logo = channel.get("ImageTags", {}).get("Primary")
        artwork = ARTWORK.get(channel["Name"])
        source = artwork or logo
        if not source:
            continue
        has_backdrop = bool(channel.get("BackdropImageTags"))
        if has_backdrop and channel_id in rendered:
            current[channel_id] = rendered[channel_id]
            if rendered[channel_id] == source:
                continue
        print(f"backdrop {channel['Name']}")
        if dry_run:
            continue
        try:
            try:
                backdrop = render_artwork(artwork) if artwork else render_logo(channel)
            except (OSError, subprocess.CalledProcessError):
                if not artwork or not logo or has_backdrop:
                    raise
                print(f"artwork unavailable for {channel['Name']}", file=sys.stderr)
                source = logo
                backdrop = render_logo(channel)
            set_backdrop(channel, backdrop)
            current[channel_id] = source
        except (OSError, subprocess.CalledProcessError) as error:
            print(f"failed {channel['Name']}: {error}", file=sys.stderr)
            failed = True
    if not dry_run:
        STATE.write_text(json.dumps(current))
    sys.exit(failed)


main()
