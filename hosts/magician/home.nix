# Home Manager configuration activated by nix-darwin on `magician`.
{ pkgs, lib, ... }:
{
  imports = [
    ../../modules/user
    ./shortcuts.nix
  ];

  userSettings = {
    dotfiles = {
      enable = true;
      repoRoot = "/Users/nomig/projects/personal/.dotfiles";
      entries = [
        "btop"
        "fastfetch"
        "lazygit"
        "nvim"
      ];
      # Do not deploy the legacy Linux/WSL shell startup files or .face on macOS.
      homeEntries = [ ];
    };

    tmux.enable = true;
    ghostty.enable = true;
    packages.cli.enable = true;

    dev.enabled = true;
    vcs.email = "nuno.ramos@usawacare.com";
  };

  programs.tmux.shell = lib.getExe pkgs.fish;
  programs.ghostty.settings = {
    macos-option-as-alt = "left";
    window-decoration = lib.mkForce "auto";
  };

  # Reset inherited helpers before using Keychain; never fall back to plaintext
  # credential storage. Keep gh's existing GitHub integration.
  programs.git.settings.credential = {
    helper = lib.mkForce [
      ""
      "osxkeychain"
    ];
    "https://github.com".helper = lib.mkForce [
      ""
      "!${lib.getExe pkgs.gh} auth git-credential"
    ];
  };

  # Copy the remaining Nix-managed native bundles for Spotlight discovery.
  # Core GUI apps in apps.nix are installed only through Homebrew.
  targets.darwin.copyApps.enable = true;

  home.packages = with pkgs; [
    _1password-cli
    kitty
    localsend
    mpv
    pear-desktop # YouTube Music
  ];

  home.username = "nomig";
  home.homeDirectory = "/Users/nomig";
  home.stateVersion = "25.11";
}
