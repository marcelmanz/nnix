# TODO

- [x] Package projectM for GStreamer in visuals.nix
  - [x] Override libprojectm to the pinned master commit, with submodules
  - [x] Build gst-projectm with cmake and copy the plugin in installPhase
  - [x] Fetch the cream of the crop presets and the milkdrop textures
  - [x] Confirm gst-inspect lists the projectm element

- [x] Design the song card in song-card.svg
  - [x] Cover, title, artist, album and genre at the bottom left, inside the
        TV safe area
  - [x] Dark panel that stays readable over white presets
  - [x] Live badge with the streamer name
  - [x] Channel logo in the top right corner
  - [x] No clock, elapsed time or progress bar

- [x] Write the renderer in visuals.py
  - [x] Build the pipeline from radio.mp3 to RTSP with projectm and gloverlay
  - [x] Exit on pipeline errors so mediamtx restarts it
  - [x] Read ICY title changes from the audio stream
  - [x] Look up the song in the now playing API with the forwarded proto
        header, trying the current song and then the next one
  - [x] Fall back to the ICY text when the API does not match
  - [x] Fetch the cover and embed it in the SVG
  - [x] Escape the values and shorten long titles
  - [x] Render the card with rsvg-convert and swap it in gloverlay
  - [x] Fade in on a new song and dim after 15 seconds
  - [x] Add a benchmark mode that prints the fps of each preset

- [x] Test on the laptop
  - [x] A normal song, a song without cover and a very long title
  - [x] A title in Japanese or Cyrillic

- [ ] Measure on mlab by hand
  - [x] Render to a file with surfaceless EGL and check fps and CPU load
  - [ ] Repeat while Jellyfin transcodes something else

- [x] Choose the presets
  - [x] Run the benchmark on mlab
  - [x] Write presets.txt with the ones that hold 30 fps and look good
  - [x] Build the curated preset directory from that list

- [x] Publish the visuals path
  - [x] Add paths.visuals with runOnDemand and runOnDemandRestart
  - [x] Set the GStreamer, typelib, EGL and font environment
  - [x] Give mediamtx a cache directory for the shader cache
  - [x] Import visuals.nix from the azuracast module
  - [x] Allow public reads of visuals in authcheck, next to livemix
  - [x] Deploy, and play the HLS URL on mlab
  - [x] Check the renderer stops after the last viewer leaves

- [x] Add the channel to Jellyfin
  - [x] Draw the Marcel.cool FM logo
  - [x] Serve the logo PNG from radio.marcel.cool for the channel list
  - [x] Add channel 33 in the Music group to live-tv.m3u
  - [x] Deploy and check the channel, logo and backdrop show up

- [ ] Test as a viewer
  - [ ] Web client and TV box
  - [x] Start time and a song change
  - [ ] Pausing, and visuals on the beat
  - [ ] One hour without drift or stalls
  - [ ] A live show displays the badge

- [ ] Update the projectm-visuals plan to reuse this renderer for the box and
      resona
