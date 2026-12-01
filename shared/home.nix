{
  pkgs,
  inputs,
  ...
}:

{
  imports = [
    "${inputs.self}/shared/home-base.nix"
    "${inputs.self}/shared/modules/neovim/neovim.nix"
  ];

  config = {
    home.sessionVariables = {
      BROWSER = "firefox";
      DEFAULT_BROWSER = "firefox";
      NPM_CONFIG_PREFIX = "$HOME/.npm-global";
      PATH = "$HOME/.npm-global/bin:$PATH";
      GTK_THEME = "Adwaita:dark"; # Force dark mode for GTK/Electron/Chrome applications
    };

    programs = {
      # Environment variable manager for project directories
      direnv = {
        enable = true;
        enableZshIntegration = true;
        nix-direnv.enable = true; # Enables the faster, caching Nix integration
      };

      # Replaces zsh history
      atuin = {
        enable = true;
        enableZshIntegration = true;
      };

      yazi = {
        enable = true;
        enableZshIntegration = true;
        shellWrapperName = "y";
      };

      pay-respects = {
        enable = true;
        enableZshIntegration = true;
      };

      nix-index = {
        enable = true;
        enableZshIntegration = true;
      };

      claude-code = {
        enable = true;
        package = inputs.claude-code-nix.packages.${pkgs.stdenv.hostPlatform.system}.default;
        settings = {
          permissions.defaultMode = "default";
          theme = "dark";
          enabledPlugins = {
            "superpowers@claude-plugins-official" = true;
          };
        };
      };
    };

    home.packages = with pkgs; [
      # Dev Tools
      nodejs
      lua
      pnpm
      python3
      gcc
      gnumake
      nmap
    ];
  };
}
