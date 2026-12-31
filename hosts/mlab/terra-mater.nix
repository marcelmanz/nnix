{
  config,
  pkgs,
  ...
}: let
  whisperModel = pkgs.fetchurl {
    url = "https://huggingface.co/ggerganov/whisper.cpp/resolve/5359861c739e955e79d9a303bcbc70fb988958b1/ggml-large-v3-turbo-q5_0.bin";
    hash = "sha256-OUIhcJzVrR9AxG5gMcphvOiJMebgiMGIKUxtWlX/p+I=";
  };
  vadModel = pkgs.fetchurl {
    url = "https://huggingface.co/ggml-org/whisper-vad/resolve/9ffd54a1e1ee413ddf265af9913beaf518d1639b/ggml-silero-v5.1.2.bin";
    hash = "sha256-KZQNmNQrkfvQXOSJ8+z3xy8KQvAn5IdZGaKPtMBOos8=";
  };
in {
  systemd.services.terra-mater = {
    description = "Terra Mater WILD with English subtitles for Jellyfin";
    wantedBy = ["multi-user.target"];
    wants = ["network-online.target"];
    after = ["network-online.target"];
    path = [pkgs.ffmpeg pkgs.whisper-cpp-vulkan];
    environment = {
      PORT = "8295";
      WHISPER_PORT = "8294";
      SOURCE_URL = "https://53ff3982.wurl.com/master/f36d25e7e52f1ba8d7e56eb859c636563214f541/UmxheHhUVi1ldV9UZXJyYU1hdGVyV2lsZF9ITFM/playlist.m3u8";
      WHISPER_MODEL = whisperModel;
      VAD_MODEL = vadModel;
      TRANSLATOR_URL = "https://api.synthetic.new/openai/v1";
      TRANSLATOR_MODEL = "syn:large:text";
      TRANSLATOR_KEY_FILE = "%d/synthetic_api_key";
      XDG_CACHE_HOME = "%C/terra-mater";
    };
    serviceConfig = {
      ExecStart = "${pkgs.python3}/bin/python3 ${./terra-mater.py}";
      LoadCredential = "synthetic_api_key:${config.sops.secrets."synthetic_api_key".path}";
      DynamicUser = true;
      SupplementaryGroups = ["render"];
      RuntimeDirectory = "terra-mater";
      CacheDirectory = "terra-mater";
      Restart = "on-failure";
      RestartSec = 10;
      CPUWeight = 20;
      IOWeight = 20;
    };
  };
}
