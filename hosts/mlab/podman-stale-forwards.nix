{
  config,
  lib,
  pkgs,
  ...
}: let
  dropStaleForwards = pkgs.writeShellApplication {
    name = "drop-stale-podman-forwards";
    runtimeInputs = [pkgs.nftables pkgs.jq];
    text = ''
      ruleset=$(nft -j -a list table inet netavark 2>/dev/null) || exit 0

      for published in "$@"; do
        jq -r --arg published "$published" '
          .nftables[].rule
          | select(. != null and any(.expr[]; has("dnat")))
          | select(any(.expr[].match | select(. != null);
              .left.payload.field? == "dport"
              and "\(.right)/\(.left.payload.protocol)" == $published))
          | "\(.chain) \(.handle)"
        ' <<<"$ruleset" | while read -r chain handle; do
          echo "dropping stale forward for $published"
          nft delete rule inet netavark "$chain" handle "$handle"
        done
      done
    '';
  };

  hostPort = published: let
    mapping = lib.splitString "/" published;
    protocol =
      if lib.length mapping > 1
      then lib.last mapping
      else "tcp";
    addressParts = lib.splitString ":" (lib.head mapping);
  in "${lib.elemAt addressParts (lib.length addressParts - 2)}/${protocol}";

  publishingContainers = lib.filterAttrs (_: container: container.ports != []) config.virtualisation.oci-containers.containers;
in {
  systemd.services =
    lib.mapAttrs' (_: container:
      lib.nameValuePair container.serviceName {
        serviceConfig.ExecStartPre = ["-${lib.getExe dropStaleForwards} ${lib.escapeShellArgs (map hostPort container.ports)}"];
      })
    publishingContainers;
}
