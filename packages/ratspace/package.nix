{
  craneLib,
  pkgs,
  inputs,
}: let
  # Drop once nixpkgs has Rust 1.101
  rust = inputs.fenix.packages.${pkgs.stdenv.hostPlatform.system}.toolchainOf {
    channel = "1.101.0";
    sha256 = "sha256-t1CsQqHaN+T3yycrJ5JtzP14MqXFAuxXBqS7nG4fRB8=";
  };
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
  (craneLib.overrideToolchain rust.minimalToolchain).buildPackage {
    pname = "ratspace";
    version = (pkgs.lib.importTOML "${inputs.ratspace}/Cargo.toml").workspace.package.version;
    cargoArtifacts = null;
    doCheck = false;
    cargoExtraArgs = "--locked --package ratspace --features tty";
    src = inputs.ratspace;
    nativeBuildInputs = [pkgs.pkg-config];
    buildInputs = [
      pkgs.fontconfig
      pkgs.libdrm
      pkgs.libgbm
      libinput
      pkgs.libxkbcommon
      pkgs.pixman
      pkgs.seatd
      pkgs.udev
      pkgs.wayland
    ];
    postFixup = ''
      patchelf --add-rpath ${pkgs.lib.makeLibraryPath dlopenedLibraries} $out/bin/ratspace
    '';
    meta.mainProgram = "ratspace";
  }
