# Adapted from aster-void/nix-meltype's core and binary packages (Unlicense).
{
  lib,
  stdenv,
  stdenvNoCC,
  fetchurl,
  unzip,
  autoPatchelfHook,
  patchelf,
  icu,
  openssl,
  clang,
  zlib,
  buildDotnetModule,
  dotnetCorePackages,
  src,
  version,
  meta,
}:
let
  releaseAssets = {
    "1.8.0" = {
      x86_64-linux = {
        suffix = "linux";
        hash = "sha256:bacdf37f7d2e79ff36858149727fa4b37ca206c614c107d3616019f883ebaa5e";
      };
      aarch64-linux = {
        suffix = "linux-arm64";
        hash = "sha256:de925ebecd9950ea99280a2b1099cdd32658ec09a401bc16ce00f3f8423278c2";
      };
    };
  };
  asset = releaseAssets.${version}.${stdenv.hostPlatform.system};
  release = fetchurl {
    url = "${meta.homepage}/releases/download/v${version}/Meltype-${version}-${asset.suffix}.zip";
    inherit (asset) hash;
  };
  installCore = library: ''
    install -Dm755 ${library} "$out/lib/meltype/libMeltypeNative.so"
    install -Dm644 LICENSE "$out/share/licenses/meltype/LICENSE"
    install -Dm644 THIRD-PARTY-NOTICES.md "$out/share/licenses/meltype/THIRD-PARTY-NOTICES.md"
    ln -s ${meltype-mozc-helper}/lib/meltype/mozc "$out/lib/meltype/mozc"
  '';
  # NativeAOT loads these with dlopen, so fixup's shrink-rpath cannot see them.
  coreRunpath = ''
    patchelf --add-rpath ${
      lib.makeLibraryPath [
        icu
        openssl
      ]
    } "$out/lib/meltype/libMeltypeNative.so"
  '';
  aotFlags = [
    "-p:PublishAot=true"
    "-p:NativeLib=Shared"
    "-p:StripSymbols=true"
    "-p:TreatWarningsAsErrors=true"
  ];
  project = "src/Meltype.Core.CApi/Meltype.Core.CApi.csproj";
  meltype-mozc-helper = stdenvNoCC.mkDerivation {
    pname = "meltype-mozc-helper";
    inherit version;
    src = release;
    nativeBuildInputs = [
      unzip
      autoPatchelfHook
    ];
    buildInputs = [ stdenv.cc.cc.lib ];
    dontConfigure = true;
    dontBuild = true;
    installPhase = ''
      runHook preInstall
      install -Dm755 mozc/meltype_mozc_helper "$out/lib/meltype/mozc/meltype_mozc_helper"
      install -Dm644 mozc/MOZC-LICENSE.txt "$out/share/licenses/meltype-mozc-helper/MOZC-LICENSE.txt"
      install -Dm644 mozc/MOZC-CREDITS.html "$out/share/licenses/meltype-mozc-helper/MOZC-CREDITS.html"
      runHook postInstall
    '';
    meta = meta // {
      description = "Official Mozc conversion helper for Meltype";
      license = with lib.licenses; [
        gpl3Plus
        bsd3
      ];
      sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    };
  };
in
{
  inherit meltype-mozc-helper release;
  meltype-bin = stdenvNoCC.mkDerivation {
    pname = "meltype-bin";
    inherit version;
    src = release;
    nativeBuildInputs = [
      unzip
      autoPatchelfHook
      patchelf
    ];
    buildInputs = [
      stdenv.cc.cc.lib
      zlib
    ];
    dontConfigure = true;
    dontBuild = true;
    installPhase = ''
      runHook preInstall
      ${installCore "libMeltypeNative.so"}
      runHook postInstall
    '';
    postFixup = coreRunpath;
    meta = meta // {
      description = "Official Meltype NativeAOT core library";
      sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    };
  };

  meltype = buildDotnetModule {
    pname = "meltype";
    inherit version src;
    projectFile = project;
    # The SDK in nixpkgs supplies all runtime packs and ILCompiler as local NuGet
    # packages. Meltype has no other PackageReferences.
    dotnet-sdk = dotnetCorePackages.sdk_11_0;
    selfContainedBuild = true;
    dotnetFlags = aotFlags;
    executables = [ ];
    nativeBuildInputs = [
      clang
      patchelf
    ];
    buildInputs = [ zlib ];
    env.GITHUB_REF_TYPE = "tag";
    # Only publish produces the shared library.
    buildPhase = ''
      runHook preBuild
      dotnet publish ${project} -c Release -r ${dotnetCorePackages.systemToDotnetRid stdenv.hostPlatform.system} \
        --no-restore ${lib.escapeShellArgs aotFlags} -o publish
      runHook postBuild
    '';
    installPhase = ''
      runHook preInstall
      ${installCore "publish/libMeltypeNative.so"}
      runHook postInstall
    '';
    postFixup = coreRunpath;
    meta = meta // {
      description = "Meltype NativeAOT core library built from source";
    };
  };
}
