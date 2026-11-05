{ pkgs, ... }:
{
  system.primaryUser = "nuno";
  system.stateVersion = 6;

  networking = {
    # Keep the repository/flake identity as magician, independent of network names.
    hostName = "nunos-macbook-air";
    localHostName = "nunos-macbook-air";
    computerName = "Nuno's MacBook Air";
    applicationFirewall = {
      enable = true;
      enableStealthMode = true;
    };
  };

  # Reuse the existing account without managing its UID, groups, or lifecycle.
  # Do not add the macOS administrator to users.knownUsers.
  users.users.nuno.home = "/Users/nuno";

  nixpkgs.config.allowUnfree = true;
  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
  ];

  # Register Fish and provide the system environment to it. The login shell can
  # be selected once with chsh; tmux explicitly uses Fish in home.nix.
  programs.fish.enable = true;
  environment.shells = [ pkgs.fish ];

  security.pam.services.sudo_local = {
    touchIdAuth = true;
    reattach = true;
  };

  services.tailscale = {
    enable = true;
  };

  time.timeZone = "Europe/Lisbon";

  # The same font collection as Tower, registered for native macOS applications.
  fonts.packages = with pkgs; [
    fira-sans
    inter
    noto-fonts
    source-sans
    source-serif
    nerd-fonts.caskaydia-mono
    nerd-fonts.commit-mono
    nerd-fonts.fira-mono
    nerd-fonts.jetbrains-mono
  ];

  # AeroSpace manages windows without weakening SIP. Power management, FileVault,
  # and OS updates remain native; personal sync/VPN and gaming stay disabled.
}
