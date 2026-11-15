let
  yanda = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIN5K1l3qutCgwLC7262LphxXg4LNSVE3EazdiOGxZSlJ";
  # For machines, get the key from /etc/ssh/
  earl_grey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIONeh5JFkxCuDO8v6wFV1AXnZfkXljwLLW9IUe63meNV root@nixos";
  rig = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAILviuLJzkvGkzW4qioVZT3rYkKhZnGSTM04H56l+tD97 root@Rig";
in {
  "cloudflare.age".publicKeys = [yanda earl_grey];
  "chocolate-bar.age".publicKeys = [yanda earl_grey];
  "wanderlog-cookie.age".publicKeys = [yanda];
  "unifi-api-key.age".publicKeys = [yanda];
  "synology.age".publicKeys = [yanda];
  "reservoir-dsm.age".publicKeys = [yanda];
  "rigplane-agent-token.age".publicKeys = [yanda rig];
  "rigplane-client-token.age".publicKeys = [yanda rig];
}
