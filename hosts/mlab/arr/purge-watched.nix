{
  config,
  pkgs,
  services,
  ...
}: let
  # sonarr/radarr are pia-confined; the host reaches them on the namespace address.
  arrUrl = svc: "http://${config.vpnNamespaces.pia.namespaceAddress}:${toString services.${svc}.port}";
  purge-watched = pkgs.writeShellApplication {
    name = "purge-watched";
    runtimeEnv = {
      JELLYFIN_URL = "http://127.0.0.1:${toString services.jellyfin.port}";
      JELLYFIN_API_KEY_FILE = config.sops.secrets."jellyfin_api".path;
      RADARR_URL = arrUrl "radarr";
      SONARR_URL = arrUrl "sonarr";
      RADARR_API_KEY_FILE = config.sops.secrets."radarr_api".path;
      SONARR_API_KEY_FILE = config.sops.secrets."sonarr_api".path;
      SEERR_URL = "http://127.0.0.1:${toString services.seerr.port}";
      SEERR_API_KEY_FILE = config.sops.secrets."seerr_api".path;
    };
    text = ''
      exec ${pkgs.python3}/bin/python3 ${./purge-watched.py} "$@"
    '';
  };
in {
  environment.systemPackages = [purge-watched];
}
