{
  config,
  lib,
  pkgs,
  ...
}: let
  # Radicle repo ID without `rad:` -> Codeberg repo that has the mirror's deploy key.
  mirrors = {
    z4Z6nPHxsUqNaf4M4RhbMrrhRmvEE = "ssh://git@codeberg.org/marcelmanz/prq.git";
    z39znYAkBEASv5SXaMGoFXFTYZwhn = "ssh://git@codeberg.org/marcelmanz/projectw.git";
  };
  storage = rid: "/var/lib/radicle/storage/${rid}";
in {
  sops.secrets.radicle_codeberg_mirror_key = {};

  programs.ssh.knownHosts."codeberg.org".publicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIIVIC02vnjFyL+I4RHfvIGNtOgJMe769VTF1VR4EB3ZB";

  systemd.services.radicle-codeberg-mirror = {
    description = "Push canonical Radicle refs to Codeberg";
    wants = ["network-online.target"];
    after = ["network-online.target"];
    path = [pkgs.openssh];
    environment.GIT_SSH_COMMAND = "ssh -i %d/codeberg-key -o IdentitiesOnly=yes";
    serviceConfig = {
      Type = "oneshot";
      User = "radicle";
      Group = "radicle";
      LoadCredential = "codeberg-key:${config.sops.secrets.radicle_codeberg_mirror_key.path}";
      ExecStart =
        lib.mapAttrsToList (
          rid: url: "${lib.getExe pkgs.gitMinimal} -C ${storage rid} push --atomic --quiet --force ${url} refs/heads/*:refs/heads/* refs/tags/*:refs/tags/*"
        )
        mirrors;
      ProtectSystem = "strict";
      ProtectHome = true;
      PrivateTmp = true;
      NoNewPrivileges = true;
    };
  };

  systemd.paths.radicle-codeberg-mirror = {
    wantedBy = ["paths.target"];
    pathConfig.PathChanged = lib.concatMap (rid: ["${storage rid}/refs/heads" "${storage rid}/refs/tags"]) (lib.attrNames mirrors);
  };

  systemd.timers.radicle-codeberg-mirror = {
    wantedBy = ["timers.target"];
    timerConfig.OnCalendar = "*:0/15";
  };
}
