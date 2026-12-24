{
  config,
  pkgs,
  services,
  ...
}: {
  systemd.services.native-metadata = {
    description = "Give Jellyfin titles a name, logo and poster in their original language";
    after = ["jellyfin.service"];
    startAt = "hourly";
    environment = {
      JELLYFIN_URL = "http://127.0.0.1:${toString services.jellyfin.port}";
      JELLYFIN_API_KEY_FILE = config.sops.secrets."jellyfin_api".path;
    };
    serviceConfig = {
      Type = "oneshot";
      StateDirectory = "native-metadata";
      ExecStart = "${pkgs.python3}/bin/python3 ${./native-metadata.py}";
    };
  };
}
