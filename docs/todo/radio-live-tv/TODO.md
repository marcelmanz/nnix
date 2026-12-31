# TODO

- [ ] Package projectM for GStreamer in visuals.nix
  - [ ] Override libprojectm to the pinned master commit, with submodules
  - [ ] Build gst-projectm with cmake and copy the plugin in installPhase
  - [ ] Fetch the cream of the crop presets and the milkdrop textures
  - [ ] Confirm gst-inspect lists the projectm element

- [ ] Design the song card in song-card.svg
  - [ ] Cover, title, artist, album and genre at the bottom left, inside the
        TV safe area
  - [ ] Dark panel that stays readable over white presets
  - [ ] Live badge with the streamer name
  - [ ] Channel logo in the top right corner
  - [ ] No clock, elapsed time or progress bar

- [ ] Write the renderer in visuals.py
  - [ ] Build the pipeline from radio.mp3 to RTSP with projectm and gloverlay
  - [ ] Exit on pipeline errors so mediamtx restarts it
  - [ ] Read ICY title changes from the bus
  - [ ] Look up the song in the now playing API with the forwarded proto
        header, trying the current song and then the next one
  - [ ] Fall back to the ICY text when the API does not match
  - [ ] Fetch the cover and embed it in the SVG
  - [ ] Escape the values and shorten long titles
  - [ ] Render the card with rsvg-convert and swap it in gloverlay
  - [ ] Fade in on a new song and dim after 15 seconds
  - [ ] Add a benchmark mode that prints the fps of each preset

- [ ] Test on the laptop
  - [ ] A normal song, a song without cover and a very long title
  - [ ] A title in Japanese or Cyrillic
  - [ ] The card changes when the song is heard changing

- [ ] Measure on mlab by hand
  - [ ] Render to a file with surfaceless EGL and check fps, CPU and iGPU load
  - [ ] Repeat while Jellyfin transcodes something else
  - [ ] Drop to 720p rendering if 30 fps does not hold

- [ ] Choose the presets
  - [ ] Run the benchmark on mlab
  - [ ] Write presets.txt with the ones that hold 30 fps and look good
  - [ ] Build the curated preset directory from that list

- [ ] Publish the visuals path
  - [ ] Add paths.visuals with runOnDemand and runOnDemandRestart
  - [ ] Set the GStreamer, typelib, EGL and font environment
  - [ ] Give mediamtx a cache directory for the shader cache
  - [ ] Import visuals.nix from the azuracast module
  - [ ] Allow public reads of visuals in authcheck, next to livemix
  - [ ] Deploy, play the HLS URL on mlab and check audio and video sync
  - [ ] Check the renderer stops after the last viewer leaves

- [ ] Add the channel to Jellyfin
  - [x] Draw the Marcel.cool FM logo
  - [ ] Serve the logo PNG from radio.marcel.cool for the channel list
  - [ ] Add channel 33 in the Music group to live-tv.m3u
  - [ ] Deploy and check the channel, logo and backdrop show up
  - [ ] Switch to MPEG-TS over HTTP if Jellyfin cannot read the HLS stream

- [ ] Test as a viewer
  - [ ] Web client and TV box
  - [ ] Start time, a song change and pausing
  - [ ] One hour without drift or stalls
  - [ ] A live show displays the badge

- [ ] Update the projectm-visuals plan to reuse this renderer for the box and
      resona
