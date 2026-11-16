{
  config,
  pkgs,
  lib,
  ...
}: let
  inventory = import ../../homelab/inventory.nix;
  homelab = import ../../homelab/lib.nix {inherit lib;};
  validatedInventory = homelab.validate inventory;
  service = (homelab.serviceById validatedInventory).beszel;
  agentPort = 45876;

  # Systems are declared here rather than added in the web UI: the hub syncs
  # beszel_data/config.yml on every start and deletes systems missing from it.
  # Systems without `users` go to the first account, and the hub exits if
  # there is no account yet, so config.yml is installed only once one exists:
  # after creating the admin account, restart beszel-hub once to add them.
  systemsConfig = (pkgs.formats.yaml {}).generate "beszel-config.yml" {
    systems =
      map (nodeId: let
        node = validatedInventory.nodes.${nodeId};
      in {
        name = node.displayName;
        host =
          if nodeId == validatedInventory.meta.ingressNode
          then "127.0.0.1"
          else node.lan.desiredIPv4;
        port = agentPort;
      })
      validatedInventory.monitoring.beszelNodes;
  };

  # The hub's SSH key is pre-generated so agents can pin its public half
  # (homelab/beszel-hub.pub) before the hub has ever run.
  installState = pkgs.writeShellScript "beszel-hub-install-state" ''
    ${pkgs.coreutils}/bin/install -D -m 0600 "$CREDENTIALS_DIRECTORY/hub-key" beszel_data/id_ed25519
    users=$(${pkgs.sqlite}/bin/sqlite3 beszel_data/data.db 'SELECT count(*) FROM users' 2>/dev/null || echo 0)
    if [ "$users" -gt 0 ]; then
      ${pkgs.coreutils}/bin/install -m 0600 ${systemsConfig} beszel_data/config.yml
    else
      ${pkgs.coreutils}/bin/rm -f beszel_data/config.yml
    fi
  '';
in {
  imports = [../../nixos/beszel-agent.nix];

  age.secrets.beszel-hub-key.file = ../../secrets/beszel-hub-key.age;

  services.beszel.hub = {
    enable = true;
    host = "127.0.0.1";
    port = service.port;
    # Used for links in alert notifications.
    environment.APP_URL = homelab.serviceUrl validatedInventory service;
  };

  systemd.services.beszel-hub.serviceConfig = {
    LoadCredential = "hub-key:${config.age.secrets.beszel-hub-key.path}";
    ExecStartPre = lib.mkBefore ["${installState}"];
  };

  # The hub polls this node's agent over loopback only.
  services.beszel.agent.environment.LISTEN = "127.0.0.1:${toString agentPort}";
}
