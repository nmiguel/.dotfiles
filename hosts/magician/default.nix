# Host glue for the macOS work laptop. Do not import the NixOS system modules.
{ inputs, ... }:
{
  imports = [
    ./configuration.nix
    ./defaults.nix
    ./apps.nix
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
    users.nomig = import ./home.nix;
  };
}
