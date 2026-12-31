{
  config,
  lib,
  pkgs,
  ...
}: let
  namespace = "adult-swim";
  interface = "adult-swim";

  close-tunnel = pkgs.writeShellApplication {
    name = "adult-swim-close-tunnel";
    runtimeInputs = [pkgs.iproute2];
    text = ''
      ip netns del ${namespace} 2>/dev/null || true
      ip link del ${interface} 2>/dev/null || true
    '';
  };

  adult-swim = pkgs.writeShellApplication {
    name = "adult-swim";
    runtimeInputs = with pkgs; [coreutils curl gawk iproute2 jq util-linux wireguard-tools];
    text = ''
      fail() {
        echo "adult-swim: $1" >&2
        sleep 10
        exit 1
      }

      ${lib.getExe close-tunnel}

      token=$(curl -s -m 15 --location https://www.privateinternetaccess.com/api/client/v2/token \
        --form-string "username=$(cat ${config.sops.secrets."pia_user".path})" \
        --form-string "password=$(cat ${config.sops.secrets."pia_pass".path})" \
        | jq -er .token) || fail "PIA login failed"
      server=$(curl -s -m 15 https://serverlist.piaservers.net/vpninfo/servers/v6 | awk 'NR==1' \
        | jq -er '.regions[] | select(.id == "us-streaming") | .servers.wg[0] | "\(.cn) \(.ip)"') \
        || fail "no PIA US streaming server"
      read -r host ip <<< "$server"

      privateKey=$(wg genkey)
      peer=$(curl -s -m 15 -G \
        --connect-to "$host::$ip:" \
        --cacert ${./pia-ca.crt} \
        --data-urlencode "pt=$token" \
        --data-urlencode "pubkey=$(wg pubkey <<< "$privateKey")" \
        "https://$host:1337/addKey") || fail "could not reach $host"
      [ "$(jq -r .status <<< "$peer")" = OK ] || fail "$host rejected the key"

      ip netns add ${namespace}
      # Created outside the namespace so the encrypted packets use the host's uplink.
      ip link add ${interface} type wireguard
      wg set ${interface} private-key <(echo "$privateKey") \
        peer "$(jq -r .server_key <<< "$peer")" \
        endpoint "$ip:$(jq -r .server_port <<< "$peer")" \
        allowed-ips 0.0.0.0/0 persistent-keepalive 25
      ip link set ${interface} netns ${namespace}
      ip -n ${namespace} addr add "$(jq -r .peer_ip <<< "$peer")/32" dev ${interface}
      ip -n ${namespace} link set ${interface} mtu 1420 up
      ip -n ${namespace} route add default dev ${interface}

      exec nsenter --net=/run/netns/${namespace} \
        setpriv --reuid=nobody --regid=nogroup --clear-groups --no-new-privs \
        ${pkgs.python3}/bin/python3 ${./adult-swim.py}
    '';
  };
in {
  systemd.sockets.adult-swim = {
    wantedBy = ["sockets.target"];
    listenStreams = ["127.0.0.1:8299"];
  };
  systemd.services.adult-swim = {
    description = "Relay Adult Swim's US-only streams to Jellyfin through PIA";
    wants = ["network-online.target"];
    after = ["network-online.target"];
    startLimitIntervalSec = 0;
    serviceConfig = {
      ExecStart = lib.getExe adult-swim;
      ExecStopPost = lib.getExe close-tunnel;
      BindReadOnlyPaths = ["${pkgs.writeText "adult-swim-resolv.conf" "nameserver 1.1.1.1\n"}:/etc/resolv.conf"];
      InaccessiblePaths = ["-/run/nscd"];
    };
  };
}
