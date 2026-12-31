# Home-manager configuration for nomig on `tower`.
#
# tower is a full NixOS desktop, so it opts into everything: the shared
# dotfiles, theming and package sets live in modules/user (reusable by other
# hosts), and are switched on here via userSettings.
{ pkgs, ... }:

{
  # Auto-imports every user (home-manager) module under modules/user.
  imports = [ ../../modules/user ];

  userSettings = {
    # Shared feature modules.
    dotfiles.enable = true;
    tmux.enable = true;
    ghostty.enable = true;
    defaultApps.enable = true;
    theming.enable = true;
    packages.cli.enable = true;
    packages.gui.enable = true;
    seafile.enable = true;
    desktop.enable = true;

    # Development toolchains for all languages (see modules/user/dev.nix).
    dev.enabled = true;
    vcs = {
      enable = true;
      # Keep Git logins in the GNOME keyring, not in a plaintext file.
      credentialHelper = "${pkgs.gitFull}/bin/git-credential-libsecret";
    };
  };

  home.username = "nomig";
  home.homeDirectory = "/home/nomig";
  home.stateVersion = "25.11";
  home.sessionVariables.GTK_IM_MODULE = "simple";

}
