{
  config,
  pkgs,
  services,
  ...
}: {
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
  systemd.services.marcel-favorites = {
    description = "Show Marcel's favorite movies to every Jellyfin account";
    after = ["jellyfin.service"];
    startAt = "*:0/10";
    environment = {
      JELLYFIN_URL = "http://127.0.0.1:${toString services.jellyfin.port}";
      JELLYFIN_API_KEY_FILE = config.sops.secrets."jellyfin_api".path;
      FAVORITES_USER = "jellyfin";
    };
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${pkgs.python3}/bin/python3 ${./jellyfin/marcel-favorites.py}";
    };
  };
  systemd.services.jellyfin-live-tv-default-tab = {
    description = "Open Jellyfin Live TV on the Channels tab for every account";
    after = ["jellyfin.service"];
    startAt = "daily";
    environment = {
      JELLYFIN_URL = "http://127.0.0.1:${toString services.jellyfin.port}";
      JELLYFIN_API_KEY_FILE = config.sops.secrets."jellyfin_api".path;
    };
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${pkgs.python3}/bin/python3 ${./jellyfin/live-tv-default-tab.py}";
    };
  };
  systemd.services.jellyfin-live-tv-guides = {
    description = "Add Jellyfin's TV guides and reload its channels";
    wantedBy = ["multi-user.target"];
    after = ["jellyfin.service"];
    restartTriggers = [./jellyfin/live-tv.m3u];
    environment = {
      JELLYFIN_URL = "http://127.0.0.1:${toString services.jellyfin.port}";
      JELLYFIN_API_KEY_FILE = config.sops.secrets."jellyfin_api".path;
      GUIDES = toString [
        "https://www.tdtchannels.com/epg/TV.xml.gz"
        "https://epgshare01.online/epgshare01/epg_ripper_UK1.xml.gz"
        "http://127.0.0.1:8298/guide.xml"
        "http://127.0.0.1:8299/guide.xml"
      ];
    };
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      Restart = "on-failure";
      RestartSec = 15;
      ExecStart = "${pkgs.python3}/bin/python3 ${./jellyfin/live-tv-guides.py}";
    };
  };
  systemd.services.jellyfin-live-tv-backdrops = {
    description = "Give Jellyfin's live TV channels an opaque backdrop";
    after = ["jellyfin.service"];
    startAt = "*:0/10";
    path = [pkgs.imagemagick];
    environment = {
      JELLYFIN_URL = "http://127.0.0.1:${toString services.jellyfin.port}";
      JELLYFIN_API_KEY_FILE = config.sops.secrets."jellyfin_api".path;
      ARTWORK_FILE = "${./jellyfin/live-tv-backdrops.json}";
    };
    serviceConfig = {
      Type = "oneshot";
      StateDirectory = "jellyfin-live-tv-backdrops";
      ExecStart = "${pkgs.python3}/bin/python3 ${./jellyfin/live-tv-backdrops.py}";
    };
  };
  users.users.jellyfin.extraGroups = [
    "render"
    "video"
    "media"
    "slskd"
  ];
}
