- [ ] Setup Anki Server in mlab
- [x] Fix Soulbeet
- [ ] Calibrate the live recording A/V offset
  - Go live, clap on camera, stop, open the mkv in /var/lib/media/shows and
    measure how far the sound lags the clap. Write the seconds into
    /var/lib/azuracast-live-record/offset (no rebuild needed).
  - Until it's set the recorder uses 0, so video runs ahead of the audio by
    darkice's 5s buffer plus whatever liquidsoap adds. The livedj page says
    "not calibrated" while the file is empty.
- [ ] Revisit 4K webcam when building the custom radio client
  - The BRIO does MJPG 2160p30 on SuperSpeed; publishing it costs 2.34 cores
    and 16 Mbit/s per viewer (both measured). The server side is fine - uplink
    has been seen at 896 Mbit/s - so the blocker is viewers, not mlab.
  - Blocked on adaptive bitrate: mediamtx forwards the single track ffmpeg
    pushes, no simulcast, so every viewer gets one bitrate and a phone on
    mobile data freezes rather than degrading. The custom client is where
    quality selection can live - either a second mediamtx path publishing
    1080p alongside 4K, or real simulcast via a WebRTC publish instead of
    the RTSP push.
  - Also check phone H.264 4K High profile hardware decode before committing.

- [ ] Point the router's DHCP at mlab for DNS (192.168.1.140)
  - Hairpin NAT is broken on the router: from the LAN the WAN IPv4
    79.116.21.243 refuses 80/443 (only 22 hairpins), so every *.marcel.cool
    name is unreachable over IPv4 from inside. Only the AAAA path works.
  - mlab's dnsmasq already answers 192.168.1.140 for the whole zone
    (address=/marcel.cool/192.168.1.140, deployed), but the router answers :53
    itself and hands itself out, so no LAN client ever asks mlab.
  - If the router supports a static DNS entry instead, marcel.cool ->
    192.168.1.140 fixes every LAN device without touching DHCP.

- [ ] Drop insertNameservers on the laptop (nixos/configuration.nix:178)
  - NetworkManager prepends 1.1.1.1/8.8.8.8, which overrides whatever DHCP
    hands out - so the router change above will not reach this machine.
  - Cannot simply become ["192.168.1.140" ...]: off-LAN every lookup would
    stall on an unreachable resolver first. Wants systemd-resolved split DNS
    routing only ~marcel.cool to 192.168.1.140, scoped to the home connection.

- [ ] Give the work laptop its own Radicle key
  - It shares the NixOS key (z6MkjaayU3LXnyyeA2LQ5BnNN98bECs1BcQMSszTEPL59y18),
    so both push to one namespace and the seeds reject the fork as
    "diverged rad/sigrefs". NixOS keeps the key; on 2026-12-05 I aligned its
    storage with mlab (sigrefs 8c77331).
  - On work: `mv ~/.radicle/keys ~/.radicle/keys.shared-bak`, then `make hm`
    (the radicleKey activation generates a fresh key; don't use `rad auth`, it
    rewrites the nix-managed config.json), then
    `systemctl --user restart radicle-node` and `rad self --did`.
  - The node refuses to start until `~/.radicle/node/fingerprint` is moved
    aside too (it caches the old key's fingerprint).
  - [x] Done on work 2026-12-09: new DID
        did:key:z6MkenGiFhswhDk6F8oMiX6TAikepwHez3myZyYmva6JGXQ8, node running.
        Old node db and fingerprint are in `~/.radicle/node/*.old` and
        `fingerprint.shared-old`.
  - [x] Done on NixOS 2026-12-09 for prq: work laptop added as a delegate
        with threshold 1, and `rad sync --announce` synced it to the seed.
  - [x] Same on NixOS for every other repo the work laptop pushes to:
        `rad id update --title "Add work laptop" --delegate did:key:z6MkenGiFhswhDk6F8oMiX6TAikepwHez3myZyYmva6JGXQ8 --threshold 1`
        then `rad sync --announce`.
  - [x] Then on work, re-`rad clone` each repo, or point its push URL at the
        new NID (z6MkenGiFhswhDk6F8oMiX6TAikepwHez3myZyYmva6JGXQ8):
        `git remote set-url --push rad rad://<rid>/<new-nid>`.
  - [x] Done 2026-12-09: the seed and Codeberg serve the latest prq commit
        (ba4cd7b), and `nixu prq` moved the flake input to it.
  - [x] Commit flake.lock, then rebuild on NixOS and on work to get `A`, `:`
        and `T` from the new prq.
  - [ ] In a day or two, check `ssh mlab journalctl -u radicle-node` has no
        repeated "Closing conflicting session" lines for either laptop's ID. One
        for z6MkrLMM... at 04:22 on 2026-12-09 is not either laptop, ignore it
        unless it repeats.
  - Keep `main` fast-forward between the two machines (pull before push): with
    threshold 1 and two delegates a split `main` has no canonical head.
  - Once it works, delete `~/.radicle/keys.shared-bak` on work.

- [x] Setup a radio

- [x] Setup an auto sync of bandcamp buys

- [x] Setup SOPS properly
  - [x] Setup passwords for vps apps via sops

- [ ] Close the Radicle connection before suspend on the main laptop
  - After a resume the node can reconnect while the seed still holds the old
    session, so it is reset as a conflict until the seed times it out. Only
    do this if it still happens now that the work laptop has its own key.
  - Add a system unit to the laptop's host config that stops the user's
    radicle-node before sleep.target and starts it after resume.
  - Untested sketch: oneshot with RemainAfterExit, wantedBy and before
    sleep.target, ExecStart `systemctl --user -M marcel@ stop radicle-node`,
    ExecStop the same with start. Check the stop runs before suspend.
