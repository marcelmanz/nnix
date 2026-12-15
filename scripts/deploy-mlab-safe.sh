#!/usr/bin/env bash

# Activates the new mlab config without making it the boot default, and rolls
# back on its own unless mlab still reaches the internet afterwards.

set -euo pipefail

grace_seconds="${GRACE_SECONDS:-300}"
rollback_unit=mlab-deploy-rollback

if ssh -q -o ConnectTimeout=5 root@mlab-local exit 2>/dev/null; then
	host=root@mlab-local
elif ssh -q -o ConnectTimeout=5 root@mlab exit 2>/dev/null; then
	host=root@mlab
else
	echo "Neither local nor remote mlab server is reachable" >&2
	exit 1
fi

previous=$(ssh "$host" readlink -f /run/current-system)
ssh "$host" "systemctl stop $rollback_unit.timer 2>/dev/null || true"
ssh "$host" "systemd-run --quiet --unit=$rollback_unit --on-active=${grace_seconds}s $previous/bin/switch-to-configuration test"
echo "rollback to $previous in ${grace_seconds}s unless this script cancels it"

# A unit that fails to start must not skip the connectivity check below.
nixos-rebuild test --flake .#mlab --target-host "$host" || echo "activation reported failed units, checking connectivity anyway"

for attempt in 1 2 3 4 5 6; do
	if ssh -o ConnectTimeout=10 "$host" ping -c2 -W3 1.1.1.1 >/dev/null 2>&1; then
		ssh "$host" "systemctl stop $rollback_unit.timer"
		nixos-rebuild switch --flake .#mlab --target-host "$host"
		echo "deployed, rollback cancelled"
		exit 0
	fi
	echo "mlab does not answer yet (attempt $attempt/6)"
	sleep 10
done

echo "mlab lost its connection, it rolls itself back within ${grace_seconds}s" >&2
exit 1
