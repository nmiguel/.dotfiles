# User package sets.
#
# Home-manager module: declares `userSettings.packages.{cli,gui}.enable`.
#   - `cli` is the portable terminal toolchain shared by Linux and macOS.
#   - `gui` layers on the graphical desktop apps — browsers, editors, Wayland
#     utilities, and hardware tools.
# Splitting them lets a headless or foreign-distro host take just the CLI set
# while a full desktop (tower) enables both.
{
  config,
  inputs,
  pkgs,
  lib,
  ...
}:
let
  cfg = config.userSettings.packages;
in
{
  options.userSettings.packages = {
    cli.enable = lib.mkEnableOption "the portable command-line package set";
    gui.enable = lib.mkEnableOption "the graphical desktop package set";
  };

  config = lib.mkMerge [
    (lib.mkIf cfg.cli.enable {
      home.packages =
        with pkgs;
        [
          bat
          ncdu
          borgmatic
          btop
          curl
          dnsutils # `dig` + `nslookup`
          eza
          fastfetch
          fd
          file
          fzf # A command-line fuzzy finder
          stdenv.cc
          gh
          gnutar
          iftop # network monitoring
          jq
          lazydocker
          lazygit
          lsof
          inputs.neovim-nightly-overlay.packages.${pkgs.stdenv.hostPlatform.system}.default
          nix-index
          nix-search-cli
          pkg-config
          ripgrep
          tokei
          tree
          silicon
          tree-sitter
          unzip
          wget
          which
          xz
          zip
          zstd
          yazi
        ]
        ++ lib.optionals pkgs.stdenv.hostPlatform.isLinux [
          ethtool
          foliate # Preserve the Linux reader without pulling GTK/WebKit into macOS.
          pciutils
          usbutils # lsusb
        ];
    })

    (lib.mkIf cfg.gui.enable {
      home.packages = with pkgs; [
        blueman
        bluetui
        brightnessctl
        cliphist
        libreoffice
        chromium
        evince
        firefox
        file-roller
        gimp
        gnome-calendar
        gnome-disk-utility
        gnome-keyring
        gnome-system-monitor
        gnome-themes-extra
        google-chrome
        grim
        imv
        localsend
        logiops
        mousepad
        mpv
        nwg-displays
        nwg-look
        obs-studio
        openrgb
        papirus-icon-theme
        playerctl
        qalculate-gtk
        satty
        slurp
        wev
        wl-clipboard
        wtype
        pear-desktop # youtube-music
      ];
    })
  ];
}
