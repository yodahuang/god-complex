{
  pkgs,
  desiredManifest,
  apiKeyPath,
  cloudflareEnvPath,
  synologyEnvPath,
  reservoirDsmEnvPath,
}: let
  manifest = pkgs.writeText "homelab-manifest.json" (builtins.toJSON desiredManifest);
  dsmProvider = pkgs.callPackage ../pkgs/synology-dsm-provider {};
  providerConfig = pkgs.writeText "homelab-tofu.tfrc" ''
    provider_installation {
      dev_overrides {
        "registry.terraform.io/batonogov/synology-dsm" = "${dsmProvider}/bin"
      }
      direct {}
    }
  '';

  app = pkgs.writeShellApplication {
    name = "homelab";
    runtimeInputs = [pkgs.coreutils pkgs.curl pkgs.opentofu pkgs.python3 pkgs.tailscale];
    text = ''
      # The agenix paths contain a $(...) command substitution, so assign them
      # first: `export VAR=$(...)` trips shellcheck SC2155.
      unifi_api_key_file=${apiKeyPath}
      cloudflare_env_file=${cloudflareEnvPath}
      synology_env_file=${synologyEnvPath}
      reservoir_dsm_env_file=${reservoirDsmEnvPath}
      export HOMELAB_MANIFEST_FILE=${manifest}
      # A pure-flake build copies this tree into the read-only store, so .tf and
      # compose edits need a re-switch before OpenTofu reads them. `homelab
      # bump` rewrites the live checkout instead (see scripts/homelab).
      export HOMELAB_TOFU_MODULE=${builtins.toString ./opentofu}
      export HOMELAB_COMPOSE_DIR=${builtins.toString ./opentofu/compose}
      export HOMELAB_TOFU_LAUNCHER=${./scripts/homelab-tofu}
      export HOMELAB_BUMP_SCRIPT=${./scripts/bump-images}
      export UNIFI_API_KEY_FILE="''${unifi_api_key_file}"
      export CLOUDFLARE_ENV_FILE="''${cloudflare_env_file}"
      export SYNOLOGY_ENV_FILE="''${synology_env_file}"
      export RESERVOIR_DSM_ENV_FILE="''${RESERVOIR_DSM_ENV_FILE:-$reservoir_dsm_env_file}"
      # Scope the pinned, patched provider to homelab; leave global tofu config
      # and the registry provider cache untouched.
      export TF_CLI_CONFIG_FILE=${providerConfig}
      exec ${./scripts/homelab} "$@"
    '';
  };
in
  # Wrap so the shell completions ship in the package output; Home Manager picks
  # them up from share/fish/vendor_completions.d and friends.
  pkgs.symlinkJoin {
    name = "homelab";
    paths = [app];
    postBuild = ''
      install -Dm644 ${./completions/homelab.fish} $out/share/fish/vendor_completions.d/homelab.fish
      install -Dm644 ${./completions/homelab.bash} $out/share/bash-completion/completions/homelab
      install -Dm644 ${./completions/_homelab} $out/share/zsh/site-functions/_homelab
    '';
  }
