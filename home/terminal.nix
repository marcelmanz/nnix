{
  config,
  lib,
  pkgs,
  inputs ? null,
  pkgsStable ? null,
  ...
}: let
  homeDir = config.home.homeDirectory;
  pstore = "${homeDir}/clones/own/password-store";
  mlabRadicleNodeId = "z6MkhWXzth9QTkmC34zcJ83BfEyzwBcKHUqN3GavcGWPkMBj";
  mlabRadicleTunnel = "127.0.0.1:18776";
  terminalPackages = import ./terminal-packages.nix {inherit config pkgs pkgsStable;};
  cowsayFiles = pkgs.fetchFromGitHub {
    owner = "paulkaefer";
    repo = "cowsay-files";
    rev = "66f85b8643f92b94865cd50b202af3da3b2f1a41";
    hash = "sha256-Sz8N+H0nQvHagGjCqR5oz6OAvJU2j0m/NmkdDoo2bxA=";
  };
in {
  home.stateVersion = "26.05";
  programs.home-manager.enable = true;

  home.sessionVariables = {
    EDITOR = "nvim";
    VISUAL = "nvim";
    PKG_CONFIG_PATH = "${pkgs.openssl.dev}/lib/pkgconfig";
    OPENSSL_DIR = "${pkgs.openssl.out}";
    OPENSSL_LIB_DIR = "${pkgs.openssl.out}/lib";
    OPENSSL_INCLUDE_DIR = "${pkgs.openssl.dev}/include";
    PLAYWRIGHT_BROWSERS_PATH = "${pkgs.playwright-driver.browsers}";
    PLAYWRIGHT_SKIP_VALIDATE_HOST_REQUIREMENTS = "true";
    USE_GKE_GCLOUD_AUTH_PLUGIN = "True";
    COWPATH = "${cowsayFiles}/cows:${pkgs.cowsay}/share/cowsay/cows";
  };

  services.ollama = {
    enable = true;
  };

  xdg.configFile."vja/config.rc".text = ''
    [application]
    frontend_url=https://todo.marcel.cool/
    api_url=https://todo.marcel.cool/api/v2
  '';

  # each machine gets its own key, never shared; `rad auth` can't be used as it rewrites the nix-managed config.json
  home.activation.radicleKey = lib.hm.dag.entryAfter ["writeBoundary"] ''
    if [ ! -e "$HOME/.radicle/keys/radicle" ]; then
      run mkdir -p "$HOME/.radicle/keys"
      run ${pkgs.openssh}/bin/ssh-keygen -q -t ed25519 -N "" -C "" -f "$HOME/.radicle/keys/radicle"
    fi
  '';

  systemd.user.services.mlab-radicle-tunnel = {
    Unit = {
      Description = "SSH tunnel to the Radicle node on mlab";
      StartLimitIntervalSec = 0;
    };
    Service = {
      ExecStart = "${pkgs.openssh}/bin/ssh -N -o BatchMode=yes -o ControlMaster=no -o ControlPath=none -o ExitOnForwardFailure=yes -o ServerAliveInterval=15 -L ${mlabRadicleTunnel}:[::1]:8776 mlab";
      Restart = "always";
      RestartSec = "10s";
    };
    Install.WantedBy = ["default.target"];
  };

  systemd.user.services.radicle-node = {
    Unit = {
      Description = "Radicle node";
      Wants = ["mlab-radicle-tunnel.service"];
      StartLimitIntervalSec = 0;
    };
    Service = {
      ExecStart = "${pkgs.radicle-node}/bin/radicle-node --force";
      Environment = ["PATH=${pkgs.lib.makeBinPath [pkgs.git]}" "RUST_LOG=info"];
      Restart = "on-failure";
      RestartSec = "10s";
    };
    Install.WantedBy = ["default.target"];
  };

  systemd.user.services.radicle-announce = {
    Unit = {
      Description = "Announce own Radicle repositories to seeds";
      After = ["radicle-node.service"];
    };
    Service = {
      Type = "oneshot";
      ExecStart = lib.getExe (pkgs.writeShellApplication {
        name = "radicle-announce";
        runtimeInputs = with pkgs; [radicle-node git gnugrep findutils];
        text = ''
          rad ls | grep -o 'rad:z[[:alnum:]]*' | xargs -rn1 rad sync --announce
        '';
      });
    };
  };

  systemd.user.timers.radicle-announce = {
    Unit.Description = "Retry Radicle announcements missed while offline";
    Timer = {
      OnStartupSec = "2min";
      OnUnitInactiveSec = "5min";
    };
    Install.WantedBy = ["timers.target"];
  };

  home.packages =
    terminalPackages
    ++ (with pkgs; [
      tmex
      alejandra
      asciinema
      # nvim-nightly
      jdd
      sops
      age
      playwright-driver.browsers
      avrdude
      devenv
      ((zulip-term.override {python3 = python313;}).overridePythonAttrs {doCheck = false;})
      (writeShellApplication {
        name = "radit";
        runtimeInputs = [radicle-node openssh];
        excludeShellChecks = ["SC2029"];
        text = ''
          rid="''${1:-$(rad .)}"
          host=root@mlab-local
          ssh -q -o ConnectTimeout=5 "$host" exit 2>/dev/null || host=root@mlab
          ssh "$host" rad-system seed --scope all "$rid"
        '';
      })
      (writeShellApplication {
        name = "nix-dev";
        runtimeInputs = [coreutils];
        text = ''
          src=$(realpath "''${1:-.}")
          [ -f "$src/flake.nix" ] || { echo "no flake.nix in $src" >&2; exit 1; }
          root="$HOME/.cache/nix-roots/$(basename "$src")-dev"
          mkdir -p "$(dirname "$root")" "$HOME/.local/bin"
          nix build "$src" --out-link "$root"
          [ -d "$root/bin" ] || { echo "$src builds no bin/" >&2; exit 1; }
          for bin in "$root"/bin/*; do
            ln -sfn "$bin" "$HOME/.local/bin/$(basename "$bin")-dev"
            echo "$(basename "$bin")-dev -> $(readlink -f "$bin")"
          done
        '';
      })
    ]);

  programs.direnv = {
    enable = true;
    nix-direnv.enable = true;
    stdlib = ''
      eval "$(declare -f use_flake | sed '1s/use_flake/_nix_direnv_use_flake/')"
      use_flake() { local keep_shell=$SHELL; _nix_direnv_use_flake "$@"; export SHELL=$keep_shell; }
    '';
  };

  programs.rbw = {
    enable = true;
    settings = {
      email = "vaultwarden@marcel.cool";
      base_url = "https://vault.marcel.cool";
      lock_timeout = 3600;
      sync_interval = 3600;
      pinentry = pkgs.pinentry-rbw;
    };
  };

  programs.ssh = {
    enable = true;
    enableDefaultConfig = false;
    settings = {
      "github.com" = {
        user = "git";
        identityFile = "~/.ssh/github_ed25519";
        identitiesOnly = true;
      };
      "bitbucket.org ssh.bitbucket.org" = {
        user = "git";
        identityFile = "~/.ssh/id_rsa_bitbucket";
        identitiesOnly = true;
        logLevel = "ERROR";
      };
      "gitlab.com" = {
        user = "git";
        identityFile = "~/.ssh/id_ed25519_gitlab";
        identitiesOnly = true;
      };
      "codeberg.org" = {
        user = "git";
        identityFile = "~/.ssh/id_ed25519_codeberg";
        identitiesOnly = true;
      };
      "git.sr.ht" = {
        user = "git";
        identityFile = "~/.ssh/srht_ed25519";
        identitiesOnly = true;
      };
      "vps" = {
        hostname = "204.168.128.208";
        user = "git";
        identityFile = "~/.ssh/hetzner_ai";
        identitiesOnly = true;
      };
      "mlab" = {
        hostname = "ssh.marcel.cool";
        user = "root";
        identityFile = "~/.ssh/mlab_key";
        identitiesOnly = true;
        addressFamily = "inet";
        obscureKeystrokeTiming = "no";
      };
      "mlab-local" = {
        hostname = "192.168.1.140";
        user = "root";
        identityFile = "~/.ssh/mlab_key";
        identitiesOnly = true;
        obscureKeystrokeTiming = "no";
      };
      "droid" = {
        hostname = "100.112.164.46";
        user = "nix-on-droid";
        port = 8022;
        identityFile = "~/.ssh/id_ed25519";
        identitiesOnly = true;
        serverAliveInterval = 60;
      };
      "x4" = {
        hostname = "192.168.7.2";
        user = "root";
        identityFile = "~/.ssh/id_ed25519";
        identitiesOnly = true;
        serverAliveInterval = 60;
      };
      "tgw" = {
        hostname = "192.168.1.173";
        user = "root";
        # gw terminfo db is minimal
        SetEnv = {TERM = "vt100";};
        LocalForward = [
          {
            bind.port = 8443;
            host.address = "172.18.0.1";
            host.port = 8443;
          }
          {
            bind.port = 8080;
            host.address = "172.18.0.1";
            host.port = 8080;
          }
        ];
      };
      "tgw50" = {
        hostname = "10.42.0.50";
        user = "root";
        proxyJump = "wseng@10.20.10.27";
        # sshd only accepts CA-signed certs or the password, so share one authenticated connection
        controlMaster = "auto";
        controlPath = "~/.ssh/cm-%r@%h:%p";
        controlPersist = "8h";
        serverAliveInterval = 60;
        # device terminfo db is minimal
        SetEnv = {TERM = "vt100";};
      };
      "tgw40" = {
        hostname = "test40.gateways-x4.vpn";
        user = "root";
        # sshd ignores authorized_keys, so share one password-authenticated connection
        controlMaster = "auto";
        controlPath = "~/.ssh/cm-%r@%h:%p";
        controlPersist = "8h";
        serverAliveInterval = 60;
        # device terminfo db is minimal
        SetEnv = {TERM = "vt100";};
      };
      "*.gateways-x4.vpn" = {
        # Pritunl Zero signs this key for a few hours; refresh it with `pritunl-ssh`
        identityFile = "~/.ssh/id_ed25519_pritunl";
        certificateFile = "~/.ssh/id_ed25519_pritunl-cert.pub";
        identitiesOnly = true;
        serverAliveInterval = 60;
        SetEnv = {TERM = "vt100";};
      };
    };
  };

  home.file = let
    link = config.lib.file.mkOutOfStoreSymlink;
    clonesOwn = "${homeDir}/clones/own";
    dots = "${clonesOwn}/dots";
    nvim = "${clonesOwn}/nvim";
    notes = "${clonesOwn}/notes";

    mirrorDir = p: {
      name = p;
      value = {
        source = link "${dots}/${p}";
        recursive = true;
      };
    };
  in
    builtins.listToAttrs (map mirrorDir [
      "scripts"
      ".config/erdtree"
      ".config/fish"
      ".config/nushell"
      ".config/reedline-bash"
      ".config/tmux"
      ".config/cbfmt"
      ".config/eza"
      ".config/bat"
      ".config/beets"
      ".config/vale"
      ".config/opencode"
      ".config/tombi"
      ".config/rumdl"
      ".config/zellij"
      ".config/zk"
      ".config/cliflux"
      ".config/bluetuith"
      ".config/iamb"
      ".pi"
      ".newsboat"
    ])
    // {
      ".radicle/config.json" = {
        force = true;
        text = builtins.toJSON {
          preferredSeeds = ["${mlabRadicleNodeId}@git.marcel.cool:8776"];
          node = {
            alias = "marcelmanz";
            connect = ["${mlabRadicleNodeId}@${mlabRadicleTunnel}"];
            seedingPolicy.default = "block";
          };
        };
      };
      ".vimrc".source = link "${dots}/.vimrc";
      ".gitconfig".source = link "${dots}/.gitconfig";
      ".ssh/srht_ed25519.pub".source = ./srht_ed25519.pub;
      ".gitignore".source = link "${dots}/.gitignore";
      ".bashrc".source = link "${dots}/.bashrc";
      ".bash_aliases".source = link "${dots}/.bash_aliases";
      ".bash-preexec.sh".source = link "${dots}/.bash-preexec.sh";
      ".config/starship.toml".source = link "${dots}/.config/starship.toml";
      ".config/shellcheckrc".source = link "${dots}/.config/shellcheckrc";
      ".config/prq/config.toml".source = link "${dots}/.config/prq/config.toml";
      ".local/bin/clipfile" = {
        source = link "${dots}/scripts/clipfile";
        force = true;
      };
      # ".cargo/env".source = link "${dots}/.cargo/env";
      # ".cargo/env.fish".source = link "${dots}/.cargo/env.fish";
      # ".cargo/env.nu".source = link "${dots}/.cargo/env.nu";
      ".inputrc".source = link "${dots}/.inputrc";
      ".taskrc".source = link "${dots}/.taskrc";
      ".config/direnv/direnv.toml".source = link "${dots}/.config/direnv/direnv.toml";
      ".claude/settings.json".source = link "${dots}/.claude/settings.json";
      ".symposium/config.toml" = {
        source = link "${dots}/.symposium/config.toml";
        force = true;
      };
      ".agents/skills/" = {
        source = link "${dots}/.agents/skills";
        force = true;
      };
      ".claude/skills/antislop" = {
        source = link "${dots}/.agents/skills/antislop";
        force = true;
      };
      ".claude/skills/branch-explained" = {
        source = link "${dots}/.agents/skills/branch-explained";
        force = true;
      };
      ".claude/skills/dive-in" = {
        source = link "${dots}/.agents/skills/dive-in";
        force = true;
      };
      ".claude/skills/sources-plan-and-todo" = {
        source = link "${dots}/.agents/skills/sources-plan-and-todo";
        force = true;
      };
      ".claude/skills/summarize-changes" = {
        source = link "${dots}/.agents/skills/summarize-changes";
        force = true;
      };
      ".claude/skills/changelog-enrich" = {
        source = link "${dots}/.agents/skills/changelog-enrich";
        force = true;
      };
      ".claude/skills/diagram" = {
        source = link "${dots}/.agents/skills/diagram";
        force = true;
      };
      ".claude/skills/evaluate-data-fetching" = {
        source = link "${dots}/.agents/skills/evaluate-data-fetching";
        force = true;
      };
      ".claude/skills/find-skills" = {
        source = link "${dots}/.agents/skills/find-skills";
        force = true;
      };
      ".claude/skills/package-fallback" = {
        source = link "${dots}/.agents/skills/package-fallback";
        force = true;
      };
      ".claude/skills/tp-search" = {
        source = link "${dots}/.agents/skills/tp-search";
        force = true;
      };
      ".claude/skills/home-router" = {
        source = link "${dots}/.agents/skills/home-router";
        force = true;
      };
      ".agents/AGENTS.md".source = link "${dots}/.agents/AGENTS.md";
      ".config/btop/btop.conf".source = link "${dots}/.config/btop/btop.conf";
      ".codex/AGENTS.md".source = link "${dots}/.agents/AGENTS.md";
      ".claude/AGENTS.md".source = link "${dots}/.agents/AGENTS.md";
      ".claude/CLAUDE.md".source = link "${dots}/.agents/AGENTS.md";

      ".tasks" = {
        source = link "${dots}/.tasks";
        recursive = true;
      };
      ".password-store" = {
        source = link "${pstore}/";
        recursive = true;
      };
      ".config/nvim" = {
        source = link nvim;
        recursive = true;
      };
      "notes" = {
        source = link notes;
        recursive = true;
      };
      # ".kube" = {
      #   source = link "${dots}/.kube";
      #   recursive = true;
      # };
    };
}
