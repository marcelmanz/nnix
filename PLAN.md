# Plan: CCC Live TV Channel

## Goal

Add a "CCC" channel to Jellyfin Live TV on mlab. When CCC is broadcasting, the
channel shows the live stream.

The rest of the time it plays the best talks from past congresses, with a talk
from the most recent congress repeated every few slots.

Only talks that CCC has subtitled in English are used, with their original
sound. The subtitles are always shown. In practice nearly all are English talks.

A small Python service streams the talks straight from CCC's servers. It follows
the same shape as the other single-file services in `hosts/mlab`, such as
`podcast-adcut`.

Videos are not stored on disk, only small subtitle files. `ffmpeg` only runs
while someone is watching.

---

## Upstream contract

### Recorded talks

Base URL `https://api.media.ccc.de/public`, no key needed.

| Request                      | What we use                        |
| ---------------------------- | ---------------------------------- |
| `GET /conferences`           | newest congress acronym            |
| `GET /conferences/{acronym}` | `events[]` with the fields below   |
| `GET /events/{guid}`         | `recordings[]` with the video URLs |

Event fields used: `guid`, `title`, `description`, `original_language`,
`view_count`, `duration`.

Each talk has several recordings. We want the 1080p MP4 whose `language` is the
talk's `original_language`:

```json
{
  "mime_type": "video/mp4",
  "width": 1920,
  "height": 1080,
  "language": "deu",
  "high_quality": true,
  "recording_url": "https://cdn.media.ccc.de/congress/2026/h264-hd/40c3-....mp4"
}
```

Skip recordings with `slides` in the URL, and multi-language files such as
`eng-deu-spa`, which are bigger for no benefit.

Older congresses (29C3 for example) only have 720x576, so they are left out.

Subtitles come from the same `recordings[]` list, as an SRT or VTT file with
`language` set to `eng`.

Some listed files return 404 or hold only a few lines, so each one is downloaded
and checked before its talk is used.

### Live streams

`GET https://streaming.media.ccc.de/streams/v2.json` returns a list of events.
It returns `[]` when nothing is on.

The format comes from CCC's own code, `view/streams-json-v2.php` in
`voc/streaming-website`:

```json
[
  {
    "conference": "...",
    "isCurrentlyStreaming": true,
    "groups": [
      {
        "rooms": [
          {
            "display": "...",
            "talks": { "current": { "title": "..." } },
            "streams": [
              {
                "slug": "hd-native",
                "type": "video",
                "videoSize": [1920, 1080],
                "isTranslated": false,
                "urls": { "hls": { "url": "https://..." } }
              }
            ]
          }
        ]
      }
    ]
  }
]
```

A room is on air when `talks.current` is set and has no `special` key. Breaks
have `special` set to `pause`, `gap` or `daychange`.

---

## Service contract

Listens on `127.0.0.1:8298`. Only Jellyfin talks to it, so there is no nginx
entry.

| Endpoint         | Returns                                              |
| ---------------- | ---------------------------------------------------- |
| `GET /ccc.ts`    | endless MPEG-TS stream, live or recorded             |
| `GET /guide.xml` | XMLTV guide for the next 3 days, channel id `ccc.tv` |
| `GET /health`    | catalogue size, and whether CCC is live              |

---

## Behaviour

### Choosing the talks

- Congresses from 30C3 to the newest one, found automatically.
- Talks with complete English subtitles from CCC, 20 to 90 minutes long.
- "Best" means most viewed: the top 25 of each congress.
- Rank per congress, not overall. View counts differ too much between years, and
  a single 32C3 talk has 754,000 views.

### English subtitles

- Burned into the picture. That is the only way to have them always on in every
  Jellyfin app, without each viewer turning them on.
- Use CCC's own English subtitles. Whisper is left out: it would add the German
  talks, but at the cost of days of processing and shaky translations.
- Live broadcasts have no English subtitles. They play with their original
  sound.

### Building the schedule

- Every fourth slot is a talk from the newest congress, the others come from
  past ones.
- The order is random, favouring talks that have not aired for longest.
- The schedule is saved to disk 3 days ahead. It stays the same after a restart
  or a catalogue refresh, and always matches the guide.
- Like normal TV, tuning in joins the current talk partway through.

### Switching to live

- Check the live endpoint every 60 seconds while someone is watching.
- When a broadcast starts, cut over to it, even in the middle of a talk.
- When it ends, go back to whatever the schedule has at that time.
- Pick the untranslated HD stream of the first room that is on air.
- If the endpoint fails or its format changes, keep playing recorded talks.

---

## Files to create / modify

1. `hosts/mlab/ccc-tv.py` NEW
   - Standard library only, like `purge-watched.py`.
   - Catalogue: build in the background, save to `STATE_DIRECTORY`, refresh
     weekly. Keep the old one if a refresh fails.
   - Refresh daily during the month after a congress, while new talks are still
     being published.
   - `schedule_at(moment)`: returns the talk and the offset into it. Used by
     both the stream and the guide.
   - `live_stream()`: returns the HLS URL and title, or `None`.
   - Stream handler: one shared `ffmpeg` for all viewers, stopped when the last
     one leaves.
   - Burning in subtitles means converting the video. Use the Intel graphics
     chip (VAAPI) for it, to keep the CPU free for Jellyfin.

   ```
   ffmpeg -readrate 1 -readrate_initial_burst 8 -ss <offset> -copyts -i <url>
     -vf "subtitles=<file>,setpts=PTS-STARTPTS,format=nv12,hwupload"
     -af asetpts=PTS-STARTPTS -c:v h264_vaapi -c:a aac
     -output_ts_offset <seconds sent so far> -f mpegts -
   ```

2. `hosts/mlab/ccc-tv.nix` NEW
   - `systemd.services.ccc-tv` with `DynamicUser`, `StateDirectory`, `ffmpeg` in
     `path`, and `Restart = "on-failure"`.
   - Access to `/dev/dri` through the `render` group.
   - Low CPU and IO weight, so Jellyfin always goes first.

3. `hosts/mlab/default.nix` MODIFY
   - Import `./ccc-tv.nix`.

4. `hosts/mlab/jellyfin/live-tv.m3u` MODIFY
   - Add channel 15, `CCC`, with `tvg-id="ccc.tv"` and
     `http://127.0.0.1:8298/ccc.ts`.

5. Jellyfin settings, through its API after the deploy
   - Add `http://127.0.0.1:8298/guide.xml` as an XMLTV guide.
   - Refresh the guide. No Jellyfin restart needed.

---

## Order of work

1. Write the catalogue and schedule, and check the picks by eye.
2. Download and check the English subtitles.
3. Add the stream handler and test it on the laptop: subtitles in sync when
   joining partway through, and no freeze between talks.
4. Test the live switch with a fake `v2.json` that points at another live HLS
   stream.
5. Add the guide and check it matches what is playing.
6. Write the nix module, import it and add the channel to the playlist.
7. Build the full mlab system on the laptop, then deploy.
8. Measure the load on mlab with the channel on, when nobody is watching a
   movie.
9. Add the guide to Jellyfin and watch the channel in the browser and on the
   TV.

All stream tests run on the laptop. Before deploying, check that nobody is
watching: a change to the Jellyfin unit would restart it and cut their stream.

---

## Open questions / assumptions

- **Live switch is untested on a real broadcast.** It works against a fake one
  built from an old CCC sample. Watch it at the next CCC event.
- **Several rooms at once.** A congress has several halls live at the same time.
  This plan shows only the first one. A channel per hall could come later.
- **Any CCC broadcast counts as live**, including smaller events. Limiting it to
  the yearly congress is a one-line change.
- **Few talks from 38C3.** Only 3 have usable English subtitles.
- **Load on mlab.** Burning in subtitles costs more than the first idea of
  copying the video. The graphics chip is shared with Jellyfin's own
  conversions, so step 8 must show that movies are not affected.
- **Live subtitles.** CCC does not provide any. Left out for now.
- **The guide does not know about live broadcasts in advance.** It keeps showing
  the recorded schedule while a live stream is on.
- **Internet use.** Watching pulls roughly 1 to 3 Mbit/s from CCC's servers, once
  for all viewers.
- Port 8298 is free, in the config and on mlab.
