{config, ...}: let
  synapsePort = 8088;
  tailnetHttpsPort = 8443;
  tailscale = config.services.tailscale.package;
in {
  # Reaches Synapse while mlab only has the USB tether, which accepts no inbound connections.
  # One-time login on mlab: tailscale up --accept-dns=false
  services.tailscale = {
    enable = true;
    extraSetFlags = ["--accept-dns=false"];
  };

  # Tailscale terminates TLS with its own cert for mlab's ts.net name, so the clients
  # use https://<mlab's ts.net name>:${toString tailnetHttpsPort} as their homeserver.
  systemd.services.tailscale-serve-synapse = {
    description = "Publish Synapse on the tailnet over https";
    wantedBy = ["multi-user.target"];
    after = ["tailscaled.service"];
    wants = ["tailscaled.service"];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      # Fails until the first login, then succeeds on a retry.
      Restart = "on-failure";
      RestartSec = 30;
      ExecStart = "${tailscale}/bin/tailscale serve --bg --https=${toString tailnetHttpsPort} http://127.0.0.1:${toString synapsePort}";
      ExecStop = "${tailscale}/bin/tailscale serve --https=${toString tailnetHttpsPort} off";
    };
  };
}
