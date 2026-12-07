{
  config,
  lib,
  pkgs,
  ...
}: let
  stateDir = "/var/lib/radicle-ci";
  radHome = config.systemd.services.radicle-node.environment.RAD_HOME;

  ciRepository = "rad:z4Z6nPHxsUqNaf4M4RhbMrrhRmvEE";
  ciNodes = ["z6MkjaayU3LXnyyeA2LQ5BnNN98bECs1BcQMSszTEPL59y18"];

  brokerConfig = pkgs.writeText "ci-broker.yaml" ''
    db: ${stateDir}/ci-broker.db
    report_dir: ${stateDir}/reports
    queue_len_interval: 1min
    update_job_cobs: false
    adapters:
      native:
        command: ${lib.getExe pkgs.radicle-native-ci}
        env:
          RADICLE_NATIVE_CI: ${nativeConfig}
          PATH: ${lib.makeBinPath runnerPackages}
          HOME: ${stateDir}/home
        sensitive_env: {}
    triggers:
      - adapter: native
        filters:
          - !And
            - !Repository "${ciRepository}"
            - !HasFile ".radicle/native.yaml"
            - !AnyOf
              ${lib.concatMapStringsSep "\n          " (nid: "- !Node ${nid}") ciNodes}
            - !Or
              - !PatchCreated
              - !PatchUpdated
  '';

  nativeConfig = pkgs.writeText "native-ci.yaml" ''
    state: ${stateDir}/reports/runs
    base_url: https://git.marcel.cool/ci/runs
    log: ${stateDir}/native-ci.log
  '';

  runnerPackages = with pkgs; [
    bash
    coreutils
    findutils
    gawk
    gitMinimal
    gnugrep
    gnused
    gnutar
    gzip
    nix
    openssh
    xz
  ];
in {
  systemd.services.radicle-ci = {
    description = "Radicle CI broker";
    after = ["radicle-node.service" "network-online.target"];
    wants = ["radicle-node.service" "network-online.target"];
    wantedBy = ["multi-user.target"];
    path = runnerPackages;
    environment = {
      RAD_HOME = radHome;
      HOME = "${stateDir}/home";
      RUST_LOG = "info";
    };
    serviceConfig = {
      ExecStart = "${lib.getExe' pkgs.radicle-ci-broker "cib"} --config ${brokerConfig} process-events";
      User = "radicle";
      Group = "radicle";
      Restart = "on-failure";
      RestartSec = "30s";
      StateDirectory = "radicle-ci";
      BindReadOnlyPaths = [
        "${config.services.radicle.configFile}:${radHome}/config.json"
        "${config.services.radicle.publicKey}:${radHome}/keys/radicle.pub"
      ];
      ProtectSystem = "strict";
      ProtectHome = true;
      PrivateTmp = true;
      NoNewPrivileges = true;
      ReadOnlyPaths = ["${radHome}/storage" "${radHome}/cobs" "${radHome}/node"];
      MemoryMax = "8G";
      TasksMax = 2048;
      CPUQuota = "800%";
      TimeoutStopSec = "30s";
    };
  };

  systemd.tmpfiles.rules = [
    "d ${stateDir}/home 0700 radicle radicle -"
    "d ${stateDir}/reports 0755 radicle radicle -"
    "d ${stateDir}/reports/runs 0755 radicle radicle -"
  ];
}
