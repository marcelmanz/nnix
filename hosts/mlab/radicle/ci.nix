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

  reportsUrl = "https://git.marcel.cool/ci";

  commentOnPatches = pkgs.writeShellApplication {
    name = "radicle-ci-comment";
    runtimeInputs = [pkgs.coreutils pkgs.gnugrep pkgs.jq pkgs.radicle-node];
    text = ''
      seen=${stateDir}/comments
      mkdir -p "$seen"

      home=$(mktemp -d -p "$RUNTIME_DIRECTORY")
      mkdir "$home/keys"
      install -m 600 "$CREDENTIALS_DIRECTORY/node-key" "$home/keys/radicle"
      cp ${config.services.radicle.publicKey} "$home/keys/radicle.pub"
      cp ${config.services.radicle.configFile} "$home/config.json"
      ln -s ${radHome}/storage "$home/storage"
      ln -s ${radHome}/cobs "$home/cobs"
      ln -s ${radHome}/node "$home/node"
      export RAD_HOME=$home RAD_PASSPHRASE=

      runs=$(${lib.getExe' pkgs.radicle-ci-broker "cibtool"} --db ${stateDir}/ci-broker.db run list --json)

      jq -c '
        map(select(.whence.Patch != null))
        | sort_by(.timestamp)
        | group_by(.whence.Patch.revision.id)
        | map(last)
        | .[]
        | {
            repo: .repo_id,
            revision: .whence.Patch.revision.id,
            commit: (.whence.Patch.commit[0:7]),
            url: .adapter_info_url,
            status: (
              if .state == "running" then "running"
              elif ((.result | tostring) | test("fail|error"; "i")) then "failed"
              elif ((.result | tostring) | test("succe"; "i")) then "passed"
              else (.state | tostring)
              end
            )
          }
      ' <<<"$runs" | while read -r run; do
        revision=$(jq -r .revision <<<"$run")
        status=$(jq -r .status <<<"$run")
        state_file=$seen/$revision

        if [ -f "$state_file" ] && [ "$(cut -d' ' -f1 "$state_file")" = "$status" ]; then
          continue
        fi

        repo=$(jq -r .repo <<<"$run")
        commit=$(jq -r .commit <<<"$run")
        link=$(jq -r .url <<<"$run")
        if [ "$status" = running ]; then
          link=${reportsUrl}/''${repo#rad:}.html
        fi
        # The explorer routes same-origin https links client-side; http forces a real page load.
        link=''${link/#https:\/\//http:\/\/}
        message="CI $status on $commit: $link"

        if [ -f "$state_file" ]; then
          comment=$(cut -d' ' -f2 "$state_file")
          rad patch comment "$revision" --repo "$repo" --edit "$comment" -m "$message" >/dev/null
        else
          output=$(rad patch comment "$revision" --repo "$repo" -m "$message")
          comment=$(grep -oE '\b[0-9a-f]{7}\b' <<<"$output" | head -1)
        fi
        echo "$status $comment" >"$state_file"
      done
    '';
  };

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
    iproute2
    nix
    openssh
    util-linux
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

  systemd.services.radicle-ci-comment = {
    description = "Comment Radicle CI results on patches";
    after = ["radicle-node.service"];
    wants = ["radicle-node.service"];
    serviceConfig = {
      Type = "oneshot";
      User = "radicle";
      Group = "radicle";
      ExecStart = lib.getExe commentOnPatches;
      LoadCredential = "node-key:${config.sops.secrets.radicle_node_key.path}";
      RuntimeDirectory = "radicle-ci-comment";
      RuntimeDirectoryMode = "0700";
      StateDirectory = "radicle-ci";
      ReadWritePaths = ["${radHome}/storage" "${radHome}/cobs"];
      ProtectSystem = "strict";
      ProtectHome = true;
      PrivateTmp = true;
      NoNewPrivileges = true;
    };
  };

  systemd.timers.radicle-ci-comment = {
    wantedBy = ["timers.target"];
    timerConfig = {
      OnBootSec = "2min";
      OnUnitActiveSec = "30s";
    };
  };

  systemd.tmpfiles.rules = [
    "d ${stateDir}/home 0700 radicle radicle -"
    "d ${stateDir}/reports 0755 radicle radicle -"
    "d ${stateDir}/reports/runs 0755 radicle radicle -"
  ];
}
