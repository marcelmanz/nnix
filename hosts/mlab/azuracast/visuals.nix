{
  lib,
  pkgs,
  services,
  ...
}: let
  # gst-projectm needs functions that only projectM's master branch has until 4.2 is released.
  libprojectm = pkgs.libprojectm.overrideAttrs {
    version = "4.1.8-unstable-2026-12-30";
    src = pkgs.fetchFromGitHub {
      owner = "projectM-visualizer";
      repo = "projectm";
      rev = "a764b269e7247601781229eb7d0403ce60b38251";
      hash = "sha256-QEgnck/hUmtS9X8ow1D7p+hSPuWmgn9PTljm6uicw74=";
      fetchSubmodules = true;
    };
  };

  gst-projectm = pkgs.stdenv.mkDerivation {
    pname = "gst-projectm";
    version = "0-unstable-2026-12-30";
    src = pkgs.fetchFromGitHub {
      owner = "projectM-visualizer";
      repo = "gst-projectm";
      rev = "a985c95197141dd79f10d7679d75d7b37e244abf";
      hash = "sha256-G/vE7LvQhPbAP4ysZ+xv48WD8niK0pJrUY1fNe7iDd8=";
    };
    nativeBuildInputs = [pkgs.cmake pkgs.pkg-config];
    buildInputs = [libprojectm pkgs.gst_all_1.gstreamer pkgs.gst_all_1.gst-plugins-base pkgs.glib pkgs.libGL];
    installPhase = "install -Dm755 libgstprojectm.so $out/lib/gstreamer-1.0/libgstprojectm.so";
  };

  allPresets = pkgs.fetchFromGitHub {
    owner = "projectM-visualizer";
    repo = "presets-cream-of-the-crop";
    rev = "0180df21f5e0bd39b9060cc5de420ed2f1f9e509";
    hash = "sha256-4ZyrXmiLR8hyzad9qPjOiDaVEEpPDR+nBr2uTrbRxLw=";
  };
  textures = pkgs.fetchFromGitHub {
    owner = "projectM-visualizer";
    repo = "presets-milkdrop-texture-pack";
    rev = "6368812f27bc747b517218fbf89d21d59afce4d9";
    hash = "sha256-wanqBRiJd/I1niuryj5WjQjSmRymZNs8r4TMBsym3BM=";
  };
  curatedPresets = pkgs.runCommand "radio-marcel-presets" {} ''
    mkdir $out
    while IFS= read -r preset; do
      cp "${allPresets}/$preset" $out/
    done < ${./presets.txt}
  '';

  # The whole package is 690 MB.
  cardFont = pkgs.runCommand "rounded-mgenplus-1cp" {} ''
    mkdir -p $out/share/fonts
    find ${pkgs.rounded-mgenplus} -name 'rounded-mgenplus-1cp-*' -exec cp {} $out/share/fonts/ \;
  '';

  gstreamerPackages = [
    pkgs.gst_all_1.gstreamer.out
    pkgs.gst_all_1.gst-plugins-base
    pkgs.gst_all_1.gst-plugins-good
    pkgs.gst_all_1.gst-plugins-bad
    pkgs.gst_all_1.gst-libav
    gst-projectm
  ];

  radio-visuals = pkgs.writeShellApplication {
    name = "radio-visuals";
    runtimeInputs = [pkgs.librsvg];
    text = ''
      export GST_PLUGIN_SYSTEM_PATH_1_0=${lib.makeSearchPathOutput "lib" "lib/gstreamer-1.0" gstreamerPackages}
      export GI_TYPELIB_PATH=${lib.makeSearchPathOutput "lib" "lib/girepository-1.0" [pkgs.gst_all_1.gstreamer.out pkgs.glib.out]}
      export GST_REGISTRY="''${CACHE_DIRECTORY:-/tmp}/radio-visuals-registry.bin"
      export XDG_CACHE_HOME="''${CACHE_DIRECTORY:-/tmp}"
      export GST_GL_PLATFORM=egl
      export GST_GL_WINDOW=surfaceless
      export FONTCONFIG_FILE=${pkgs.makeFontsConf {fontDirectories = [cardFont pkgs.noto-fonts pkgs.noto-fonts-cjk-sans];}}
      export AZURACAST_URL="''${AZURACAST_URL:-http://127.0.0.1:${toString services.azuracast.port}}"
      export PRESETS="''${PRESETS:-${curatedPresets}}"
      export TEXTURES=${textures}/textures
      export CARD_TEMPLATE=${./song-card.svg}
      export LOGO=${../jellyfin/branding/marcel-cool-fm.svg}
      exec ${pkgs.python3.withPackages (python: [python.pygobject3])}/bin/python3 ${./visuals.py} "$@"
    '';
  };
in {
  systemd.services.radio-tv = {
    description = "Radio Marcel with visuals as a Jellyfin live TV channel";
    wantedBy = ["multi-user.target"];
    environment = {
      PORT = "8293";
      RENDERER = lib.getExe radio-visuals;
    };
    serviceConfig = {
      ExecStart = "${pkgs.python3}/bin/python3 ${./radio-tv.py}";
      DynamicUser = true;
      SupplementaryGroups = ["render"];
      CacheDirectory = "radio-tv";
      Restart = "on-failure";
      RestartSec = 10;
      CPUWeight = 50;
    };
  };

  environment.systemPackages = [radio-visuals];
}
