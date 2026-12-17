{
  config,
  pkgs,
  services,
  ...
}: {
  systemd.services.bazarr-subtitles = {
    description = "Keep Bazarr searching English subtitles for every movie and series";
    after = ["podman-bazarr.service"];
    wants = ["podman-bazarr.service"];
    wantedBy = ["multi-user.target"];
    restartTriggers = [./bazarr-subtitles.py];
    environment = {
      # bazarr is pia-confined; the host reaches it on the namespace address.
      BAZARR_URL = "http://${config.vpnNamespaces.pia.namespaceAddress}:${toString services.bazarr.port}";
      BAZARR_API_KEY_FILE = config.sops.secrets."bazarr_api".path;
    };
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = "${pkgs.python3}/bin/python3 ${./bazarr-subtitles.py}";
    };
  };
}
