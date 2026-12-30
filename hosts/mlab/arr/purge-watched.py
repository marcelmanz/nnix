"""Delete movies and episodes someone has watched in Jellyfin.

`purge-watched list` prints one watched file per line: path, kind, title, size, last played.
`purge-watched delete` reads paths from stdin. Each file is deleted through Radarr or Sonarr and
its movie or episode is unmonitored, so it is not downloaded again; subtitles and other files
sharing its name go too. Files neither manages are skipped. Jellyfin rescans and Seerr re-checks
availability afterwards.
"""

import json
import os
import sys
import urllib.parse
import urllib.request

JELLYFIN = (os.environ["JELLYFIN_URL"], os.environ["JELLYFIN_API_KEY_FILE"])
RADARR = (os.environ["RADARR_URL"], os.environ["RADARR_API_KEY_FILE"])
SONARR = (os.environ["SONARR_URL"], os.environ["SONARR_API_KEY_FILE"])
SEERR = (os.environ["SEERR_URL"], os.environ["SEERR_API_KEY_FILE"])


def read_key(path):
    with open(path) as key_file:
        return key_file.read().strip()


def request(url, method, headers, body=None):
    data = None if body is None else json.dumps(body).encode()
    req = urllib.request.Request(
        url,
        method=method,
        data=data,
        headers={**headers, "Content-Type": "application/json"},
    )
    with urllib.request.urlopen(req, timeout=60) as response:
        return json.loads(response.read() or "null")


def jellyfin(method, path, **query):
    base, key_file = JELLYFIN
    url = f"{base}{path}?{urllib.parse.urlencode(query)}"
    token = read_key(key_file)
    return request(url, method, {"Authorization": f'MediaBrowser Token="{token}"'})


def arr(instance, method, path, body=None):
    base, key_file = instance
    return request(
        f"{base}/api/v3{path}", method, {"X-Api-Key": read_key(key_file)}, body
    )


def watched_items():
    items = {}
    for user in jellyfin("GET", "/Users"):
        played = jellyfin(
            "GET",
            "/Items",
            userId=user["Id"],
            Recursive="true",
            IncludeItemTypes="Movie,Episode",
            Filters="IsPlayed",
            Fields="Path",
        )["Items"]
        for item in played:
            if not item.get("Path") or not os.path.isfile(item["Path"]):
                continue
            path = os.path.realpath(item["Path"])
            last_played = (item.get("UserData") or {}).get("LastPlayedDate", "")[:10]
            previous = items.get(path)
            if previous and previous["last_played"] >= last_played:
                continue
            if item["Type"] == "Episode":
                title = f"{item.get('SeriesName', '?')} S{item.get('ParentIndexNumber', 0):02}E{item.get('IndexNumber', 0):02} {item['Name']}"
            else:
                title = f"{item['Name']} ({item.get('ProductionYear', '?')})"
            items[path] = {
                "kind": item["Type"].lower(),
                "title": title,
                "last_played": last_played,
            }
    return items


def list_watched():
    items = sorted(watched_items().items(), key=lambda entry: entry[1]["last_played"])
    title_width = min(70, max((len(item["title"]) for _, item in items), default=0))
    for path, item in items:
        size_gb = os.path.getsize(path) / 2**30
        title = item["title"][:title_width]
        row = f"{item['kind']:<7}  {title:<{title_width}}  {size_gb:>6.1f} GB  {item['last_played']}"
        print(f"{path}\t{row}")


def radarr_files():
    files = {}
    for movie in arr(RADARR, "GET", "/movie"):
        movie_file = movie.get("movieFile")
        if movie_file:
            files[movie_file["path"]] = (movie, movie_file)
    return files


def sonarr_files():
    files = {}
    for series in arr(SONARR, "GET", "/series"):
        for episode_file in arr(SONARR, "GET", f"/episodefile?seriesId={series['id']}"):
            files[episode_file["path"]] = episode_file
    return files


def delete_movie_file(movie, movie_file):
    arr(RADARR, "PUT", "/movie/editor", {"movieIds": [movie["id"]], "monitored": False})
    arr(RADARR, "DELETE", f"/moviefile/{movie_file['id']}")


def delete_episode_file(episode_file):
    episodes = arr(SONARR, "GET", f"/episode?episodeFileId={episode_file['id']}")
    episode_ids = [episode["id"] for episode in episodes]
    if episode_ids:
        arr(
            SONARR,
            "PUT",
            "/episode/monitor",
            {"episodeIds": episode_ids, "monitored": False},
        )
    arr(SONARR, "DELETE", f"/episodefile/{episode_file['id']}")


def remove_leftovers(path):
    folder, name = os.path.split(path)
    stem = os.path.splitext(name)[0]
    if not os.path.isdir(folder):
        return
    for entry in os.listdir(folder):
        sidecar = os.path.join(folder, entry)
        if entry.startswith(stem + ".") and os.path.isfile(sidecar):
            os.remove(sidecar)
    if not os.listdir(folder):
        os.rmdir(folder)


def seerr_availability_sync():
    base, key_file = SEERR
    request(
        f"{base}/api/v1/settings/jobs/availability-sync/run",
        "POST",
        {"X-Api-Key": read_key(key_file)},
    )


def delete_watched(paths):
    movies = radarr_files()
    episodes = sonarr_files()
    freed = 0
    for path in paths:
        if not os.path.isfile(path):
            print(f"gone already: {path}")
            continue
        size = os.path.getsize(path)
        if path in movies:
            delete_movie_file(*movies[path])
        elif path in episodes:
            delete_episode_file(episodes[path])
        else:
            print(f"skipped, not managed by Radarr or Sonarr: {path}")
            continue
        remove_leftovers(path)
        freed += size
        print(f"deleted {path}")
    jellyfin("POST", "/Library/Refresh")
    seerr_availability_sync()
    print(f"freed {freed / 2**30:.1f} GB")


def main():
    command = sys.argv[1] if len(sys.argv) > 1 else ""
    if command == "list":
        list_watched()
    elif command == "delete":
        delete_watched([line.rstrip("\n") for line in sys.stdin if line.strip()])
    else:
        print(
            "usage: purge-watched list | purge-watched delete < paths", file=sys.stderr
        )
        sys.exit(2)


if __name__ == "__main__":
    main()
