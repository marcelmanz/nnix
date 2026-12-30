"""Give Jellyfin movies and series a title, logo and poster in their original language.

English titles are left alone, Jellyfin already prefers English metadata.
Titles without a native image keep the one they have and are looked up again on the next run. Each
title and image is only changed once, so one picked by hand afterwards stays.
"""

import json
import os
import sys
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

URL = os.environ["JELLYFIN_URL"]
API_KEY = Path(os.environ["JELLYFIN_API_KEY_FILE"]).read_text().strip()
STATE_DIRECTORY = Path(os.environ["STATE_DIRECTORY"])
# ISO 639-1, the other languages get the English title in parentheses
EUROPEAN_LANGUAGES = set(
    "be bg bs ca cs cy da de el es et eu fi fr ga gl hr hu is it lb lt lv mk mt nb nl nn no pl"
    " pt ro ru sk sl sq sr sv uk".split()
)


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


def native_images(item, image_type):
    images = jellyfin(
        "GET",
        f"/Items/{item['Id']}/RemoteImages",
        type=image_type,
        includeAllLanguages="true",
    )["Images"]
    return [
        image
        for image in images
        if image.get("Language") == item["OriginalLanguage"]
        and not image["Url"].endswith(".svg")
    ]


def widest(images):
    return max(images, key=lambda image: image.get("Width") or 0, default=None)


def top_rated(images):
    return max(
        images, key=lambda image: image.get("CommunityRating") or 0, default=None
    )


def set_native_images(items, image_type, pick, state_file, dry_run):
    done = json.loads(state_file.read_text()) if state_file.exists() else {}
    for item in items:
        if item["Id"] in done:
            continue
        try:
            image = pick(native_images(item, image_type))
            if image is None:
                continue
            if not dry_run:
                jellyfin(
                    "POST",
                    f"/Items/{item['Id']}/RemoteImages/Download",
                    type=image_type,
                    imageUrl=image["Url"],
                )
        except (urllib.error.URLError, TimeoutError) as error:
            print(f"{item['Name']}: {error}", file=sys.stderr)
            continue
        print(f"{item['Name']}: {image_type} {item['OriginalLanguage']} {image['Url']}")
        if not dry_run:
            done[item["Id"]] = image["Url"]
            state_file.write_text(json.dumps(done))


def native_title(item):
    original, english = item["OriginalTitle"], item["Name"]
    if (
        item["OriginalLanguage"] in EUROPEAN_LANGUAGES
        or original.casefold() == english.casefold()
    ):
        return original
    return f"{original} ({english})"


def set_native_titles(items, state_file, dry_run):
    done = json.loads(state_file.read_text()) if state_file.exists() else {}
    user_id = jellyfin("GET", "/Users")[0]["Id"]
    for item in items:
        if item["Id"] in done or not item.get("OriginalTitle"):
            continue
        title = native_title(item)
        print(f"{item['Name']}: {title}")
        if dry_run:
            continue
        try:
            details = jellyfin("GET", f"/Items/{item['Id']}", userId=user_id)
            details["Name"] = title
            details["LockedFields"] = sorted({*details.get("LockedFields", []), "Name"})
            if item["OriginalLanguage"] not in EUROPEAN_LANGUAGES:
                details["ForcedSortName"] = item["Name"]
            jellyfin("POST", f"/Items/{item['Id']}", body=details)
        except (urllib.error.URLError, TimeoutError) as error:
            print(f"{item['Name']}: {error}", file=sys.stderr)
            continue
        done[item["Id"]] = item["Name"]
        state_file.write_text(json.dumps(done))


def main():
    dry_run = "--dry-run" in sys.argv
    items = jellyfin(
        "GET",
        "/Items",
        recursive="true",
        includeItemTypes="Movie,Series",
        fields="OriginalLanguage,OriginalTitle",
    )["Items"]
    foreign = [
        item for item in items if item.get("OriginalLanguage") not in (None, "", "en")
    ]
    set_native_titles(foreign, STATE_DIRECTORY / "titles.json", dry_run)
    set_native_images(foreign, "Logo", widest, STATE_DIRECTORY / "logos.json", dry_run)
    set_native_images(
        foreign, "Primary", top_rated, STATE_DIRECTORY / "posters.json", dry_run
    )


if __name__ == "__main__":
    main()
