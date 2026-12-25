{
  config,
  lib,
  modulesPath,
  pkgs,
  ...
}: let
  # Mihomo's mixed (HTTP + SOCKS5) proxy port, from mihomo-profile.yaml.
  proxyPort = 7890;
  # Clash API; it also serves MetaCubeXD under /ui/.
  controllerPort = 9090;
  profileTemplate = ./mihomo-profile.yaml;
  renderedProfile = "/run/pogo-mihomo/config.yaml";
  # The controller serves the UI under /ui/, so the page's own origin is the
  # backend, whether it is opened by Tailscale IP or through Caddy. Without
  # this, MetaCubeXD probes http://127.0.0.1:9090 and asks for an endpoint.
  metacubexd = pkgs.runCommand "metacubexd-same-origin" {} ''
    cp -r ${pkgs.metacubexd} $out
    chmod -R u+w $out
    cat > $out/config.js <<'JS'
    window.__METACUBEXD_CONFIG__ = {
      defaultBackendURL: window.location.origin,
      githubToken: "",
    }
    JS
  '';
in {
  imports = [(modulesPath + "/installer/sd-card/sd-image-aarch64.nix")];

  networking.hostName = "pogo";
  networking.useDHCP = true;
  # The proxy and controller have no auth of their own: only the tailnet may
  # reach them (Earl Grey's Caddy proxies the dashboard from there).
  networking.firewall.interfaces.tailscale0.allowedTCPPorts =
    [22]
    ++ lib.optionals config.services.mihomo.enable [proxyPort controllerPort];

  users.users.yanda = {
    isNormalUser = true;
    extraGroups = ["wheel"];
    openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIN5K1l3qutCgwLC7262LphxXg4LNSVE3EazdiOGxZSlJ"
    ];
  };
  security.sudo.wheelNeedsPassword = false;

  services.openssh = {
    enable = true;
    openFirewall = false;
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "no";
    };
  };

  services.mihomo = {
    enable = true;
    tunMode = false;
    configFile = renderedProfile;
    webui = metacubexd;
    # The profile has no external-controller; set it here so it isn't
    # buried in the profile.
    extraOpts = "-ext-ctl 0.0.0.0:${toString controllerPort}";
  };

  # The profile is plain text in the repo; only the Passwall subscription base
  # URL (it carries the account token) is a secret. It is spliced in at boot.
  age.secrets.pass-wall-url = lib.mkIf config.services.mihomo.enable {
    file = ../../secrets/pass-wall-url.age;
    mode = "0400";
  };

  systemd.services.pogo-mihomo-profile = lib.mkIf config.services.mihomo.enable {
    description = "Render Pogo's Mihomo profile with the Passwall URL";
    before = ["mihomo.service"];
    requiredBy = ["mihomo.service"];
    restartTriggers = [profileTemplate config.age.secrets.pass-wall-url.file];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      RuntimeDirectory = "pogo-mihomo";
      RuntimeDirectoryMode = "0700";
      UMask = "0077";
    };
    script = ''
      template=$(<${profileTemplate})
      url=$(<${config.age.secrets.pass-wall-url.path})
      printf '%s\n' "''${template//@PASS_WALL_URL@/"$url"}" > ${renderedProfile}
    '';
  };

  systemd.services.mihomo = lib.mkIf config.services.mihomo.enable {
    after = ["pogo-mihomo-profile.service"];
    restartTriggers = [profileTemplate config.age.secrets.pass-wall-url.file];
  };

  system.stateVersion = "26.11";
}
