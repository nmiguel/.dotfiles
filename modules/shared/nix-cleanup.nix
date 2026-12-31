# Clean up the Nix store every week. For NixOS and nix-darwin.
#
# gc deletes system generations that were last used over 14 days ago, then every
# package that nothing needs any more. optimise stores identical files only once.
{ lib, pkgs, ... }:
let
  # nix-darwin has no `dates` option; its default is weekly already.
  weekly = lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux { dates = "weekly"; };
in
{
  nix.gc = weekly // {
    automatic = true;
    options = "--delete-older-than 14d";
  };

  nix.optimise = weekly // {
    automatic = true;
  };
}
