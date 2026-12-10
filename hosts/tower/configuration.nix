{
  inputs,
  config,
  pkgs,
  ...
}:
let
  # Desktop compositor: change only this to "umbriel" or "hyprland".
  compositor = "umbriel";

  graphicalRuntimeLibraries = with pkgs; [
    libX11
    libXcursor
    libXi
    libXrandr
    libxkbcommon
    vulkan-loader
    wayland
  ];
in
{
  home-manager.extraSpecialArgs = { inherit graphicalRuntimeLibraries; };

  modules.games.enable = true;

  systemSettings = {
    # Desktop shell: flip to `noctalia.enable = true;` to go back.
    dux.enable = true;
    fonts.enable = true;
    hyprland.enable = compositor == "hyprland";
    umbriel.enable = compositor == "umbriel";
    sddm.enable = true;
    boot_options.enable = true;
    audio = {
      enable = true;
      virtualOutputs = {
        headphones = {
          target = "alsa_output.usb-1532_Razer_BlackShark_V2_Pro_2.4_O001000007-00.analog-stereo";
          volume = 30;
          targetVolume = 6;
        };
        speakers = {
          target = "alsa_output.usb-Yamaha_Corporation_Digital_Keyboard-00.analog-stereo";
          volume = 25;
        };
      };
      virtualInputs.microphone = {
        target = "alsa_input.usb-1532_Razer_BlackShark_V2_Pro_2.4_O001000007-00.mono-fallback";
        boost = 1.35;
      };
    };
    fish.enable = true;
    logitech.enable = true;
    onepassword = {
      enable = true;
      polkitPolicyOwners = [ "nomig" ];
      browserExtensions.enable = true;
    };
    openrgb = {
      enable = true;
      # All tower controllers support Direct; the Corsair RAM has no Static mode.
      profileMode = "Direct";
    };
  };

  services.displayManager.defaultSession =
    {
      hyprland = "hyprland-uwsm";
      umbriel = "umbriel";
    }
    .${compositor};

  # Bootloader.
  boot = {
    loader = {
      timeout = 3;
      efi.efiSysMountPoint = "/boot";
      efi.canTouchEfiVariables = true;

      limine = {
        enable = true;

        maxGenerations = 5;

        panicOnChecksumMismatch = false; # your hash_mismatch_panic: no

        style = {
          backdrop = "1a1b26";
          wallpapers = [ ];

          interface = {
            branding = "Tower";
            # brandingColor = "2"; # your interface_branding_color: 2
          };

          graphicalTerminal = {
            background = "1a1b26";
            brightBackground = "24283b";
            foreground = "c0caf5";
            brightForeground = "c0caf5";

            # Palette is semicolon-separated, same format as your existing config
            palette = "15161e;f7768e;9ece6a;e0af68;7aa2f7;bb9af7;7dcfff;a9b1d6";
            brightPalette = "414868;f7768e;9ece6a;e0af68;7aa2f7;bb9af7;7dcfff;c0caf5";
          };
        };

        # Extra static entries — Windows
        # NixOS generations are added automatically by the module
        extraEntries = ''
          /Windows
            comment: Windows Boot Manager
            comment: order-priority=20
            protocol: efi_chainload
            image_path: guid(03a6aa5d-56b4-4a71-b96d-4a09175ca1ac):/EFI/Microsoft/Boot/bootmgfw.efi

          /EFI fallback
            comment: Default EFI loader
            comment: order-priority=10
            protocol: efi_chainload
            image_path: boot():/EFI/BOOT/BOOTX64.EFI
        '';
      };
    };
  };

  # Use latest kernel.
  boot.kernelPackages = pkgs.linuxPackages_latest;

  networking.hostName = "tower"; # Define your hostname.

  # Enable networking
  networking.networkmanager.enable = true;

  services.tailscale = {
    enable = true;
    openFirewall = true;
  };

  # Set your time zone.
  time.timeZone = "Europe/Lisbon";

  # Select internationalisation properties.
  i18n.defaultLocale = "en_US.UTF-8";

  services.xserver.enable = true;

  programs.thunar = {
    enable = true;
    plugins = with pkgs; [
      thunar-archive-plugin
      thunar-volman
    ];
  };

  services.gvfs.enable = true;
  services.tumbler.enable = true;

  # Configure keymap in X11
  services.xserver.xkb = {
    layout = "us";
    variant = "";
  };

  # Enable CUPS to print documents.
  services.printing.enable = true;

  # Enable touchpad support (enabled default in most desktopManager).
  # services.xserver.libinput.enable = true;

  # Define a user account. Don't forget to set a password with ‘passwd’.
  users.users."nomig" = {
    isNormalUser = true;
    description = "Nuno Ramos";
    extraGroups = [
      "networkmanager"
      "wheel"
      "greeter"
    ];
    uid = 1000;
    packages = with pkgs; [
    ];
  };

  programs.firefox.enable = true;

  programs.nix-ld = {
    enable = true;
    libraries = graphicalRuntimeLibraries;
  };

  # Nix-linked development binaries bypass nix-ld, so expose only the
  # graphical additions to their native loader.
  programs.fish.shellInit = ''
    set -gx NIX_LD /run/current-system/sw/share/nix-ld/lib/ld.so
    set -gx NIX_LD_LIBRARY_PATH /run/current-system/sw/share/nix-ld/lib
    set -gx LD_LIBRARY_PATH ${pkgs.lib.makeLibraryPath graphicalRuntimeLibraries}
  '';

  nixpkgs.config.allowUnfree = true;

  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
  ];
  environment.systemPackages = with pkgs; [
    vim
    kitty
    wget
    neovim
    git
  ];

  system.stateVersion = "25.11"; # Did you read the comment?

}
