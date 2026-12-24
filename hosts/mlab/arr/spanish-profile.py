"""Keep a "Spanish" quality profile in Radarr and Sonarr that only grabs Spanish releases.

Picking this profile for a movie or series is how you ask for its Spanish version; every other
profile is left alone.
"""

import json
import os
import time
import urllib.error
import urllib.request
from pathlib import Path

NAME = "Spanish"
BASE_PROFILE = "HD-1080p"
SPANISH_SCORE = 1000
# Indexers report Latin American dubs as plain "Spanish", so the release title has to say Castilian
SPAIN_TITLE = r"\b(castellano|spanish|espa[ñn]ol|esp|spa)\b"
LATIN_TITLE = r"\b(latino|lat|latam|latin)\b"
LOW_BITRATE_TITLE = r"\bmicro[ ._-]?hd"
CUTOFF_QUALITY = "Bluray-1080p"
INSTANCES = {
    "radarr": (os.environ["RADARR_URL"], os.environ["RADARR_API_KEY_FILE"]),
    "sonarr": (os.environ["SONARR_URL"], os.environ["SONARR_API_KEY_FILE"]),
}


def api(base, key, method, path, body=None):
    request = urllib.request.Request(
        f"{base}/api/v3{path}",
        method=method,
        data=None if body is None else json.dumps(body).encode(),
        headers={"X-Api-Key": key, "Content-Type": "application/json"},
    )
    with urllib.request.urlopen(request, timeout=30) as response:
        return json.loads(response.read() or "null")


def wait_until_up(base, key):
    for _ in range(60):
        try:
            return api(base, key, "GET", "/system/status")
        except (urllib.error.URLError, ConnectionError):
            time.sleep(5)
    raise RuntimeError(f"{base} did not come up")


def by_name(items, name):
    return next((item for item in items if item["name"] == name), None)


def specification(schemas, implementation, name, value, negate=False):
    schema = next(spec for spec in schemas if spec["implementation"] == implementation)
    return {
        "name": name,
        "implementation": implementation,
        "negate": negate,
        "required": True,
        "fields": [
            {**field, "value": value} if field["name"] == "value" else field
            for field in schema["fields"]
        ],
    }


def ensure_custom_format(base, key):
    schemas = api(base, key, "GET", "/customformat/schema")
    custom_format = {
        "name": NAME,
        "includeCustomFormatWhenRenaming": False,
        "specifications": [
            specification(
                schemas, "ReleaseTitleSpecification", "Castilian title", SPAIN_TITLE
            ),
            specification(
                schemas,
                "ReleaseTitleSpecification",
                "Latin American title",
                LATIN_TITLE,
                negate=True,
            ),
            specification(
                schemas,
                "ReleaseTitleSpecification",
                "Low bitrate title",
                LOW_BITRATE_TITLE,
                negate=True,
            ),
        ],
    }
    existing = by_name(api(base, key, "GET", "/customformat"), NAME)
    if existing:
        return api(
            base,
            key,
            "PUT",
            f"/customformat/{existing['id']}",
            {**custom_format, "id": existing["id"]},
        )
    return api(base, key, "POST", "/customformat", custom_format)


def ensure_quality_profile(base, key, custom_format, any_language):
    profiles = api(base, key, "GET", "/qualityprofile")
    profile = by_name(profiles, NAME)
    if profile is None:
        profile = {**by_name(profiles, BASE_PROFILE), "name": NAME}
        del profile["id"]

    format_items = [
        item for item in profile["formatItems"] if item["format"] != custom_format["id"]
    ]
    format_items.append(
        {"format": custom_format["id"], "name": NAME, "score": SPANISH_SCORE}
    )
    profile["formatItems"] = format_items
    profile["minFormatScore"] = SPANISH_SCORE

    cutoff = next(
        item
        for item in profile["items"]
        if item.get("quality", {}).get("name") == CUTOFF_QUALITY
    )
    cutoff["allowed"] = True
    profile["cutoff"] = cutoff["quality"]["id"]
    profile["upgradeAllowed"] = True

    # Radarr rejects releases outside the profile language before custom formats are scored
    if "language" in profile:
        profile["language"] = any_language

    if "id" in profile:
        api(base, key, "PUT", f"/qualityprofile/{profile['id']}", profile)
    else:
        api(base, key, "POST", "/qualityprofile", profile)


def main():
    for app, (base, key_file) in INSTANCES.items():
        key = Path(key_file).read_text().strip()
        wait_until_up(base, key)
        languages = api(base, key, "GET", "/language")
        custom_format = ensure_custom_format(base, key)
        ensure_quality_profile(base, key, custom_format, by_name(languages, "Any"))
        print(f"{app}: {NAME} profile up to date")


if __name__ == "__main__":
    main()
