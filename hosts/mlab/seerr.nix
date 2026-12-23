{
  config,
  pkgs,
  _lib,
  services,
  ...
}: {
  sops.secrets."seerr_api" = {};

  systemd.tmpfiles.rules = [
    "d /var/lib/seerr 0775 1000 media -"
  ];

  systemd.services.seerr-arr-hosts = {
    description = "Point Seerr at Radarr and Sonarr inside the PIA namespace";
    before = ["podman-seerr.service"];
    requiredBy = ["podman-seerr.service"];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    script = ''
      file=/var/lib/seerr/settings.json
      [ -f "$file" ] || exit 0
      tmp=$(mktemp)
      ${pkgs.jq}/bin/jq --arg host "${config.vpnNamespaces.pia.namespaceAddress}" \
        --rawfile jellyfinKey ${config.sops.secrets."jellyfin_api".path} \
        '(.radarr[]?, .sonarr[]?).hostname = $host | .jellyfin.apiKey = ($jellyfinKey | rtrimstr("\n"))' \
        "$file" > "$tmp"
      cat "$tmp" > "$file"
      rm "$tmp"
    '';
  };

  virtualisation.oci-containers.containers.seerr = {
    image = "ghcr.io/seerr-team/seerr:latest";
    volumes = [
      "/var/lib/seerr:/app/config"
    ];
    environment = {
      TZ = config.time.timeZone;
      PORT = toString services.seerr.port;
    };
    extraOptions = [
      "--network=host"
      "--init"
    ];
  };
}
