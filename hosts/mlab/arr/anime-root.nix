{
  config,
  pkgs,
  services,
  ...
}: let
  # sonarr/radarr are pia-confined; the host reaches them on the namespace address.
  arrUrl = svc: "http://${config.vpnNamespaces.pia.namespaceAddress}:${toString services.${svc}.port}";
  arrEnvironment = {
    RADARR_URL = arrUrl "radarr";
    SONARR_URL = arrUrl "sonarr";
    RADARR_API_KEY_FILE = config.sops.secrets."radarr_api".path;
    SONARR_API_KEY_FILE = config.sops.secrets."sonarr_api".path;
  };
  anime-move = pkgs.writeShellApplication {
    name = "anime-move";
    runtimeEnv = arrEnvironment;
    text = ''
      if [ "$#" -eq 0 ]; then
        echo "usage: anime-move TITLE" >&2
        exit 2
      fi
      exec ${pkgs.python3}/bin/python3 ${./anime-root.py} "$@"
    '';
  };
in {
  environment.systemPackages = [anime-move];

  systemd.services.arr-anime-root = {
    description = "Move anime in Radarr and Sonarr under the anime root folder for Shoko";
    after = ["radarr.service" "sonarr.service"];
    wants = ["radarr.service" "sonarr.service"];
    environment = arrEnvironment;
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${pkgs.python3}/bin/python3 ${./anime-root.py}";
    };
  };

  systemd.timers.arr-anime-root = {
    wantedBy = ["timers.target"];
    timerConfig = {
      OnBootSec = "5min";
      OnUnitActiveSec = "10min";
    };
  };
}
