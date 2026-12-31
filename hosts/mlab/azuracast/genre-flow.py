"""Order the default AzuraCast playlist into genre sets, using Navidrome's genre and BPM tags.

Usage: genre-flow.py [--dry-run | --self-check]
"""

import json
import os
import random
import sqlite3
import subprocess
import sys
import time
from collections import Counter, defaultdict, deque
from datetime import datetime, timedelta
from itertools import pairwise
from statistics import median

NAVIDROME_DB = os.environ.get("NAVIDROME_DB", "/var/lib/navidrome/navidrome.db")
STATE_FILE = os.environ.get("STATE_FILE", "/var/lib/azuracast-genre-flow/state.json")

LAP_HOURS = 4
MIN_SET_HOURS = 0.75

DAY_START_HOUR = 8
NIGHT_START_HOUR = 21
OFF_HOURS_SET_CHANCE = 0.15

# Airing order: neighbours should sound good next to each other, and the last leads to the first.
DAY_FAMILIES = ["ambient", "dub", "jazz", "house"]
NIGHT_FAMILIES = ["electro", "techno", "trance", "hard", "bass"]
# Shared out over the cycle: one short set every day and every night.
SHARED_FAMILY = "rock"
FAMILIES = [*DAY_FAMILIES, *NIGHT_FAMILIES, SHARED_FAMILY]

# First match wins, so specific names go before the generic ones they contain.
GENRE_KEYWORDS = [
    ("electro", ["dark disco", "disco punk", "electroclash", "ebm", "miami bass"]),
    ("hard", ["hard techno", "hardcore", "hard house", "gabber", "schranz", "donk"]),
    ("hard", ["acid techno", "industrial", "rave", "bounce", "eurodance"]),
    ("bass", ["drum and bass", "jungle", "dubstep", "footwork", "garage", "grime"]),
    ("bass", ["hip hop", "bassline", "skweee"]),
    ("rock", ["metal", "rock", "punk", "gothic", "new wave", "alternative"]),
    ("jazz", ["jazz", "zeuhl", "avant-prog", "mpb", "forró", "pop"]),
    ("trance", ["trance", "psychedelic"]),
    ("techno", ["techno"]),
    ("house", ["house", "disco"]),
    ("electro", ["breaks", "breakbeat", "big beat"]),
    ("ambient", ["ambient", "drone", "new age", "downtempo", "lounge", "idm"]),
    ("ambient", ["dungeon synth", "easy listening", "exotica", "shoegaze"]),
    ("ambient", ["sound art", "glitch", "vaporwave", "instrumental"]),
    ("dub", ["dub", "reggae", "ska", "worldbeat", "afrobeat"]),
]


def genre_family(genre):
    name = genre.lower()
    if name == "electro":
        return "electro"
    for family, keywords in GENRE_KEYWORDS:
        if any(keyword in name for keyword in keywords):
            return family
    return None


def tagged_family(genres):
    votes = Counter(filter(None, map(genre_family, genres)))
    if not votes:
        return None
    return max(votes, key=lambda family: (votes[family], -FAMILIES.index(family)))


def bpm_family(bpm):
    if bpm < 105:
        return "ambient"
    return "house" if bpm < 128 else "techno"


def assign_families(tracks):
    albums = defaultdict(list)
    for track in tracks:
        track["family"] = tagged_family(track["genres"])
        albums[os.path.dirname(track["path"])].append(track)
    for album in albums.values():
        tagged = Counter(t["family"] for t in album if t["family"])
        if tagged:
            fallback = tagged.most_common(1)[0][0]
        else:
            fallback = bpm_family(median(t["bpm"] for t in album))
        for track in album:
            track["family"] = track["family"] or fallback


def spread(groups, rng):
    """Interleave groups so each one is evenly distributed over the result."""
    placed = []
    for group in groups:
        group = rng.sample(group, len(group))
        offset = rng.random()
        placed += [((i + offset) / len(group), t) for i, t in enumerate(group)]
    return [track for _, track in sorted(placed, key=lambda item: item[0])]


def separate_artists(tracks):
    remaining = list(tracks)
    ordered = []
    while remaining:
        last_artist = ordered[-1]["artist"] if ordered else None
        pick = next((t for t in remaining if t["artist"] != last_artist), remaining[0])
        remaining.remove(pick)
        ordered.append(pick)
    return ordered


def build_sets(tracks, families, start_family, rng):
    hours = sum(t["length"] for t in tracks) / 3600
    laps = max(1, round(hours / LAP_HOURS))
    by_family = defaultdict(list)
    for track in tracks:
        by_family[track["family"]].append(track)

    start = families.index(start_family) if start_family in families else 0
    ring = families[start:] + families[:start]
    sets = []
    for position, family in enumerate(ring):
        members = by_family[family]
        if not members:
            continue
        by_artist = defaultdict(list)
        for track in members:
            by_artist[track["artist"]].append(track)
        mixed = spread(by_artist.values(), rng)
        family_hours = sum(t["length"] for t in members) / 3600
        count = max(1, min(laps, len(members), int(family_hours / MIN_SET_HOURS)))
        first_lap = 0 if position == 0 else rng.randrange(-(-laps // count))
        for i in range(count):
            chunk = mixed[i * len(mixed) // count : (i + 1) * len(mixed) // count]
            chunk.sort(key=lambda t: t["bpm"])
            lap = min(laps - 1, i * laps // count + first_lap)
            sets.append((lap, position, i, separate_artists(chunk)))
    sets.sort(key=lambda s: s[:3])
    return [chunk for *_, chunk in sets]


def is_daytime(timestamp):
    hour = datetime.fromtimestamp(timestamp).hour
    return DAY_START_HOUR <= hour < NIGHT_START_HOUR


def period_of(timestamp):
    """Identify the day or night that contains the timestamp."""
    shifted = datetime.fromtimestamp(timestamp) - timedelta(hours=DAY_START_HOUR)
    return shifted.date(), is_daytime(timestamp)


def period_end(timestamp):
    now = datetime.fromtimestamp(timestamp)
    hour = NIGHT_START_HOUR if is_daytime(timestamp) else DAY_START_HOUR
    end = now.replace(hour=hour, minute=0, second=0, microsecond=0)
    return (end if end > now else end + timedelta(days=1)).timestamp()


def build_shared_sets(tracks, cycle_hours, rng):
    if not tracks:
        return deque()
    by_artist = defaultdict(list)
    for track in tracks:
        by_artist[track["artist"]].append(track)
    mixed = spread(by_artist.values(), rng)
    count = min(len(mixed), max(1, round(cycle_hours / 12)))
    chunks = (
        mixed[i * len(mixed) // count : (i + 1) * len(mixed) // count]
        for i in range(count)
    )
    return deque(
        separate_artists(sorted(chunk, key=lambda t: t["bpm"])) for chunk in chunks
    )


def plan(tracks, start_family, start_time, rng):
    queued = [t for t in tracks if t["queued"]]
    day_tracks = [t for t in queued if t["family"] in DAY_FAMILIES]
    night_tracks = [t for t in queued if t["family"] in NIGHT_FAMILIES]
    shared = [t for t in tracks if t["family"] == SHARED_FAMILY]
    day_sets = deque(build_sets(day_tracks, DAY_FAMILIES, start_family, rng))
    night_sets = deque(build_sets(night_tracks, NIGHT_FAMILIES, start_family, rng))
    cycle_hours = sum(t["length"] for t in queued) / 3600
    shared_sets = build_shared_sets(
        [t for t in shared if t["queued"]], cycle_hours, rng
    )
    served_periods = {period_of(t["last_played"]) for t in shared if t["last_played"]}
    shared_due = {}
    ordered = []
    clock = start_time
    while day_sets or night_sets:
        period = period_of(clock)
        if period not in shared_due:
            wait = rng.uniform(0.2, 0.7) * (period_end(clock) - clock)
            shared_due[period] = clock + wait
        preferred, other = (
            (day_sets, night_sets) if is_daytime(clock) else (night_sets, day_sets)
        )
        if shared_sets and period not in served_periods and clock >= shared_due[period]:
            chunk = shared_sets.popleft()
            served_periods.add(period)
        else:
            if ordered and other and rng.random() < OFF_HOURS_SET_CHANCE:
                preferred = other
            chunk = (preferred or other).popleft()
        ordered += chunk
        clock += sum(t["length"] for t in chunk)
    return ordered + [t for chunk in shared_sets for t in chunk]


def sql(statements):
    result = subprocess.run(
        [
            "podman",
            "exec",
            "-i",
            "azuracast",
            "sh",
            "-c",
            'MYSQL_PWD="$MYSQL_PASSWORD" exec mariadb -N -B -u azuracast azuracast',
        ],
        input=statements,
        capture_output=True,
        text=True,
        check=True,
    )
    return [line.split("\t") for line in result.stdout.splitlines()]


def navidrome_tags():
    db = sqlite3.connect(f"file:{NAVIDROME_DB}?mode=ro", uri=True)
    rows = db.execute(
        "SELECT path, artist, bpm, tags FROM media_file WHERE missing = 0"
    )
    tags = {}
    for path, artist, bpm, raw_tags in rows:
        genres = [g["value"] for g in json.loads(raw_tags or "{}").get("genre", [])]
        tags[path] = {"artist": artist, "bpm": bpm or 0, "genres": genres}
    db.close()
    return tags


def load_tracks(playlist_id):
    tags = navidrome_tags()
    untagged = {"artist": "", "bpm": 0, "genres": []}
    tracks = []
    for row_id, path_hex, length, is_queued, last_played in sql(
        "SELECT spm.id, HEX(sm.path), sm.length, spm.is_queued, spm.last_played "
        "FROM station_playlist_media spm JOIN station_media sm ON sm.id = spm.media_id "
        f"WHERE spm.playlist_id = {playlist_id};"
    ):
        path = bytes.fromhex(path_hex).decode()
        track = {
            "id": int(row_id),
            "path": path,
            "length": float(length),
            "queued": is_queued == "1",
            "last_played": int(last_played),
            **tags.get(path, untagged),
        }
        tracks.append(track)
    assign_families(tracks)
    return tracks


def read_state():
    try:
        with open(STATE_FILE) as state:
            return json.load(state)
    except FileNotFoundError:
        return None


def self_check():
    assert genre_family("Hard techno") == "hard"
    assert genre_family("Dub techno") == "techno"
    assert genre_family("Dubstep") == "bass"
    assert genre_family("Dub") == "dub"
    assert genre_family("Electronic") is None
    album = [
        {"path": "a/1", "genres": ["Jazz"], "bpm": 90},
        {"path": "a/2", "genres": [], "bpm": 180},
        {"path": "b/1", "genres": ["Electronic"], "bpm": 140},
        {"path": "c/1", "genres": [], "bpm": 0},
    ]
    assign_families(album)
    assert [t["family"] for t in album] == ["jazz", "jazz", "techno", "ambient"]
    assert {family for family, _ in GENRE_KEYWORDS} == set(FAMILIES)

    tracks = [
        {
            "id": i,
            "artist": str(i % 11),
            "bpm": i % 60 + 90,
            "length": 330,
            "queued": True,
            "last_played": 0,
            "family": FAMILIES[i % 10],
        }
        for i in range(700)
    ]
    evening = datetime(2026, 1, 1, NIGHT_START_HOUR).timestamp()
    ordered = plan(tracks, "techno", evening, random.Random(1))
    assert sorted(t["id"] for t in ordered) == list(range(700))
    assert ordered[0]["family"] == "techno"
    assert (
        plan(tracks, "techno", evening + 12 * 3600, random.Random(1))[0]["family"]
        == "ambient"
    )
    changes = sum(a["family"] != b["family"] for a, b in pairwise(ordered))
    assert changes < 150
    assert plan([], "techno", evening, random.Random(1)) == []
    print("self-check ok")


def main():
    if "--self-check" in sys.argv:
        return self_check()
    dry_run = "--dry-run" in sys.argv

    playlist = sql(
        "SELECT sp.id, sp.queue_reset_at FROM station_playlists sp "
        "JOIN station s ON s.id = sp.station_id WHERE s.short_name = 'radio_marcel' "
        "AND sp.name = 'default' AND sp.source = 'songs' "
        "AND sp.playback_order = 'shuffle' LIMIT 1;"
    )
    if not playlist:
        print("genre-flow: no default shuffle playlist, nothing to do")
        return
    playlist_id, reset_at = playlist[0]

    tracks = load_tracks(playlist_id)
    if not tracks:
        return
    latest = max(tracks, key=lambda t: t["last_played"])
    start_time = max(time.time(), latest["last_played"] + latest["length"])
    state = {
        "reset_at": reset_at,
        "ids": sorted(t["id"] for t in tracks),
        "daytime": is_daytime(start_time),
    }
    if not dry_run and read_state() == state:
        return

    if not any(t["queued"] for t in tracks):
        return
    ordered = plan(tracks, latest["family"], start_time, random.Random())

    if dry_run:
        clock = start_time
        for track in ordered:
            starts = datetime.fromtimestamp(clock).strftime("%a %H:%M")
            clock += track["length"]
            print(f"{starts} {track['family']:8} {track['bpm']:>4} {track['path']}")
        return

    updates = "".join(
        f"UPDATE station_playlist_media SET weight = {weight} WHERE id = {track['id']};\n"
        for weight, track in enumerate(ordered, 1)
    )
    sql(f"START TRANSACTION;\n{updates}COMMIT;\n")
    with open(STATE_FILE, "w") as state_file:
        json.dump(state, state_file)
    print(
        f"genre-flow: ordered {len(ordered)} tracks, starting with {ordered[0]['family']}"
    )


if __name__ == "__main__":
    main()
