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

    opencode = {
      url = "github:anomalyco/opencode";
      # url = "github:anomalyco/opencode/164eb20ffefb7fe099fcd0653b9d37626bfdbb8b";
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
      overlaysFor = system: [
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
        (_final: _prev: {
          opencode =
            let
              package = inputs.opencode.packages.${system}.default;
            in
            # Dependency hash for this revision with our followed nixpkgs toolchain.
            # Keep the workaround scoped so future OpenCode updates use upstream hashes.
            if system == darwinSystem && inputs.opencode.rev == "6d1c444b8c53da667b51ed45b0a7c0aca1174674" then
              package.override {
                node_modules = package.node_modules.override {
                  hash = "sha256-/m2P7uU1zXAQrTQfA4gyNOCs7Kme/G7jU6DSz9GNr0U=";
                };
              }
            else
              package;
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

          { nixpkgs.overlays = overlaysFor linuxSystem; }

          home-manager.nixosModules.home-manager
        ];
      };

      nixosConfigurations.chariot = nixpkgs.lib.nixosSystem {
        system = linuxSystem;
        specialArgs = { inherit inputs; };
        modules = [
          ./hosts/chariot

          { nixpkgs.overlays = overlaysFor linuxSystem; }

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
          overlays = overlaysFor linuxSystem;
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
            nixpkgs.overlays = overlaysFor darwinSystem;
          }

          home-manager.darwinModules.home-manager
        ];
      };
    };
}
