let
  yanda = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIN5K1l3qutCgwLC7262LphxXg4LNSVE3EazdiOGxZSlJ";
  # For machines, get the key from /etc/ssh/
  earl_grey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIONeh5JFkxCuDO8v6wFV1AXnZfkXljwLLW9IUe63meNV root@nixos";
  rig = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAILviuLJzkvGkzW4qioVZT3rYkKhZnGSTM04H56l+tD97 root@Rig";
  studio = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMg8MJk29jYac3dQNuW4mwVbOFUrhjDE8wZt8Vo9OQq8";
  pogo = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAILFjP4mK56cbhEA0L18bC0p0VOvGd7lWTAUJmioEFQEm";
in {
  "cloudflare.age".publicKeys = [yanda earl_grey];
  "chocolate-bar.age".publicKeys = [yanda earl_grey];
  "wanderlog-cookie.age".publicKeys = [yanda];
  "unifi-api-key.age".publicKeys = [yanda];
  "synology.age".publicKeys = [yanda];
  "reservoir-dsm.age".publicKeys = [yanda];
  "pass-wall-url.age".publicKeys = [yanda pogo];
  "rigplane-agent-token.age".publicKeys = [yanda rig];
  "rigplane-client-token.age".publicKeys = [yanda rig];
  # Beszel hub SSH key; the public half is homelab/beszel-hub.pub.
  "beszel-hub-key.age".publicKeys = [yanda earl_grey];
  # HOMEPAGE_VAR_* lines for the dashboard's service widgets.
  "homepage.age".publicKeys = [yanda earl_grey];
  # Alert bot, as env lines: TELEGRAM_BOT_TOKEN=... and TELEGRAM_CHAT_ID=...
  "telegram.age".publicKeys = [yanda studio earl_grey];
}
