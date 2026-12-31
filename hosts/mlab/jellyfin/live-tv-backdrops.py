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
STATE = Path(os.environ["STATE_DIRECTORY"]) / "logos.json"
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


def render_backdrop(logo):
    return subprocess.run(
        ["magick", "-", "-resize", "640x360", "-background", BACKGROUND]
        + ["-gravity", "center", "-extent", "1920x1080", "-quality", "90", "jpg:-"],
        input=logo,
        capture_output=True,
        check=True,
    ).stdout


def set_backdrop(channel):
    images = f"/Items/{channel['Id']}/Images"
    backdrop = render_backdrop(jellyfin("GET", f"{images}/Primary", format="Png"))
    for _ in channel.get("BackdropImageTags", []):
        jellyfin("DELETE", f"{images}/Backdrop/0")
    jellyfin("POST", f"{images}/Backdrop", base64.b64encode(backdrop), "image/jpeg")


def main():
    dry_run = "--dry-run" in sys.argv
    rendered = json.loads(STATE.read_text()) if STATE.exists() else {}
    current = {}
    failed = False
    for channel in json.loads(jellyfin("GET", "/LiveTv/Channels"))["Items"]:
        logo = channel.get("ImageTags", {}).get("Primary")
        if not logo:
            continue
        if channel.get("BackdropImageTags") and rendered.get(channel["Id"]) == logo:
            current[channel["Id"]] = logo
            continue
        print(f"backdrop {channel['Name']}")
        if dry_run:
            continue
        try:
            set_backdrop(channel)
            current[channel["Id"]] = logo
        except (OSError, subprocess.CalledProcessError) as error:
            print(f"failed {channel['Name']}: {error}", file=sys.stderr)
            failed = True
    if not dry_run:
        STATE.write_text(json.dumps(current))
    sys.exit(failed)


main()
