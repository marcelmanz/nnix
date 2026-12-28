{
  config,
  pkgs,
  lib,
  username,
  ...
}: let
  ratspaceLogin = pkgs.writeShellScript "ratspace-login" ''
    ${pkgs.ratspace}/bin/ratspace --tty
    ${pkgs.systemd}/bin/systemctl --user stop graphical-session.target
    ${pkgs.systemd}/bin/systemctl --user unset-environment WAYLAND_DISPLAY XDG_CURRENT_DESKTOP
  '';
  ratspaceSession =
    (pkgs.writeTextDir "share/wayland-sessions/ratspace.desktop" ''
      [Desktop Entry]
      Name=Ratspace
      Comment=Your terminals and apps, together in one space
      Exec=${ratspaceLogin}
      Type=Application
      DesktopNames=ratspace
    '').overrideAttrs {
      passthru.providedSessions = ["ratspace"];
    };
in {
  imports = [
    ./hardware-configuration.nix
    # ./nixbuild-enabler.nix # enable this for external building with nixbuild.net
  ];

  boot = {
    binfmt.emulatedSystems = ["aarch64-linux"];
    # Cezanne: scanout from GTT causes flicker, blank-and-recover and hard hangs
    kernelParams = ["amdgpu.sg_display=0"];
    kernelModules = ["netconsole"];
    kernel.sysctl."kernel.printk" = "7 4 1 7";
    loader = {
      systemd-boot.enable = true;
      efi.canTouchEfiVariables = true;
    };
  };

  programs.nix-ld.enable = true;

  # TODO: go back to using mlab for builds when it gets more RAM and disk
  nix.distributedBuilds = false;
  nix.buildMachines = [
    {
      hostName = "mlab";
      system = "x86_64-linux";
      protocol = "ssh-ng";
      # sshUser = "root";
      # sshKey = "/home/${username}/.ssh/mlab_key";
      maxJobs = 8;
      speedFactor = 2;
      supportedFeatures = ["nixos-test" "benchmark" "big-parallel" "kvm"];
    }
  ];

  programs.ssh.extraConfig = ''
    Host mlab ssh.marcel.cool
      HostName ssh.marcel.cool
      User root
      IdentityFile /etc/nix/keys/mlab_key
      IdentitiesOnly yes
      AddressFamily inet
      Compression yes
      ServerAliveInterval 15
      ServerAliveCountMax 2
      TCPKeepAlive yes
      ControlMaster auto
      ControlPath /tmp/ssh-%r@%h:%p
      ControlPersist 10m
      ConnectTimeout 5
      ExitOnForwardFailure yes
      Ciphers aes128-gcm@openssh.com
      # Toggle Compression: ssh -o Compression=no mlab
  '';

  nix.package = pkgs.lixPackageSets.lix_2_96.lix;
  nix.daemonCPUSchedPolicy = "idle";
  nix.settings = {
    cores = 0;
    builders-use-substitutes = true;
    auto-optimise-store = true;
    connect-timeout = 15;
    http-connections = 0;
    keep-derivations = true;
    keep-going = true;
    keep-outputs = true;
    max-jobs = 2;
    max-substitution-jobs = 128;
    warn-dirty = false;

    trusted-users = ["root" "marcel"];
    experimental-features = ["nix-command" "flakes"];

    substituters = [
      "https://cache.marcel.cool/system"
      "https://psysonic.cachix.org"
      "https://cache.nixos.org"
    ];
    trusted-public-keys = [
      "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
      "system:Ve/kZ+DnW135w7Z44yIxH0kOgIXoK6akWv282O2xmWM="
      "psysonic.cachix.org-1:M9cQyQ7tgvUWOQ5Pyt8ozlMoPLtOZir6MfRuTH9/VYA="
    ];
  };

  services.tailscale.enable = true;
  services.tailscale.extraSetFlags = ["--accept-dns=false"];

  networking.firewall.trustedInterfaces = ["tailscale0" "waydroid0"];
  networking.firewall.allowedUDPPorts = [config.services.tailscale.port];

  services.protonmail-bridge = {
    enable = true;
  };

  services.mpd = {
    enable = true;
    user = "marcel";
    startWhenNeeded = true;
    settings = {
      music_directory = "/home/marcel/techno-electronica/";
      audio_output = [
        {
          type = "pipewire";
          name = "PipeWire Output";
        }
      ];
    };
  };

  systemd.services.mpd.environment = {
    XDG_RUNTIME_DIR = "/run/user/1000";
  };

  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 30d";
  };

  networking.hostName = "nixos";
  services.fwupd.enable = true;

  hardware = {
    graphics = {
      enable = true;
      enable32Bit = true;
    };
    bluetooth = {
      enable = true;
      powerOnBoot = true;
      settings = {
        General = {
          Experimental = true;
          ReconnectAttempts = "0";
        };
      };
    };
    trackpoint = {
      enable = true;
      device = "TPPS/2 Elan TrackPoint";
      sensitivity = 160;
    };
  };
  services.flatpak.enable = true;

  virtualisation = {
    libvirtd = {
      enable = true;
      qemu.swtpm.enable = true;
    };
    spiceUSBRedirection.enable = true;

    waydroid = {
      enable = true;
    };

    podman = {
      enable = true;
    };

    docker = {
      enable = true;
      enableOnBoot = true;
      autoPrune = {
        enable = true;
        dates = "weekly";
      };
    };
  };

  networking = {
    # enableIPv6 = false;
    nameservers = ["1.1.1.1" "8.8.8.8"];
    networkmanager = {
      enable = true;
      wifi.macAddress = "random";
      ethernet.macAddress = "random";
      plugins = with pkgs; [networkmanager-openvpn];
      insertNameservers = ["1.1.1.1" "8.8.8.8"];
      # Kernel log to mlab (laptop-netconsole.nix there), only when mlab is on this LAN
      dispatcherScripts = [
        {
          source = pkgs.writeShellScript "netconsole-mlab" ''
            target=/sys/kernel/config/netconsole/mlab
            current=$(cat "$target/dev_name" 2>/dev/null)
            if [ "$2" = down ] && [ "$1" = "$current" ]; then
              echo 0 > "$target/enabled"
              exec "$0" wlp3s0 up
            fi
            [ "$2" = up ] || [ "$2" = dhcp4-change ] || exit 0
            # Prefer a wired link: Wi-Fi only takes over when the cable is gone
            case "$1" in
              wl*) [ -n "$current" ] && [ "$current" != "$1" ] && [ "$(cat "/sys/class/net/$current/carrier" 2>/dev/null)" = 1 ] && exit 0 ;;
            esac
            mlab_ip=192.168.1.140
            mlab_mac=80:3f:5d:fd:d0:35
            ip=${pkgs.iproute2}/bin/ip
            ${pkgs.iputils}/bin/ping -c1 -W2 -I "$1" "$mlab_ip" >/dev/null 2>&1 || exit 0
            $ip neigh show "$mlab_ip" dev "$1" | grep -qi "lladdr $mlab_mac" || exit 0
            local_ip=$($ip -4 -o addr show dev "$1" | ${pkgs.gawk}/bin/awk '{split($4, a, "/"); print a[1]; exit}')
            mkdir -p "$target"
            echo 0 > "$target/enabled"
            echo "$1" > "$target/dev_name"
            echo "$local_ip" > "$target/local_ip"
            echo "$mlab_ip" > "$target/remote_ip"
            echo 6666 > "$target/remote_port"
            echo "$mlab_mac" > "$target/remote_mac"
            echo 1 > "$target/enabled"
          '';
        }
      ];
    };
  };
  services.openssh = {
    enable = true;
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "no";

      # SSH latency optimizations
      ClientAliveInterval = 15;
      ClientAliveCountMax = 2;
      TCPKeepAlive = "yes";
    };
  };

  time.timeZone = "Europe/Madrid";
  i18n.defaultLocale = "en_US.UTF-8";
  i18n.extraLocaleSettings = {
    LC_ADDRESS = "en_US.UTF-8";
    LC_IDENTIFICATION = "en_US.UTF-8";
    LC_MEASUREMENT = "en_US.UTF-8";
    LC_MONETARY = "en_US.UTF-8";
    LC_NAME = "en_US.UTF-8";
    LC_NUMERIC = "en_US.UTF-8";
    LC_PAPER = "en_US.UTF-8";
    LC_TELEPHONE = "en_US.UTF-8";
    LC_TIME = "en_US.UTF-8";
  };

  # kde
  services.desktopManager.plasma6.enable = true;
  xdg.portal.enable = true;
  # xdg-desktop-portal-gtk 1.15.3 does NOT implement org.freedesktop.appearance.color-scheme,
  # so Brave/Chromium can't read the system dark preference from the portal and falls back to
  # the (non-live) GTK-theme-name check. The GNOME portal reads org.gnome.desktop.interface
  # color-scheme and emits SettingChanged live. Used under Hyprland for color-scheme only.
  xdg.portal.extraPortals = [pkgs.xdg-desktop-portal-gnome pkgs.xdg-desktop-portal-termfilechooser];

  # Configure keymap in X11
  services.xserver.xkb = {
    layout = "us";
    variant = "";
  };
  services.nzbget = {
    enable = true;
  };

  systemd.services.slskd.serviceConfig.ProtectHome = lib.mkForce false;

  systemd.tmpfiles.rules = [
    "d /home/${username}/music/downloads 0755 ${username} users -"
    "d /home/${username}/music/incompleted 0755 ${username} users -"
    "d /home/${username}/music/share 0755 ${username} users -"
  ];

  services.slskd = {
    # mlab runs slskd now; the soulseek account allows only one session.
    enable = false;
    openFirewall = true;
    domain = null;
    user = username;
    group = "users";
    environmentFile = config.sops.templates."slskd.env".path;
    settings = {
      directories = {
        downloads = "/home/${username}/music/downloads";
        incomplete = "/home/${username}/music/incompleted";
      };
      shares = {
        directories = ["/home/${username}/music/share"];
      };
      soulseek = {
        listen_port = 50300;
        username = "mwallace";
      };
      web = {
        port = 5030;
        authentication = {
          username = username;
        };
      };
      global = {
        upload.slots = 10;
        download.slots = 10;
      };
    };
  };

  # services.ollama = {
  #   enable = true;
  # };

  systemd.services.ollama.environment = {
    OLLAMA_CONTEXT_LENGTH = "32768";
    OLLAMA_FLASH_ATTENTION = "1";
    OLLAMA_KEEP_ALIVE = "24h";
  };

  # Enable CUPS to print documents.
  services.printing.enable = true;

  # Enable sound with pipewire.
  services.pulseaudio.enable = false;
  security.rtkit.enable = true;
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
    wireplumber = {
      enable = true;
      extraConfig."51-edifier-software-volume"."monitor.bluez.rules" = [
        {
          matches = [{"device.name" = "bluez_card.FC_E8_06_5A_8D_B2";}];
          actions.update-props."bluez5.hw-volume" = [];
        }
      ];
    };
  };

  # Pioneer DDJ-FLX4 HID interface (jog wheel touch/position) is root-only by
  # default, which breaks Mixxx's HID mapping for it. TAG+="uaccess" alone
  # doesn't work here: 99-local.rules runs after 73-seat-late.rules, which is
  # what actually applies the uaccess ACL, so the tag lands too late. Grant
  # the group directly instead.
  services.udev.extraRules = ''
    SUBSYSTEM=="hidraw", ATTRS{idVendor}=="2b73", ATTRS{idProduct}=="0045", GROUP="users", MODE="0660"
    ACTION=="add", SUBSYSTEM=="block", ENV{ID_FS_TYPE}=="vfat", ENV{ID_FS_LABEL}=="FIESTA", TAG+="systemd", ENV{SYSTEMD_USER_WANTS}+="dj-stick@%k.service"
  '';

  musnix.enable = false;

  users.users.marcel = {
    isNormalUser = true;
    description = "marcel";
    extraGroups = [
      "networkmanager"
      "wheel"
      "audio"
      "docker"
      "libvirtd"
      "kvm"
      "input"
    ];
    packages = with pkgs; [
      kitty
    ];
  };

  services.dbus.enable = true;
  services.gnome.gnome-keyring.enable = true;

  services.xserver = {
    enable = true;
    windowManager.i3 = {
      enable = true;
      extraPackages = with pkgs; [dmenu];
    };
  };

  # plasma6 and seahorse both mkDefault this; pick plasma's ksshaskpass
  programs.ssh.askPassword = lib.mkForce "${pkgs.kdePackages.ksshaskpass.out}/bin/ksshaskpass";

  services.displayManager = {
    ly = {
      enable = true;
      settings = {
        vi_mode = true;
        vi_default_mode = "insert";
        default_input = "password";
        hide_borders = true;
        clear_password = true;
      };
    };
    sessionPackages = [
      pkgs.hyprland
      ratspaceSession
      # pkgs.niri
    ];
    defaultSession = "hyprland";
  };

  systemd.services.kernel-log-console = {
    wantedBy = ["display-manager.service"];
    before = ["display-manager.service"];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${pkgs.kbd}/bin/setlogcons 12";
    };
  };

  programs.seahorse.enable = true;
  programs.hyprland.enable = true;
  programs.mosh.enable = true;

  # Some programs need SUID wrappers, can be configured further or are
  # started in user sessions.
  # programs.mtr.enable = true;
  programs.gnupg.agent = {
    enable = true;
    enableSSHSupport = true;
    pinentryPackage = pkgs.pinentry-curses;
    settings = {
      default-cache-ttl = 28800;
      max-cache-ttl = 86400;
    };
  };

  environment.systemPackages = with pkgs; [
    attic-client
    virt-manager
    distrobox
    swaybg
    vim
    brave-origin
    neovim
    wget
    mullvad-vpn
    mullvad
    git
    gnumake
    usbutils
    networkmanagerapplet
    glib
    gcc
    gnupg
    pass-wayland
    openssl
    openvpn
    sbc
    chromium
    localsend
    proton-authenticator
  ];

  sops = {
    defaultSopsFile = ../secrets/nixos.yaml;
    defaultSopsFormat = "yaml";
    age.sshKeyPaths = ["/etc/ssh/ssh_host_ed25519_key"];

    secrets = {
      # owned by the interactive user so plain `ssh mlab` can read it;
      # root (nix builder) reads it regardless of owner
      "mlab_builder_key" = {
        owner = username;
        group = "root";
        mode = "0600";
        path = "/etc/nix/keys/mlab_key";
      };
      "SLSKD_SLSK_USERNAME" = {
        owner = username;
      };
      "SLSKD_SLSK_PASSWORD" = {
        owner = username;
      };
      "SLSKD_SOULSEEK_PASSWORD" = {
        owner = username;
      };
      "SLSKD_WEB_USERNAME" = {
        owner = username;
      };
      "SLSKD_WEB_PASSWORD" = {
        owner = username;
      };
      "SLSKD_USERNAME" = {
        owner = username;
      };
      "SLSKD_PASSWORD" = {
        owner = username;
      };
      "attic_token" = {};
      "matrix_admin_password" = {
        owner = username;
        mode = "0400";
      };
      "github_ssh_key" = {
        sopsFile = ../secrets/ssh.yaml;
        owner = username;
        mode = "0600";
        path = "/home/${username}/.ssh/github_ed25519";
      };
      "srht_ssh_key" = {
        sopsFile = ../secrets/ssh.yaml;
        owner = username;
        mode = "0600";
        path = "/home/${username}/.ssh/srht_ed25519";
      };
    };

    templates."slskd.env" = {
      content = ''
        SLSKD_SLSK_USERNAME="${config.sops.placeholder.SLSKD_SLSK_USERNAME}"
        SLSKD_SLSK_PASSWORD="${config.sops.placeholder.SLSKD_SLSK_PASSWORD}"
        SLSKD_SOULSEEK_PASSWORD="${config.sops.placeholder.SLSKD_SOULSEEK_PASSWORD}"
        SLSKD_WEB_USERNAME="${config.sops.placeholder.SLSKD_WEB_USERNAME}"
        SLSKD_WEB_PASSWORD="${config.sops.placeholder.SLSKD_WEB_PASSWORD}"
        SLSKD_USERNAME="${config.sops.placeholder.SLSKD_USERNAME}"
        SLSKD_PASSWORD="${config.sops.placeholder.SLSKD_PASSWORD}"
      '';
      owner = username;
    };

    templates."attic-watch.env" = {
      content = ''
        ATTIC_TOKEN="${config.sops.placeholder.attic_token}"
      '';
    };
  };

  systemd.services.attic-watch-store = {
    description = "Attic Watch Store";
    wantedBy = ["multi-user.target"];
    wants = ["network-online.target"];
    after = ["network-online.target"];

    serviceConfig = {
      User = "root";
      EnvironmentFile = config.sops.templates."attic-watch.env".path;
      # Use a dedicated state directory for the attic config
      StateDirectory = "attic-client";
      ExecStartPre = pkgs.writeShellScript "attic-login" ''
        ${pkgs.attic-client}/bin/attic login mlab https://cache.marcel.cool "$ATTIC_TOKEN"
      '';
      ExecStart = "${pkgs.attic-client}/bin/attic watch-store mlab:system";
      Restart = "always";
    };
  };

  networking.firewall.enable = true;
  networking.nftables.enable = false;
  networking.networkmanager.wifi.powersave = false;

  users.users.marcel.openssh.authorizedKeys.keys = [
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIHe+ZUUCwet0+uaGYfr3hE4zNVASmQPWuoGpk5QAbKG4 nix-on-droid@localhost"
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFOV3aJpB4vMnB/K83FphMp7fTLKmObYMzRiA98hocw4 root@mlab"
  ];

  system.stateVersion = "26.05";
}
