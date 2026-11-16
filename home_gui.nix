{
  config,
  pkgs,
  lib,
  flake-inputs,
  ...
}: let
  pkgs-ext = import flake-inputs.nixpkgs {
    system = pkgs.stdenv.hostPlatform.system;
    config.allowUnfree = true;
    overlays = [
      (final: prev: {
        python3 = prev.python3.override {
          packageOverrides = _pyFinal: pyPrev: {
            jedi-language-server = pyPrev.jedi-language-server.overridePythonAttrs (old: {
              # jedi-language-server 0.46.0 has not relaxed its metadata for jedi 0.20 yet.
              pythonRelaxDeps = (old.pythonRelaxDeps or []) ++ ["jedi"];
            });
          };
        };
      })
      flake-inputs.nix-vscode-extensions.overlays.default
    ];
  };
  vscode_marketplace = (pkgs-ext.forVSCodeVersion pkgs.vscode.version).vscode-marketplace;
  vscode_marketplace_release = pkgs-ext.vscode-marketplace-release;
  is_darwin = pkgs.stdenv.hostPlatform.isDarwin;
  jetbrains-mono = pkgs.callPackage ./pkgs/jetbrains-mono.nix {};
in {
  fonts.fontconfig.enable = true;

  home.packages = with pkgs;
    [
      # Fonts
      comic-mono
      jetbrains-mono
      nerd-fonts.meslo-lg
      # Apps
      obsidian
      discord
    ]
    ++ lib.optionals (!is_darwin) [
      logseq
    ];

  programs.kitty = {
    enable = true;
    font = {
      name = "Meslo";
      size = 16;
    };
    # theme = "Catppuccin-Macchiato";
    settings = {
      background_opacity = "0.8";
      background_blur = 64;
    };
  };

  programs.vscode = {
    enable = true;
    profiles.default.extensions = with vscode_marketplace;
      [
        # Look
        sainnhe.gruvbox-material
        jonathanharty.gruvbox-material-icon-theme
        catppuccin.catppuccin-vsc-icons
        catppuccin.catppuccin-vsc
        azemoh.one-monokai
        # General
        ms-vscode-remote.remote-ssh
        asvetliakov.vscode-neovim
        eamodio.gitlens
        # Tools
        # mkhl.direnv
        # Languages
        jnoortheen.nix-ide
        mattn.lisp
        tamasfe.even-better-toml
        rust-lang.rust-analyzer
        ms-python.vscode-pylance
        ms-python.python
        charliermarsh.ruff
        ms-toolsai.jupyter
        # Fun
        hoovercj.vscode-power-mode
        tonybaloney.vscode-pets
        # Markdown
        streetsidesoftware.code-spell-checker
      ]
      ++ (with vscode_marketplace_release; [
        # CoPilot
        github.copilot
      ]);
    profiles.default.userSettings = {
      "nix.enableLanguageServer" = true;
      "nix.serverPath" = "nil";
      "nix.serverSettings" = {
        nil = {
          formatting = {
            command = ["alejandra" "--quiet" "--"];
          };
        };
      };
      "workbench.iconTheme" = "catppuccin-macchiato";
      "workbench.colorTheme" = "One Monokai";
      "editor.formatOnSave" = true;
      "editor.inlineSuggest.enabled" = true;
      "editor.fontFamily" = "'Comic Mono','Droid Sans Mono', 'monospace', monosspace";
      "editor.fontSize" = 16;
      "remote.SSH.useLocalServer" = false;
      "remote.SSH.remotePlatform" = {
        "earl_grey" = "linux";
        "rig" = "linux";
        "octo" = "linux";
      };
      "extensions.autoUpdate" = false;
      "extensions.autoCheckUpdates" = false;
      "extensions.experimental.affinity" = {
        "asvetliakov.vscode-neovim" = 1;
      };
      "[python]" = {
        "editor.defaultFormatter" = "charliermarsh.ruff";
        "editor.codeActionsOnSave" = {
          "source.organizeImports" = "explicit";
        };
      };
      "vscode-neovim.neovimClean" = true;
    };
  };

  programs.firefox = {
    # https://github.com/NixOS/nixpkgs/issues/71689
    enable = !is_darwin;
    # Keep the existing profile where it is rather than migrating to the XDG
    # default that applies from home.stateVersion 26.05.
    configPath = ".mozilla/firefox";
    profiles.default = {
      id = 0;
      name = "Default";
      extensions.packages = with pkgs.nur.repos.rycee.firefox-addons; [
        darkreader
        onepassword-password-manager
        ublock-origin
        tampermonkey
      ];
      search = {
        force = true;
        engines = {
          "Kagi" = {
            urls = [{template = "https://kagi.com/search?q={searchTerms}";}];
          };
        };
        default = "Kagi";
      };
    };
  };

  programs.zed-editor = {
    enable = true;
    # nixpkgs' zed-editor is a from-source Rust build (no vendor prebuilt in
    # nixpkgs) — huge compile, huge /nix/store growth. Get the actual app from
    # the Homebrew cask (darwin/common/packages.nix) instead and just let this
    # module manage settings/extensions/keymaps.
    package = lib.mkIf is_darwin null;
    extensions = ["html" "toml" "git-firefly" "nix" "catppuccin-blur"];
    userSettings = {
      features = {
        edit_prediction_provider = "copilot";
      };
      assistant = {
        default_model = {
          provider = "copilot_chat";
          model = "claude-sonnet-4-5";
        };
        version = "2";
      };
      theme = "Catppuccin Macchiato (Blur)";
      vim_mode = true;
      ui_font_size = 16;
      buffer_font_size = 16;
      lsp = {
        nil = {
          initialization_options = {
            formatting = {
              command = ["alejandra" "--quiet" "--"];
            };
          };
        };
        rust-analyzer = {
          binary = {
            path_lookup = true;
          };
        };
        nix = {
          binary = {
            path_lookup = true;
          };
        };
      };
    };
  };

  programs.ghostty = {
    # https://github.com/NixOS/nixpkgs/issues/388984
    enable = true;
    # On Darwin this need to be from brew.
    package =
      if is_darwin
      then pkgs.writeShellScriptBin "ghostty" "" # Creates a "ghostty" executable that does nothing
      else pkgs.ghostty;
    enableFishIntegration = true;
    installBatSyntax = true;
    settings = {
      font-family = "Comic Code";
      font-size = 16;
      theme = "TokyoNight";
      background-opacity = 0.8;
      background-blur-radius = 20;
    };
  };
}
