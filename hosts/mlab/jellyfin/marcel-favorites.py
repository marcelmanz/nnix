"""Show the movies Marcel marks as favorite to every Jellyfin account, as a tag and a collection."""

import json
import os
import sys
import urllib.parse
import urllib.request
from pathlib import Path

URL = os.environ["JELLYFIN_URL"]
API_KEY = Path(os.environ["JELLYFIN_API_KEY_FILE"]).read_text().strip()
FAVORITES_USER = os.environ["FAVORITES_USER"]
TAG = "Marcel's Favorite"
COLLECTION = "Certified Marcel's Favorites"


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


def items(**query):
    return {
        item["Id"]: item["Name"]
        for item in jellyfin("GET", "/Items", recursive="true", **query)["Items"]
    }


def set_tagged(item_id, user_id, tagged):
    details = jellyfin("GET", f"/Items/{item_id}", userId=user_id)
    tags = [tag for tag in details["Tags"] if tag != TAG]
    details["Tags"] = [*tags, TAG] if tagged else tags
    jellyfin("POST", f"/Items/{item_id}", details)


def main():
    dry_run = "--dry-run" in sys.argv
    user_id = next(
        user["Id"]
        for user in jellyfin("GET", "/Users")
        if user["Name"] == FAVORITES_USER
    )
    movies = {"userId": user_id, "includeItemTypes": "Movie"}
    favorites = items(filters="IsFavorite", **movies)
    tagged = items(tags=TAG, **movies)
    collection_id = next(
        (
            item_id
            for item_id, name in items(
                userId=user_id, includeItemTypes="BoxSet"
            ).items()
            if name == COLLECTION
        ),
        None,
    )
    collected = items(parentId=collection_id, userId=user_id) if collection_id else {}

    for item_id in favorites.keys() - tagged.keys():
        print(f"tag {favorites[item_id]}")
        if not dry_run:
            set_tagged(item_id, user_id, True)
    for item_id in tagged.keys() - favorites.keys():
        print(f"untag {tagged[item_id]}")
        if not dry_run:
            set_tagged(item_id, user_id, False)

    added = ",".join(favorites.keys() - collected.keys())
    removed = ",".join(collected.keys() - favorites.keys())
    if dry_run:
        return
    if added and collection_id:
        jellyfin("POST", f"/Collections/{collection_id}/Items", ids=added)
    elif added:
        jellyfin("POST", "/Collections", name=COLLECTION, ids=added)
    if removed:
        jellyfin("DELETE", f"/Collections/{collection_id}/Items", ids=removed)


main()
