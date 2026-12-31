# Plan: Radio Marcel Live TV Channel

## Goal

Add radio.marcel.cool to Jellyfin as live TV channel 33: the broadcast audio
with projectM visuals reacting to it, and a song card on top.

The card shows cover, title, artist, album and genre. No clock, elapsed time or
progress bar.

mlab renders it as a mediamtx path, `visuals`, that runs only while someone
watches. Jellyfin reads that path like any other channel in `live-tv.m3u`.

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

The last point is the main risk. mlab has a different iGPU and has not been
measured.

`docs/todo/projectm-visuals` assumed the element was in gst-plugins-bad. It is
not: it lives in `projectM-visualizer/gst-projectm`, which needs unreleased
libprojectM functions, so nixpkgs' 4.1.8 is too old.

---

## Stream contract

| Path | Video | Audio | Read access |
| --- | --- | --- | --- |
| `visuals` | H.264 1080p30, no B-frames, GOP 30, 6 Mbit/s | AAC 160k | always, it only carries the public broadcast |

| Who | URL |
| --- | --- |
| Jellyfin | `http://127.0.0.1:8890/visuals/index.m3u8` |
| Renderer, audio in | `http://127.0.0.1:8280/listen/radio_marcel/radio.mp3` |
| Renderer, song data | `http://127.0.0.1:8280/api/nowplaying/radio_marcel` |

The API answers 307 to https on loopback unless the request has
`X-Forwarded-Proto: https`. The mp3 does not need it.

Pipeline:

```
souphttpsrc (radio.mp3, ICY on) ! decodebin ! audioconvert ! audioresample
  ! audio/x-raw,format=F32LE,rate=44100,channels=2 ! tee name=t
t. ! queue ! projectm ! GLMemory RGBA 1920x1080@30
   ! gloverlay name=card ! glcolorconvert ! gldownload (NV12)
   ! vapostproc ! vah264enc ! h264parse ! sink.
t. ! queue ! audioconvert ! avenc_aac ! aacparse ! sink.
rtspclientsink name=sink location=rtsp://127.0.0.1:$RTSP_PORT/$RTSP_PATH
```

---

## Song card

The template is an SVG file with `$title`, `$artist`, `$album`, `$genre`,
`$cover` and `$badge` placeholders. Changing the design means editing the SVG.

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
| Genre | first three of `song.genre`, which is separated by `;` |
| Cover | `song.art`, fetched through loopback and embedded in the SVG |
| Badge | `LIVE` plus `live.streamer_name` when `live.is_live` |

Layout, bottom left inside a 5% TV safe area:

```
+-------+  Hands All Over My Body
| cover |  Coco Bryce
|       |  Eraser / Hands All Over My Body
+-------+  Breakbeat · Drum and bass · Hip hop
```

The card fades in on a new song, stays bright for 15s, then dims to 60% so it
stays readable without dominating. The text sits on a dark panel, because some
presets turn almost white.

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
   - `services.mediamtx.settings.paths.visuals`: `runOnDemand` as a
     `writeShellScript` that sets the GStreamer and typelib paths,
     `GST_GL_PLATFORM=egl` and `GST_GL_WINDOW=surfaceless`, then `exec`s
     `visuals.py`. `runOnDemandRestart = true`.
   - `MESA_SHADER_CACHE_DIR` in a mediamtx `CacheDirectory`.
2. `hosts/mlab/azuracast/visuals.py` (NEW)
   - Builds the pipeline with PyGObject and exits on any pipeline error, so
     mediamtx restarts it.
   - Listens for ICY title tags on the bus and updates the card.
   - Fills the SVG with escaped values, shortens long text and drives the fade
     through the `alpha` property of `gloverlay`.
   - `--benchmark <dir>`: renders each preset for a few seconds and prints its
     fps, used to build `presets.txt`.
3. `hosts/mlab/azuracast/song-card.svg` (NEW)
   - The template: dark panel, cover, text lines, live badge and the channel
     logo in the top right corner.
4. `hosts/mlab/azuracast/presets.txt` (NEW)
   - Presets that hold 30 fps on mlab, minus the ones that look bad.
5. `hosts/mlab/azuracast/default.nix` (MODIFY)
   - Add `./visuals.nix` to `imports`.
6. `hosts/mlab/azuracast/webcam-control.py` (MODIFY)
   - Allow every read of path `visuals` in `/authcheck`, like `livemix`.
7. `hosts/mlab/jellyfin/live-tv.m3u` (MODIFY)
   - Channel 33, `tvg-id="radio.marcel.cool"`, name "Radio Marcel", group
     "Music", pointing at the HLS URL above.

8. `hosts/mlab/jellyfin/branding/marcel-cool-fm.svg` and `.png` (DONE)
   - The channel logo. The white outline keeps it readable on dark themes.
9. `hosts/mlab/proxy.nix` (MODIFY)
   - `"= /marcel-cool-fm.png"` on `radio.marcel.cool`, serving the PNG for
     `tvg-logo`.

The m3u change reloads Jellyfin's channels by itself, and the backdrop job uses
the logo when a channel has no artwork.

---

## Order of work

1. Package `libprojectm` and `gst-projectm`.
2. Write `visuals.py` and `song-card.svg`, and test them on the laptop.
3. Run it by hand on mlab into a file. Measure fps, CPU and iGPU load while
   Jellyfin transcodes something else.
4. Benchmark the presets on mlab and write `presets.txt`.
5. Add the mediamtx path, the import and the `/authcheck` rule. Deploy.
6. Play the HLS URL on mlab. Check sync, and that the renderer stops when the
   last viewer leaves.
7. Add the channel to `live-tv.m3u` and deploy.
8. Test in the Jellyfin web client and on the TV box: start time, a song
   change, pause, and an hour of playback.

---

## Open questions / assumptions

- **Speed on mlab**: if the curated presets cannot hold 30 fps, render at 720p
  and let `vapostproc` scale up.
- **HLS into Jellyfin**: mediamtx serves low-latency HLS with audio as a
  separate rendition. Assumed Jellyfin's ffmpeg reads it. Fallback: serve
  MPEG-TS over HTTP behind a playlist, like `ccc-tv.py`.
- **ICY tags**: assumed they reach the bus in step with the audio through
  `decodebin`. Fallback: poll the API and delay by a fixed offset.
- **Preset change**: assumed every 30s with a 3s blend, and not tied to songs.
- **Fonts**: titles may hold Japanese or Cyrillic. The renderer needs a
  fontconfig with Noto fallbacks, since mediamtx runs without a user profile.
- **Live shows**: the channel keeps the visuals and shows the badge. It does
  not switch to the webcam.
- **Guide**: none for now. Jellyfin reloads guides too rarely to list songs.
- **Listeners**: a running channel counts as one AzuraCast listener, however
  many people watch.
- **Logo on screen**: assumed a small one stays in the top right corner, like
  a TV channel.
