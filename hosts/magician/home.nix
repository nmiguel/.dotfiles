# Home Manager configuration activated by nix-darwin on `magician`.
{
  pkgs,
  lib,
  osConfig,
  ...
}:
{
  imports = [
    ../../modules/user
    ./shortcuts.nix
    ./window-management.nix
  ];

  userSettings = {
    dotfiles = {
      enable = true;
      repoRoot = "/Users/nuno/projects/personal/.dotfiles";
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
    vcs.email = "nmiguel123@gmail.com";
  };

  # Native Rust builds outside nix develop (including blink.cmp) still need
  # Nix's deployment target and libiconv, which is separate from its Apple SDK.
  programs.cargo = {
    enable = true;
    settings = {
      env.MACOSX_DEPLOYMENT_TARGET = pkgs.stdenv.hostPlatform.darwinMinVersion;
      target.aarch64-apple-darwin = {
        linker = "${pkgs.stdenv.cc}/bin/cc";
        # Cargo merges this with project flags, preserving Blink's dynamic_lookup.
        rustflags = [ "-Lnative=${lib.getLib pkgs.libiconv}/lib" ];
      };
    };
  };

  # The flake target stays magician even when the Mac's hostname changes.
  programs.fish.shellAbbrs.nx-switch = lib.mkForce "sudo darwin-rebuild switch --flake .#magician";

  programs.tmux.shell = lib.getExe pkgs.fish;
  programs.ghostty.settings = {
    # tmux inherits Nix's initialization flags from its server, but takes PATH
    # from the client for new sessions. Set up the GUI client's environment too,
    # otherwise Fish skips initialization while inheriting macOS's minimal PATH.
    command = lib.mkForce (
      toString (
        pkgs.writeShellScript "ghostty-tmux" ''
          . ${osConfig.system.build.setEnvironment}
          exec ${lib.getExe pkgs.tmux} "$@"
        ''
      )
    );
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
    # Docker includes the Compose plugin; Colima supplies the Linux VM on macOS.
    docker
    docker-compose # Also expose the standalone command.
    colima

    kitty
    localsend
    mpv
    pear-desktop # YouTube Music

    just
    # TestVersionWithoutHostname calls sandbox-exec, which can't nest inside
    # the Nix darwin build sandbox. `go test` honours only the last -skip, so
    # keep nixpkgs' existing skip in the same regex.
    (flyctl.overrideAttrs (_: {
      checkFlags = [ "-skip=^(TestSetupGitHubActionsToken|TestVersionWithoutHostname)$" ];
    }))
    doppler
    gnupg
  ];

  home.username = "nuno";
  home.homeDirectory = "/Users/nuno";
  home.stateVersion = "25.11";
}
