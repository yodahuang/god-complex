{
  meta = {
    localDomain = "home";
    publicDomain = "int.yanda.rocks";
    publicZone = "yanda.rocks";
    ingressNode = "earl_grey";
    # Node whose DSM OpenTofu talks to (homelab/opentofu/synology.tf).
    nasNode = "nas";
    # DSM HTTPS port (DSM's web UI is moved off 5001 here).
    dsmPort = 4201;
    unifiSite = "default";
  };

  # These are the networks known to the inventory.  The gateway for the IoT
  # network is intentionally left out until it is confirmed from UniFi.
  networks = {
    home = {
      cidr = "192.168.1.0/24";
      gateway = "192.168.1.1";
      # UniFi's internal network ID used by the fixed-IP client endpoint.
      unifiId = "68831ebb83b606252f6bf0ae";
    };
    iot = {
      cidr = "192.168.4.0/24";
    };
  };

  # This is desired state, not a copy of live DHCP or Tailscale observations.
  # reservationMac is the hardware identity UniFi uses for a fixed-IP record;
  # null means the device has not been safely identified yet.
  nodes = {
    earl_grey = {
      displayName = "Earl Grey";
      lan = {
        network = "home";
        desiredIPv4 = "192.168.1.46";
        reservationMac = "e4:5f:01:67:99:1c";
      };
      tailscale = {
        enabled = true;
        selector = "EarlGrey";
      };
    };
    studio = {
      displayName = "Studio";
      lan = {
        network = "home";
        desiredIPv4 = "192.168.1.143";
        reservationMac = "a4:fc:14:00:c1:b3";
      };
      tailscale = {
        enabled = false;
      };
    };
    nas = {
      displayName = "NAS";
      lan = {
        network = "home";
        desiredIPv4 = "192.168.1.168";
        reservationMac = "00:11:32:de:0e:bd";
      };
      tailscale = {
        # Managed by Synology, not Nix; Tailscale machine name is "dumpster".
        enabled = true;
        selector = "dumpster";
      };
    };
    reservoir = {
      displayName = "Reservoir";
      lan = null;
      tailscale = {
        enabled = true;
        selector = "Reservoir";
        ipv4 = "100.93.41.121";
      };
    };
    pogo = {
      displayName = "Pogo";
      lan = null;
      tailscale = {
        enabled = true;
        selector = "pogo";
        ipv4 = "100.89.168.101";
      };
    };
    rig = {
      displayName = "Rig";
      lan = {
        network = "home";
        desiredIPv4 = "192.168.1.124";
        reservationMac = "04:d9:f5:f4:e6:f1";
      };
      tailscale = {
        enabled = true;
        selector = "Rig";
      };
    };
    heos = {
      displayName = "HEOS";
      lan = {
        network = "home";
        desiredIPv4 = "192.168.1.198";
        reservationMac = "00:06:78:f5:38:e4"; # Denon AVR-X3700H
      };
      tailscale = {
        enabled = false;
      };
    };
    homepod = {
      displayName = "HomePod mini";
      lan = {
        network = "home";
        # Home Assistant's firewall rule for AirPlay callbacks trusts this IP.
        desiredIPv4 = "192.168.1.251";
        reservationMac = "04:99:b9:8b:87:8d";
      };
      tailscale = {
        enabled = false;
      };
    };
  };

  tvs.green-mirror = {
    adbHost = "reservoir";
    model = "sabrina";
  };
  tvs.mi-box-s = {
    adbHost = "reservoir";
    model = "twilight";
    apps.surfboard = {
      package = "com.getsurfboard";
      versionCode = 10;
      url = "https://github.com/getsurfboard/surfboard/releases/download/tv-1.3.0/tv-armeabi-v7a-release.apk";
      sha256 = "ad8bbf39276aa175a69037f89af4d213065f2fee97327c977cf4ded5113de6ad";
    };
  };

  # Services are defined once.  Caddy and Homepage derive their hostnames and
  # URLs from this list, so a backend host/IP is never repeated in either UI
  # configuration.
  services = [
    {
      id = "my";
      name = "Dashboard";
      node = "earl_grey";
      port = 8082;
      caddy = {kind = "homepage";};
    }
    {
      id = "hermes";
      name = "Hermes Agent";
      node = "studio";
      port = 9119;
      caddy = {
        kind = "reverseProxy";
        setHostToBackend = true;
      };
      dashboard = {
        category = "Apps & files";
        iconPath = "/favicon.ico";
        subtitle = "Web console and message bridge";
      };
    }
    {
      id = "pages";
      name = "Static Sites";
      node = "earl_grey";
      caddy = {kind = "pages";};
      dashboard = {
        category = "Apps & files";
        icon = "mdi-web";
        subtitle = "Upload and manage family sites";
        path = "/admin/";
      };
    }
    {
      id = "pixiv";
      name = "Pixiv Viewer";
      node = "earl_grey";
      caddy = {
        kind = "staticSite";
        site = "pixiv";
        # Same-origin transports for the PWA. The app rewrites Pixiv API calls
        # to /pixiv-app-api, /pixiv-oauth and /pixiv-image in development;
        # production needs the equivalent reverse proxies here. kind selects
        # the header policy in hosts/earl_grey/caddy.nix.
        proxies = [
          {
            path = "/pixiv-app-api/*";
            upstream = "https://app-api.pixiv.net";
            host = "app-api.pixiv.net";
            kind = "pixivApp";
          }
          {
            path = "/pixiv-oauth/*";
            upstream = "https://oauth.secure.pixiv.net";
            host = "oauth.secure.pixiv.net";
            kind = "pixivApp";
          }
          {
            path = "/pixiv-image/*";
            upstream = "https://i.pximg.net";
            host = "i.pximg.net";
            kind = "pixivImage";
          }
        ];
      };
      dashboard = {
        category = "Apps & files";
        iconPath = "/img/icons/apple-touch-icon-152x152.png";
        subtitle = "Manga reader with AI translation";
      };
    }
    {
      # Semantic translation service on the Mac Studio. The PWA calls it
      # through Caddy so the HTTPS bundle never talks plain HTTP.
      id = "semantic";
      name = "Semantic Translation";
      node = "studio";
      port = 8790;
      caddy = {
        kind = "reverseProxy";
        setHostToBackend = true;
      };
    }
    {
      id = "adguard";
      name = "AdGuard Home";
      node = "earl_grey";
      port = 1080;
      caddy = {kind = "reverseProxy";};
      dashboard = {
        category = "Home management";
        icon = "adguard-home.png";
      };
    }
    {
      id = "radarr";
      name = "Radarr";
      node = "nas";
      port = 7878;
      caddy = {kind = "reverseProxy";};
      dashboard = {
        category = "Theatre";
        monitorPath = "/ping";
        icon = "radarr.png";
        subtitle = "Get movies";
      };
    }
    {
      id = "bazarr";
      name = "Bazarr";
      node = "nas";
      port = 6767;
      caddy = {kind = "reverseProxy";};
      dashboard = {
        category = "Theatre";
        icon = "bazarr.png";
        subtitle = "Get subtitles";
      };
    }
    {
      id = "sonarr";
      name = "Sonarr";
      node = "nas";
      port = 8989;
      caddy = {kind = "reverseProxy";};
      dashboard = {
        category = "Theatre";
        monitorPath = "/ping";
        icon = "sonarr.png";
      };
    }
    {
      id = "plex";
      name = "Plex";
      node = "nas";
      port = 32400;
      caddy = {kind = "reverseProxy";};
      dashboard = {
        category = "Theatre";
        monitorPath = "/identity";
        icon = "plex.png";
        subtitle = "Movies";
      };
    }
    {
      id = "jellyfin";
      name = "Jellyfin";
      node = "nas";
      port = 8096;
      caddy = {kind = "reverseProxy";};
      dashboard = {
        category = "Theatre";
        icon = "jellyfin.png";
        subtitle = "Vlogs";
      };
    }
    {
      id = "home-assistant";
      name = "Home Assistant";
      node = "earl_grey";
      port = 8123;
      caddy = {kind = "reverseProxy";};
      dashboard = {
        category = "Home management";
        icon = "home-assistant.png";
        subtitle = "One place to store them all";
      };
    }
    {
      id = "homebridge";
      name = "HomeBridge";
      node = "earl_grey";
      port = 8581;
      caddy = {kind = "reverseProxy";};
      dashboard = {
        category = "Home management";
        icon = "homebridge.png";
        subtitle = "Username and password are both admin";
      };
    }
    {
      id = "nas";
      name = "NAS";
      node = "nas";
      port = 4200;
      caddy = {kind = "reverseProxy";};
      dashboard = {
        category = "Apps & files";
        icon = "synology.png";
        subtitle = "One NAS to host them all";
      };
    }
    {
      id = "reservoir";
      name = "Reservoir DSM";
      node = "reservoir";
      port = 5000;
      caddy = {
        kind = "reverseProxy";
        private = true;
      };
      dashboard = {
        category = "Parents' house";
        icon = "synology.png";
        subtitle = "Synology NAS in China";
      };
    }
    {
      id = "metacubexd";
      name = "MetaCubeXD";
      node = "reservoir";
      port = 18080;
      caddy = {
        kind = "reverseProxy";
        private = true;
        clashApiPort = 19090;
      };
      dashboard = {
        category = "Parents' house";
        iconPath = "/apple-touch-icon-180x180.png";
        subtitle = "Reservoir's Mihomo dashboard";
      };
    }
    {
      id = "pogo-metacubexd";
      name = "Pogo Proxy";
      node = "pogo";
      # Mihomo's external controller; the dashboard is its bundled /ui/.
      port = 9090;
      caddy = {
        kind = "reverseProxy";
        private = true;
      };
      dashboard = {
        category = "Parents' house";
        iconPath = "/ui/apple-touch-icon-180x180.png";
        subtitle = "Pogo's Mihomo dashboard";
        path = "/ui/";
      };
    }
    {
      id = "reservoir-jellyfin";
      name = "Jellyfin";
      node = "reservoir";
      port = 8096;
      caddy = {
        kind = "reverseProxy";
        private = true;
      };
      dashboard = {
        category = "Parents' house";
        icon = "jellyfin.png";
        subtitle = "Reservoir's media library";
      };
    }
    {
      id = "notifiarr";
      name = "Notifiarr";
      node = "nas";
      port = 5454;
      caddy = {kind = "reverseProxy";};
      dashboard = {
        category = "Downloads";
        icon = "notifiarr.png";
        subtitle = "Notification settings";
      };
    }
    {
      id = "paperless";
      name = "Paperless";
      node = "nas";
      port = 8000;
      caddy = {kind = "reverseProxy";};
      dashboard = {
        category = "Apps & files";
        icon = "paperless-ngx.png";
        subtitle = "The (not) paperless docs";
      };
    }
    {
      id = "sabnzbd";
      name = "SABnzbd";
      node = "nas";
      port = 8080;
      caddy = {kind = "reverseProxy";};
      dashboard = {
        category = "Downloads";
        icon = "sabnzbd.png";
        subtitle = "Download manager";
      };
    }
    {
      id = "jdownloader";
      name = "JDownloader";
      node = "nas";
      port = 5800;
      caddy = {kind = "reverseProxy";};
      dashboard = {
        category = "Downloads";
        icon = "jdownloader.png";
        subtitle = "Filehost downloads";
      };
    }
    {
      id = "power";
      name = "Power";
      node = "nas";
      port = 9999;
      caddy = {kind = "reverseProxy";};
    }
    {
      id = "beszel";
      name = "Beszel";
      node = "earl_grey";
      port = 8090;
      caddy = {kind = "reverseProxy";};
      dashboard = {
        category = "Home management";
        icon = "beszel.png";
        subtitle = "Machine health and alerts";
      };
    }
    {
      id = "chocolate";
      name = "Chocolate";
      node = "earl_grey";
      port = 8000;
      caddy = {kind = "reverseProxy";};
      dashboard = {
        category = "Home management";
        iconPath = "/favicon.svg";
        subtitle = "Vestaboard controller";
      };
    }
  ];

  # Nodes the Beszel hub polls. The hub connects to each agent on its LAN
  # address (port 45876); the ingress node is polled over localhost.
  monitoring.beszelNodes = ["earl_grey" "studio" "rig" "nas"];

  dashboard = {
    categories = [
      {
        name = "Theatre";
        serviceIds = ["radarr" "sonarr" "bazarr" "plex" "jellyfin"];
      }
      {
        name = "Downloads";
        serviceIds = ["sabnzbd" "jdownloader" "notifiarr"];
      }
      {
        name = "Home management";
        serviceIds = ["home-assistant" "homebridge" "adguard" "beszel" "chocolate"];
      }
      {
        name = "Apps & files";
        serviceIds = ["nas" "paperless" "pages" "pixiv" "hermes"];
      }
      {
        name = "Parents' house";
        serviceIds = ["reservoir" "metacubexd" "pogo-metacubexd" "reservoir-jellyfin"];
      }
    ];
  };
}
