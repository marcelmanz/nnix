"""Keep anime under the anime root folder, where Shoko watches, instead of the Jellyfin movie/tv libraries.

A Radarr movie counts as anime when it carries the "anime" tag (auto-tagged for Japanese animation);
a Sonarr series when it carries that tag or its type is Anime. Anything outside the anime root is moved there with its files,
and any other Sonarr series inside it is moved to the tv root folder.

`anime-move TITLE` marks a movie or series as anime and moves it right away.
"""

import json
import os
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

ANIME_ROOT = "/var/lib/media/anime"
TV_ROOT = "/var/lib/media/tv"
TAG = "anime"
AUTO_TAG_NAME = "Japanese animation"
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


def by_name(items, name, field="name"):
    return next((item for item in items if item[field] == name), None)


def under_anime_root(path):
    return path.rstrip("/").startswith(ANIME_ROOT + "/")


def movable(app, item):
    if item["path"].rstrip("/") == ANIME_ROOT:
        print(
            f"{app}: {item['title']} has the anime root itself as its path, fix it by hand"
        )
        return False
    return not under_anime_root(item["path"])


def ensure_root_folder(base, key):
    if not any(
        folder["path"].rstrip("/") == ANIME_ROOT
        for folder in api(base, key, "GET", "/rootfolder")
    ):
        api(base, key, "POST", "/rootfolder", {"path": ANIME_ROOT})


def ensure_tag(base, key):
    tag = by_name(api(base, key, "GET", "/tag"), TAG, field="label")
    return tag or api(base, key, "POST", "/tag", {"label": TAG})


def specification(schemas, implementation, name, value):
    schema = next(spec for spec in schemas if spec["implementation"] == implementation)
    return {
        "name": name,
        "implementation": implementation,
        "negate": False,
        "required": True,
        "fields": [
            {**field, "value": value} if field["name"] == "value" else field
            for field in schema["fields"]
        ],
    }


def ensure_auto_tagging(base, key, tag):
    schemas = api(base, key, "GET", "/autotagging/schema")
    japanese = by_name(api(base, key, "GET", "/language"), "Japanese")
    rule = {
        "name": AUTO_TAG_NAME,
        "removeTagsAutomatically": False,
        "tags": [tag["id"]],
        "specifications": [
            specification(
                schemas, "GenreSpecification", "Animation", ["Animation", "Anime"]
            ),
            specification(
                schemas, "OriginalLanguageSpecification", "Japanese", japanese["id"]
            ),
        ],
    }
    existing = by_name(api(base, key, "GET", "/autotagging"), AUTO_TAG_NAME)
    if existing:
        api(
            base,
            key,
            "PUT",
            f"/autotagging/{existing['id']}",
            {**rule, "id": existing["id"]},
        )
    else:
        api(base, key, "POST", "/autotagging", rule)


def move_movies(base, key, movies):
    if not movies:
        return
    api(
        base,
        key,
        "PUT",
        "/movie/editor",
        {
            "movieIds": [m["id"] for m in movies],
            "rootFolderPath": ANIME_ROOT,
            "moveFiles": True,
        },
    )
    for movie in movies:
        print(f"radarr: moved {movie['title']} to {ANIME_ROOT}")
        api(
            base,
            key,
            "POST",
            "/command",
            {"name": "RescanMovie", "movieId": movie["id"]},
        )


def set_anime_type(base, key, series):
    if not series:
        return
    api(
        base,
        key,
        "PUT",
        "/series/editor",
        {"seriesIds": [s["id"] for s in series], "seriesType": "anime"},
    )
    for show in series:
        show["seriesType"] = "anime"
        print(f"sonarr: set {show['title']} to the anime series type")


def move_series(base, key, series, root):
    if not series:
        return
    api(
        base,
        key,
        "PUT",
        "/series/editor",
        {
            "seriesIds": [s["id"] for s in series],
            "rootFolderPath": root,
            "moveFiles": True,
        },
    )
    for show in series:
        print(f"sonarr: moved {show['title']} to {root}")
        api(
            base,
            key,
            "POST",
            "/command",
            {"name": "RescanSeries", "seriesId": show["id"]},
        )


def sync_radarr(base, key):
    ensure_root_folder(base, key)
    tag = ensure_tag(base, key)
    ensure_auto_tagging(base, key, tag)
    misplaced = [
        movie
        for movie in api(base, key, "GET", "/movie")
        if tag["id"] in movie["tags"] and movable("radarr", movie)
    ]
    move_movies(base, key, misplaced)


def sync_sonarr(base, key):
    ensure_root_folder(base, key)
    tag = ensure_tag(base, key)
    ensure_auto_tagging(base, key, tag)
    series = api(base, key, "GET", "/series")
    set_anime_type(
        base,
        key,
        [
            show
            for show in series
            if tag["id"] in show["tags"] and show["seriesType"] != "anime"
        ],
    )
    misplaced_anime = [
        show
        for show in series
        if show["seriesType"] == "anime" and movable("sonarr", show)
    ]
    misplaced_tv = [
        show
        for show in series
        if show["seriesType"] != "anime" and under_anime_root(show["path"])
    ]
    move_series(base, key, misplaced_anime, ANIME_ROOT)
    move_series(base, key, misplaced_tv, TV_ROOT)


def matching(items, title):
    needle = title.casefold()
    return [item for item in items if needle in item["title"].casefold()]


def mark_as_anime(keys, title):
    radarr_base, radarr_key = keys["radarr"]
    sonarr_base, sonarr_key = keys["sonarr"]
    movies = matching(api(radarr_base, radarr_key, "GET", "/movie"), title)
    series = matching(api(sonarr_base, sonarr_key, "GET", "/series"), title)
    found = [f"movie: {m['title']} ({m['year']})" for m in movies] + [
        f"series: {s['title']} ({s['year']})" for s in series
    ]
    if len(found) != 1:
        print(
            f"{len(found)} matches for {title!r}, need exactly one:", *found, sep="\n  "
        )
        sys.exit(1)

    if movies:
        tag = ensure_tag(radarr_base, radarr_key)
        api(
            radarr_base,
            radarr_key,
            "PUT",
            "/movie/editor",
            {"movieIds": [movies[0]["id"]], "tags": [tag["id"]], "applyTags": "add"},
        )
    else:
        show = api(sonarr_base, sonarr_key, "GET", f"/series/{series[0]['id']}")
        api(
            sonarr_base,
            sonarr_key,
            "PUT",
            f"/series/{show['id']}",
            {**show, "seriesType": "anime"},
        )
    print(f"marked {found[0]} as anime")


def main():
    keys = {}
    for app, (base, key_file) in INSTANCES.items():
        key = Path(key_file).read_text().strip()
        wait_until_up(base, key)
        keys[app] = (base, key)

    if len(sys.argv) > 1:
        mark_as_anime(keys, " ".join(sys.argv[1:]))

    sync_radarr(*keys["radarr"])
    sync_sonarr(*keys["sonarr"])


if __name__ == "__main__":
    main()
