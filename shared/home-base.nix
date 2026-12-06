{
  config,
  pkgs,
  inputs,
  lib,
  ...
}:

{
  imports = [
    "${inputs.self}/shared/modules/zsh/zsh.nix"
    "${inputs.self}/shared/modules/tinty/tinty.nix"
  ];

  options = {
    modules.btop.package = lib.mkOption {
      type = lib.types.package;
      default = pkgs.btop;
      description = "The btop package to install.";
    };
  };

  config = {
    home = {
      username = "jacob";
      homeDirectory = "/home/jacob";
      stateVersion = "24.11";
      sessionVariables = {
        EDITOR = "nvim";
      };
      shellAliases = {
        ll = "eza -l --git";
        gs = "git status";
        ga = "git add";
        gc = "git commit -m";
        gp = "git push";
        gprune = "git fetch --prune && git branch -vv | grep ': gone]' | awk '{print $1}' | xargs git branch -d";
        nf = "fzf -m --preview='bat --color=always {}' --bind 'enter:become(nvim {+})'";

        # Tool replacements
        ls = "eza";
        grep = "rg";
        cat = "bat";
        find = "fd";
        ps = "procs";
        fuck = "f";
        copy = "wl-copy";
      };

      packages = with pkgs; [
        vim
        net-tools

        # Tool replacements
        # grep
        ripgrep
        # ls
        eza
        # ps
        procs
        # find
        fd
        # top
        config.modules.btop.package
        # cat
        bat
        # tmux
        zellij
        # du
        dust

        # Utilities
        jq
        tldr
        zip
        unzip
        tree
      ];

      # Base SSH aliases for the fleet, kept out of ~/.ssh/config itself so
      # personal/work entries there (added by hand, not tracked here) stay
      # untouched. Requires one manual one-time line at the END of
      # ~/.ssh/config: `Include ~/.ssh/conf.d/*.conf` - putting it at the end
      # means anything defined earlier in that file wins (ssh_config uses
      # first-match-wins), so hand-written entries can still override these.
      #
      # Fleet hosts are tried over mDNS first (home LAN), then over Tailscale
      # via MagicDNS - so the same alias works at home and away. mDNS answers
      # in milliseconds on the LAN but takes ~25s to give up away from it, so
      # the check is capped at 1s. IPv4 only (ahostsv4): `getent hosts` asks
      # for IPv6 first, which mdns4_minimal can't answer - hosts that don't
      # reply over LLMNR (nixos-pc) then fall through resolve/dns/mdns4 for
      # 15s+, blowing the 1s cap even at home. HostKeyAlias
      # keeps one known_hosts entry per host, whichever name was used.
      file.".ssh/conf.d/nixos-hosts.conf".text = ''
        Match host nixos-laptop,nixos-pc,nixos-server,nixos-wsl,nixos-pihole,nixos-printer exec "timeout 1 getent ahostsv4 %h.local"
          HostName %h.local

        Match host nixos-laptop,nixos-pc,nixos-server,nixos-wsl,nixos-pihole,nixos-printer
          HostName %h.tail69efc.ts.net

        Host nixos-laptop
          HostKeyAlias nixos-laptop
          User jacob

        Host nixos-pc
          HostKeyAlias nixos-pc
          User jacob

        Host nixos-server
          HostKeyAlias nixos-server
          User jacob

        # `rebuild <pi>` reaches the server by LAN IP (works away from home via
        # the Tailscale subnet route). Check it against the same key as the
        # alias - a separate known_hosts entry for the IP went stale when the
        # server's host key was regenerated (2026-12-01) and broke Pi deploys.
        Host 192.168.1.167
          HostKeyAlias nixos-server

        Host nixos-wsl
          HostKeyAlias nixos-wsl
          User jacob

        Host nixos-pihole
          HostKeyAlias nixos-pihole
          User jacob

        Host nixos-printer
          HostKeyAlias nixos-printer
          User jacob

        Host tv
          HostName 192.168.1.223
          HostKeyAlias tv
          User root

        # Dual-boots Fire OS (Termux sshd) and CoreELEC on the same IP and
        # port. known_hosts holds both host keys under `cube` (ssh accepts
        # either), and Termux ignores the username, so root suits both.
        Host cube
          HostName 192.168.1.190
          HostKeyAlias cube
          User root

        # Tailscale IP: it lives on another network, so .local (mDNS) never
        # resolves from here or from the server that builds for it.
        Host nixos-parents
          HostName 100.71.38.51
          HostKeyAlias nixos-parents
          User jacob
      '';
    };

    programs = {
      home-manager.enable = true;

      # `rebuild` / `rebuild-boot` / `rebuild-test` with no host arg rebuild the current machine
      # locally (any flags, e.g. `rebuild --show-trace`, pass straight through
      # to nixos-rebuild). With a host arg (e.g. `rebuild nixos-pihole`), they deploy to
      # that host over ssh - --elevate=sudo handles activation on the target.
      # Where the build runs depends on the host, so another machine's closure
      # never lands on (or streams through) this one:
      #   - nixos-pc, nixos-server: build on the target itself.
      #   - the Pis: build on nixos-server (fast, wired, emulates aarch64, has
      #     the attic cache), driven from the server so it copies straight to
      #     the Pi. nixos-rebuild's own --build-host would relay a
      #     remote-to-remote copy through this machine. --use-substitutes has
      #     the Pi fetch anything on cache.nixos.org itself, so only what the
      #     server built (config, the Pi kernel) crosses the home uplink.
      #   - anything else, or `--local` right after the host: build here.
      # The server is addressed by LAN IP so this works away from home too, via
      # its Tailscale subnet route.
      zsh.initContent = ''
        _nixos_deploy() {
          local action="$1"
          shift
          # No host (or flags straight away - hostnames never start with "-"):
          # rebuild this machine, passing any flags through.
          if [ -z "$1" ] || [ "''${1#-}" != "$1" ]; then
            sudo nixos-rebuild "$action" --flake ~/nixos-config "$@"
            return
          fi

          local host="$1"
          shift
          local builder=local
          if [ "$1" = "--local" ]; then
            shift
          else
            case "$host" in
              nixos-pc|nixos-server) builder=self ;;
              nixos-pihole|nixos-parents|nixos-printer) builder=server ;;
            esac
          fi

          case "$builder" in
            local)
              nixos-rebuild "$action" --flake ~/nixos-config#"$host" --target-host "jacob@$host" --elevate=sudo "$@"
              ;;
            self)
              nixos-rebuild "$action" --flake ~/nixos-config#"$host" --target-host "jacob@$host" --build-host "jacob@$host" --elevate=sudo "$@"
              ;;
            server)
              # Ship this flake's source (uncommitted changes included) plus
              # any locked inputs the server doesn't have yet. `nix flake
              # archive` rather than `flake metadata` + `nix copy`: since Nix
              # 2.35 (lazy trees, 2026-12) metadata reports a store path it
              # never actually creates, so the copy failed with "no
              # substituter can build it".
              # It prints the path even when the copy then fails, so check its
              # own exit status, not just that a path came out of jq.
              local server=jacob@192.168.1.167 json src
              json=$(nix flake archive --json --to "ssh-ng://$server" ~/nixos-config) \
                || { echo "rebuild: copying the flake to $server failed" >&2; return 1; }
              src=$(jq -r .path <<< "$json")
              ssh -t "$server" nixos-rebuild "$action" --flake "$src#$host" --target-host "jacob@$host" --elevate=sudo --use-substitutes "$@"
              ;;
          esac
        }

        rebuild() { _nixos_deploy switch "$@"; }
        rebuild-boot() { _nixos_deploy boot "$@"; }
        # Activate without making it the boot default, so a reboot rolls back -
        # the first step for networking/SSH/Tailscale changes (CLAUDE.md).
        rebuild-test() { _nixos_deploy test "$@"; }
      '';

      git = {
        enable = true;
        signing.format = "openpgp";
        settings.user = {
          name = "Jacob Hunter";
          email = "jacobguinhunter@gmail.com";
        };
      };

      fzf = {
        enable = true;
        enableZshIntegration = true;
        defaultCommand = "fd --type f";
      };

      # Replaces cd
      zoxide = {
        enable = true;
        enableZshIntegration = true;
        options = [ "--cmd cd" ];
      };
    };

    modules = {
      zsh = {
        enable = true;
      };
      tinty = {
        enable = true;
      };
    };
  };
}
