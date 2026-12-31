{services, ...}: {
  services.ersatztv = {
    enable = true;
    environment.ETV_UI_PORT = services.ersatztv.port;
  };
  systemd.services.ersatztv.serviceConfig = {
    SupplementaryGroups = ["media" "render"];
    CPUWeight = 20;
    IOWeight = 20;
  };
}
