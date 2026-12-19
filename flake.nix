{
  description = "Jacob's NixOS Monorepo";

  nixConfig = {
    extra-substituters = [
      "https://nix-gaming.cachix.org"
      "https://hyprland.cachix.org"
      "https://claude-code.cachix.org"
      "https://noctalia.cachix.org"
    ];
    extra-trusted-public-keys = [
      "nix-gaming.cachix.org-1:nbjlureqMbRAxR1gJ/f3hxemL9svXaZF/Ees8vCUUs4="
      "hyprland.cachix.org-1:a7pgxzMz7+chwVL3/pzj6jIBMioiJM7ypFP8PwtkuGc="
      "claude-code.cachix.org-1:YeXf2aNu7UTX8Vwrze0za1WEDS+4DuI2kVeWEE4fsRk="
      "noctalia.cachix.org-1:pCOR47nnMEo5thcxNDtzWpOxNFQsBRglJzxWPp3dkU4="
    ];
  };

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";
    nixos-hardware.url = "github:NixOS/nixos-hardware/master";
    home-manager.url = "github:nix-community/home-manager";
    home-manager.inputs.nixpkgs.follows = "nixpkgs";

    # No nixpkgs follows, so builds match hyprland.cachix.org
    hyprland.url = "github:hyprwm/Hyprland/v0.57.1";
    hyprland-plugins = {
      url = "github:hyprwm/hyprland-plugins";
      inputs.hyprland.follows = "hyprland";
    };
    # hyprland plugins
    # hyprspace = {
    #   url = "github:KZDKM/Hyprspace";
    #   inputs.hyprland.follows = "hyprland";
    # };
    # Re-enable when updated for hyprland 55
    # hyprland-easymotion = {
    #   url = "github:zakk4223/hyprland-easymotion";
    #   inputs.hyprland.follows = "hyprland";
    # };
    hyprsplit = {
      url = "github:shezdy/hyprsplit";
      inputs.hyprland.follows = "hyprland";
    };
    # Dropped for now in favour of Hyprland's built-in blur variants (0.57+,
    # e.g. decoration.blur.variant = "acrylic"). Re-enable along with
    # hyprglassPlugin in shared/graphical/modules/hyprland/home.nix.
    # hyprglass = {
    #   url = "github:hyprnux/hyprglass/v1.1.1";
    #   flake = false;
    # };

    # No nixpkgs follows, so builds match noctalia.cachix.org
    noctalia.url = "github:noctalia-dev/noctalia";

    # Alternative quickshell-based desktop shells, for trying out alongside noctalia.
    # See shared/graphical/modules/{caelestia,dank-material-shell}.
    caelestia-shell = {
      url = "github:caelestia-dots/shell";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # No nixpkgs follows: its flake needs a newer `go` than our pinned nixpkgs ships.
    dank-material-shell.url = "github:AvengeMedia/DankMaterialShell/stable";

    nix-vscode-extensions.url = "github:nix-community/nix-vscode-extensions";

    # Hyprland plugin source, tracking upstream main. A flake input (not
    # fetchFromGitHub rev = "main") so flake.lock pins the commit + hash:
    # the old fixed sha256 broke fresh builds every time upstream pushed
    # (hash mismatch, 2026-12-12). `nix flake update` moves it forward.
    split-monitor-workspaces = {
      url = "github:zjeffer/split-monitor-workspaces";
      flake = false;
    };

    # Server specific
    disko.url = "github:nix-community/disko";
    disko.inputs.nixpkgs.follows = "nixpkgs";

    # WSL specific
    nixos-wsl.url = "github:nix-community/NixOS-WSL/main";
    nixos-wsl.inputs.nixpkgs.follows = "nixpkgs";

    lazyvim-starter = {
      url = "github:LazyVim/starter";
      flake = false;
    };

    claude-code-nix.url = "github:sadjow/claude-code-nix";
    # nixpkgs' mcp-nixos (2.4.3) still scrapes home-manager's options.xhtml,
    # which became a redirect stub - every home-manager lookup came back
    # empty (Dec 2026). 3.0+ reads print.html. Drop this once nixpkgs ships 3.x.
    mcp-nixos = {
      url = "github:utensils/mcp-nixos/v3.1.1";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Claude Code skills plugin, declared here rather than installed from the
    # marketplace by hand - the server's Remote Control sessions never had it.
    superpowers = {
      url = "github:obra/superpowers";
      flake = false;
    };

    nixcord.url = "github:FlameFlag/nixcord";

    spicetify-nix = {
      url = "github:Gerg-L/spicetify-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix-gaming = {
      url = "github:fufexan/nix-gaming";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    zen-browser = {
      url = "github:youwen5/zen-browser-flake";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    attic = {
      url = "github:zhaofengli/attic";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    git-hooks = {
      url = "github:cachix/git-hooks.nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix-obsidian-extensions = {
      url = "github:karaolidis/nix-obsidian-extensions";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Not in nixpkgs. Its x86_64-darwin-only nixpkgs input is never used on
    # Linux, so point it at ours too rather than locking a second nixpkgs.
    webos-dev-manager = {
      url = "github:webosbrew/dev-manager-desktop";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.nixpkgs-x86-darwin.follows = "nixpkgs";
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      nixos-hardware,
      home-manager,
      disko,
      git-hooks,
      ...
    }@inputs:
    let
      # Systems this repo is edited/developed from (drives devShells/checks below).
      # NixOS build targets (nixosConfigurations) declare their own `system` and don't need an entry here.
      devSystems = [
        "x86_64-linux"
        "aarch64-linux"
      ];
    in
    {
      nixosConfigurations = {
        # LAPTOP CONFIG
        nixos-laptop = nixpkgs.lib.nixosSystem {
          system = "x86_64-linux";
          specialArgs = { inherit inputs self; };
          modules = [
            # Host-specific configurations
            ./nixos-laptop/configuration.nix
            ./nixos-laptop/hardware-configuration.nix
            nixos-hardware.nixosModules.lenovo-thinkpad-e15-intel

            # Shared configurations
            ./shared/configuration.nix
            ./shared/graphical/configuration.nix
            ./shared/graphical/modules/hyprland/configuration.nix
            ./shared/modules/attic-push/attic-push.nix
            ./shared/modules/makemkv/makemkv.nix

            # Home Manager
            home-manager.nixosModules.home-manager
            {
              home-manager = {
                useGlobalPkgs = true;
                useUserPackages = true;
                extraSpecialArgs = { inherit inputs self; };
                backupFileExtension = "backup";
                users.jacob = {
                  imports = [
                    ./nixos-laptop/home.nix
                    ./shared/home.nix
                    ./shared/graphical/home.nix
                    ./shared/graphical/modules/kitty/kitty.nix
                    ./shared/graphical/modules/wayle/wayle.nix
                    ./shared/graphical/modules/quickshell/quickshell.nix
                    ./nixos-laptop/modules/hyprland/home.nix
                  ];
                };
              };
            }
          ];
        };

        # SERVER CONFIG
        nixos-server = nixpkgs.lib.nixosSystem {
          system = "x86_64-linux";
          specialArgs = { inherit inputs self; };
          modules = [
            # Host-specific configurations
            disko.nixosModules.disko
            inputs.attic.nixosModules.atticd
            ./nixos-server/configuration.nix
            ./nixos-server/disk-config.nix
            ./nixos-server/media-disk.nix
            ./nixos-server/modules/jellyfin/jellyfin.nix
            ./nixos-server/modules/homepage/homepage.nix
            ./nixos-server/modules/calibre-web/calibre-web.nix
            ./nixos-server/modules/attic/attic.nix
            ./nixos-server/modules/caddy/caddy.nix
            ./nixos-server/modules/scrutiny/scrutiny.nix
            ./nixos-server/modules/hwmon-log/hwmon-log.nix
            ./nixos-server/modules/backup/backup.nix
            ./nixos-server/modules/claude-remote/claude-remote.nix

            # Shared configurations
            ./shared/configuration.nix
            ./shared/modules/pihole/pihole.nix
            ./shared/modules/attic-push/attic-push.nix
            ./shared/modules/makemkv/makemkv.nix
            ./shared/modules/tailscale/tailscale.nix

            # Home Manager
            home-manager.nixosModules.home-manager
            {
              home-manager = {
                useGlobalPkgs = true;
                useUserPackages = true;
                extraSpecialArgs = { inherit inputs self; };
                backupFileExtension = "backup";
                users.jacob = {
                  imports = [
                    ./nixos-server/home.nix
                    ./shared/home.nix
                  ];
                };
              };
            }
          ];
        };

        # WSL CONFIG
        nixos-wsl = nixpkgs.lib.nixosSystem {
          system = "x86_64-linux";
          specialArgs = { inherit inputs self; };
          modules = [
            # Host-specific configurations
            ./nixos-wsl/configuration.nix

            # Shared configurations
            ./shared/configuration.nix

            # Home Manager
            home-manager.nixosModules.home-manager
            {
              home-manager = {
                useGlobalPkgs = true;
                useUserPackages = true;
                extraSpecialArgs = { inherit inputs self; };
                backupFileExtension = "backup";
                users.jacob = {
                  imports = [
                    ./nixos-wsl/home.nix
                    ./shared/home.nix
                    ./shared/graphical/modules/kitty/kitty.nix
                  ];
                };
              };
            }
          ];
        };

        # PC CONFIG
        nixos-pc = nixpkgs.lib.nixosSystem {
          system = "x86_64-linux";
          specialArgs = { inherit inputs self; };
          modules = [
            # Host-specific configurations
            ./nixos-pc/configuration.nix
            ./nixos-pc/hardware-configuration.nix

            # Shared configurations
            ./shared/configuration.nix
            ./shared/graphical/configuration.nix
            ./shared/graphical/modules/hyprland/configuration.nix
            ./shared/modules/attic-push/attic-push.nix
            inputs.nix-gaming.nixosModules.platformOptimizations
            inputs.nix-gaming.nixosModules.pipewireLowLatency

            # Home Manager
            home-manager.nixosModules.home-manager
            {
              home-manager = {
                useGlobalPkgs = true;
                useUserPackages = true;
                extraSpecialArgs = { inherit inputs self; };
                backupFileExtension = "backup";
                users.jacob = {
                  imports = [
                    ./nixos-pc/home.nix
                    ./shared/home.nix
                    ./shared/graphical/home.nix
                    ./shared/graphical/modules/kitty/kitty.nix
                    ./shared/graphical/modules/wayle/wayle.nix
                    ./shared/graphical/modules/quickshell/quickshell.nix
                    ./nixos-pc/modules/hyprland/home.nix
                  ];
                };
              };
            }
          ];
        };

        # PI-HOLE CONFIG (Raspberry Pi 5)
        nixos-pihole = nixpkgs.lib.nixosSystem {
          system = "aarch64-linux";
          specialArgs = { inherit inputs self; };
          modules = [
            # Host-specific configuration
            nixos-hardware.nixosModules.raspberry-pi-5
            "${nixpkgs}/nixos/modules/installer/sd-card/sd-image-aarch64.nix"
            ./nixos-pihole/configuration.nix
            ./shared/modules/pi-wifi/pi-wifi.nix
            ./nixos-pihole/pi-hole.nix

            # Shared configurations
            ./shared/configuration.nix
            ./shared/modules/pihole/pihole.nix
            ./shared/modules/tailscale/tailscale.nix

            # Home Manager
            home-manager.nixosModules.home-manager
            {
              home-manager = {
                useGlobalPkgs = true;
                useUserPackages = true;
                extraSpecialArgs = { inherit inputs self; };
                users.jacob = {
                  imports = [
                    ./shared/home-base.nix
                  ];
                };
              };
            }
          ];
        };

        # PARENTS EXIT NODE CONFIG (Raspberry Pi 3B)
        nixos-parents = nixpkgs.lib.nixosSystem {
          system = "aarch64-linux";
          specialArgs = { inherit inputs self; };
          modules = [
            # Host-specific configuration
            nixos-hardware.nixosModules.raspberry-pi-3
            "${nixpkgs}/nixos/modules/installer/sd-card/sd-image-aarch64.nix"
            ./nixos-parents/configuration.nix
            ./nixos-parents/server-watch.nix
            ./shared/modules/pi-wifi/pi-wifi.nix

            # Shared configurations
            ./shared/configuration.nix
            ./shared/modules/tailscale/tailscale.nix

            # Home Manager
            home-manager.nixosModules.home-manager
            {
              home-manager = {
                useGlobalPkgs = true;
                useUserPackages = true;
                extraSpecialArgs = { inherit inputs self; };
                users.jacob = {
                  imports = [
                    ./shared/home-base.nix
                  ];
                };
              };
            }
          ];
        };

        # 3D PRINTER CONFIG (Raspberry Pi 3B) - Klipper/Moonraker/Mainsail for the Sovol SV06
        nixos-printer = nixpkgs.lib.nixosSystem {
          system = "aarch64-linux";
          specialArgs = { inherit inputs self; };
          modules = [
            # Host-specific configuration
            nixos-hardware.nixosModules.raspberry-pi-3
            "${nixpkgs}/nixos/modules/installer/sd-card/sd-image-aarch64.nix"
            ./nixos-printer/configuration.nix
            ./shared/modules/pi-wifi/pi-wifi.nix

            # Shared configurations
            ./shared/configuration.nix

            # Home Manager
            home-manager.nixosModules.home-manager
            {
              home-manager = {
                useGlobalPkgs = true;
                useUserPackages = true;
                extraSpecialArgs = { inherit inputs self; };
                users.jacob = {
                  imports = [
                    ./shared/home-base.nix
                  ];
                };
              };
            }
          ];
        };
      };

      checks = nixpkgs.lib.genAttrs devSystems (system: {
        pre-commit-check = git-hooks.lib.${system}.run {
          src = ./.;
          hooks = {
            nixfmt.enable = true;
            deadnix.enable = true;
            statix.enable = true;
          };
        };
      });

      devShells = nixpkgs.lib.genAttrs devSystems (system: {
        default = nixpkgs.legacyPackages.${system}.mkShell {
          inherit (self.checks.${system}.pre-commit-check) shellHook;
        };
      });
    };
}
