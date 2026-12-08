{
  description = "Meltype Japanese input method for NixOS and Home Manager";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    meltype-src = {
      url = "github:yksr-melt/Meltype/v1.8.0";
      flake = false;
    };
  };

  outputs =
    { nixpkgs, meltype-src, ... }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];
      packagesFor = import ./packages.nix {
        inherit systems;
        src = meltype-src;
      };
    in
    {
      packages = nixpkgs.lib.genAttrs systems (
        system:
        let
          packages = packagesFor nixpkgs.legacyPackages.${system};
          cudaPkgs = import nixpkgs {
            inherit system;
            config.allowUnfree = true;
          };
        in
        packages
        // {
          default = packages.fcitx5-meltype;
          meltype-llama-server-cuda = (packagesFor cudaPkgs).meltype-llama-server-cuda;
        }
      );

      checks = nixpkgs.lib.genAttrs systems (
        system:
        let
          packages = packagesFor nixpkgs.legacyPackages.${system};
        in
        {
          inherit (packages)
            fcitx5-meltype
            ibus-meltype
            meltype-settings
            meltype-settings-bin
            ;
        }
      );

      overlays.default = final: _prev: packagesFor final;
      nixosModules.default = import ./module.nix {
        inherit packagesFor;
        homeManager = false;
      };
      homeManagerModules.default = import ./module.nix {
        inherit packagesFor;
        homeManager = true;
      };
    };
}
