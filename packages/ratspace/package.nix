{
  craneLib,
  pkgs,
}: let
  dlopenedLibraries = with pkgs; [libGL libxkbcommon wayland];
in
  craneLib.buildPackage {
    pname = "ratspace";
    version = "0.2.0";
    cargoArtifacts = null;
    doCheck = false;
    cargoExtraArgs = "--locked --package ratspace --features tty";
    src = pkgs.fetchFromGitHub {
      owner = "orhun";
      repo = "ratspace";
      rev = "v0.2.0";
      hash = "sha256-aiMNY3K56l61ziYB2o/gNeMcVre+ammfavhR2wd4lB8=";
    };
    nativeBuildInputs = [pkgs.pkg-config];
    buildInputs = with pkgs; [
      fontconfig
      libdrm
      libgbm
      libinput
      libxkbcommon
      seatd
      udev
      wayland
    ];
    postFixup = ''
      patchelf --add-rpath ${pkgs.lib.makeLibraryPath dlopenedLibraries} $out/bin/ratspace
    '';
    meta.mainProgram = "ratspace";
  }
