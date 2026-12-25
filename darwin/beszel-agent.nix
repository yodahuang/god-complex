# Beszel agent for macOS nodes; nix-darwin has no module for it. The hub on
# Earl Grey connects in over SSH on port 45876 and authenticates with the key
# in homelab/beszel-hub.pub, so the agent holds no secrets. macmon reports
# Apple GPU usage without root, so the agent runs as the primary user.
{
  config,
  pkgs,
  lib,
  ...
}: let
  user = config.system.primaryUser;
  home = config.users.users.${user}.home;
in {
  # The command option waits for /nix/store before starting the agent at boot.
  launchd.daemons.beszel-agent.command = lib.escapeShellArg "${pkgs.beszel}/bin/beszel-agent";
  launchd.daemons.beszel-agent.serviceConfig = {
    UserName = user;
    RunAtLoad = true;
    KeepAlive = true;
    EnvironmentVariables = {
      KEY = lib.fileContents ../homelab/beszel-hub.pub;
      DATA_DIR = "${home}/.local/state/beszel-agent";
      GPU_COLLECTOR = "macmon";
      PATH = "${pkgs.macmon}/bin:/usr/bin:/bin:/usr/sbin:/sbin";
    };
    StandardOutPath = "${home}/Library/Logs/beszel-agent.log";
    StandardErrorPath = "${home}/Library/Logs/beszel-agent.log";
  };
}
