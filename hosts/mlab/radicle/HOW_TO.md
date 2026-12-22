# Radicle on mlab

mlab runs a Radicle seed node. Public repos are browsable at
https://git.marcel.cool and served to peers on `ssh.marcel.cool:8776`.

- Node ID: `z6MkhWXzth9QTkmC34zcJ83BfEyzwBcKHUqN3GavcGWPkMBj`
- Seeding policy: `block`, mlab only hosts repos it is told to seed.
- Only use public repos. The 1.x node protocol is unencrypted and
  unauthenticated, see the links next to `radicle-node` in
  `permittedInsecurePackages` in `flake.nix`.

## Pieces

| Where                        | What                                                         |
| ---------------------------- | ------------------------------------------------------------ |
| `default.nix`                | radicle-node + radicle-httpd (port from `proxy.nix`)         |
| `default.nix`                | radicle-search + Meilisearch, repo search on git.marcel.cool |
| `codeberg-mirror.nix`        | pushes canonical branches and tags to Codeberg mirrors       |
| `radicle.pub`                | node public key                                              |
| `secrets/ssh.yaml`           | `radicle_node_key`, the node private key (sops)              |
| `../proxy.nix`               | `git.marcel.cool`: explorer UI + httpd API/git routes        |
| `home/terminal-packages.nix` | `rad` CLI (`radicle-node`)                                   |
| `home/terminal.nix`          | `radit`, seeds the current repo on mlab                      |
| `home/terminal.nix`          | `mlab-radicle-tunnel`, connects the laptop node to mlab      |
| `home/gui.nix`               | `radicle-desktop`, GUI for issues/patches/comments           |
| dots `.bashrc`               | `rad` wrapper: `rad init` is public + radit reminder         |

## New laptop

1. Apply the Nix config.
2. Copy `~/.radicle/keys/radicle` and `radicle.pub` from an existing laptop
   (same identity), or run `rad auth` and add the new key as a delegate per
   repo with `rad id update --delegate did:key:...`.
3. Connect to mlab and start the node:

   ```sh
   systemctl --user start mlab-radicle-tunnel radicle-node
   rad node status   # mlab should show as connected
   ```

SSH access to mlab is needed for `radit` and the tunnel.

mlab takes 128 inbound peers and rejects the rest, except loopback ones. The
tunnel ends at `[::1]` there, so laptops always get in. `127.0.0.1` would not
count as loopback, as the node listens on `[::]`.

## Publish a repo

```sh
rad init     # public, via the dots wrapper
radit        # mlab seeds it, shows up on git.marcel.cool
```

Push to Codeberg and Radicle with one `git push`:

```sh
git remote set-url --add --push origin ssh://git@codeberg.org/marcelmanz/<repo>.git
git remote set-url --add --push origin "$(git remote get-url --push rad)"
```

Clone over HTTPS: `git clone https://git.marcel.cool/<rid-without-rad:>.git`

Short link to a repo page: `https://git.marcel.cool/<repo name>`

## Mirror a repo to Codeberg

1. `radit` to seed it on mlab.
2. Add the mirror's public key to the Codeberg repo as a deploy key with
   write access:

   ```sh
   sops decrypt --extract '["radicle_codeberg_mirror_key"]' secrets/mlab.yaml \
     | ssh-keygen -y -f /dev/stdin
   ```

3. Add the repo to `mirrors` in `codeberg-mirror.nix` and deploy.

To mirror tags too, make them canonical once per repo:

```sh
rad id update --title "Make tags canonical" \
  --payload xyz.radicle.crefs rules '{"refs/tags/*": {"threshold": 1, "allow": "delegates"}}'
```

Logs: `journalctl -u radicle-codeberg-mirror`.

## Day to day

```sh
git push                                   # or `git push rad main`
rad issue open / list / comment <id> -m ""
rad patch show <id>
rad patch comment <revision-id> -m ""
rad patch review <id> --accept -m ""
rad sync --announce                        # after working offline
```

git.marcel.cool is read-only; write from the CLI or `radicle-desktop`.

## On mlab

```sh
sudo rad-system ls                         # seeded repos
sudo rad-system seed <rid>                 # what radit does
sudo rad-system follow <did> --alias <name>
journalctl -u radicle-node -u radicle-httpd
```

## Rotating the node key

```sh
ssh-keygen -t ed25519 -N "" -C "" -f /tmp/radicle
```

Put the private key in `secrets/ssh.yaml` as `radicle_node_key`, the public
key in `radicle.pub` (no comment), deploy. The Node ID changes, so update
`mlabRadicleNodeId` in `home/terminal.nix`.
