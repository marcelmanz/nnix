{
  config,
  pkgs,
  pkgsStable,
  inputs,
  ...
}: let
  homeDir = config.home.homeDirectory;
  # cinny-desktop's wrapper sets GST_PLUGIN_SYSTEM_PATH_1_0 to only the Tauri asset plugin, so WebKitGTK has zero audio decoders.
  cinnyWithCodecs = pkgs.writeShellScriptBin "cinny" ''
    export GST_PLUGIN_SYSTEM_PATH_1_0="${pkgs.lib.makeSearchPath "lib/gstreamer-1.0" (with pkgs.gst_all_1; [gstreamer.out gst-plugins-base gst-plugins-good gst-plugins-bad gst-plugins-ugly gst-libav])}''${GST_PLUGIN_SYSTEM_PATH_1_0:+:$GST_PLUGIN_SYSTEM_PATH_1_0}"
    exec ${pkgs.cinny-desktop}/bin/cinny "$@"
  '';
  sweethome3dHiDpi = pkgs.symlinkJoin {
    name = "sweethome3d-hidpi";
    paths = [pkgs.sweethome3d];
    nativeBuildInputs = [pkgs.makeWrapper];
    postBuild = ''
      wrapProgram $out/bin/sweethome3d --set JAVA_TOOL_OPTIONS "-Dsun.java2d.uiScale=1.5"
    '';
    meta.mainProgram = "sweethome3d";
  };
in {
  # GDM's systemd-user session (Hyprland included) only reads environment.d, never .bashrc,
  # so without this, hm-installed programs are invisible to anything launched outside a bash shell.
  xdg.configFile."environment.d/20-nix-path.conf".text = ''
    PATH=${homeDir}/.nix-profile/bin:/nix/var/nix/profiles/default/bin''${PATH:+:}$PATH
  '';

  programs.firefox = {
    package = config.lib.nixGL.wrap pkgs.firefox;
  };

  programs.gpg = {
    enable = true;
    package = pkgs.gnupg;
  };

  services.gpg-agent = {
    enable = true;
    pinentry.package = pkgs.pinentry-curses;
    defaultCacheTtl = 3600;
    maxCacheTtl = 28800;
  };

  services.gnome-keyring.enable = true;

  home.packages = with pkgs; [
    (element-desktop.override {commandLineArgs = "--password-store=gnome-libsecret";})
    # _1password-cli # installed manually
    (config.lib.nixGL.wrap cinnyWithCodecs)
    pnpm
    attic-client
    # sway # for now we will install it via apt
    # python313Packages.python-lsp-server
    (config.lib.nixGL.wrap _1password-gui)
    (config.lib.nixGL.wrap alacritty)
    (config.lib.nixGL.wrap neovide)
    (config.lib.nixGL.wrap imv)
    # (config.lib.nixGL.wrap niri)
    (config.lib.nixGL.wrap freetube)
    (config.lib.nixGL.wrap sweethome3dHiDpi)
    (config.lib.nixGL.wrap mermaid-cli)
    (config.lib.nixGL.wrap aonsoku)
    (config.lib.nixGL.wrap localsend)
    (config.lib.nixGL.wrap proton-authenticator)
    (config.lib.nixGL.wrap brave-origin)
    (config.lib.nixGL.wrap inputs.openlogi.packages.${pkgs.stdenv.hostPlatform.system}.default)
    xdg-desktop-portal-termfilechooser
  ];

  # FiiO EH11 keeps its a2dp-only codecs; hfp roles are back so headsets
  # (WH-1000XM4) can offer HSP/HFP for mic. hfp_ag is REQUIRED by this
  # pipewire build: the native backend only registers its HFP application
  # with BlueZ when the ag role is present (hfp_hf alone is not enough).
  # REMEMBER: if the FiiO EH11 A2DP "Host is down" wedge returns, hfp_ag
  # in this roles line is the knob — drop it and XM4 loses the mic instead.
  # Must be SPA-JSON for the nix WirePlumber 0.5 below; 0.4 lua files are
  # silently ignored.
  xdg.configFile."wireplumber/wireplumber.conf.d/51-a2dp-only.conf".text = ''
    monitor.bluez.properties = {
      bluez5.roles = [ a2dp_sink a2dp_source hfp_hf hfp_ag hsp_hs ]
      bluez5.codecs = [ ldac aac sbc_xq sbc ]
      bluez5.enable-sbc-xq = true
      bluez5.enable-hw-volume = true
    }
  '';

  xdg.configFile."systemd/user/pipewire.service.d/nix.conf".text = ''
    [Service]
    ExecStart=
    ExecStart=${pkgs.pipewire}/bin/pipewire
  '';
  xdg.configFile."systemd/user/pipewire-pulse.service.d/nix.conf".text = ''
    [Service]
    ExecStart=
    ExecStart=${pkgs.pipewire}/bin/pipewire-pulse
  '';
  xdg.configFile."systemd/user/filter-chain.service.d/nix.conf".text = ''
    [Service]
    ExecStart=
    ExecStart=${pkgs.pipewire}/bin/pipewire -c filter-chain.conf
  '';
  xdg.configFile."systemd/user/wireplumber.service.d/nix.conf".text = ''
    [Service]
    ExecStart=
    ExecStart=${pkgs.wireplumber}/bin/wireplumber
    Environment=WIREPLUMBER_CONFIG_DIR=%h/.config/wireplumber:${pkgs.wireplumber}/share/wireplumber
    Environment=WIREPLUMBER_DATA_DIR=${pkgs.wireplumber}/share/wireplumber
  '';
  # ponytail: also keep the broken 0.5-syntax file from coming back if some
  # other config layer re-adds it; roles lua above wins on conflict.

  sops = {
    defaultSopsFile = ../../secrets/work.yaml;
    defaultSopsFormat = "yaml";
    age.keyFile = "${config.home.homeDirectory}/.config/sops/age/keys.txt";

    secrets.attic_token = {};
    secrets.mlab_key = {
      path = "${config.home.homeDirectory}/.ssh/mlab_key";
      mode = "0600";
    };
    secrets.github_ssh_key = {
      sopsFile = ../../secrets/ssh.yaml;
      path = "${config.home.homeDirectory}/.ssh/github_ed25519";
    };
    secrets.srht_ssh_key = {
      sopsFile = ../../secrets/ssh.yaml;
      path = "${config.home.homeDirectory}/.ssh/srht_ed25519";
    };
  };

  systemd.user.services.fiio-a2dp-rescue = {
    Unit = {
      Description = "Connect A2DP when the FiiO EH11 reconnects with only HFP";
      After = ["pipewire-pulse.service" "wireplumber.service"];
    };

    Install = {
      WantedBy = ["default.target"];
    };

    Service = {
      ExecStart = let
        rescue = pkgs.writeShellApplication {
          name = "bt-a2dp-rescue";
          runtimeInputs = with pkgs; [pulseaudio systemd gawk gnugrep coreutils];
          text = ''
            mac="$1"
            card="bluez_card.''${mac//:/_}"
            device_path="/org/bluez/hci0/dev_''${mac//:/_}"
            a2dp_sink_uuid=0000110b-0000-1000-8000-00805f9b34fb
            last_attempt=0

            card_block() {
              pactl list cards | awk -v name="Name: $card" '/^Card #/ {p = 0} $0 ~ name"$" {p = 1} p'
            }

            missing_a2dp() {
              local block
              block=$(card_block)
              [ -n "$block" ] && ! grep -qE 'a2dp-sink[a-z_-]*: .*available: yes' <<<"$block"
            }

            rescue() {
              missing_a2dp || return 0
              sleep 5
              missing_a2dp || return 0
              local now
              now=$(date +%s)
              ((now - last_attempt >= 30)) || return 0
              last_attempt=$now
              echo "$mac connected without A2DP, connecting it"
              busctl call org.bluez "$device_path" org.bluez.Device1 ConnectProfile s "$a2dp_sink_uuid" || return 0
              sleep 3
              pactl set-card-profile "$card" a2dp-sink || true
            }

            rescue
            pactl subscribe | while read -r event; do
              case "$event" in *" on card "*) rescue ;; esac
            done
          '';
        };
      in "${rescue}/bin/bt-a2dp-rescue 40:ED:98:1F:08:BE";
      Restart = "always";
      RestartSec = "5s";
    };
  };

  systemd.user.services.attic-watch-store = {
    Unit = {
      Description = "Attic Watch Store (Background Upload to mlab)";
      After = ["network-online.target"];
    };

    Install = {
      WantedBy = ["default.target"];
    };

    Service = {
      ExecStart = pkgs.writeShellScript "attic-watch-wrapper" ''
        TOKEN=$(${pkgs.coreutils}/bin/cat ${config.sops.secrets.attic_token.path})
        ${pkgs.attic-client}/bin/attic login mlab https://cache.marcel.cool "$TOKEN"
        exec ${pkgs.attic-client}/bin/attic watch-store mlab:system
      '';
      Restart = "always";
      RestartSec = "10s";
    };
  };

  # Name is started by hyprland.lua; BindsTo pulls in graphical-session.target,
  # which the GNOME portal backend requires for the Settings interface.
  systemd.user.targets.nixos-fake-graphical-session = {
    Unit = {
      Description = "Hyprland session target for graphical-session dependents";
      BindsTo = ["graphical-session.target"];
      Wants = ["graphical-session-pre.target"];
      After = ["graphical-session-pre.target"];
      PropagatesStopTo = ["graphical-session.target"];
    };
  };

  services.swayosd.enable = true;

  # The server pushes routes for everything work needs; its default route times out on most other IPv4 hosts (GitHub, Google).
  home.activation.wsVpnSplitTunnel = config.lib.dag.entryAfter ["writeBoundary"] ''
    nmcli=/usr/bin/nmcli
    if $nmcli -t -f NAME connection show | grep -qx "WS VPN EU" \
      && [ "$($nmcli -g ipv4.never-default connection show "WS VPN EU")" != "yes" ]; then
      run $nmcli connection modify "WS VPN EU" ipv4.never-default yes
    fi
  '';

  # TEMPORARY while mlab's fiber is down: remove this, the warning below and the /etc/hosts block once it is back.
  warnings = [
    "TEMPORARY: mlabTailnetHosts routes *.marcel.cool over the tailnet while mlab's fiber is down; remove it from hosts/work/default.nix once the fiber is back."
  ];

  # mlab's uplink accepts no inbound connections, so *.marcel.cool is reached over the tailnet while tailscale knows mlab.
  home.activation.mlabTailnetHosts = let
    mlabHostnames = [
      "marcel.cool"
      "ssh.marcel.cool"
      "git.marcel.cool"
      "cache.marcel.cool"
      "matrix.marcel.cool"
      "agent.marcel.cool"
      "ai.marcel.cool"
      "audiobooks.marcel.cool"
      "auth.marcel.cool"
      "bazarr.marcel.cool"
      "bcsync.marcel.cool"
      "blog.marcel.cool"
      "calibre.marcel.cool"
      "chaptarr.marcel.cool"
      "djexport.marcel.cool"
      "files.marcel.cool"
      "grafana.marcel.cool"
      "home.marcel.cool"
      "img.marcel.cool"
      "insta.marcel.cool"
      "jellyfin.marcel.cool"
      "lidarr.marcel.cool"
      "live.marcel.cool"
      "livedj.marcel.cool"
      "maintenance.marcel.cool"
      "metube.marcel.cool"
      "music.marcel.cool"
      "navi.marcel.cool"
      "nitter.marcel.cool"
      "notes.marcel.cool"
      "offtiktok.marcel.cool"
      "offtiktok-api.marcel.cool"
      "paperless.marcel.cool"
      "pinchflat.marcel.cool"
      "prowlarr.marcel.cool"
      "qbit.marcel.cool"
      "radarr.marcel.cool"
      "radio.marcel.cool"
      "rss.marcel.cool"
      "sabnzbd.marcel.cool"
      "seafile.marcel.cool"
      "search.marcel.cool"
      "seerr.marcel.cool"
      "shoko.marcel.cool"
      "slskd.marcel.cool"
      "sonarr.marcel.cool"
      "soulbeet.marcel.cool"
      "status.marcel.cool"
      "streamcam.marcel.cool"
      "studio.marcel.cool"
      "sync.marcel.cool"
      "tags.marcel.cool"
      "tiktok.marcel.cool"
      "todo.marcel.cool"
      "vault.marcel.cool"
      "vpn.marcel.cool"
      "yt.marcel.cool"
    ];
  in
    config.lib.dag.entryAfter ["writeBoundary"] ''
      begin="# mlab-tailnet begin (home-manager)"
      end="# mlab-tailnet end (home-manager)"
      wanted=""
      if mlabIp=$(/usr/bin/tailscale ip -4 mlab 2>/dev/null) && [ -n "$mlabIp" ]; then
        wanted="$begin
      $mlabIp ${builtins.concatStringsSep " " mlabHostnames}
      $end"
      fi
      current=$(${pkgs.gawk}/bin/awk -v b="$begin" -v e="$end" '$0==b{p=1} p{print} $0==e{p=0}' /etc/hosts)
      if [ "$current" != "$wanted" ]; then
        newHosts=$(mktemp)
        ${pkgs.gawk}/bin/awk -v b="$begin" -v e="$end" '$0==b{p=1} !p{print} $0==e{p=0}' /etc/hosts > "$newHosts"
        [ -n "$wanted" ] && printf '%s\n' "$wanted" >> "$newHosts"
        run /usr/bin/sudo /usr/bin/cp "$newHosts" /etc/hosts
        rm -f "$newHosts"
      fi
    '';

  systemd.user.services.openlogi-agent = {
    Unit = {
      Description = "OpenLogi background agent (Logitech HID++ device control)";
      After = ["graphical-session.target"];
      PartOf = ["graphical-session.target"];
    };

    Install = {
      WantedBy = ["graphical-session.target"];
    };

    Service = {
      ExecStart = "${inputs.openlogi.packages.${pkgs.stdenv.hostPlatform.system}.default}/bin/openlogi-agent";
      Restart = "on-failure";
      RestartSec = 5;
    };
  };

  nix.package = pkgs.nix;
  nix.distributedBuilds = true;
  nix.buildMachines = [
    {
      hostName = "ssh.marcel.cool";
      protocol = "ssh";
      systems = ["x86_64-linux"];
      sshKey = "/root/.ssh/mlab_key";
      maxJobs = 8;
      speedFactor = 2;
      supportedFeatures = ["nixos-test" "benchmark" "big-parallel" "kvm"];
    }
  ];
  nix.settings = {
    trusted-users = ["root" "mmanzanares"];
    experimental-features = ["nix-command" "flakes"];
    fallback = true;
    "builders-use-substitutes" = true;
    substituters = [
      # Temporarily off: mlab is unreachable while its fiber is down, and every build waits out the timeouts.
      # "https://cache.marcel.cool/system"
      "https://cache.nixos.org"
    ];
    trusted-public-keys = [
      "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
      "system:Ve/kZ+DnW135w7Z44yIxH0kOgIXoK6akWv282O2xmWM="
    ];
  };

  # auto-accept mlab host key on first build (non-interactive); pinned after
  programs.ssh.settings."mlab".strictHostKeyChecking = "accept-new";

  home.file = let
    link = config.lib.file.mkOutOfStoreSymlink;
    clonesOwn = "${homeDir}/clones/own";
    dots = "${clonesOwn}/dots";
  in {
    ".config/kanshi/config".source = link "${dots}/.config/kanshi/config-work";
    ".cargo/env".source = link "${dots}/.cargo/env";
    ".cargo/env.fish".source = link "${dots}/.cargo/env.fish";
    ".cargo/env.nu".source = link "${dots}/.cargo/env.nu";
    ".config/hypr/devices/WS0277.lua".source =
      link "${dots}/.config/hypr/devices/WS0277.lua";
    ".config/hypr/device.lua".source = link "${dots}/.config/hypr/devices/WS0277.lua";
    ".local/state/udev-rules/70-openlogi.rules".source = "${inputs.openlogi.packages.${pkgs.stdenv.hostPlatform.system}.default}/lib/udev/rules.d/70-openlogi.rules";
    ".config/xdg-desktop-portal/hyprland-portals.conf".source =
      link "${dots}/.config/xdg-desktop-portal/hyprland-portals.conf";
    ".config/xdg-desktop-portal-termfilechooser/config".source =
      link "${dots}/.config/xdg-desktop-portal-termfilechooser/config";
    ".mozilla/native-messaging-hosts/passff.json".source = "${pkgs.passff-host}/lib/mozilla/native-messaging-hosts/passff.json";
  };

  xdg.configFile."ironbar/tray.css".text = ''
    .tray picture, .tray image {
        -gtk-icon-filter: brightness(0);
    }
  '';

  xdg.configFile."systemd/user/waybar.service.d/after-portal.conf".text = ''
    [Unit]
    After=xdg-desktop-portal.service
  '';
}
