# Dux Shell desktop shell (formerly DankMaterialShell).
#
# Two-layer module: declares the `systemSettings.dux.enable` flag and stays
# inert until a host flips it on. When enabled it is self-contained across
# both layers — it installs the shell from the upstream flake (built against
# this nixpkgs) and links the repo-backed settings into ~/.config/dms — so
# flipping the single flag is all that's needed. It is the counterpart of
# noctalia.nix; enable exactly one of the two.
{
  inputs,
  pkgs,
  config,
  lib,
  ...
}:
let
  cfg = config.systemSettings.dux;
in
{
  imports = [ inputs.dux-shell.nixosModules.default ];

  options.systemSettings.dux.enable = lib.mkEnableOption "the Dux desktop shell";

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = !config.systemSettings.noctalia.enable;
        message = "Enable only one desktop shell: systemSettings.dux or systemSettings.noctalia.";
      }
    ];

    # Publish the active shell for the Hyprland config to branch on.
    # A Lua module so it can be read with dofile.
    environment.etc."hypr/shell.lua".text = ''return "dux"'';

    programs.dank-material-shell = {
      enable = true;
      systemd.enable = true; # dms.service, bound to graphical-session.target
      enableAudioWavelength = false; # No cava, as before.
      plugins = {
        volumeMixer.src = inputs.dms-volume-mixer;
        calculator.src = inputs.dank-calculator;
      };
    };

    systemd.user.services.dms.environment = {
      QT_QPA_PLATFORMTHEME = "gtk3";
      QS_ICON_THEME = "Papirus-Dark";
    };

    environment.systemPackages = [ pkgs.papirus-icon-theme ];

    # Leave the rest of the system as noctalia does, so flipping the flag only
    # swaps the shell: Secret Service plus noctalia's recommended services.
    # The upstream module already adds power-profiles-daemon, accounts-daemon,
    # geoclue2 and polkit.
    services.gnome.gnome-keyring.enable = true;
    hardware.bluetooth.enable = lib.mkDefault true;
    services.upower.enable = lib.mkDefault true;

    # Drive the home-manager side from here so the whole shell toggles as a unit.
    home-manager.users.nomig =
      { config, lib, ... }:
      let
        repoDir = "${config.userSettings.dotfiles.repoRoot}/stow/config/dms";
        link = path: config.lib.file.mkOutOfStoreSymlink "${repoDir}/${path}";
      in
      {
        # Writable and repo-backed: dms writes through the symlinks, so GUI
        # changes land in the repo, like noctalia's state file.
        xdg.configFile = {
          "dms/settings.json".source = link "settings.json";
          "dms/plugin_settings.json".source = link "plugin_settings.json";
          "dms/themes/tokyoNightNightMoon/theme.json".source = link "themes/tokyoNightNightMoon/theme.json";
        };

        # dms links ~/.config/dms to the pre-2.0 ~/.config/DankMaterialShell
        # when it starts before a dms dir exists; drop such a link so the
        # files above can be installed.
        home.activation.duxLegacyConfigLink = lib.hm.dag.entryBefore [ "checkLinkTargets" ] ''
          configLink=${lib.escapeShellArg "${config.xdg.configHome}/dms"}
          if [ -L "$configLink" ]; then
            run rm "$configLink"
          fi
        '';

        # Seed the session state (wallpaper, weather location, tray, pins) once.
        # It is runtime state, so it is copied rather than linked. The pre-2.0
        # session is moved aside so dms's legacy-dir merge only brings the rest.
        home.activation.duxSessionSeed = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
          stateDir=${lib.escapeShellArg "${config.xdg.stateHome}/dms"}
          legacyDir=${lib.escapeShellArg "${config.xdg.stateHome}/DankMaterialShell"}
          if [ ! -e "$stateDir/.dux-seed-v1" ]; then
            run mkdir -p "$stateDir"
            if [ -f "$legacyDir/session.json" ] && [ ! -L "$legacyDir" ]; then
              run mv --backup=numbered "$legacyDir/session.json" "$legacyDir/session.json.pre-dux"
            fi
            if [ -e "$stateDir/session.json" ]; then
              run mv --backup=numbered "$stateDir/session.json" "$stateDir/session.json.pre-dux"
            fi
            run install -m 644 ${../../stow/state/dms/session.seed.json} "$stateDir/session.json"
            run touch "$stateDir/.dux-seed-v1"
          fi
        '';
      };
  };
}
