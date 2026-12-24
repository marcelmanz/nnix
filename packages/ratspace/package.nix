{
  craneLib,
  pkgs,
}: let
  dlopenedLibraries = with pkgs; [libGL libxkbcommon wayland];
  # Drop once nixpkgs has libinput 1.33.1: https://gitlab.freedesktop.org/libinput/libinput/-/issues/1389
  libinput = pkgs.libinput.overrideAttrs (old: {
    patches =
      (old.patches or [])
      ++ [
        (pkgs.fetchpatch {
          url = "https://gitlab.freedesktop.org/libinput/libinput/-/commit/f3260513579a30495c2234e98864435428dbeab9.patch";
          hash = "sha256-9WLlcDJe6ruNMbOICio3JdwpsO6/P63R2by52DMX4So=";
        })
      ];
  });
in
  craneLib.buildPackage {
    pname = "ratspace";
    version = "0.2.0";
    cargoArtifacts = null;
    doCheck = false;
    cargoExtraArgs = "--locked --package ratspace --features tty";
    src = pkgs.fetchFromGitHub {
      owner = "marcelmanz";
      repo = "ratspace";
      rev = "45a5be64e3b8e9f5b38d2a78cbc7c14fbdbcc18f";
      hash = "sha256-5gaaIcSIgIVXERlhAtI7G7MwLWtjmj28+0CEYWDc7EE=";
    };
    nativeBuildInputs = [pkgs.pkg-config];
    buildInputs = [
      pkgs.fontconfig
      pkgs.libdrm
      pkgs.libgbm
      libinput
      pkgs.libxkbcommon
      pkgs.seatd
      pkgs.udev
      pkgs.wayland
    ];
    postFixup = ''
      patchelf --add-rpath ${pkgs.lib.makeLibraryPath dlopenedLibraries} $out/bin/ratspace
    '';
    meta.mainProgram = "ratspace";
  }
