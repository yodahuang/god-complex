# Beszel agent for NixOS nodes. The hub on Earl Grey connects in over SSH on
# port 45876 and authenticates with the key in homelab/beszel-hub.pub, so the
# agent holds no secrets. List the node in inventory.monitoring.beszelNodes.
{lib, ...}: {
  services.beszel.agent = {
    enable = true;
    environment.KEY = lib.fileContents ../homelab/beszel-hub.pub;
  };
}
