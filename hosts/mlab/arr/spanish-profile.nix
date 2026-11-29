{
  config,
  pkgs,
  services,
  ...
}: let
  # sonarr/radarr are pia-confined; the host reaches them on the namespace address.
  arrUrl = svc: "http://${config.vpnNamespaces.pia.namespaceAddress}:${toString services.${svc}.port}";
in {
  systemd.services.arr-spanish-profile = {
    description = "Keep the Spanish quality profile in Radarr and Sonarr";
    after = ["radarr.service" "sonarr.service"];
    wants = ["radarr.service" "sonarr.service"];
    wantedBy = ["multi-user.target"];
    restartTriggers = [./spanish-profile.py];
    environment = {
      RADARR_URL = arrUrl "radarr";
      SONARR_URL = arrUrl "sonarr";
      RADARR_API_KEY_FILE = config.sops.secrets."radarr_api".path;
      SONARR_API_KEY_FILE = config.sops.secrets."sonarr_api".path;
    };
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = "${pkgs.python3}/bin/python3 ${./spanish-profile.py}";
    };
  };
}
