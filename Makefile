.PHONY: format nixos nixos-nixbuild prepare-dev mlab mlab-safe mlab-gc nixos-nixbuild-mlab droid hm news sops android-mirror whatsapp-register whatsapp-update azuracast-connect azuracast-report azuracast-clear-chat purge-offtiktok purge-watched radicle-app

lint: 
	@nix run .#ruff -- check --fix

format:
	@nix run .#ruff -- format
	@nix run .#oxfmt -- .
	alejandra .

nixos:
	sudo nixos-rebuild switch --flake .#nixos

hm:
	home-manager switch --flake .#work

news:
	@if [ -f /etc/NIXOS ]; then \
		echo "On NixOS news shows during 'make nixos'."; \
	else \
		home-manager news --flake .#work; \
	fi

nixos-nixbuild:
	sudo nixos-rebuild switch --flake .#nixos \
		--option builders "@/tmp/nixbuild-machines" \
		--option builders-use-substitutes true \
		--option max-jobs 0

prepare-dev:
	nix flake update nvim dots

mlab: prepare-dev
	@if ssh -q -o ConnectTimeout=5 root@mlab-local exit 2>/dev/null; then \
		nixos-rebuild switch  --flake .#mlab --target-host root@mlab-local; \
	else \
		nixos-rebuild switch  --flake .#mlab --target-host root@mlab; \
	fi
	@# pin the mlab closure as a local GC root. 
	@# reuses the toplevel just built above (instant), just adds the root.
	@mkdir -p $(HOME)/.cache/nix-roots
	@nix build .#nixosConfigurations.mlab.config.system.build.toplevel --out-link $(HOME)/.cache/nix-roots/mlab

mlab-safe: prepare-dev
	scripts/deploy-mlab-safe.sh

mlab-gc:
	@host=root@mlab-local; \
	ssh -q -o ConnectTimeout=5 $$host exit 2>/dev/null || host=root@mlab; \
	ssh $$host nix-collect-garbage -d

purge-offtiktok:
	@host=root@mlab-local; \
	ssh -n -q -o ConnectTimeout=5 $$host exit 2>/dev/null || host=root@mlab; \
	db=/var/lib/offtiktokapi/offtiktok.db; \
	selected=$$(ssh -n $$host "sqlite3 $$db \"SELECT p.tiktokId, p.type, '@' || a.handle, replace(replace(coalesce(trim(p.postDescription), ''), char(10), ' '), '|', '/') FROM Post p JOIN Author a ON a.id = p.authorId ORDER BY p.createdAt DESC;\"" \
		| fzf --multi --delimiter='|' --prompt='purge (tab selects)> ' --header='tiktokId | type | author | description'); \
	[ -n "$$selected" ] || { echo "nothing selected"; exit 0; }; \
	echo "$$selected" | cut -c1-120; \
	printf 'Delete these %s post(s) from mlab? [y/N] ' "$$(echo "$$selected" | wc -l)"; \
	read answer; \
	[ "$$answer" = y ] || { echo "aborted"; exit 0; }; \
	ids=$$(echo "$$selected" | cut -d'|' -f1 | grep -E '^[0-9]+$$' | tr '\n' ' '); \
	ssh -n $$host "cd /var/lib/offtiktokapi/public && for id in $$ids; do \
		rm -f videos/\$$id.mp4 thumbnails/\$$id.jpg audio/\$$id.mp4; rm -rf images/\$$id; \
		runuser -u offtiktokapi -- sqlite3 $$db \"PRAGMA foreign_keys = ON; DELETE FROM Video WHERE postId IN (SELECT id FROM Post WHERE tiktokId = '\$$id'); DELETE FROM Carousel WHERE postId IN (SELECT id FROM Post WHERE tiktokId = '\$$id'); DELETE FROM Post WHERE tiktokId = '\$$id';\"; \
		if [ -f /var/lib/tiktok-follow/follow.db ]; then runuser -u tiktok-follow -- sqlite3 /var/lib/tiktok-follow/follow.db \"UPDATE videos SET status = 'purged', post_id = NULL, error = NULL WHERE tiktok_id = '\$$id';\"; fi; \
		echo \"removed \$$id\"; done"

purge-watched:
	@host=root@mlab-local; \
	ssh -n -q -o ConnectTimeout=5 $$host exit 2>/dev/null || host=root@mlab; \
	selected=$$(ssh -n $$host purge-watched list \
		| fzf --multi --delimiter='\t' --with-nth=2 --prompt='delete watched (tab selects)> '); \
	[ -n "$$selected" ] || { echo "nothing selected"; exit 0; }; \
	echo "$$selected" | cut -f2-; \
	printf 'Delete these %s file(s) from mlab? [y/N] ' "$$(echo "$$selected" | wc -l)"; \
	read answer; \
	[ "$$answer" = y ] || { echo "aborted"; exit 0; }; \
	echo "$$selected" | cut -f1 | ssh $$host purge-watched delete

# make radicle-app APP=<name-or-rid>; names resolve through local `rad ls`
radicle-app:
	@[ -n "$(APP)" ] || { echo "usage: make radicle-app APP=<name-or-rid>"; exit 1; }; \
	rid=$(APP); \
	case "$$rid" in rad:*) ;; *) \
		rid=$$(rad ls | awk -v name="$(APP)" '$$2 == name { print $$3 }'); \
		[ -n "$$rid" ] || { echo "no local radicle repo named $(APP)"; exit 1; }; \
	esac; \
	echo "seeding $$rid on mlab"; \
	radit "$$rid"

nixos-nixbuild-mlab: prepare-dev
	sudo nixos-rebuild switch --flake .#mlab --target-host root@mlab-local; \
		--option builders "@/tmp/nixbuild-machines" \
		--option builders-use-substitutes true \
		--option max-jobs 0

# two commands, both thin wrappers over the scripts in hosts/mlab/azuracast/:
#   azuracast-connect - ssh to the azuracast box (mlab-local/mlab autodetect);
#                       ARGS='sql "SELECT 1"' for ad-hoc queries
#   azuracast-report  - 1) music dir vs library/playlist sync  2) never-played tracks
azuracast-connect:
	@hosts/mlab/azuracast/connect $(ARGS)

azuracast-report:
	@hosts/mlab/azuracast/report

# chat history is in-memory only (resona's chat.py) - a service restart is all "clear the chat" needs.
azuracast-clear-chat:
	@hosts/mlab/azuracast/connect systemctl restart resona-chat

# a bit complex but its the only way to deploy to android that I (claude) found so the phone does not do the build
droid:
	nix build .#nixOnDroidConfigurations.default.activationPackage --impure
	nix copy --to "ssh://nix-on-droid@droid?remote-program=/data/data/com.termux.nix/files/home/.nix-profile/bin/nix-store" ./result
	rsync -avz --delete --exclude='.git' --rsync-path="/data/data/com.termux.nix/files/home/.nix-profile/bin/rsync" ./ droid:~/.config/nix-on-droid/
	ssh droid "/data/data/com.termux.nix/files/home/.nix-profile/bin/bash -l -c 'nix-on-droid switch --flake ~/.config/nix-on-droid#default'"

sops:
	@selected=$$(ls secrets/ | fzf); \
	if [ -n "$$selected" ]; then \
		sops secrets/$$selected; \
	fi

# bootstrap zip for a fresh nix-on-droid install, impure by upstream design
bootstrap:
	nix build --impure --no-link --print-out-paths --expr 'let f = builtins.getFlake (toString ./.); in import ./hosts/android/bootstrap.nix { pkgs = f.inputs.nixpkgs.legacyPackages.x86_64-linux; nix-on-droid = f.inputs.nix-on-droid; system = "x86_64-linux"; targetSystem = "aarch64-linux"; sshKeyPath = ./hosts/android/ssh.pub; flakeSource = ./.; }'

android-mirror:
	@echo "Disconnecting stale ADB connections..."
	@adb disconnect 127.0.0.1:5555 2>/dev/null || true
	@echo "Starting SSH tunnel..."
	@ssh -N -L 5555:127.0.0.1:5555 -o ServerAliveInterval=15 -o ExitOnForwardFailure=yes root@mlab & \
	SSH_PID=$$!; \
	trap "echo '\nCleaning up...'; kill $$SSH_PID 2>/dev/null; adb disconnect 127.0.0.1:5555 2>/dev/null" EXIT INT TERM; \
	echo "Waiting for SSH port forward..."; \
	while ! nc -z 127.0.0.1 5555 2>/dev/null; do sleep 0.2; done; \
	echo "Connecting ADB..."; \
	until adb connect 127.0.0.1:5555 | grep -q "already connected to\|connected to"; do sleep 0.5; done; \
	adb -s 127.0.0.1:5555 wait-for-device; \
	scrcpy --no-audio -s 127.0.0.1:5555 --mouse=sdk --max-fps 30

android-mirror-old:
	@echo "Starting SSH tunnel..."
	@ssh -N -L 5555:127.0.0.1:5555 root@mlab & \
	SSH_PID=$$!; \
	trap "echo '\nCleaning up...'; kill $$SSH_PID 2>/dev/null; adb disconnect 127.0.0.1:5555 2>/dev/null" EXIT INT TERM; \
	sleep 2; \
	echo "Connecting ADB to remote device..."; \
	adb connect 127.0.0.1:5555; \
	scrcpy --no-audio -s 127.0.0.1:5555

whatsapp-register:
	@adb connect 127.0.0.1:5555 | grep -q "already connected to\|connected to" \
		|| { echo "ADB connect failed — is 'make android-mirror' running?"; exit 1; }
	uv run --python python3 --with uiautomator2 python scripts/whatsapp-register.py

# redroid has no Play Store; reinstalling over the old APK keeps chats and the session
whatsapp-update:
	@adb connect 127.0.0.1:5555 | grep -q "already connected to\|connected to" \
		|| { echo "ADB connect failed — is 'make android-mirror' running?"; exit 1; }
	@set -e; url=$$(curl -sL https://www.whatsapp.com/android/ \
		| grep -oE 'https://scontent[^"]*WhatsApp\.apk[^"]*' | head -1 | sed 's/&amp;/\&/g'); \
	[ -n "$$url" ] || { echo "APK link not found on whatsapp.com/android"; exit 1; }; \
	apk=$$(mktemp --suffix=.apk); \
	trap 'rm -f "$$apk"' EXIT; \
	curl -fL -o "$$apk" "$$url"; \
	adb -s 127.0.0.1:5555 install -r "$$apk"; \
	adb -s 127.0.0.1:5555 shell dumpsys package com.whatsapp | grep -m1 versionName
