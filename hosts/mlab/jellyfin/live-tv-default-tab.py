"""Open Live TV on the Channels tab for every Jellyfin account that hasn't picked a tab."""

import json
import os
import sys
import urllib.parse
import urllib.request
from pathlib import Path

URL = os.environ["JELLYFIN_URL"]
API_KEY = Path(os.environ["JELLYFIN_API_KEY_FILE"]).read_text().strip()
PREFERENCE = "landing-livetv"
DEFAULT_TAB = "channels"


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
    for user in jellyfin("GET", "/Users"):
        web_client = {"userId": user["Id"], "client": "emby"}
        preferences = jellyfin("GET", "/DisplayPreferences/usersettings", **web_client)
        if preferences["CustomPrefs"].get(PREFERENCE):
            continue
        print(f"set {user['Name']}: {DEFAULT_TAB}")
        if not dry_run:
            preferences["CustomPrefs"][PREFERENCE] = DEFAULT_TAB
            jellyfin(
                "POST", "/DisplayPreferences/usersettings", preferences, **web_client
            )


main()
