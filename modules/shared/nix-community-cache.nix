# Download nix-community packages, such as the Neovim nightly build in
# modules/user/packages.nix, instead of compiling them. For NixOS and nix-darwin.
{
  nix.settings = {
    extra-substituters = [ "https://nix-community.cachix.org" ];
    extra-trusted-public-keys = [
      "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
    ];
  };
}
