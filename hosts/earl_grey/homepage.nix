# Homepage (gethomepage.dev) dashboard at my.<publicDomain>. Groups and links
# come from homelab/inventory.nix; icons are dashboard-icons names (fetched
# by the browser from jsDelivr) or mdi-* names. Caddy proxies to it and serves
# the wallpaper (hosts/earl_grey/caddy.nix).
#
# The look is Nord over Omarchy's Nord "Black Moon" wallpaper: each group is
# one panel with its services as rows. Homepage has no Nord palette, so
# customCSS restyles its slate theme using Homepage's own class names.
{lib, ...}: let
  inventory = import ../../homelab/inventory.nix;
  homelab = import ../../homelab/lib.nix {inherit lib;};
  validatedInventory = homelab.validate inventory;
  servicesById = homelab.serviceById validatedInventory;
  service = servicesById.my;
  categories = validatedInventory.dashboard.categories;
in {
  services.homepage-dashboard = {
    enable = true;
    listenPort = service.port;
    allowedHosts = lib.concatStringsSep "," [
      "my.${validatedInventory.meta.publicDomain}"
      "my.${validatedInventory.meta.localDomain}"
    ];

    settings = {
      title = "Yanda's home dashboard";
      description = "Hey hey";
      theme = "dark";
      color = "slate";
      headerStyle = "clean";
      statusStyle = "dot";
      hideVersion = true;
      # Creates the #background element; customCSS sets the image and tint.
      background.image = "/wallpaper.jpg";
    };

    widgets = [
      {
        greeting = {
          text_size = "3xl";
          text = "Yanda's home dashboard";
        };
      }
      {
        datetime = {
          format = {
            dateStyle = "medium";
            timeStyle = "short";
          };
        };
      }
      {
        resources = {
          label = "Earl Grey";
          cpu = true;
          memory = true;
          disk = "/";
        };
      }
    ];

    services =
      map (category: {
        ${category.name} =
          map (serviceId: homelab.dashboardItem validatedInventory servicesById.${serviceId})
          category.serviceIds;
      })
      categories;

    customCSS = ''
      :root {
        --nord0: #2e3440;
        --nord1: #3b4252;
        --nord2: #434c5e;
        --nord3: #4c566a;
        --nord4: #d8dee9;
        --nord6: #eceff4;
        --nord8: #88c0d0;
        --nord-muted: #c3cad6;
      }

      body {
        background-color: var(--nord0);
        font-family: system-ui, -apple-system, "Segoe UI", sans-serif;
      }

      /* Wallpaper with a Nord tint, darker at the top behind the header. */
      #background {
        background-image:
          linear-gradient(180deg, rgb(46 52 64 / 0.55) 0%, rgb(46 52 64 / 0.15) 45%, rgb(46 52 64 / 0.35) 100%),
          url("/wallpaper.jpg") !important;
        background-size: cover;
        background-position: center;
      }

      #information-widgets,
      .information-widget-greeting span {
        color: var(--nord6);
        text-shadow: 0 1px 12px rgb(0 0 0 / 0.6);
      }
      .information-widget-greeting span {
        font-weight: 700;
        letter-spacing: -0.01em;
      }

      /* Each group is one panel; the group's padding is the gutter. */
      .services-group {
        position: relative;
        isolation: isolate;
        padding: 14px 18px 8px !important;
        margin-bottom: 8px;
      }
      .services-group::before {
        content: "";
        position: absolute;
        inset: 0 6px;
        z-index: -1;
        background: rgb(59 66 82 / 0.88);
        border: 1px solid rgb(76 86 106 / 0.8);
        border-radius: 14px;
        box-shadow: 0 16px 40px rgb(0 0 0 / 0.3);
        backdrop-filter: blur(12px);
        -webkit-backdrop-filter: blur(12px);
      }
      .service-group-name {
        color: var(--nord8) !important;
        font-size: 13px !important;
        font-weight: 700 !important;
        letter-spacing: 0.06em;
        text-transform: uppercase;
      }
      .services-list {
        margin-top: 6px !important;
      }

      /* Services are rows inside the panel rather than separate cards. */
      .service-card {
        background: transparent !important;
        box-shadow: none !important;
        border-radius: 0 !important;
        border-top: 1px solid rgb(76 86 106 / 0.7);
        margin: 0 !important;
        padding: 4px 0 !important;
      }
      .service-card:hover {
        background: rgb(236 239 244 / 0.04) !important;
      }
      .service-name {
        color: var(--nord6);
        font-size: 15px;
        font-weight: 600;
      }
      .service-description {
        color: var(--nord-muted) !important;
        font-size: 13px;
        font-weight: 400;
      }
    '';
  };
}
