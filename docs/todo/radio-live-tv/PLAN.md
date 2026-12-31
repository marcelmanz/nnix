# Plan: Radio Marcel Live TV Channel

## Goal

Add radio.marcel.cool to Jellyfin as live TV channel 33: the broadcast audio
with projectM visuals reacting to it, and a song card on top.

The card shows cover, title, artist and album. No clock, elapsed time or
progress bar.

Its own service, `radio-tv`, renders it only while someone watches and shares
one render between all viewers. It is separate from mediamtx, so the channel and
the webcam never interrupt each other.

The channel runs about 10s behind the radio. Jellyfin starts playing with 3s
buffered, and that ran out when a segment came late.

The same stream can later feed the box and resona consumers planned in
`docs/todo/projectm-visuals`. This plan replaces that plan's renderer.

---

## Decision: projectM, not butterchurn

| | projectM | butterchurn |
| --- | --- | --- |
| Runs as | GStreamer element, one process | WebGL page, needs headless Chromium |
| Audio | Straight from the pipeline | Through a browser audio graph |
| Audio and video sync | Same clock, muxed together | Captured separately, then muxed |
| Encoding | Frames go to the iGPU encoder | Screen capture first |
| Packaging | Needs two small derivations | Not in nixpkgs, plus a browser |

butterchurn fits visuals drawn in the viewer's own browser. A TV channel is
rendered on the server, where the browser is only overhead.

---

## What the proof of concept showed

Run on the laptop (AMD iGPU), with no display server:

- projectM, song card, `vah264enc` and AAC work in one pipeline at 1080p.
- `GST_GL_WINDOW=surfaceless` works. `gbm` fails to create an EGL display.
- Changing the card and fading it work while the stream runs.
- First frame after 0.3s, with all 9795 presets in the playlist.
- 20.8 fps on average over a few random presets, below the 30 needed.

mlab is much faster: of 600 random presets the slowest ran at 35 fps and the
median at 127. `presets.txt` holds the 350 that also reach 110 fps at the final
quality, encoding included, which leaves room for blending two presets. None are
too bright, dark or flat.

`docs/todo/projectm-visuals` assumed the element was in gst-plugins-bad. It is
not: it lives in `projectM-visualizer/gst-projectm`, which needs unreleased
libprojectM functions, so nixpkgs' 4.1.8 is too old.

---

## Stream contract

H.264 1080p60, no B-frames, GOP 60, 15 Mbit/s, with AAC 320k, in MPEG-TS.

| Who | URL |
| --- | --- |
| Jellyfin | `http://127.0.0.1:8293/radio.m3u8` |
| Renderer, audio in | `http://127.0.0.1:8280/listen/radio_marcel/radio-320.mp3` |
| Renderer, song data | `http://127.0.0.1:8280/api/nowplaying/radio_marcel` |

The API answers 307 to https on loopback unless the request has
`X-Forwarded-Proto: https`. The mp3 does not need it.

The 10s head start comes from Icecast: the 320k mount has a `burst-size` of
400000 bytes. The service also keeps the last 20 MB for viewers who join later.

Sound comes first: when the visuals fall behind, the renderer skips frames until
they catch up.

Pipeline:

```
souphttpsrc (radio-320.mp3, ICY on) ! decodebin ! audioconvert ! audioresample
  ! audio/x-raw,format=F32LE,rate=44100,channels=2 ! tee name=t
t. ! queue ! projectm ! GLMemory RGBA 1920x1080@60
   ! gloverlay name=card ! glcolorconvert ! gldownload (NV12)
   ! vapostproc ! vah264lpenc ! h264parse ! sink.
t. ! queue ! audioconvert ! avenc_aac ! aacparse ! sink.
mpegtsmux name=sink ! filesink location=/dev/stdout
```

---

## Song card

The template is an SVG file with `$title`, `$artist`, `$album`, `$cover`
and `$badge` placeholders. Changing the design means editing the SVG.

On each song the renderer fills it in, turns it into a transparent PNG with
`rsvg-convert` (0.2s) and points `gloverlay` at it. The GPU does the blending.

When to switch and what to show come from different places:

- **When**: the ICY title inside the mp3, which arrives with the audio. The API
  runs ahead of what is heard.
- **What**: the now-playing API, matching the ICY title against `now_playing`
  and then `playing_next`. If neither matches, split the ICY text.

| Field | Source |
| --- | --- |
| Title, artist, album | `song.title`, `song.artist`, `song.album` |
| Cover | `song.art`, fetched through loopback and embedded in the SVG |
| Badge | `LIVE` plus `live.streamer_name` when `live.is_live` |

Layout, bottom left inside a 5% TV safe area:

```
+-------+  Hands All Over My Body
| cover |  Coco Bryce
+-------+  Eraser / Hands All Over My Body
```

The card fades in on a new song, stays bright for 15s, then dims to 60% so it
stays readable without dominating. A soft shadow and a light shade keep the
plain white text readable over presets that turn almost white.

---

## Files to create / modify

1. `hosts/mlab/azuracast/visuals.nix` (NEW)
   - `libprojectm`: `overrideAttrs` to projectM commit
     `a764b269e7247601781229eb7d0403ce60b38251`, with submodules.
   - `gst-projectm`: `stdenv.mkDerivation` at commit
     `a985c95197141dd79f10d7679d75d7b37e244abf`, built with cmake. It has no
     install target, so `installPhase` copies `libgstprojectm.so`.
   - `presets` and `textures`: `fetchFromGitHub` of
     `presets-cream-of-the-crop` and `presets-milkdrop-texture-pack`.
   - `curatedPresets`: only the presets listed in `presets.txt`.
   - `radio-visuals`: wrapper that sets the GStreamer, typelib, font and
     headless EGL environment for `visuals.py`.
   - `systemd.services.radio-tv`: runs `radio-tv.py` on port 8293 with its own
     cache directory and a lower CPU weight.
2. `hosts/mlab/azuracast/visuals.py` (NEW)
   - Builds the pipeline with PyGObject and exits on any pipeline error, so
     `radio-tv.py` can end the stream.
   - Reads ICY title tags as they pass with the audio and updates the card.
   - Fills the SVG with escaped values, shortens long text and drives the fade
     through the `alpha` property of `gloverlay`.
   - `--benchmark <dir>`: renders each preset for a few seconds and prints its
     fps, used to build `presets.txt`.
3. `hosts/mlab/azuracast/song-card.svg` (NEW)
   - The template: dark panel, cover, text lines, live badge and the channel
     logo in the top right corner.
4. `hosts/mlab/azuracast/presets.txt` (NEW)
   - Presets that hold 60 fps on mlab, minus the ones that look bad.
5. `hosts/mlab/azuracast/default.nix` (MODIFY)
   - Add `./visuals.nix` to `imports`.
   - Add the hidden `/radio-320.mp3` mount and its `burst-size`.
6. `hosts/mlab/azuracast/webcam-control.py` (MODIFY)
   - Not needed: the channel does not go through mediamtx.
7. `hosts/mlab/jellyfin/live-tv.m3u` (MODIFY)
   - Channel 33, `tvg-id="radio.marcel.cool"`, name "Radio Marcel", group
     "Music", pointing at the URL above.
8. `hosts/mlab/jellyfin/branding/marcel-cool-fm.svg` and `.png` (DONE)
   - The channel logo. The white outline keeps it readable on dark themes.
9. `hosts/mlab/proxy.nix` (MODIFY)
   - `"= /marcel-cool-fm.png"` on `radio.marcel.cool`, serving the PNG for
     `tvg-logo`.
10. `hosts/mlab/azuracast/radio-tv.py` (NEW)
    - Starts the renderer for the first viewer, stops it 30s after the last one
      leaves and serves playlists plus the MPEG-TS stream.

The m3u change reloads Jellyfin's channels by itself, and the backdrop job uses
the logo when a channel has no artwork.

---

## Order of work

1. Package `libprojectm` and `gst-projectm`.
2. Write `visuals.py` and `song-card.svg`, and test them on the laptop.
3. Run it by hand on mlab into a file. Measure fps, CPU and iGPU load while
   Jellyfin transcodes something else.
4. Benchmark the presets on mlab and write `presets.txt`.
5. Add the `radio-tv` service, the import and the 320k mount. Deploy.
6. Play the stream on mlab. Check sync, and that the renderer stops when the
   last viewer leaves.
7. Add the channel to `live-tv.m3u` and deploy.
8. Test in the Jellyfin web client and on the TV box: start time, a song
   change, pause, and an hour of playback.

---

## Open questions / assumptions

- **Website and box**: they would read `radio-tv` too. Visuals mixed over the
  webcam need a render without the head start.
- **Radio restarts**: they end the channel, and viewers have to open it again.
- **ICY tags**: they travel with the audio, so the card changes in step with
  what is heard.
- **Preset change**: assumed every 30s with a 3s blend, and not tied to songs.
- **Fonts**: titles may hold Japanese or Cyrillic. The renderer needs a
  fontconfig with Noto fallbacks, since the service runs without a user profile.
- **Live shows**: the channel keeps the visuals and shows the badge. It does
  not switch to the webcam.
- **Guide**: none for now. Jellyfin reloads guides too rarely to list songs.
- **Listeners**: a running channel counts as one AzuraCast listener, however
  many people watch.
- **Logo on screen**: assumed a small one stays in the top right corner, like
  a TV channel.
