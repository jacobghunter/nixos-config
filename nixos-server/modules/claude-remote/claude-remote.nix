{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.modules.claude-remote;
  inherit (config.users.users.${cfg.user}) home;

  # Passed to every server with `--settings`, layered over ~/.claude/settings.json.
  settingsFile = pkgs.writeText "claude-remote-settings.json" (builtins.toJSON cfg.settings);

  zellij = lib.getExe pkgs.zellij;

  # home-manager's claude wrapper hands its MCP servers (mcp-nixos) to claude
  # as `--plugin-dir` *before* the subcommand, and `claude remote-control`
  # ignores plugin flags given there ("Plugin flags before `remote-control`
  # are not used") - so Remote Control sessions had no nixos MCP. It reads
  # CLAUDE_CODE_PLUGIN_DIRS instead. home-manager keeps its plugin dir
  # private, so rebuild the same one from the user's settings.
  hmClaude = config.home-manager.users.${cfg.user}.programs.claude-code;
  jsonFile = name: value: pkgs.writeText name (builtins.toJSON value);
  hmPluginDir = pkgs.runCommand "claude-remote-hm-plugin" { } (
    ''
      install -Dm644 ${
        jsonFile "plugin.json" { name = "claude-code-home-manager"; }
      } $out/.claude-plugin/plugin.json
    ''
    + lib.optionalString (hmClaude.mcpServers != { }) ''
      install -Dm644 ${jsonFile "mcp.json" { inherit (hmClaude) mcpServers; }} $out/.mcp.json
    ''
    + lib.optionalString (hmClaude.lspServers != { }) ''
      install -Dm644 ${jsonFile "lsp.json" hmClaude.lspServers} $out/.lsp.json
    ''
  );
  pluginDirs = lib.concatMapStringsSep ":" toString (
    [ hmPluginDir ] ++ lib.attrValues hmClaude.plugins
  );

  # Each server's zellij session lives in its own runtime dir, not the
  # default $XDG_RUNTIME_DIR one - a system service has no XDG_RUNTIME_DIR, and
  # the SSH shell attaching to it must find the same socket.
  socketDir = name: "/run/claude-rc-${name}";

  # The pane runs claude, then kills its own session once claude exits: a
  # background zellij session otherwise outlives its last pane, so the unit
  # would never notice claude was gone and restart it. Before that it logs the
  # exit to the journal and holds the pane for 30s, so a startup failure (e.g.
  # not logged in) can still be read with `claude-rc-attach`.
  layout =
    name:
    let
      pane = pkgs.writeShellScript "claude-rc-${name}-pane" ''
        claude remote-control \
          --name ${lib.escapeShellArg "${config.networking.hostName}: ${name}"} \
          --spawn ${cfg.spawn} \
          --permission-mode ${lib.escapeShellArg cfg.permissionMode} \
          --settings ${settingsFile}
        rc=$?
        ${pkgs.util-linux}/bin/logger -t claude-rc-${name} "claude remote-control exited with status $rc"
        echo "claude exited with status $rc - restarting in 30s"
        sleep 30
        exec ${zellij} kill-session "$ZELLIJ_SESSION_NAME"
      '';
    in
    pkgs.writeText "claude-rc-${name}.kdl" ''
      layout {
        pane command="${pane}" close_on_exit=true
      }
    '';

  # Runs before every start, as the user, so a fresh install needs nothing but
  # the two logins. Each step is skipped once done.
  setup =
    name: project:
    pkgs.writeShellScript "claude-rc-${name}-setup" ''
      set -eu
      dir=${lib.escapeShellArg project.path}

      # zellij still saves sessions for resurrection despite
      # --session-serialization false, and `attach --create-background`
      # resurrects a saved one instead of using --layout - claude's pane comes
      # back suspended and only a shell runs. Always start from scratch.
      ${zellij} delete-session --force claude-${name} >/dev/null 2>&1 || true

      if [ ! -d "$dir" ]; then
        ${
          if project.repo == null then
            ''
              echo "$dir doesn't exist and no repo is set to clone it from" >&2
              exit 1
            ''
          else
            "git clone ${lib.escapeShellArg project.repo} \"$dir\""
        }
      fi

      # direnv never runs for these sessions, so install the flake's
      # git-hooks.nix pre-commit hook (nixfmt/statix/deadnix) the way the dev
      # shell would.
      if [ -f "$dir/flake.nix" ] && [ ! -e "$(git -C "$dir" rev-parse --git-path hooks)/pre-commit" ] \
        && nix eval "$dir#devShells.${pkgs.stdenv.hostPlatform.system}.default.name" >/dev/null 2>&1; then
        (cd "$dir" && nix develop --command true)
      fi

      # Without trust, `claude remote-control` exits ("Workspace not trusted")
      # rather than asking. Worktrees under the directory inherit it.
      ${pkgs.jq}/bin/jq --arg dir "$dir" \
        'if .projects[$dir].hasTrustDialogAccepted then empty
         else .projects[$dir].hasTrustDialogAccepted = true end' \
        "$HOME/.claude.json" > "$HOME/.claude.json.claude-rc" || true
      if [ -s "$HOME/.claude.json.claude-rc" ]; then
        mv "$HOME/.claude.json.claude-rc" "$HOME/.claude.json"
      else
        rm -f "$HOME/.claude.json.claude-rc"
      fi
    '';

  # Skips the unit (cleanly - no failure, no restart loop) until `claude auth
  # login` has been run; after logging in, `sudo systemctl start` it.
  loggedIn = pkgs.writeShellScript "claude-rc-logged-in" ''
    if claude auth status 2>/dev/null | ${pkgs.jq}/bin/jq -e .loggedIn >/dev/null; then
      exit 0
    fi
    echo "Not logged in - run \`claude auth login\` as ${cfg.user}, then start this unit" >&2
    exit 1
  '';
in
{
  options.modules.claude-remote = {
    enable = lib.mkEnableOption ''
      always-on Claude Code Remote Control servers, so sessions can be started
      and driven from the Claude app (Code tab) or claude.ai/code
    '';

    user = lib.mkOption {
      type = lib.types.str;
      default = "jacob";
      description = "User the servers run as (uses their ~/.claude login).";
    };

    projects = lib.mkOption {
      type = lib.types.attrsOf (
        lib.types.submodule {
          options = {
            path = lib.mkOption {
              type = lib.types.str;
              description = "Directory the server's sessions run in (or in git worktrees of).";
            };
            repo = lib.mkOption {
              type = lib.types.nullOr lib.types.str;
              default = null;
              description = "Git URL to clone into `path` if it doesn't exist yet.";
            };
          };
        }
      );
      default = { };
      example = {
        nixos-config = {
          path = "/home/jacob/nixos-config";
          repo = "https://github.com/jacobghunter/nixos-config";
        };
      };
      description = ''
        One `claude remote-control` server per entry. Every session started
        from the phone against a server runs in its directory, or a git
        worktree of it.
      '';
    };

    spawn = lib.mkOption {
      type = lib.types.enum [
        "same-dir"
        "worktree"
      ];
      default = "worktree";
      description = ''
        `worktree` gives each on-demand session its own git worktree, so
        concurrent sessions can't clobber each other's edits.
      '';
    };

    permissionMode = lib.mkOption {
      type = lib.types.str;
      default = "acceptEdits";
      description = "Starting permission mode for the servers' sessions.";
    };

    settings = lib.mkOption {
      inherit (pkgs.formats.json { }) type;
      default = { };
      description = "Extra Claude Code settings for the servers' sessions (permission rules etc).";
    };
  };

  config = lib.mkIf cfg.enable {
    # Attach to a server's terminal: `claude-rc-attach nixos-config` (detach
    # with zellij's usual Ctrl-o d). Needed once, to accept Remote Control's
    # one-time "Enable Remote Control?" consent, and for the QR code (spacebar).
    environment.systemPackages = [
      (pkgs.writeShellScriptBin "claude-rc-attach" ''
        ZELLIJ_SOCKET_DIR=/run/claude-rc-"$1" exec ${zellij} attach "claude-$1"
      '')
    ];

    systemd.services = lib.mapAttrs' (
      name: project:
      lib.nameValuePair "claude-rc-${name}" {
        description = "Claude Code Remote Control server (${name})";
        wantedBy = [ "multi-user.target" ];
        wants = [ "network-online.target" ];
        after = [ "network-online.target" ];
        # A session deploying the server with `nixos-rebuild switch` runs
        # inside this unit - restarting it mid-switch would kill the switch.
        # Changes here apply on the next manual restart instead.
        restartIfChanged = false;

        # Same PATH an interactive login gets, so sessions see claude, git,
        # nix, sudo and the user's home-manager packages (forced over the
        # minimal coreutils-only PATH NixOS gives services).
        environment = {
          HOME = home;
          PATH = lib.mkForce (
            lib.concatStringsSep ":" [
              "/run/wrappers/bin"
              "/etc/profiles/per-user/${cfg.user}/bin"
              "/run/current-system/sw/bin"
            ]
          );
          TERM = "xterm-256color";
          ZELLIJ_SOCKET_DIR = socketDir name;
          CLAUDE_CODE_PLUGIN_DIRS = pluginDirs;
        };

        # Run inside zellij rather than bare: the first start asks to enable
        # Remote Control, which needs a terminal. The zellij server is the unit's main process and exits
        # with claude (see `layout`), so systemd restarts it - e.g. after the
        # ~10 min network-outage give-up. `--continue` would resume the
        # previous session, but can't be combined with --spawn, so each
        # restart starts a fresh one.
        serviceConfig = {
          Type = "forking";
          User = cfg.user;
          RuntimeDirectory = "claude-rc-${name}";
          ExecCondition = loggedIn;
          ExecStartPre = setup name project;
          # `nix develop` on first start can take a few minutes.
          TimeoutStartSec = "15min";
          # Not WorkingDirectory: the directory may not exist until setup clones it.
          ExecStart = lib.escapeShellArgs [
            "${pkgs.coreutils}/bin/env"
            "--chdir=${project.path}"
            zellij
            "--layout"
            (layout name)
            "attach"
            "--create-background"
            "claude-${name}"
            "options"
            "--session-serialization"
            "false"
            "--show-startup-tips"
            "false"
            "--show-release-notes"
            "false"
          ];
          # "-": usually the session already ended itself (see `layout`).
          ExecStop = "-${zellij} kill-session claude-${name}";
          Restart = "always";
          RestartSec = 5; # the pane already waited 30s
        };
      }
    ) cfg.projects;
  };
}
