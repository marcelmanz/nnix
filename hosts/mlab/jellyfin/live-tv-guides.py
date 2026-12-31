"""Add missing XMLTV guides to Jellyfin and reload its channels and programmes."""

import json
import os
import sys
import urllib.parse
import urllib.request
from pathlib import Path

URL = os.environ["JELLYFIN_URL"]
API_KEY = Path(os.environ["JELLYFIN_API_KEY_FILE"]).read_text().strip()
GUIDES = os.environ["GUIDES"].split()


def jellyfin(method, path, body=None, **query):
    request = urllib.request.Request(
        f"{URL}{path}?{urllib.parse.urlencode(query)}",
        method=method,
        data=None if body is None else json.dumps(body).encode(),
        headers={
            "Authorization": f'MediaBrowser Token="{API_KEY}"',
            "Content-Type": "application/json",
        },
    )
    with urllib.request.urlopen(request, timeout=60) as response:
        return json.loads(response.read() or "null")


def main():
    dry_run = "--dry-run" in sys.argv
    live_tv = jellyfin("GET", "/System/Configuration/livetv")
    existing = {provider["Path"] for provider in live_tv["ListingProviders"]}
    for guide in GUIDES:
        if guide in existing:
            continue
        print(f"add {guide}")
        if not dry_run:
            provider = {"Type": "xmltv", "Path": guide, "EnableAllTuners": True}
            jellyfin("POST", "/LiveTv/ListingProviders", provider)
    tasks = jellyfin("GET", "/ScheduledTasks")
    refresh = next(task for task in tasks if task["Key"] == "RefreshGuide")
    print(f"run {refresh['Name']}")
    if not dry_run:
        jellyfin("POST", f"/ScheduledTasks/Running/{refresh['Id']}")


main()
