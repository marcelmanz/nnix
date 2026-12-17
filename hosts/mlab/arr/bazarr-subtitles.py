"""Make Bazarr look for English subtitles on every movie and series by default.

Keeps an "English" languages profile, makes it the default for new items, assigns it to items that
have no profile yet and keeps the login-free providers enabled. Provider logins stay in the UI.
"""

import json
import os
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

PROFILE_NAME = "English"
LANGUAGE = "en"
MINIMUM_SCORE_MOVIE = 60
# addic7ed only has TV subtitles and its scraper breaks on every search
BROKEN_PROVIDERS = {"addic7ed"}
LOGIN_FREE_PROVIDERS = {"yifysubtitles", "embeddedsubtitles", "animetosho"}

BASE = os.environ["BAZARR_URL"]
KEY = Path(os.environ["BAZARR_API_KEY_FILE"]).read_text().strip()


def api(method, path, form=None):
    request = urllib.request.Request(
        f"{BASE}/api{path}",
        method=method,
        data=None
        if form is None
        else urllib.parse.urlencode(form, doseq=True).encode(),
        headers={"X-API-KEY": KEY},
    )
    with urllib.request.urlopen(request, timeout=60) as response:
        return json.loads(response.read() or "null")


def wait_until_up():
    for _ in range(60):
        try:
            return api("GET", "/system/status")
        except (urllib.error.URLError, ConnectionError):
            time.sleep(5)
    raise RuntimeError(f"{BASE} did not come up")


def ensure_profile():
    profiles = api("GET", "/system/languages/profiles")
    profile = next((p for p in profiles if p["name"] == PROFILE_NAME), None)
    if profile:
        return profile["profileId"], profiles

    profile = {
        "profileId": max((p["profileId"] for p in profiles), default=0) + 1,
        "name": PROFILE_NAME,
        "cutoff": None,
        "items": [
            {
                "id": 1,
                "language": LANGUAGE,
                "hi": "False",
                "forced": "False",
                "audio_exclude": "False",
                "audio_only_include": "False",
            }
        ],
        "mustContain": [],
        "mustNotContain": [],
        "originalFormat": None,
        "tag": None,
    }
    return profile["profileId"], profiles + [profile]


def main():
    wait_until_up()
    profile_id, profiles = ensure_profile()
    settings = api("GET", "/system/settings")
    enabled_languages = {
        language["code2"]
        for language in api("GET", "/system/languages")
        if language["enabled"]
    }
    providers = (
        set(settings["general"]["enabled_providers"]) - BROKEN_PROVIDERS
    ) | LOGIN_FREE_PROVIDERS

    api(
        "POST",
        "/system/settings",
        {
            "languages-enabled": sorted(enabled_languages | {LANGUAGE}),
            "languages-profiles": json.dumps(profiles),
            "settings-general-enabled_providers": sorted(providers),
            "settings-general-movie_default_enabled": "true",
            "settings-general-movie_default_profile": profile_id,
            "settings-general-serie_default_enabled": "true",
            "settings-general-serie_default_profile": profile_id,
            "settings-general-minimum_score_movie": MINIMUM_SCORE_MOVIE,
        },
    )

    movies = [m for m in api("GET", "/movies")["data"] if m["profileId"] is None]
    if movies:
        api(
            "POST",
            "/movies",
            {
                "radarrid": [m["radarrId"] for m in movies],
                "profileid": [profile_id] * len(movies),
            },
        )
    series = [s for s in api("GET", "/series")["data"] if s["profileId"] is None]
    if series:
        api(
            "POST",
            "/series",
            {
                "seriesid": [s["sonarrSeriesId"] for s in series],
                "profileid": [profile_id] * len(series),
            },
        )
    print(
        f"bazarr: {PROFILE_NAME} profile is default; assigned to {len(movies)} movies "
        f"and {len(series)} series; providers: {', '.join(sorted(providers))}"
    )


if __name__ == "__main__":
    main()
