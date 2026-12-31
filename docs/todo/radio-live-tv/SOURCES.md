# Sources: Radio Marcel Live TV Channel

| Source | What it gives us |
| ------ | ---------------- |
| `hosts/mlab/azuracast/webcam.nix:39-112` | `runOnDemand` script plus `runOnDemandRestart` pattern, and why no B-frames and a short GOP |
| `hosts/mlab/azuracast/webcam.nix:21-32` | mediamtx HLS on `127.0.0.1:8890`, low-latency variant, HTTP auth |
| `hosts/mlab/azuracast/webcam.nix:165-168` | mediamtx service override, where the cache directory goes |
| `hosts/mlab/ccc-tv.py:29-38` | Jellyfin only relays playlists, and the MPEG-TS playlist fallback |
| `hosts/mlab/ccc-tv.py:319-332` | H.264 and AAC settings that already play in Jellyfin |
| `hosts/mlab/jellyfin/live-tv.m3u` | Channel entry format, last number in use is 32 |
| `hosts/mlab/jellyfin.nix:62-84` | Guide job that reloads the channels when the m3u changes |
| `hosts/mlab/jellyfin/live-tv-backdrops.py:65-105` | Backdrop falls back to the channel logo |
| `hosts/mlab/azuracast/webcam-control.py:184-222` | `/authcheck` and the `livemix` exception to copy |
| `hosts/mlab/azuracast/default.nix:7` | `imports` list for `./visuals.nix` |
| `hosts/mlab/proxy.nix:26-29` | AzuraCast port 8280 |
| `hosts/mlab/proxy.nix:778-807` | `radio.marcel.cool` locations, where the logo is served |
| `hosts/mlab/jellyfin/branding/marcel-cool-fm.svg` | Channel logo |
| `hosts/mlab/default.nix:247-250` | iGPU driver for VA encoding |
| `~/clones/own/resona/web/nowplaying.js:89-123` | Matching the ICY title against `now_playing` and `playing_next` |
| `~/clones/own/resona/web/nowplaying.js:125-165` | How a live show replaces title and artist |
| `docs/todo/projectm-visuals/PLAN.md` | Earlier plan for the same stream, with the box and resona consumers |
| `https://radio.marcel.cool/api/nowplaying/radio_marcel` | Fields for the card: title, artist, album, genre, art, live state |
| https://github.com/projectM-visualizer/gst-projectm | The `projectm` element: `src/plugin.c` for properties, `src/caps.c` for formats, `CMakeLists.txt` for the libprojectM functions it needs |
| https://github.com/projectM-visualizer/projectm | libprojectM master, needed until 4.2 is released |
| https://github.com/projectM-visualizer/presets-cream-of-the-crop | 9795 presets grouped by style |
| https://github.com/projectM-visualizer/presets-milkdrop-texture-pack | Textures the presets refer to |
| https://codeberg.org/ravachol/pmstream | Working example of projectM on a surfaceless EGL context |
| nixpkgs `pkgs/by-name/li/libprojectm/package.nix` | 4.1.8 derivation to override |
