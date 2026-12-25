{
  config,
  flake-inputs,
  pkgs,
  lib,
  ...
}: let
  inventory = import ../../homelab/inventory.nix;
  homelab = import ../../homelab/lib.nix {inherit lib;};
  validatedInventory = homelab.validate inventory;
  staticSitesUi = flake-inputs.static-sites.packages.${pkgs.stdenv.hostPlatform.system}.default;

  # Dashboard wallpaper: Omarchy's Nord theme "Black Moon" (homepage.nix).
  dashboardAssets = pkgs.linkFarm "dashboard-assets" [
    {
      name = "wallpaper.jpg";
      path = pkgs.fetchurl {
        url = "https://raw.githubusercontent.com/basecamp/omarchy/29fbc4e2de4e57525acc6195351e86a31773e158/themes/nord/backgrounds/0-black-moon.jpg";
        hash = "sha256-aHP799TLuaOWBAlN2NgE620jHmPs9W5cKXqukDWO/4E=";
      };
    }
    # Homer registered a service worker that keeps serving its cached shell
    # (which then 404s on /assets/config.yml). Browsers re-fetch /sw.js on
    # navigation; this replacement clears its caches, unregisters itself and
    # reloads open tabs so they get Homepage.
    {
      name = "sw.js";
      path = pkgs.writeText "homer-sw-killswitch.js" ''
        self.addEventListener("install", () => self.skipWaiting());
        self.addEventListener("activate", (event) => {
          event.waitUntil((async () => {
            await Promise.all((await caches.keys()).map((key) => caches.delete(key)));
            await self.registration.unregister();
            const clients = await self.clients.matchAll({type: "window"});
            clients.forEach((client) => client.navigate(client.url));
          })());
        });
      '';
    }
  ];

  pagesConfig = ''
    request_body {
      max_size 250MB
    }

    redir /admin /admin/ 308
    redir /api /api/ 308

    handle_path /api/* {
      reverse_proxy 127.0.0.1:5000
    }

    handle_path /admin/* {
      root * ${staticSitesUi}
      file_server
    }

    encode gzip zstd
    root * /var/lib/static-sites

    @hidden {
      path_regexp static_sites_hidden (^|/)\\.
    }
    respond @hidden 404

    @spa_missing {
      not file
      not path /api*
      not path /admin*
      path_regexp static_site ^/([^/]+)(?:/.*)?$
    }
    rewrite @spa_missing /{re.static_site.1}/index.html

    file_server
  '';

  # Mirror the development proxies (vue.config.js) so the production PWA has
  # transports for the Pixiv APIs: strip browser-only headers, present the
  # Android app user agent, and forward the rest untouched. Pixiv images also
  # require a pixiv.net referer, which a browser cannot send.
  pixivAppUserAgent = "PixivAndroidApp/6.180.0 (Android 15; Pixel 9)";
  browserOnlyHeaders = [
    "Origin"
    "Referer"
    "Cookie"
    "Sec-Fetch-Site"
    "Sec-Fetch-Mode"
    "Sec-Fetch-Dest"
    "Sec-Ch-Ua"
    "Sec-Ch-Ua-Mobile"
    "Sec-Ch-Ua-Platform"
    "If-None-Match"
    "If-Modified-Since"
  ];
  proxyPolicies = {
    pixivApp = {
      headers = {
        User-Agent = pixivAppUserAgent;
        Accept = "application/json";
        Accept-Language = "zh-CN";
      };
      removeHeaders = browserOnlyHeaders;
    };
    pixivImage = {
      headers = {
        User-Agent = pixivAppUserAgent;
        Referer = "https://www.pixiv.net/";
        Accept = "image/avif,image/webp,image/apng,image/*,*/*;q=0.8";
      };
      removeHeaders = builtins.filter (name: name != "Referer") browserOnlyHeaders;
    };
  };
  staticSiteProxies = proxies:
    lib.concatMapStrings (proxy: let
      policy = proxyPolicies.${proxy.kind};
      headerLines = lib.concatStringsSep "\n          " (
        lib.mapAttrsToList (name: value: "header_up ${name} \"${value}\"") policy.headers
        ++ map (name: "header_up -${name}") policy.removeHeaders
      );
    in ''
      handle_path ${proxy.path} {
        reverse_proxy ${proxy.upstream} {
          header_up Host ${proxy.host}
          ${headerLines}
        }
      }
    '')
    proxies;

  extraConfig = service:
    if service.caddy.kind == "homepage"
    then ''
      handle /wallpaper.jpg {
        header Cache-Control "public, max-age=86400"
        root * ${dashboardAssets}
        file_server
      }
      handle /sw.js {
        header Cache-Control "no-cache"
        root * ${dashboardAssets}
        file_server
      }
      handle {
        reverse_proxy 127.0.0.1:${toString service.port}
      }
    ''
    else if service.caddy.kind == "pages"
    then pagesConfig
    else if service.caddy.kind == "staticSite"
    then ''
      encode gzip zstd

      ${staticSiteProxies (service.caddy.proxies or [])}handle {
        root * ${staticSiteRoot service}
        try_files {path} /index.html
        file_server
      }
    ''
    else let
      backend = homelab.backendTarget validatedInventory service;
      upstream = "${backend}:${toString service.port}";
      # Nodes without a LAN address are reached over Tailscale. After an idle
      # spell the tunnel can take longer than Caddy's default 3s dial timeout
      # to come back (seen with Reservoir in China), which surfaces as 502s.
      overTailscale = validatedInventory.nodes.${service.node}.lan == null;
      proxy = target: extra: ''
        reverse_proxy ${target} {
          ${lib.optionalString overTailscale ''
          transport http {
            dial_timeout 15s
          }
        ''}${extra}
        }
      '';
    in
      if service.caddy ? clashApiPort
      then ''
        handle_path /clash-api/* {
          ${proxy "${backend}:${toString service.caddy.clashApiPort}" ""}
        }
        handle {
          ${proxy upstream ""}
        }
      ''
      else if service.caddy.setHostToBackend or false
      then proxy upstream "header_up Host ${backend}"
      else proxy upstream "";

  privateConfig = contents: ''
    route {
      @outside not remote_ip ${validatedInventory.networks.home.cidr} 100.64.0.0/10 fd7a:115c:a1e0::/48 127.0.0.1 ::1
      respond @outside 403
      ${contents}
    }
  '';

  # A Nix-built bundle can replace the Dufs-managed directory for a static
  # site. The override is keyed by service ID and must be a store path.
  staticSiteRoot = service:
    config.services.caddy.staticSiteRoots.${service.id}
    or "/var/lib/static-sites/${service.caddy.site}";

  transformToVirtualHosts = services:
    lib.listToAttrs (map (service: {
        name = homelab.caddyHostnames validatedInventory service;
        value = {
          logFormat = "output file ${config.services.caddy.logDir}/access-${service.id}.log";
          extraConfig =
            if service.caddy.private or false
            then privateConfig (extraConfig service)
            else extraConfig service;
        };
      })
      services);
in {
  options.services.caddy.staticSiteRoots = lib.mkOption {
    type = lib.types.attrsOf lib.types.package;
    default = {};
    description = ''
      Document roots for services of kind "staticSite", keyed by service ID.
      The package's store path replaces the default Dufs-managed
      /var/lib/static-sites/<site> directory.
    '';
  };

  config = {
    services.caddy = {
      enable = true;
      package = pkgs.caddy.withPlugins {
        plugins = [
          "github.com/caddy-dns/cloudflare@v0.0.0-20250407183951-bbf79111721a"
        ];
        hash = "sha256-yn9/LF25YjQ+1hS4NBMF0YycK3pOa/Pq5ypXFk+EJ6M=";
      };
      logFormat = ''
        level INFO
      '';
      globalConfig = ''
        acme_dns cloudflare {env.CF_API_TOKEN}
      '';
      # Caddy is the shared ingress. Local clients reach it through UniFi DNS;
      # Tailscale clients use the same hostname through the Tailnet/public DNS
      # path. Backends are selected from the shared inventory above.
      virtualHosts = transformToVirtualHosts validatedInventory.services;
    };

    systemd.services.caddy = {
      serviceConfig = {
        # CF_API_TOKEN=XXX
        EnvironmentFile = config.age.secrets.cloudflare.path;
      };
    };
  };
}
