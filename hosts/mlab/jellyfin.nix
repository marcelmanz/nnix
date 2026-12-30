{pkgs, ...}: {
  sops.secrets."jellyfin_api" = {};

  services.jellyfin = {
    enable = true;
    openFirewall = false; # nginx fronts this
  };
  environment.etc."jellyfin/live-tv.m3u".source = ./jellyfin/live-tv.m3u;
  systemd.services.jellyfin.serviceConfig = {
    CPUQuota = "800%";
    MemoryHigh = "18G";
  };
  # Deleting the secret and restarting this unit revokes every shared link.
  systemd.services.jellyfin-share-secret = {
    wantedBy = ["multi-user.target"];
    before = ["nginx.service"];
    path = [pkgs.openssl];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      User = "nginx";
      StateDirectory = "jellyfin-share";
      StateDirectoryMode = "0700";
      UMask = "0077";
    };
    script = ''
      [ -s /var/lib/jellyfin-share/secret ] || openssl rand -hex 32 > /var/lib/jellyfin-share/secret
    '';
  };
  users.users.jellyfin.extraGroups = [
    "render"
    "video"
    "media"
    "slskd"
  ];
}
