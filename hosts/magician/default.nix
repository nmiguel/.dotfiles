# Host glue for the macOS work laptop. Do not import the NixOS system modules.
{ inputs, ... }:
{
  imports = [
    ./configuration.nix
    ./defaults.nix
    ./apps.nix

    ../../modules/shared/nix-cleanup.nix
    ../../modules/shared/nix-community-cache.nix
  ];

  home-manager = {
    useGlobalPkgs = true;
    useUserPackages = true;
    backupFileExtension = "backup";
    extraSpecialArgs = {
      inherit inputs;
      # The shared Fish module also accepts Tower's Linux runtime libraries.
      graphicalRuntimeLibraries = [ ];
    };
    users.nuno = import ./home.nix;
  };
}
