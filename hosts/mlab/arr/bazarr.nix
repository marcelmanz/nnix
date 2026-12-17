{
  config,
  _pkgs,
  _lib,
  _services,
  ...
}: {
  sops.secrets."bazarr_api" = {};

  # Bazarr+ (https://github.com/LavX/bazarr): its config is not backward compatible with upstream Bazarr,
  # so going back means restoring a pre-migration copy of /var/lib/bazarr.
  virtualisation.oci-containers.containers.bazarr = {
    image = "ghcr.io/lavx/bazarr:2.8.1";
    volumes = [
      "/var/lib/bazarr:/config"
      # same path as in Radarr/Sonarr, so no path mappings are needed
      "/var/lib/media:/var/lib/media"
    ];
    environment = {
      TZ = config.time.timeZone;
      PUID = "994"; # static bazarr user UID
      PGID = "986"; # system's 'media' group GID
    };
    extraOptions = [
      "--network=host"
      "--init"
    ];
  };

  users.users.bazarr = {
    isSystemUser = true;
    group = "media";
    uid = 994;
  };
}
