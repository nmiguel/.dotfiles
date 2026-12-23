{
  description = "NixOS, nix-darwin, and Home Manager configurations";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";

    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix-darwin = {
      url = "github:nix-darwin/nix-darwin/master";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    neovim-nightly-overlay = {
      url = "github:nix-community/neovim-nightly-overlay";
    };

    # Dux Shell (formerly DankMaterialShell), tracked from upstream's default
    # branch for the newest release; bump with `nix flake update dux-shell`.
    dux-shell = {
      url = "github:duxlabs-dev/dux-shell";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Tower's alternative compositor. Use the stable release, not nixpkgs'
    # older pre-release snapshot. Update this tag explicitly for upgrades.
    umbriel = {
      url = "github:noctalia-dev/umbriel/v1.0.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Noctalia shell, tracked from upstream's default branch: nixpkgs trails
    # releases, and Umbriel 1.0.0 needs 5.7.0 or later for the workspace taskbar.
    noctalia = {
      url = "github:noctalia-dev/noctalia";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Luciole file manager. No nixpkgs.follows: overriding inputs changes the
    # derivation hash and misses the noctalia Cachix cache.
    luciole.url = "github:noctalia-dev/luciole";

    # jjui tracked from upstream main: the text-object/remotes-line redesign
    # (push/fetch the focused bookmark, esc dismisses flash messages) is
    # unreleased after v0.10.14. Bump with `nix flake update jjui`; drop back
    # to nixpkgs once a release ships it.
    jjui = {
      url = "github:idursun/jjui";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Claude Code from sadjow/claude-code-nix, which tracks upstream releases
    # within hours; nixpkgs trails them. Bump with
    # `nix flake update claude-code`.
    claude-code = {
      url = "github:sadjow/claude-code-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    dms-volume-mixer = {
      url = "github:cwelsys/dms-volume-mixer";
      flake = false;
    };

    dank-calculator = {
      url = "github:rochacbruno/DankCalculator";
      flake = false;
    };

  };

  outputs =
    {
      self,
      nixpkgs,
      home-manager,
      nix-darwin,
      ...
    }@inputs:
    let
      linuxSystem = "x86_64-linux";
      darwinSystem = "aarch64-darwin";
      overlays = [
        (_final: prev: {
          tmux = prev.tmux.overrideAttrs (
            finalAttrs: _previousAttrs: {
              version = "3.8";
              src = prev.fetchFromGitHub {
                owner = "tmux";
                repo = "tmux";
                tag = finalAttrs.version;
                hash = "sha256-pv2wlr3coo+E0pfpb58giJJQn9PGgMFqtVA6nk+9JdE=";
              };
            }
          );
        })
      ];
    in
    {
      # NixOS hosts. Home-manager is wired in as a NixOS module; each host
      # points nomig's home at its own home.nix.
      nixosConfigurations.tower = nixpkgs.lib.nixosSystem {
        system = linuxSystem;
        specialArgs = { inherit inputs; };
        modules = [
          ./hosts/tower

          { nixpkgs.overlays = overlays; }

          home-manager.nixosModules.home-manager
        ];
      };

      nixosConfigurations.chariot = nixpkgs.lib.nixosSystem {
        system = linuxSystem;
        specialArgs = { inherit inputs; };
        modules = [
          ./hosts/chariot

          { nixpkgs.overlays = overlays; }

          home-manager.nixosModules.home-manager
        ];
      };

      # Standalone home-manager hosts (non-NixOS, e.g. Ubuntu). Build/apply with
      #   nix run home-manager -- switch --flake .#hermit -b backup   # first time
      #   home-manager switch --flake .#hermit              # thereafter
      homeConfigurations.hermit = home-manager.lib.homeManagerConfiguration {
        pkgs = import nixpkgs {
          system = linuxSystem;
          config.allowUnfree = true;
          inherit overlays;
        };
        extraSpecialArgs = { inherit inputs; };
        modules = [ ./hosts/hermit/home.nix ];
      };

      # Apple Silicon work laptop. Home Manager is activated by nix-darwin:
      #   sudo darwin-rebuild switch --flake .#magician
      darwinConfigurations.magician = nix-darwin.lib.darwinSystem {
        specialArgs = { inherit inputs; };
        modules = [
          ./hosts/magician

          {
            nixpkgs.hostPlatform = darwinSystem;
            nixpkgs.overlays = overlays;
          }

          home-manager.darwinModules.home-manager
        ];
      };
    };
}
