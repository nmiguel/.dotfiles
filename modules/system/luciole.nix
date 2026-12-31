# Luciole, Noctalia's native Wayland file manager.
#
# Follows upstream's NixOS install guide (docs/user/installation.md): the
# NixOS module installs the package, GVfs is enabled separately (the module
# does not) for Trash and remote locations, and the Noctalia Cachix cache
# serves prebuilt binaries. Optional helpers (ffmpeg, poppler, bat, 7zz,
# bubblewrap, xdg-terminal-exec) are already wrapped into the package.
{
  inputs,
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.systemSettings.luciole;
in
{
  imports = [ inputs.luciole.nixosModules.default ];

  options.systemSettings.luciole.enable = lib.mkEnableOption "the Luciole file manager";

  config = lib.mkIf cfg.enable {
    programs.luciole.enable = true;

    # System file picker (docs/user/file-picker.md). Registers Luciole's
    # FileChooser backend; each session's portals.conf picks it:
    # - Umbriel: xdg-desktop-portal-umbriel's umbriel-portals.conf already
    #   prefers `luciole;gtk`, so it is not overridden here (an /etc copy would
    #   shadow the packaged one).
    # - Hyprland: its packaged conf has no FileChooser preference, so write
    #   one, keeping the packaged default.
    xdg.portal = {
      enable = true;
      extraPortals = [
        config.programs.luciole.package
        pkgs.xdg-desktop-portal-gtk
      ];
      config.hyprland = lib.mkIf config.systemSettings.hyprland.enable {
        default = [
          "hyprland"
          "gtk"
        ];
        "org.freedesktop.impl.portal.FileChooser" = [
          "luciole"
          "gtk"
        ];
      };
    };

    # Trash and sftp://, smb://, WebDAV locations.
    services.gvfs.enable = true;

    # Home Manager loads dconf settings at boot, before anyone logs in. That
    # starts GVfs, whose FUSE mount is then left behind as a dead ~/.gvfs.
    systemd.services.home-manager-nomig.environment.GVFS_DISABLE_FUSE = "1";

    nix.settings = {
      extra-substituters = [ "https://noctalia.cachix.org" ];
      extra-trusted-public-keys = [
        "noctalia.cachix.org-1:pCOR47nnMEo5thcxNDtzWpOxNFQsBRglJzxWPp3dkU4="
      ];
    };
  };
}
