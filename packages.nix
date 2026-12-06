# The packagesFor pattern comes from aster-void/nix-meltype (Unlicense).
{ src, systems }:
pkgs:
let
  inherit (pkgs) lib callPackage;
  version = lib.elemAt (builtins.match ".*<Version>([^<]+)</Version>.*" (builtins.readFile "${src}/src/Meltype.Core/Meltype.Core.csproj")) 0;
  meta = {
    homepage = "https://github.com/yksr-melt/Meltype";
    license = lib.licenses.gpl3Plus;
    platforms = systems;
  };
  zenzai = import ./zenzai.nix { inherit pkgs src meta; };
in
rec {
  inherit (zenzai)
    zenzai-model
    meltype-llama-server
    meltype-llama-server-cuda
    meltype-llama-server-vulkan
    ;

  inherit (callPackage ./core.nix { inherit src version meta; })
    meltype
    meltype-bin
    meltype-mozc-helper
    ;

  meltype-settings = callPackage ./settings.nix {
    inherit src version meta;
    # Generate the fallback schema from the official core for this same release.
    meltype = meltype-bin;
  };

  fcitx5-meltype = callPackage ./frontend.nix {
    inherit
      src
      version
      meta
      meltype
      meltype-settings
      ;
    framework = "fcitx5";
  };
  ibus-meltype = callPackage ./frontend.nix {
    inherit
      src
      version
      meta
      meltype
      meltype-settings
      ;
    framework = "ibus";
  };
}
