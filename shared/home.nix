{
  pkgs,
  inputs,
  ...
}:

let
  # Claude Code's twin of conform.nvim's on-save chain (neovim/nix-lang.lua):
  # after Claude edits a .nix file, deadnix + statix fix it in place, then
  # nixfmt. Anything left that can't be auto-fixed (or a parse error) goes
  # back to Claude via exit 2 so it fixes it before moving on.
  nixLintHook = pkgs.writeShellScript "claude-nix-lint" ''
    file=$(${pkgs.jq}/bin/jq -r '.tool_input.file_path // empty')
    case "$file" in
      */hardware-configuration.nix) exit 0 ;; # generated, see nix-lang.lua
      *.nix) [ -f "$file" ] || exit 0 ;;
      *) exit 0 ;;
    esac

    ${pkgs.deadnix}/bin/deadnix --edit "$file" >/dev/null 2>&1
    ${pkgs.statix}/bin/statix fix "$file" >/dev/null 2>&1
    if ! out=$(${pkgs.nixfmt}/bin/nixfmt "$file" 2>&1); then
      printf 'nixfmt failed on %s:\n%s\n' "$file" "$out" >&2
      exit 2
    fi

    out=$(
      ${pkgs.statix}/bin/statix check -o errfmt "$file" 2>&1
      ${pkgs.deadnix}/bin/deadnix --fail "$file" 2>&1
    ) || {
      printf 'Lint issues left in %s after auto-fix:\n%s\n' "$file" "$out" >&2
      exit 2
    }
  '';
in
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
      # fzf (home-base.nix) and Atuin both bind Ctrl-R; Atuin always won since
      # it's sourced later. Say so explicitly - home-manager warns otherwise.
      fzf.historyWidget.command = "";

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
          # Claude Code's shell snapshot replays zoxide's functions but not
          # zsh's chpwd hook list, so zoxide's "initialize me at the end of
          # .zshrc" check misfires on every `cd` no matter where init runs.
          env._ZO_DOCTOR = "0";
          theme = "dark";
          hooks.PostToolUse = [
            {
              matcher = "Edit|Write|MultiEdit";
              hooks = [
                {
                  type = "command";
                  command = "${nixLintHook}";
                }
              ];
            }
          ];
        };
        # Live lookups of nixpkgs packages and NixOS / home-manager options,
        # instead of Claude guessing option names from training data.
        mcpServers.nixos = {
          type = "stdio";
          # See the mcp-nixos input in flake.nix for why not pkgs.mcp-nixos.
          command = "${inputs.mcp-nixos.lib.mkMcpNixos { inherit pkgs; }}/bin/mcp-nixos";
        };
        # Replaces the marketplace install ("superpowers@claude-plugins-official"
        # in enabledPlugins), which existed only on machines where it had been
        # installed by hand. Loaded via --plugin-dir, and on the server's Remote
        # Control sessions via CLAUDE_CODE_PLUGIN_DIRS (claude-remote module).
        plugins.superpowers = inputs.superpowers;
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
      gh
    ];
  };
}
