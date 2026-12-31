# Host glue for `chariot`.
{ inputs, ... }:
{
  imports = [
    ./hardware-configuration.nix
    ./configuration.nix
    ./llm.nix
    ./alerts.nix

    ../../modules/system
    ../../modules/shared/nix-cleanup.nix
    ../../modules/shared/nix-community-cache.nix

    inputs.sops-nix.nixosModules.sops
  ];

  home-manager.useGlobalPkgs = true;
  home-manager.useUserPackages = true;
  home-manager.backupFileExtension = "backup";
  home-manager.extraSpecialArgs = { inherit inputs; };
  home-manager.users.nomig.imports = [ ./home.nix ];
}
