{pkgs, ...}: {
  systemd.services.ccc-tv = {
    description = "Live TV channel of Chaos Communication Congress talks";
    wantedBy = ["multi-user.target"];
    wants = ["network-online.target"];
    after = ["network-online.target"];
    path = [pkgs.ffmpeg];
    environment.PORT = "8298";
    serviceConfig = {
      ExecStart = "${pkgs.python3}/bin/python3 ${./ccc-tv.py}";
      DynamicUser = true;
      SupplementaryGroups = ["render"];
      StateDirectory = "ccc-tv";
      Restart = "on-failure";
      RestartSec = 10;
      CPUWeight = 20;
      IOWeight = 20;
    };
  };
}
