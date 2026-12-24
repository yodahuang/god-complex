{modulesPath, ...}: {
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

  system.stateVersion = "26.11";
}
