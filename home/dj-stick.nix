{
  pkgs,
  config,
  ...
}: let
  overlay = config.lib.nixGL.wrap pkgs.quickshell;
  djStick = pkgs.writeShellApplication {
    name = "dj-stick";
    runtimeInputs = with pkgs; [
      coreutils
      curl
      gnused
      jq
      libnotify
      openssh
      rsync
      systemd
      udisks
      util-linux
    ];
    text = ''
      usage="usage: dj-stick [--yes] [--format] <partition or disk, e.g. sdb1>"
      ask=1
      format=0
      while [ "''${1:-}" = "--yes" ] || [ "''${1:-}" = "--format" ]; do
        case "$1" in
          --yes) ask=0 ;;
          --format) format=1 ;;
        esac
        shift
      done
      partition="''${1:?$usage}"
      device="/dev/''${partition#/dev/}"
      library="''${DJ_LIBRARY:-$HOME/Music/dj}"
      rekordbox="''${DJ_REKORDBOX:-$HOME/Music/dj-rekordbox}"
      syncthingConfig="''${XDG_STATE_HOME:-$HOME/.local/state}/syncthing/config.xml"
      notifyId=0
      stickStatusFd=""
      currentStep=check
      runtimeDir="''${XDG_RUNTIME_DIR:-/tmp}/dj-stick"
      localStatus="$runtimeDir/state.json"
      answerFile="$runtimeDir/answer"
      overlayConfig="$HOME/.config/quickshell/dj-stick"

      show() {
        local urgency=$1 title=$2 body=$3
        shift 3
        notifyId=$(notify-send --app-name="DJ stick" --icon=drive-removable-media \
          --urgency="$urgency" --print-id --replace-id="$notifyId" "$@" "$title" "$body")
      }

      publish() {
        local state=$1 percent=$2 detail=$3 mlabState=$1
        case "$state" in
          formatting) mlabState=checking ;;
          confirm) mlabState="" ;;
        esac
        if [ -n "$stickStatusFd" ] && [ -n "$mlabState" ]; then
          jq -nc --arg state "$mlabState" --argjson percent "$percent" --arg detail "$detail" \
            '{state: $state, percent: $percent, detail: $detail, updated: now}' \
            1>&"$stickStatusFd" 2>/dev/null || true
        fi
        jq -nc --arg state "$state" --argjson percent "$percent" --arg detail "$detail" \
          --arg step "$currentStep" --argjson withFormat "$format" '
          {check: "Check", format: "Format", copy: "Copy", flush: "Flush"} as $labels
          | ["check", (if $withFormat == 1 then "format" else empty end), "copy", "flush"] as $ids
          | ($ids | index($step)) as $at
          | {state: $state, percent: $percent, detail: $detail, step: $step, updated: now,
            steps: [$ids | to_entries[] | .key as $i | {id: .value, label: $labels[.value],
              status: (if $state == "ready" or $i < $at then "done"
                elif $i == $at then (if $state == "failed" then "failed" else "active" end)
                else "pending" end)}]}' \
          >"$localStatus.tmp" 2>/dev/null && mv "$localStatus.tmp" "$localStatus" || true
      }

      diskOf() {
        local parent
        parent=$(lsblk -no PKNAME "$device" | head -n1)
        echo "''${parent:-''${device#/dev/}}"
      }

      confirmErase() {
        local disk=$1 model size started=$SECONDS
        model=$(lsblk -dno MODEL "/dev/$disk" | sed 's/ *$//')
        size=$(lsblk -dno SIZE "/dev/$disk")
        currentStep=format
        rm -f "$answerFile"
        publish confirm 0 "Erase $model ($size, /dev/$disk)? Everything on it is deleted, then the DJ library is copied."
        while [ ! -s "$answerFile" ]; do
          ((SECONDS - started < 300)) || return 1
          sleep 0.3
        done
        [ "$(cat "$answerFile")" = yes ]
      }

      eraseStick() {
        local disk=$1 node created newPath
        [ "$(lsblk -dno TRAN "/dev/$disk")" = usb ] ||
          fail "/dev/$disk is not a USB drive, refusing to format it."
        currentStep=format
        publish formatting 0 "Erasing /dev/$disk"
        show normal "Formatting the stick" "Erasing /dev/$disk" --expire-time=0
        for node in $(lsblk -lnpo NAME "/dev/$disk"); do
          udisksctl unmount --block-device "$node" --no-user-interaction >/dev/null 2>&1 || true
        done
        busctl --system call org.freedesktop.UDisks2 "/org/freedesktop/UDisks2/block_devices/$disk" \
          org.freedesktop.UDisks2.Block Format 'sa{sv}' dos 0 >/dev/null ||
          fail "Could not create the partition table on /dev/$disk."
        publish formatting 50 "Creating the FAT32 partition"
        created=$(busctl --system call org.freedesktop.UDisks2 "/org/freedesktop/UDisks2/block_devices/$disk" \
          org.freedesktop.UDisks2.PartitionTable CreatePartitionAndFormat 'ttssa{sv}sa{sv}' \
          0 0 0x0c "" 0 vfat 1 label s FIESTA) ||
          fail "Could not create the FAT32 partition on /dev/$disk."
        newPath=$(sed -n 's/^o "\(.*\)"$/\1/p' <<<"$created")
        device="/dev/''${newPath##*/}"
        udevadm settle --timeout=15 || true
        [ -b "$device" ] || fail "The new partition $device did not appear."
      }

      fail() {
        publish failed 0 "$1"
        show critical "Stick not updated" "$1" --expire-time=0
        exit 1
      }

      reportProgress() {
        local line percent rate eta lastUpdate=0
        while IFS= read -r -d $'\r' line || [ -n "$line" ]; do
          read -r _ percent rate eta _ <<<"$line" || true
          percent=''${percent%\%}
          [[ $percent =~ ^[0-9]+$ ]] || continue
          if ((SECONDS - lastUpdate >= 2)); then
            lastUpdate=$SECONDS
            show normal "Copying DJ library" "$percent % at $rate, $eta left" \
              --expire-time=0 --hint="int:value:$percent"
            publish copying "$percent" "$percent % at $rate, $eta left"
          fi
        done
      }

      [ -b "$device" ] || fail "$device is not a block device."

      mkdir -p "$runtimeDir"
      exec {lockFd}>"$runtimeDir/lock"
      flock -n "$lockFd" || {
        echo "dj-stick is already running." >&2
        exit 0
      }
      rm -f "$localStatus" "$answerFile"
      if [ -d "$overlayConfig" ]; then
        publish checking 0 "Checking the export and Syncthing"
        ${overlay}/bin/qs -p "$overlayConfig" --no-duplicate --daemonize >/dev/null 2>&1 || true
      fi

      trap "" PIPE
      exec {stickStatusFd}> >(ssh -o BatchMode=yes -o ConnectTimeout=5 mlab \
        'mkdir -p /run/dj-stick && while IFS= read -r line; do
          printf "%s\n" "$line" >/run/dj-stick/status.json.tmp &&
            mv /run/dj-stick/status.json.tmp /run/dj-stick/status.json
        done' >/dev/null 2>&1 || true)
      publish checking 0 "Checking the export and Syncthing"

      [ -f "$rekordbox/rekordbox/exportLibrary.db" ] ||
        fail "There is no Rekordbox export in $rekordbox yet."

      exportState=$(ssh -o BatchMode=yes -o ConnectTimeout=5 mlab \
        systemctl is-active dj-rekordbox.service 2>/dev/null || true)
      case "$exportState" in
        active | activating | reloading | deactivating)
          fail "An export is running on mlab. Try again when djexport.marcel.cool says Ready to copy."
          ;;
      esac

      apiKey=$(sed -n 's:.*<apikey>\(.*\)</apikey>.*:\1:p' "$syncthingConfig")
      for folder in dj-library dj-rekordbox; do
        folderStatus=$(curl -fsS -H "X-API-Key: $apiKey" \
          "http://127.0.0.1:8384/rest/db/status?folder=$folder") ||
          fail "Can't get the $folder folder from Syncthing on this laptop."
        folderState=$(jq -r .state <<<"$folderStatus")
        itemsLeft=$(jq -r .needTotalItems <<<"$folderStatus")
        if [ "$folderState" != idle ] || [ "$itemsLeft" != 0 ]; then
          fail "Syncthing is still receiving $folder ($itemsLeft items left). Try again when djexport.marcel.cool says Ready to copy."
        fi
      done

      diskName=$(diskOf)
      if [ "$format" = 1 ]; then
        if [ "$ask" = 1 ] && ! confirmErase "$diskName"; then
          rm -f "$localStatus"
          exit 0
        fi
        eraseStick "$diskName"
      fi

      stickProblem=""
      mountPoint=$(findmnt -nro TARGET --source "$device" | head -n1 || true)
      if [ -z "$mountPoint" ]; then
        udisksctl mount --block-device "$device" --no-user-interaction >/dev/null 2>&1 || true
        mountPoint=$(findmnt -nro TARGET --source "$device" | head -n1 || true)
      fi
      fsType=$(findmnt -nro FSTYPE --source "$device" | head -n1 || true)
      if [ -z "$mountPoint" ]; then
        stickProblem="The stick can't be mounted"
      elif [ "$fsType" != vfat ]; then
        stickProblem="The stick is $fsType, CDJs need FAT32"
      fi
      if [ "$format" = 1 ] && [ -n "$stickProblem" ]; then
        fail "$stickProblem after formatting."
      fi

      staging=$(mktemp -d)
      ln -s "$library" "$staging/dj"
      ln -s "$rekordbox" "$staging/PIONEER"
      needed=$(du -scb --exclude=.stfolder --exclude=.stversions "$library" "$rekordbox" |
        tail -n1 | cut -f1)

      if [ "$format" = 0 ]; then
        if [ -z "$stickProblem" ]; then
          pending=$(rsync -rtLn -O --modify-window=2 --delete-before --itemize-changes --stats \
            --filter='P /*' --exclude=.stfolder --exclude=.stversions \
            "$staging/" "$mountPoint/" 2>&1) ||
            fail "Could not compare the stick with the library: $(tail -n3 <<<"$pending")"
          addedFiles=$(grep -c '^>f+++' <<<"$pending" || true)
          changedFiles=$(($(grep -c '^>f' <<<"$pending" || true) - addedFiles))
          removedFiles=$(grep -c '^\*deleting' <<<"$pending" || true)
          transferBytes=$(sed -n 's/^Total transferred file size: \([0-9,]*\) bytes.*/\1/p' <<<"$pending" | tr -d ,)
          if ((addedFiles + changedFiles + removedFiles == 0)); then
            publish ready 100 "FIESTA stick already in sync"
            show normal "FIESTA stick already in sync" "Nothing to copy. Safe to unplug." --expire-time=0
            udisksctl unmount --block-device "$device" --no-user-interaction >/dev/null 2>&1 || true
            trap 'exit 0' TERM INT
            udisksctl power-off --block-device "/dev/$diskName" --no-user-interaction >/dev/null 2>&1 || true
            exit 0
          fi
        fi

        if [ "$ask" = 1 ]; then
          actions=()
          if [ -z "$stickProblem" ]; then
            title="FIESTA stick is out of date"
            body="Add $addedFiles new and update $changedFiles files ($(numfmt --to=iec "''${transferBytes:-0}")), remove $removedFiles from /dj and /PIONEER. Format and copy erases the whole stick first and copies the library ($(numfmt --to=iec "$needed"))."
            actions+=(--action=copy="Copy changes")
          else
            title="FIESTA stick can't be used as it is"
            body="$stickProblem. Format and copy erases the whole stick as FAT32 and copies the library ($(numfmt --to=iec "$needed"))."
          fi
          choice=$(notify-send --app-name="DJ stick" --icon=drive-removable-media \
            --expire-time=0 --wait "''${actions[@]}" \
            --action=format="Format and copy" --action=skip="Leave it" "$title" "$body" || true)
          case "$choice" in
            copy) ;;
            format)
              format=1
              if ! confirmErase "$diskName"; then
                rm -f "$localStatus"
                exit 0
              fi
              exec {lockFd}>&-
              exec systemd-run --user --quiet --collect --unit=dj-stick-format \
                "$0" --yes --format "$diskName"
              ;;
            *) exit 0 ;;
          esac
        fi
        [ -z "$stickProblem" ] ||
          fail "$stickProblem. Run it again with --format to erase and copy."
      fi

      replaced=$(du -scb "$mountPoint/dj" "$mountPoint/PIONEER" 2>/dev/null | tail -n1 | cut -f1 || true)
      available=$(($(df --output=avail -B1 "$mountPoint" | tail -n1 | tr -d ' ') + ''${replaced:-0}))
      if ((needed + 64 * 1024 * 1024 > available)); then
        fail "The library needs $(numfmt --to=iec "$needed"), the stick has $(numfmt --to=iec "$available") for it."
      fi

      trap 'fail "The copy stopped before it finished. Plug the stick in again to retry."' TERM INT

      currentStep=copy
      show normal "Copying DJ library" "Starting" --expire-time=0 --hint=int:value:0
      publish copying 0 "Starting"
      errors=$(mktemp)
      if rsync -rtL --modify-window=2 --delete-before --info=progress2 --no-inc-recursive \
        --filter='P /*' --exclude=.stfolder --exclude=.stversions \
        "$staging/" "$mountPoint/" 2>"$errors" | reportProgress; then
        rsyncStatus=0
      else
        rsyncStatus=''${PIPESTATUS[0]}
      fi
      if [ "$rsyncStatus" != 0 ]; then
        fail "rsync failed ($rsyncStatus): $(tail -n3 "$errors")"
      fi

      show normal "Copying DJ library" "Writing the last data to the stick" \
        --expire-time=0 --hint=int:value:100
      currentStep=flush
      publish syncing 100 "Writing the last data to the stick"
      sync -f "$mountPoint"
      udisksctl unmount --block-device "$device" --no-user-interaction >/dev/null ||
        fail "Copied, but could not unmount $device. Eject it before unplugging."
      trap 'exit 0' TERM INT
      show normal "Stick ready" \
        "Copied $(numfmt --to=iec "$needed") to /dj and /PIONEER. Safe to unplug." --expire-time=0
      publish ready 100 "Copied $(numfmt --to=iec "$needed") to /dj and /PIONEER."
      udisksctl power-off --block-device "/dev/$diskName" --no-user-interaction >/dev/null 2>&1 || true
    '';
  };
in {
  home.packages = [djStick];

  systemd.user.services."dj-stick@" = {
    Unit = {
      Description = "Offer to copy the DJ library to the CDJ stick on %I";
      BindsTo = ["dev-%i.device"];
      After = ["dev-%i.device" "graphical-session.target"];
    };
    Service = {
      Type = "exec";
      ExecStart = "${djStick}/bin/dj-stick %I";
    };
  };
}
