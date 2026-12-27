{pkgs, ...}: {
  sops.secrets."jellyfin_api" = {};

  services.jellyfin = {
    enable = true;
    package = pkgs.jellyfin.override {
      jellyfin-web = pkgs.jellyfin-web.overrideAttrs (old: {
        patches = (old.patches or []) ++ [./jellyfin/share-link-button.patch];
      });
    };
    openFirewall = false; # nginx fronts this
  };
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
