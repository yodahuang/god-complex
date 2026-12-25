{modulesPath, ...}: let
  profilePath = "/var/lib/pogo-mihomo/config.yaml";
in {
  imports = [(modulesPath + "/installer/sd-card/sd-image-aarch64.nix")];

  networking.hostName = "pogo";
  networking.useDHCP = true;
  networking.firewall.interfaces.tailscale0.allowedTCPPorts = [22];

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
    configFile = profilePath;
  };

  # The Passwall profile contains credentials and is installed over SSH.
  systemd.tmpfiles.rules = ["d /var/lib/pogo-mihomo 0700 root root -"];
  systemd.services.mihomo.unitConfig.ConditionPathExists = profilePath;

  system.stateVersion = "26.11";
}
