{
  config,
  pkgs,
  lib,
  inputs,
  ...
}: let
  services = {
    agent = {
      port = 3100;
      href = "https://agent.marcel.cool";
      protected = true;
    };
    attic = {
      port = 4321;
      href = "https://cache.marcel.cool";
    };
    audiobooks = {
      port = 8000;
      href = "https://audiobooks.marcel.cool";
    };
    auth = {
      port = 9091;
      href = "https://auth.marcel.cool";
    };
    azuracast = {
      port = 8280;
      href = "https://radio.marcel.cool";
    };
    bazarr = {
      port = 6767;
      href = "https://bazarr.marcel.cool";
      vpn = "pia";
    };
    calibre = {
      port = 8083;
      href = "https://calibre.marcel.cool";
    };
    chaptarr = {
      port = 8789;
      href = "https://chaptarr.marcel.cool";
      vpn = "pia";
    };
    djexport = {
      port = 8297;
      href = "https://djexport.marcel.cool";
      protected = true;
    };
    grafana = {
      port = 3005;
      href = "https://grafana.marcel.cool";
    };
    files = {
      socket = "/run/filebrowser/http.sock";
      href = "https://files.marcel.cool";
      protected = true;
    };
    home = {
      port = 8082;
      href = "https://home.marcel.cool";
      protected = true;
    };
    homeassistant = {
      port = 8123;
      href = "https://ha.marcel.cool";
    };
    immich = {
      port = 2283;
      href = "https://img.marcel.cool";
    };
    insta = {
      port = 3022;
      href = "https://insta.marcel.cool";
    };
    jellyfin = {
      port = 8096;
      href = "https://jellyfin.marcel.cool";
    };
    lidarr = {
      port = 8686;
      href = "https://lidarr.marcel.cool";
      vpn = "pia";
    };
    # live.marcel.cool is the one page you drive a show from. It serves livedj's backend at
    # / and streamcam's at /cam/; both entries below stay because live.nix and webcam.nix
    # read their ports, but their hostnames are only redirects now (see virtualHosts).
    live = {
      port = 8290;
      href = "https://live.marcel.cool";
      protected = true;
    };
    livedj = {
      port = 8290;
      href = "https://livedj.marcel.cool";
      protected = true;
    };
    streamcam = {
      port = 8291;
      href = "https://streamcam.marcel.cool";
      protected = true;
    };
    metube = {
      port = 8093;
      href = "https://metube.marcel.cool";
      protected = true;
    };
    miniflux = {
      port = 8085;
      href = "https://rss.marcel.cool";
    };
    navidrome = {
      port = 4533;
      href = "https://music.marcel.cool";
    };
    nitter = {
      port = 8087;
      href = "https://nitter.marcel.cool";
      protected = true;
    };
    notes = {
      port = 3021;
      href = "https://notes.marcel.cool";
      protected = true;
    };
    offtiktok = {
      port = 3010;
      href = "https://offtiktok.marcel.cool";
    };
    offtiktokapi = {
      port = 2000;
      href = "https://offtiktok-api.marcel.cool";
    };
    openwebui = {
      port = 3000;
      href = "https://ai.marcel.cool";
    };
    prowlarr = {
      port = 9696;
      href = "https://prowlarr.marcel.cool";
      vpn = "pia";
    };
    qbit = {
      port = 8081;
      href = "https://qbit.marcel.cool";
      # Arr stack talks to qbit on localhost, so this only gates browser access.
      protected = true;
      vpn = "pia";
    };
    radicle = {
      port = 8777;
      href = "https://git.marcel.cool";
    };
    radarr = {
      port = 7878;
      href = "https://radarr.marcel.cool";
      vpn = "pia";
    };
    pinchflat = {
      port = 8945;
      href = "https://pinchflat.marcel.cool";
      protected = true;
    };
    paperless = {
      port = 28981;
      href = "https://paperless.marcel.cool";
    };
    sabnzbd = {
      port = 8080;
      href = "https://sabnzbd.marcel.cool";
      # no `vpn` tag: sabnzbd runs on the host network, not in the pia
      # namespace (see vpn.nix for the throughput measurement behind that).
      protected = true;
    };
    seafile = {
      port = 8008;
      href = "https://seafile.marcel.cool";
      # host-side published ports for the 13.0 sibling containers (host nginx
      # reaches these; container-internal ports are 8083 for notification, 80 for seadoc)
      notifPort = 8009;
      seadocPort = 8888;
    };
    seerr = {
      port = 5055;
      href = "https://seerr.marcel.cool";
    };
    shoko = {
      port = 8111;
      href = "https://shoko.marcel.cool";
    };
    slskd = {
      port = 5030;
      href = "https://slskd.marcel.cool";
    };
    sonarr = {
      port = 8989;
      href = "https://sonarr.marcel.cool";
      vpn = "pia";
    };
    tagr = {
      port = 3020;
      href = "https://tags.marcel.cool";
      protected = true;
    };
    tiktok = {
      port = 8296;
      href = "https://tiktok.marcel.cool";
      protected = true;
    };
    syncthing = {
      port = 8384;
      href = "https://sync.marcel.cool";
      protected = true;
    };
    soulbeet = {
      port = 9765;
      href = "https://soulbeet.marcel.cool";
    };
    status = {
      port = 3001;
      href = "https://status.marcel.cool";
    };
    prometheus = {
      port = 9090;
      href = "http://127.0.0.1:9090";
    };
    searxng = {
      port = 8084;
      href = "https://search.marcel.cool";
      protected = true;
    };
    youtube = {
      port = 9800;
      href = "https://yt.marcel.cool";
      protected = true;
    };
    vaultwarden = {
      port = 8222;
      href = "https://vault.marcel.cool";
    };
    vikunja = {
      port = 3456;
      href = "https://todo.marcel.cool";
    };
  };

  # Must match vpnNamespaces.pia.namespaceAddress in vpn.nix.
  vpnAddresses = {
    pia = "192.168.16.1";
  };

  mkProxyHost = name: service: {
    serverName = lib.removePrefix "https://" service.href;
    forceSSL = true;
    useACMEHost = "marcel.cool";

    locations."/" = {
      proxyPass =
        if service ? socket
        then "http://unix:${service.socket}"
        else "http://${
          if service ? vpn
          then vpnAddresses.${service.vpn}
          else "127.0.0.1"
        }:${toString service.port}";
      proxyWebsockets = true;
      extraConfig = ''
        # Tell the app what the original URL and IP were
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto https;
        proxy_set_header X-Forwarded-Host $host;

        proxy_connect_timeout 3s;
        proxy_send_timeout 15m;
        proxy_read_timeout 15m;
        error_page 502 503 504 = @maintenance;

        ${lib.optionalString (service.protected or false) ''
          auth_request /internal/authelia/authz;
          error_page 401 = @authelia_login;
          # Overwrites whatever the client sent, so it cannot be spoofed.
          # Only apps configured to trust it (filebrowser) read it.
          auth_request_set $authelia_user $upstream_http_remote_user;
          proxy_set_header Remote-User $authelia_user;
        ''}
      '';
    };
    extraConfig = ''
      location @maintenance {
        # only redirect top-level browser navigations to the maintenance page.
        if ($http_sec_fetch_mode = navigate) {
          rewrite ^ https://maintenance.marcel.cool?from=${lib.removePrefix "https://" service.href} redirect;
        }
        return 503;
      }

      ${lib.optionalString (service.protected or false) ''
        location /internal/authelia/authz {
          internal;
          proxy_pass http://127.0.0.1:${toString services.auth.port}/api/verify;
          proxy_pass_request_body off;
          proxy_set_header Content-Length "";
          proxy_set_header X-Original-URL $scheme://$http_host$request_uri;
          proxy_set_header X-Forwarded-Method $request_method;
          proxy_set_header X-Forwarded-Proto $scheme;
          proxy_set_header X-Forwarded-Host $http_host;
          proxy_set_header X-Forwarded-URI $request_uri;
          proxy_set_header X-Forwarded-For $remote_addr;
        }

        location @authelia_login {
          return 302 https://auth.marcel.cool/?rd=$scheme://$http_host$request_uri&rm=$request_method;
        }
      ''}
    '';
  };

  # Shared by both LAN desk monitors below: the plain-http one on the LAN address and
  # the TLS one on radiolan.marcel.cool. Same page, same proxies - only the origin
  # differs. The mp3 leg and the now-playing proxy are gone: this page is the desk feed
  # only, the broadcast has its own page on radio.marcel.cool.
  radioLanLocations = {
    "/" = {
      index = "index.html";
      tryFiles = "$uri $uri/ =404";
    };
    # WHEP leg for the desk monitor (mediamtx path livemix, published by
    # azuracast-live-monitor). Only the media itself is direct - the browser
    # reaches mediamtx on UDP 8189 over the LAN, this proxies the signalling.
    "/livemix/" = {
      proxyPass = "http://127.0.0.1:8889/livemix/";
      extraConfig = ''
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
      '';
    };
    # Playlist pointing at the RTSP feed, for players that keep a library rather than
    # take a pasted URL (mpv-android has no bookmarks - this is the saveable handle).
    # .m3u is not in nginx's mime.types, and without a type Android will not offer a
    # player in the "open with" chooser.
    "= /desk.m3u" = {
      extraConfig = "default_type audio/x-mpegurl;";
    };
    # The manifest is what makes this installable to a home screen, which is the whole
    # point: an installed app is its own task with its own lifecycle, not a browser tab
    # the OS freezes when the screen locks. .webmanifest is not in nginx's mime.types,
    # and Chrome ignores a manifest served as octet-stream.
    "= /app.webmanifest" = {
      extraConfig = "default_type application/manifest+json;";
    };
    # Installability needs a >=192px icon. These are AzuraCast's own, proxied rather
    # than copied so there is no binary blob in the repo to keep in sync.
    "/static/icons/" = {
      proxyPass = "http://127.0.0.1:${toString services.azuracast.port}";
      extraConfig = ''
        proxy_set_header Host radio.marcel.cool;
        proxy_set_header X-Forwarded-Proto https;
      '';
    };
  };

  feishinSettings = pkgs.writeTextDir "settings.js" ''
    "use strict";
    window.SERVER_NAME = "Navidrome";
    window.SERVER_TYPE = "navidrome";
    window.SERVER_URL = "${services.navidrome.href}";
    window.SERVER_LOCK = "true";
    window.ANALYTICS_DISABLED = "true";
  '';

  serviceVirtualHosts = lib.mapAttrs mkProxyHost services;
in {
  _module.args.services = services;

  security.acme = {
    acceptTerms = true;
    defaults.email = "admin@marcel.cool";
    # force a real recursive resolver for the dns-01 zone lookup instead.
    defaults.dnsResolver = "1.1.1.1:53";
    certs."marcel.cool" = {
      domain = "marcel.cool";
      extraDomainNames = ["*.marcel.cool"];
      dnsProvider = "cloudflare";
      environmentFile = config.sops.templates."cloudflare-acme.env".path;
    };
    certs."matrix.marcel.cool" = {
      domain = "*.matrix.marcel.cool";
      dnsProvider = "cloudflare";
      environmentFile = config.sops.templates."cloudflare-acme.env".path;
    };
  };

  services.nginx = {
    enable = true;
    clientMaxBodySize = "0";
    additionalModules = [pkgs.nginxModules.njs];

    appendHttpConfig = ''
      limit_req_zone $binary_remote_addr zone=webcam:10m rate=10r/m;
      limit_req_zone $binary_remote_addr zone=radicle:10m rate=10r/s;
      limit_conn_zone $binary_remote_addr zone=webcam_conn:10m;
      js_shared_dict_zone zone=jellyfin_playbacks:1m timeout=6h evict;

      map $request $redacted_request {
        default $request;
        "~*^(?<request_before_token>.*[?&](?:api_?key|access_token|token|secret)=)[^& ]+(?<request_after_token>.*)$" "$request_before_token<hidden>$request_after_token";
      }
      log_format redacted '$remote_addr - $remote_user [$time_local] "$redacted_request" '
                          '$status $body_bytes_sent "$http_referer" "$http_user_agent"';
      access_log /var/log/nginx/access.log redacted;
    '';

    virtualHosts =
      (builtins.removeAttrs serviceVirtualHosts ["auth" "jellyfin" "seafile" "azuracast" "live" "livedj" "streamcam" "navidrome" "radicle" "vaultwarden" "offtiktokapi" "homeassistant"])
      // {
        "offtiktok-api.marcel.cool" = let
          base = mkProxyHost "offtiktokapi" services.offtiktokapi;
        in
          base
          // {
            locations =
              base.locations
              // {
                "/by_url/".return = "403";
              };
          };

        "vault.marcel.cool" = let
          base = mkProxyHost "vaultwarden" services.vaultwarden;
        in
          base
          // {
            locations =
              base.locations
              // {
                "/admin" =
                  base.locations."/"
                  // {
                    extraConfig =
                      ''
                        allow 127.0.0.1;
                        allow 192.168.1.0/24;
                        include /var/lib/lan-ipv6-prefix/nginx-allow*.conf;
                        deny all;
                      ''
                      + base.locations."/".extraConfig;
                  };
              };
          };

        "ha.marcel.cool" = let
          base = mkProxyHost "homeassistant" services.homeassistant;
        in
          base
          // {
            locations."/" =
              base.locations."/"
              // {
                extraConfig =
                  ''
                    allow 127.0.0.1;
                    allow 192.168.1.0/24;
                    include /var/lib/lan-ipv6-prefix/nginx-allow*.conf;
                    deny all;
                  ''
                  + base.locations."/".extraConfig;
              };
          };

        "git.marcel.cool" = let
          base = mkProxyHost "radicle" services.radicle;
          httpdLocation =
            base.locations."/"
            // {
              extraConfig =
                base.locations."/".extraConfig
                + ''
                  limit_req zone=radicle burst=50 nodelay;
                  limit_req_status 429;
                '';
            };
          explorer = pkgs.radicle-explorer.withConfig {
            preferredSeeds = [
              {
                hostname = "git.marcel.cool";
                port = 443;
                scheme = "https";
              }
            ];
          };
        in
          base
          // {
            root = explorer;
            # The repo list that short-links.js reads is too big for the default subrequest buffer.
            extraConfig = "subrequest_output_buffer_size 1m;";
            locations = {
              "/".tryFiles = "$uri $uri/ /index.html";
              "^~ /ci/" = {
                alias = "/var/lib/radicle-ci/reports/";
                # The broker and native-ci pages have fixed inline styles; this adds a dark/light theme.
                extraConfig = ''
                  sub_filter '</head>' '<meta name="viewport" content="width=device-width, initial-scale=1"><link rel="stylesheet" href="/ci-theme.css"><script src="/ci-nav.js" defer></script></head>';
                  sub_filter '<b>FAILURE</b>' '<b class="result failure">FAILURE</b>';
                  sub_filter '<b>SUCCESS</b>' '<b class="result success">SUCCESS</b>';
                  sub_filter_once on;
                '';
              };
              "= /ci-nav.js" = {
                alias = ./radicle/ci-nav.js;
                extraConfig = "default_type application/javascript;";
              };
              "= /ci-theme.css" = {
                alias = ./radicle/ci.css;
                extraConfig = "default_type text/css;";
              };
              "/api/" = httpdLocation;
              "/raw/" = httpdLocation;
              "~ \"^/z[1-9A-HJ-NP-Za-km-z]{20,}\\.git(/|$)\"" = httpdLocation // {priority = 900;};
              "~ ^/[^/.]+\\.git(/|$)" = {
                priority = 950;
                extraConfig = ''
                  set $radicle_owner "did:key:z6MkjaayU3LXnyyeA2LQ5BnNN98bECs1BcQMSszTEPL59y18";
                  js_import short_links from ${./radicle/short-links.js};
                  js_content short_links.gitRedirect;
                  limit_req zone=radicle burst=50 nodelay;
                  limit_req_status 429;
                '';
              };
              # git.marcel.cool/<repo name> redirects to that repo, for repos I'm a delegate of.
              "~ ^/[^/.]+$".extraConfig = ''
                set $radicle_owner "did:key:z6MkjaayU3LXnyyeA2LQ5BnNN98bECs1BcQMSszTEPL59y18";
                js_import short_links from ${./radicle/short-links.js};
                js_content short_links.redirect;
                limit_req zone=radicle burst=50 nodelay;
                limit_req_status 429;
              '';
            };
          };

        # Merged show-control page. / is live-toggle.py (go live, mic, recording status) and
        # /cam/ is webcam-control.py - the trailing slash on proxyPass strips the prefix, so
        # that service still sees its own "/toggle", "/effect", ... and its 303s back to "/"
        # land on this page rather than on its own.
        "live.marcel.cool" = let
          base = mkProxyHost "live" services.live;
        in
          base
          // {
            locations =
              base.locations
              // {
                "/cam/" = {
                  proxyPass = "http://127.0.0.1:${toString services.streamcam.port}/";
                  extraConfig = ''
                    proxy_set_header Host $host;
                    proxy_set_header X-Real-IP $remote_addr;
                    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
                    proxy_set_header X-Forwarded-Proto https;
                    auth_request /internal/authelia/authz;
                    error_page 401 = @authelia_login;
                  '';
                };
              };
          };

        "fm.marcel.cool" = {
          serverName = "fm.marcel.cool";
          forceSSL = true;
          useACMEHost = "marcel.cool";
          locations."/".return = "302 https://radio.marcel.cool$request_uri";
        };

        # Old bookmarks and phone shortcuts.
        "livedj.marcel.cool" = {
          serverName = "livedj.marcel.cool";
          forceSSL = true;
          useACMEHost = "marcel.cool";
          locations."/".return = "302 https://live.marcel.cool$request_uri";
        };
        "streamcam.marcel.cool" = {
          serverName = "streamcam.marcel.cool";
          forceSSL = true;
          useACMEHost = "marcel.cool";
          locations."/".return = "302 https://live.marcel.cool$request_uri";
        };

        "jellyfin.marcel.cool" = let
          base = mkProxyHost "jellyfin" services.jellyfin;
          jellyfinUrl = "http://127.0.0.1:${toString services.jellyfin.port}";
        in
          base
          // {
            extraConfig =
              base.extraConfig
              + ''
                js_import share_links from ${./jellyfin/share-links.js};
                subrequest_output_buffer_size 4m;
                set $share_secret_file /var/lib/jellyfin-share/secret;
                js_var $share_disposition;
                js_set $jellyfin_recent_playback share_links.isRecentPlayback;
                # Players stop reading while paused, and Jellyfin Desktop never reconnects.
                send_timeout 6h;
              '';
            locations =
              base.locations
              // {
                # https://github.com/jellyfin/jellyfin/issues/5415
                "~* ^(?:/[^/]+)*/(videos|audio|livetv/liverecordings|livetv/livestreamfiles)/[^/]+/stream" =
                  base.locations."/"
                  // {
                    extraConfig =
                      base.locations."/".extraConfig
                      + ''
                        set $stream_args $args;
                        auth_request /internal/jellyfin/auth;
                      '';
                  };
                # Jellyfin for Android TV direct plays without credentials, right after this authenticated request.
                "~* ^/items/[^/]+/playbackinfo$" =
                  base.locations."/"
                  // {
                    extraConfig =
                      base.locations."/".extraConfig
                      + ''
                        js_header_filter share_links.rememberPlayback;
                      '';
                  };
                "= /internal/jellyfin/auth" = {
                  proxyPass = "${jellyfinUrl}/System/Endpoint?$stream_args";
                  extraConfig = ''
                    internal;
                    if ($jellyfin_recent_playback) {
                      return 204;
                    }
                    proxy_pass_request_body off;
                    proxy_set_header Content-Length "";
                  '';
                };
                "/internal/jellyfin/item/" = {
                  proxyPass = "${jellyfinUrl}/Items/";
                  extraConfig = ''
                    internal;
                    proxy_set_header Accept-Encoding "";
                  '';
                };
                "^~ /internal/jellyfin/stream/" = {
                  proxyPass = "${jellyfinUrl}/";
                  extraConfig =
                    base.locations."/".extraConfig
                    + ''
                      internal;
                      add_header Content-Disposition $share_disposition;
                    '';
                };
                "= /share/create".extraConfig = "js_content share_links.create;";
                "^~ /share/".extraConfig = "js_content share_links.open;";
                "/web/" = {
                  proxyPass = "http://127.0.0.1:${toString services.jellyfin.port}";
                  proxyWebsockets = true;
                  extraConfig = ''
                    proxy_set_header Host $host;
                    proxy_set_header X-Real-IP $remote_addr;
                    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
                    proxy_set_header X-Forwarded-Proto https;
                    proxy_set_header X-Forwarded-Host $host;
                    proxy_set_header If-None-Match "";
                    proxy_set_header If-Modified-Since "";
                    proxy_hide_header Cache-Control;
                    add_header Cache-Control "no-cache" always;
                    error_page 502 503 504 = @maintenance;
                  '';
                };
              };
          };

        # Feishin owns only /, /settings.js and /assets/. Everything else must keep reaching
        # Navidrome: Subsonic clients, share links and Feishin itself use this host.
        "music.marcel.cool" = let
          base = mkProxyHost "navidrome" services.navidrome;
        in
          base
          // {
            locations =
              base.locations
              // {
                "= /" = {
                  root = pkgs.feishin-web;
                  tryFiles = "/index.html =404";
                  extraConfig = ''
                    add_header Cache-Control "no-cache";
                  '';
                };
                "= /settings.js" = {
                  alias = "${feishinSettings}/settings.js";
                  extraConfig = ''
                    add_header Cache-Control "no-store";
                  '';
                };
                "/assets/" = {
                  root = pkgs.feishin-web;
                  tryFiles = "$uri =404";
                  extraConfig = ''
                    gzip on;
                    gzip_vary on;
                    gzip_types text/css text/javascript application/javascript application/json application/wasm image/svg+xml;
                  '';
                };
                # .webmanifest is not in nginx's mime.types, and Chrome ignores a manifest served as octet-stream.
                "= /assets/manifest.webmanifest" = {
                  root = pkgs.feishin-web;
                  extraConfig = "default_type application/manifest+json;";
                };
              };
          };

        "navi.marcel.cool" = mkProxyHost "navidrome" (services.navidrome // {href = "https://navi.marcel.cool";});

        "auth.marcel.cool" = let
          base = mkProxyHost "auth" services.auth;
        in
          base
          // {
            locations =
              base.locations
              // {
                "/.well-known/webfinger".extraConfig = ''
                  types {} default_type application/jrd+json;
                  return 200 '{"subject":"acct:authelia@auth.marcel.cool","links":[{"rel":"http://openid.net/specs/connect/1.0/issuer","href":"https://auth.marcel.cool"}]}';
                '';
              };
          };

        "seafile.marcel.cool" = let
          base = mkProxyHost "seafile" services.seafile;
        in
          base
          // {
            locations =
              base.locations
              // {
                # WebDAV is disabled (seafdav.conf enabled=false, no wsgidav on :8080).
                "/seafdav".return = "404";
                # notification-server (separate container in 13.0); strip /notification prefix
                "/notification" = {
                  proxyPass = "http://127.0.0.1:${toString services.seafile.notifPort}";
                  proxyWebsockets = true;
                  extraConfig = ''
                    proxy_set_header Host $host;
                    proxy_set_header X-Real-IP $remote_addr;
                    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
                    proxy_set_header X-Forwarded-Proto https;
                  '';
                };
                # SeaDoc (separate container); strip /sdoc-server prefix
                "/sdoc-server/" = {
                  proxyPass = "http://127.0.0.1:${toString services.seafile.seadocPort}/";
                  proxyWebsockets = true;
                  extraConfig = ''
                    proxy_set_header Host $host;
                    proxy_set_header X-Real-IP $remote_addr;
                    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
                    proxy_set_header X-Forwarded-Proto https;
                    proxy_set_header X-Forwarded-Host $server_name;
                    client_max_body_size 100m;
                  '';
                };
                # SeaDoc websocket; keep /socket.io prefix
                "/socket.io" = {
                  proxyPass = "http://127.0.0.1:${toString services.seafile.seadocPort}";
                  proxyWebsockets = true;
                  extraConfig = ''
                    proxy_set_header Host $host;
                    proxy_set_header X-Real-IP $remote_addr;
                    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
                    proxy_set_header X-Forwarded-Proto https;
                    proxy_buffers 8 32k;
                    proxy_buffer_size 64k;
                  '';
                };
              };
          };

        # azuracast public face, admin/login routes bounce to the studio host
        "radio.marcel.cool" = let
          base = mkProxyHost "azuracast" services.azuracast;
        in
          base
          // {
            # AzuraCast sends `Permissions-Policy: autoplay=*, fullscreen=*, interest-cohort=()`.
            # interest-cohort is the dead FLoC token; Brave logs it as an unrecognized
            # directive. Drop the upstream header and re-issue a clean one without it.
            extraConfig =
              base.extraConfig
              + ''
                proxy_hide_header Permissions-Policy;
                add_header Permissions-Policy "autoplay=*, fullscreen=*" always;
                add_header_inherit merge;
              '';
            locations =
              base.locations
              // {
                "/admin" = {
                  return = "302 https://studio.marcel.cool$request_uri";
                };
                "/login" = {
                  return = "302 https://studio.marcel.cool$request_uri";
                };
                "/logout" = {
                  return = "302 https://studio.marcel.cool$request_uri";
                };
                "= /marcel-cool-fm.png" = {
                  alias = "${./jellyfin/branding/marcel-cool-fm.png}";
                };
                "= /stream" = {
                  proxyPass = "http://127.0.0.1:${toString services.azuracast.port}/listen/radio_marcel/radio.mp3";
                  extraConfig = ''
                    proxy_set_header Host $host;
                    proxy_set_header X-Real-IP $remote_addr;
                    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
                    proxy_set_header X-Forwarded-Proto https;
                    proxy_buffering off;
                    proxy_request_buffering off;
                    proxy_read_timeout 1h;
                    proxy_send_timeout 1h;
                  '';
                };
                # The player itself requests /listen/<station>/radio.mp3 directly (not via
                # /stream above), which otherwise falls through to base "/" - no
                # proxy_buffering off there, so nginx tries to buffer this endless stream
                # instead of flushing it straight through. Same bug class /stream and /live/
                # were already fixed for, just missed on the path actually in use; likely
                # cause of the audio randomly stalling (?azdebug: net::ERR_NETWORK_CHANGED /
                # waiting / stalled, recurring across fresh browser contexts).
                "/listen/" = {
                  proxyPass = "http://127.0.0.1:${toString services.azuracast.port}";
                  extraConfig = ''
                    proxy_set_header Host $host;
                    proxy_set_header X-Real-IP $remote_addr;
                    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
                    proxy_set_header X-Forwarded-Proto https;
                    proxy_buffering off;
                    proxy_request_buffering off;
                    proxy_read_timeout 1h;
                    proxy_send_timeout 1h;
                  '';
                };
                "/webcam/" = {
                  proxyPass = "http://127.0.0.1:8889/webcam/";
                  extraConfig = ''
                    limit_req zone=webcam burst=5 nodelay;
                    limit_conn webcam_conn 10;
                    proxy_set_header Host $host;
                    proxy_set_header X-Real-IP $remote_addr;
                    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
                    proxy_set_header X-Forwarded-Proto https;
                  '';
                };
                # Public, unauthenticated: whether the admin has toggled the webcam visible on
                # this page (streamcam.marcel.cool, Authelia-gated - see webcam-control.py).
                # Exact match so it isn't swallowed by base "/".
                "= /webcam-status" = {
                  proxyPass = "http://127.0.0.1:${toString services.streamcam.port}/status";
                  extraConfig = ''
                    proxy_set_header Host $host;
                    proxy_connect_timeout 3s;
                    proxy_read_timeout 10s;
                  '';
                };
                # Centrifugo-backed SSE (now-playing live updates). Base "/" location has no
                # proxy_buffering off, so nginx buffers the event stream instead of flushing it
                # -> updates arrive up to ~15s late / look dead. SSE needs the same no-buffering
                # treatment as /stream.
                "/live/" = {
                  proxyPass = "http://127.0.0.1:${toString services.azuracast.port}";
                  proxyWebsockets = true; # Centrifugo can fall back to a websocket transport under this prefix
                  extraConfig = ''
                    proxy_set_header Host $host;
                    proxy_set_header X-Real-IP $remote_addr;
                    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
                    proxy_set_header X-Forwarded-Proto https;
                    proxy_buffering off;
                    proxy_cache off;
                    proxy_read_timeout 1h;
                    proxy_send_timeout 1h;
                  '';
                };
              };
          };
        "studio.marcel.cool" = let
          base = mkProxyHost "studio" {
            port = services.azuracast.port;
            href = "https://studio.marcel.cool";
          };
        in
          base
          // {
            locations =
              base.locations
              // {
                "= /" = {
                  return = "302 /admin";
                };
              };
          };

        "brave-origin-channels.marcel.cool" = {
          forceSSL = true;
          useACMEHost = "marcel.cool";
          root = "/var/lib/brave-origin-channels";
          locations."/" = {
            index = "index.html";
            tryFiles = "$uri $uri/ =404";
          };
          locations."/_webhook/" = {
            proxyPass = "http://127.0.0.1:9000";
            extraConfig = ''
              proxy_set_header Host $host;
              proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
            '';
          };
        };

        # LAN-only player: plain HTTP, one static file, and a direct proxy to the
        # mp3 mount. No TLS handshake and none of the AzuraCast Vue bundle, so it
        # starts as soon as icecast's burst buffer lands. Bound to the LAN address
        # rather than 0.0.0.0 so it is not reachable over the public IPv6.
        "radio-lan" = {
          listen = [
            {
              addr = "192.168.1.140";
              port = 8091;
            }
          ];
          root = "${./radio-local}";
          locations = radioLanLocations;
        };

        # The same player over TLS. Not a nicety: Media Session (what keeps audio alive
        # behind a phone's lock screen, and what the AzuraCast public page uses) is a
        # secure-context API, so on http://192.168.1.140 navigator.mediaSession simply
        # does not exist and the page is a silent background tab the OS is free to freeze.
        # A private IP is not a trustworthy origin, only localhost is - so it needs a name
        # and a real cert, which the *.marcel.cool wildcard already covers.
        # radiolan.marcel.cool resolves to 192.168.1.140, so it is only findable on the LAN;
        # the allow/deny is the second lock, for anyone who reaches :443 by the public IP
        # and sets the Host header by hand. Both families are listed because LAN devices
        # have no private v6 address - they reach this over the ISP-delegated global prefix,
        # so an IPv4-only allow list 403s every one of them that resolves an AAAA.
        "radiolan.marcel.cool" = {
          forceSSL = true;
          useACMEHost = "marcel.cool";
          root = "${./radio-local}";
          extraConfig = ''
            allow 192.168.1.0/24;
            include /var/lib/lan-ipv6-prefix/nginx-allow*.conf;
            deny all;
          '';
          locations = radioLanLocations;
        };

        # Catch-all static host for *.marcel.cool subdomains not listed above.
        # Serves /var/www/pages/<sub>/index.html — used by `pir report --page`
        # (and anything else that drops a self-contained HTML file there).
        # Regex server_name is lowest priority, so explicit vhosts above win.
        "~^(?<sub>[^.]+)\\.marcel\\.cool$" = {
          forceSSL = true;
          useACMEHost = "marcel.cool";
          root = "/var/www/pages/$sub";
          locations."/" = {
            index = "index.html";
            tryFiles = "$uri $uri/ =404";
          };
        };

        "_" = {
          default = true;
          listen = [
            {
              addr = "0.0.0.0";
              port = 80;
            }
          ];
          locations."/" = {
            return = "307 https://maintenance.marcel.cool";
          };
        };
      };
  };

  # nginx proxies some vhosts into the pia netns (vpn.nix) - wait for it so
  # those don't 502 during the first seconds after boot.
  systemd.services.nginx = {
    after = ["pia.service"];
    wants = ["pia.service"];
  };

  # /var/www/pages is the docroot for the catch-all *.marcel.cool vhost above.
  # Owned by dev (who runs `pir report` on this host); 0755 so nginx can traverse+read.
  systemd.tmpfiles.rules = [
    "d /var/www/pages 0755 dev users -"
  ];

  users.users.nginx.extraGroups = ["acme"];
}
