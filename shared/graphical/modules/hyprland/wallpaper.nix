{
  pkgs,
  config,
  inputs,
  ...
}:

let
  staticWallpaper = "${inputs.self}/assets/backgrounds/outer-wilds.png";
  # videoWallpaper = "${inputs.self}/assets/backgrounds/outer-wilds.mp4";
in
{
  home.packages = [
    (pkgs.writeShellScriptBin "wpe-list" (builtins.readFile ./scripts/wpe-list.sh))
    (pkgs.writeShellScriptBin "wpe-apply" (builtins.readFile ./scripts/wpe-apply.sh))
  ];

  xdg.configFile."hypr/scripts/power_monitor.sh" = {
    text =
      builtins.replaceStrings
        [
          "STATIC_WALLPAPER=\"/nix/store/qi3biyjb3f8xw8rnjn03w8yqjik8cx9s-source/assets/backgrounds/outer-wilds.png\""
        ]
        [ "STATIC_WALLPAPER=\"${staticWallpaper}\"" ]
        (builtins.readFile ./scripts/power_monitor.sh);
    executable = true;
  };

  xdg.configFile."hypr/scripts/doom-eternal-wrapper.sh" = {
    source = ./scripts/doom-eternal-wrapper.sh;
    executable = true;
  };

  systemd.user.services.wallpaper-engine = {
    Unit = {
      Description = "Power Monitor Wallpaper Service";
      After = [ "graphical-session.target" ];
      PartOf = [ "graphical-session.target" ];
      # ExecStart is a fixed ~/.config path, so the unit never changed when
      # the script did and a rebuild kept running the old one.
      X-Restart-Triggers = [
        (builtins.hashString "sha256" config.xdg.configFile."hypr/scripts/power_monitor.sh".text)
      ];
    };
    Service = {
      ExecStart = "${config.xdg.configHome}/hypr/scripts/power_monitor.sh";
      Restart = "on-failure";
    };
    Install = {
      WantedBy = [ "graphical-session.target" ];
    };
  };
}
