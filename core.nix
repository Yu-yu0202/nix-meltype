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
    "1.9.0" = {
      x86_64-linux = {
        suffix = "linux";
        hash = "sha256:d7cdaf4596b68b4c3010ba42b03cc949ff78c30df0e6ccd3a5c059e1a494141c";
      };
      aarch64-linux = {
        suffix = "linux-arm64";
        hash = "sha256:19de556ae1d706282a8339de79f61bb0b3aa83c1eccacd3d8f89796a063471f6";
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
    ln -s ${meltype-mozc}/lib/meltype/mozc "$out/lib/meltype/mozc"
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
  meltype-mozc = stdenvNoCC.mkDerivation {
    pname = "meltype-mozc";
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
      dir="$out/lib/meltype/mozc"
      install -Dm755 mozc/mozc_server "$dir/mozc_server"
      install -Dm644 mozc/mozc.data "$dir/mozc.data"
      install -Dm644 mozc/MOZC-LICENSE.txt "$out/share/licenses/meltype-mozc/MOZC-LICENSE.txt"
      install -Dm644 mozc/MOZC-CREDITS.html "$out/share/licenses/meltype-mozc/MOZC-CREDITS.html"
      install -Dm644 mozc/MOZC-UT-NOTICE.txt "$out/share/licenses/meltype-mozc/MOZC-UT-NOTICE.txt"
      runHook postInstall
    '';
    meta = meta // {
      description = "Official Mozc server and dictionary bundle for Meltype";
      license = with lib.licenses; [
        gpl3Plus
        bsd3
      ];
      sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    };
  };
in
{
  inherit meltype-mozc release;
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
    nugetDeps = ./core-deps.json;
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
