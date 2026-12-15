{pkgs, ...}: let
  primaryInterface = "enp1s0";
  tetherMetric = 1024;
  failoverMetric = 50;
  probeTargets = ["1.1.1.1" "9.9.9.9" "8.8.8.8"];

  uplinkFailover = pkgs.writeShellApplication {
    name = "uplink-failover";
    runtimeInputs = [pkgs.iproute2 pkgs.iputils pkgs.gawk pkgs.coreutils pkgs.gnugrep];
    text = ''
      fails=0
      oks=0

      primary_reachable() {
        for target in ${toString probeTargets}; do
          if ping -c1 -W2 -I ${primaryInterface} "$target" >/dev/null 2>&1; then
            return 0
          fi
        done
        return 1
      }

      backup_active() {
        ip -4 route show default metric ${toString failoverMetric} | grep -q .
      }

      activate_backup() {
        local route
        route=$(ip -4 route show default proto dhcp | awk '$1 == "default" && $2 == "via" {print $3, $5; exit}')
        if [ -z "$route" ]; then
          echo "primary uplink is down and no tether route is available"
          return 0
        fi
        read -r gateway device <<<"$route"
        ip route replace default via "$gateway" dev "$device" metric ${toString failoverMetric}
        echo "primary uplink is down, default route moved to $device via $gateway"
      }

      deactivate_backup() {
        ip route del default metric ${toString failoverMetric} 2>/dev/null || true
      }

      trap deactivate_backup EXIT

      while true; do
        if primary_reachable; then
          fails=0
          oks=$((oks + 1))
        else
          oks=0
          fails=$((fails + 1))
        fi
        if [ "$fails" -ge 3 ] && ! backup_active; then
          activate_backup
        elif [ "$oks" -ge 6 ] && backup_active; then
          deactivate_backup
          echo "primary uplink is back, default route restored"
        fi
        sleep 10
      done
    '';
  };
in {
  # A phone tethered over USB. Its default route loses to the cable's until
  # uplink-failover sees the cable's uplink die. Inbound connections do not
  # work over the phone's carrier NAT, only outbound ones.
  systemd.network.networks."50-tether" = {
    matchConfig = {
      Type = "ether";
      Driver = "rndis_host cdc_ether cdc_ncm ipheth";
    };
    networkConfig = {
      DHCP = "ipv4";
      LLDP = false;
      IPv6AcceptRA = false;
    };
    dhcpV4Config = {
      RouteMetric = tetherMetric;
      UseDNS = false;
      UseNTP = false;
    };
    linkConfig.RequiredForOnline = "no";
  };

  systemd.services.uplink-failover = {
    description = "Route the default through the tether while the cable has no uplink";
    wantedBy = ["multi-user.target"];
    after = ["systemd-networkd.service"];
    serviceConfig = {
      ExecStart = "${uplinkFailover}/bin/uplink-failover";
      Restart = "always";
      RestartSec = 5;
      DynamicUser = true;
      AmbientCapabilities = ["CAP_NET_ADMIN" "CAP_NET_RAW"];
      CapabilityBoundingSet = ["CAP_NET_ADMIN" "CAP_NET_RAW"];
      ProtectSystem = "strict";
      ProtectHome = true;
      PrivateTmp = true;
      NoNewPrivileges = true;
      RestrictAddressFamilies = ["AF_INET" "AF_INET6" "AF_NETLINK"];
    };
  };
}
