{
  description = "NixOS and Home Manager configuration";

  inputs = {
    crane.url = "github:ipetkov/crane";
    musnix.url = "github:musnix/musnix";
    neovim-nightly-overlay.url = "github:nix-community/neovim-nightly-overlay";
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    my-nixpkgs.url = "github:marcelmanz/nixpkgs";
    nixpkgsStable.url = "github:NixOS/nixpkgs/nixos-25.11";
    nixpkgs2405.url = "github:NixOS/nixpkgs/nixos-24.05";
    # last nixpkgs whose nitter still compiles (later ones dropped pcre v1)
    nixpkgsNitter.url = "github:NixOS/nixpkgs/e7439b6b14ad3cc35d05608ebca9bce01a25f5f8";
    # open-webui 0.14.3, drop once https://github.com/NixOS/nixpkgs/pull/606374 is in nixos-unstable
    nixpkgsOpenWebui.url = "github:NixOS/nixpkgs/82c52cb7334c9e0405ba0d05ee3ed903c8ae3cc3";
    # radicle-node 1.11.0, drop once nixpkgs is updated past it
    nixpkgsRadicle.url = "github:NixOS/nixpkgs/cdaea047fcab9e534ffff5011e32872ec500665d";
    openlogi.url = "github:AprilNEA/OpenLogi?dir=packaging";
    omnidiff.url = "github:ivankovic/omnidiff";
    ironbar = {
      url = "github:marcelmanz/ironbar";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.crane.follows = "crane";
    };
    fenix = {
      url = "github:nix-community/fenix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nu-alias-converter = {
      url = "github:marcelmanz/nu-alias-converter";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.fenix.follows = "fenix";
    };
    nur.url = "github:nix-community/NUR";
    # rust-overlay = {
    #   url = "github:oxalica/rust-overlay";
    #   inputs.crane.follows = "crane";
    # };
    nvim.url = "github:marcelmanz/nvim-lua";
    psysonic.url = "github:Psysonic/psysonic?ref=release";
    cliflux.url = "git+https://codeberg.org/marcelmanz/cliflux?ref=personal";
    brave-origin-channels = {
      url = "git+https://codeberg.org/marcelmanz/brave-origin-channels";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    dots = {
      url = "github:marcelmanz/dots";
      flake = false;
    };
    myna = {
      url = "github:sayyadirfanali/Myna";
      flake = false;
    };
    xelabash = {
      url = "github:marcelmanz/xelabash";
      flake = false;
    };
    reedline-bash = {
      url = "github:maxomatic458/reedline-bash";
      flake = false;
    };
    ripdrag = {
      url = "github:marcelmanz/ripdrag";
      flake = false;
    };
    ratspace = {
      url = "github:marcelmanz/ratspace/manz";
      flake = false;
    };
    ladybird = {
      url = "github:LadybirdBrowser/ladybird";
      flake = false;
    };
    zuban.url = "github:marcelmanz/zuban";
    nix-on-droid = {
      url = "github:nix-community/nix-on-droid/master";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nixGL = {
      url = "github:nix-community/nixGL";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    tmex = {
      url = "github:marcelmanz/tmex";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    pir = {
      url = "git+https://codeberg.org/marcelmanz/pir";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    vpn-confinement.url = "github:Maroka-chan/VPN-Confinement";
    vikunja = {
      url = "github:marcelmanz/vikunja/feat/project-include-subprojects";
      flake = false;
    };
    vikunja-nightly = {
      url = "file+https://dl.vikunja.io/vikunja/unstable/vikunja-unstable-linux-amd64-full.zip";
      flake = false;
    };
    resona.url = "git+https://codeberg.org/marcelmanz/resona";
    prq = {
      url = "git+https://git.marcel.cool/prq.git";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.crane.follows = "crane";
      inputs.fenix.follows = "fenix";
    };
    projectw = {
      url = "git+https://git.marcel.cool/z39znYAkBEASv5SXaMGoFXFTYZwhn.git";
      inputs.nixpkgs.follows = "nixpkgs";
      # TODO: back to follows = "nixGL" once upstream nixGL drops pcre
      inputs.nixGL.inputs.nixpkgs.follows = "nixpkgsStable";
    };
  };

  outputs = {
    self,
    nixpkgs,
    nixpkgsStable,
    nixGL,
    home-manager,
    nix-on-droid,
    tmex,
    pir,
    neovim-nightly-overlay,
    nu-alias-converter,
    nur,
    my-nixpkgs,
    nixpkgs2405,
    crane,
    # rust-overlay,
    ...
  } @ inputs: let
    system = "x86_64-linux";
    androidSystem = "aarch64-linux";
    username = "marcel";
    hostname = "nixos";
    tmexPkg = tmex.packages.${system}.tmex;
    pkgs = import nixpkgs {
      inherit system;
      config = {
        allowUnfree = true;
        permittedInsecurePackages = [
          "qtwebengine-5.15.19"
          "pnpm-9.15.9"
          "olm-3.2.16" # mautrix-whatsapp links libolm (deprecated, CVE-2024-45191/2/3) for optional E2E
          "pinchflat-2025.9.26"
        ];
      };
      overlays = [
        nur.overlays.default
        (import ./overlays/neovim-nightly.nix {inherit inputs;})
        (import ./overlays/mautrix-whatsapp.nix)
        (import ./overlays/hyprland-glaze-fix.nix)
        (import ./overlays/myna-font.nix {inherit inputs;})
        (import ./overlays/open-webui-mcp1.nix)
        (import ./overlays/ostui-vim.nix)
        (import ./overlays/vikunja.nix {inherit inputs;})
        (import ./overlays/ladybird.nix {inherit inputs;})
        (import ./overlays/pyprland-workspace-id.nix)
        (import ./overlays/pyprland-ipc-close.nix)
        (final: prev: {tmex = tmexPkg;})
        (final: prev: {
          pir = pir.packages.${system}.pir;
          pi-coding-agent = pir.packages.${system}.pi;
        })
        (import ./overlays/pi-jiti-cache.nix)
        (import ./overlays/hookup-jailbreak.nix)
        (final: prev: {nuit = nu-alias-converter.packages.${system}.default;})
        (import ./overlays/rust.nix {inherit pkgs crane inputs;})
        (final: prev: {hax = import ./packages/hax/package.nix {inherit pkgs;};})
        (final: prev: {djsync = import ./packages/djsync/package.nix {inherit pkgs;};})
        (final: prev: {dj-rekordbox = import ./packages/dj-rekordbox/package.nix {inherit pkgs;};})
        (final: prev: {haralyzer = import ./packages/haralyzer/package.nix {inherit pkgs;};})
        (final: prev: {pinentry-rbw = import ./packages/pinentry-rbw/package.nix {inherit pkgs;};})
        (final: prev: {discogs2xlsx = import ./packages/discogs2xlsx/package.nix {inherit pkgs;};})
        (final: prev: {"nitter-session" = import ./packages/nitter-session/package.nix {inherit pkgs;};})
        (final: prev: {wikipedia-cli = import ./packages/wikipedia-cli/package.nix {inherit pkgs;};})
        (final: prev: {matrix-commander-rs = import ./packages/matrix-commander-rs/package.nix {inherit pkgs;};})
        (final: prev: {retrosmart-cursors = import ./packages/retrosmart-cursors/package.nix {inherit pkgs;};})
        (final: prev: {zuban = inputs.zuban.packages.${system}.default;})
        (final: prev: {cliflux = inputs.cliflux.packages.${system}.default;})
        (final: prev: {prq = inputs.prq.packages.${system}.default;})
        (final: prev: {
          protonmail-desktop = inputs.my-nixpkgs.legacyPackages.${system}.protonmail-desktop;
        })
        (final: prev: {"brave-origin" = inputs.brave-origin-channels.packages.${system}.nightly;})
        (final: prev: {psysonic = inputs.psysonic.packages.${system}.psysonic;})
        (final: prev: {omnidiff = inputs.omnidiff.packages.${system}.omnidiff;})
        (final: prev: {ironbar = inputs.ironbar.packages.${system}.ironbar;})
        (final: prev: {
          ripdrag = prev.ripdrag.overrideAttrs {
            version = (prev.lib.importTOML "${inputs.ripdrag}/Cargo.toml").package.version;
            src = inputs.ripdrag;
            cargoDeps = prev.rustPlatform.importCargoLock {lockFile = "${inputs.ripdrag}/Cargo.lock";};
          };
        })
        (final: prev: {
          # Remove once a nixpkgs bump builds these without the overrides (cargo hook regression).
          mdwatch = prev.mdwatch.overrideAttrs (old: {
            nativeBuildInputs = (old.nativeBuildInputs or []) ++ [prev.pkg-config];
            buildInputs = (old.buildInputs or []) ++ [prev.zstd];
          });
          xan = prev.xan.overrideAttrs (old: {
            nativeBuildInputs = (old.nativeBuildInputs or []) ++ [prev.pkg-config];
            buildInputs = (old.buildInputs or []) ++ [prev.zstd];
          });
          symposium = prev.symposium.overrideAttrs (old: {
            nativeBuildInputs = (old.nativeBuildInputs or []) ++ [prev.pkg-config];
            buildInputs = (old.buildInputs or []) ++ [prev.zstd];
            # Flaky in the sandbox: ETXTBSY when spawning a just-written binary.
            checkFlags = (old.checkFlags or []) ++ ["--skip=auto_update_re_execs_on_hook"];
          });
          gelly = prev.gelly.overrideAttrs (old: {preBuild = (old.preBuild or "") + "unset AWS_LC_SYS_USE_SYSTEM\n";});
          rabbitmqadmin-ng = prev.rabbitmqadmin-ng.overrideAttrs (old: {preBuild = (old.preBuild or "") + "unset AWS_LC_SYS_USE_SYSTEM\n";});
          lk-jwt-service = prev.lk-jwt-service.overrideAttrs (old: {preBuild = (old.preBuild or "") + "unset AWS_LC_SYS_USE_SYSTEM\n";});
          radicle-httpd = prev.radicle-httpd.overrideAttrs (old: {
            nativeBuildInputs = (old.nativeBuildInputs or []) ++ [prev.pkg-config];
            buildInputs = (old.buildInputs or []) ++ [prev.libgit2 prev.zstd];
          });
        })
        (final: prev: {
          radicle-node =
            (import inputs.nixpkgsRadicle {
              inherit system;
              config.permittedInsecurePackages = [
                # node protocol unencrypted/unauthenticated, only seed public repos; fix (breaking, iroh-based) tracked at
                # https://radicle.dev/2026/09/23/disclosure-of-vulnerability-in-network-protocol
                # https://radicle.network/nodes/seed.radicle.dev/rad%3Az3gqcJUoA1n9HaHKufZs5FCSGazv5/patches/828581ae87d842dcdc67c3b08bb3bc9d940f3d8f
                "radicle-node-1.11.0"
              ];
            }).radicle-node;
        })
        (final: prev: {
          offtiktok = pkgs.callPackage ./packages/offtiktok/frontend.nix {};
          offtiktokapi = pkgs.callPackage ./packages/offtiktok/backend.nix {};
        })
      ];
    };
    pkgs_rust = pkgs;
    pkgsAndroid = import nixpkgs2405 {
      system = androidSystem;
      config.allowUnfree = true;
    };
    pkgsStable = import nixpkgsStable {
      inherit system;
      config.allowUnfree = true;
    };
  in {
    packages.${system} = {
      lsv = pkgs.lsv;
      "ink-md" = pkgs.ink-md;
      "merman-cli" = pkgs."merman-cli";
      "audio-select" = pkgs."audio-select";
      rff = pkgs.rff;
      ratspace = pkgs.ratspace;
      "reedline-bash" = pkgs."reedline-bash";
      "pulseaudio-next-output" = pkgs."pulseaudio-next-output";
      "git-commit-search" = pkgs."git-commit-search";
      "nitter-session" = pkgs."nitter-session";
      hax = pkgs.hax;
      djsync = pkgs.djsync;
      dj-rekordbox = pkgs.dj-rekordbox;
      mautrix-whatsapp = pkgs.mautrix-whatsapp;
      # Commented out due to cycles
      # Commented out due to cycles
      ruff = pkgs.ruff;
      oxfmt = pkgs.oxfmt;
    };
    devShells.${system}.default = pkgs.mkShell {
      packages = with pkgs; [
        git
        nix-prefetch
      ];
      shellHook = ''
        echo "🐚  Dev shell for ${username} on ${system} ready!"
        export EDITOR=nvim
      '';
    };

    nixosConfigurations.${hostname} = nixpkgs.lib.nixosSystem {
      inherit system pkgs;
      specialArgs = {inherit inputs pkgsStable username;};
      modules = [
        ./nixos/configuration.nix
        ./nixos/hardware-configuration.nix
        inputs.musnix.nixosModules.musnix
        inputs.sops-nix.nixosModules.sops
        home-manager.nixosModules.home-manager
        inputs.openlogi.nixosModules.default
        inputs.projectw.nixosModules.default
        {
          disabledModules = ["programs/openlogi.nix"];
          programs.openlogi.enable = true;
          programs.projectw.enable = true;
          home-manager = {
            useGlobalPkgs = true;
            useUserPackages = true;
            users.${username} = import ./hosts/home/default.nix;
            extraSpecialArgs = {inherit inputs pkgsStable nixGL;};
          };
        }
      ];
    };

    nixosConfigurations.mlab = nixpkgs.lib.nixosSystem {
      inherit system pkgs;
      specialArgs = {inherit inputs;};
      modules = [
        inputs.sops-nix.nixosModules.sops
        inputs.openlogi.nixosModules.default
        inputs.vpn-confinement.nixosModules.default
        inputs.resona.nixosModules.default
        {
          disabledModules = ["programs/openlogi.nix"];
          programs.openlogi.enable = true;
        }
        ./hosts/mlab/default.nix
      ];
    };

    homeConfigurations = {
      work = home-manager.lib.homeManagerConfiguration {
        inherit pkgs;
        extraSpecialArgs = {inherit inputs pkgsStable nixGL;};
        modules = [
          inputs.sops-nix.homeManagerModules.sops
          inputs.projectw.homeManagerModules.default
          ./home/gui.nix
          ./home/terminal.nix
          ./home/battery-guard.nix
          ./hosts/work/default.nix
          (
            {
              config,
              pkgs,
              pkgsStable,
              nixGL,
              ...
            }: {
              home.username = "mmanzanares";
              home.homeDirectory = "/home/mmanzanares";
              targets.genericLinux.enable = true;
              programs.projectw.enable = true;

              targets.genericLinux.nixGL = {
                # TODO: back to nixGL.packages once upstream nixGL drops pcre (removed from unstable 2026-10-25)
                packages = import "${nixGL}/default.nix" {
                  pkgs = pkgs.extend (_: _: {inherit (pkgsStable) pcre;});
                };
                defaultWrapper = "mesa";
              };
            }
          )
        ];
      };
    };

    nixOnDroidConfigurations.default = nix-on-droid.lib.nixOnDroidConfiguration {
      pkgs = pkgsAndroid;
      extraSpecialArgs = {inherit inputs;};
      modules = [
        ./hosts/android/default.nix
      ];
    };
  };
}
