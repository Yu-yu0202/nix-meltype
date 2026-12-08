{
  lib,
  stdenv,
  stdenvNoCC,
  buildDotnetModule,
  dotnetCorePackages,
  autoPatchelfHook,
  makeWrapper,
  unzip,
  clang,
  zlib,
  icu,
  openssl,
  fontconfig,
  makeFontsConf,
  writeText,
  noto-fonts-cjk-sans,
  dbus,
  libglvnd,
  libice,
  libsm,
  libx11,
  libxcursor,
  libxext,
  libxfixes,
  libxi,
  libxrandr,
  vulkan-loader,
  xdg-utils,
  xvfb-run,
  xdotool,
  src,
  release,
  version,
  meta,
}:
let
  project = "src/Meltype.Settings/Meltype.Settings.csproj";
  fontsConf = makeFontsConf {
    fontDirectories = [ "${noto-fonts-cjk-sans}/share/fonts" ];
    includes = [
      "/etc/fonts/fonts.conf"
      "${fontconfig.out}/etc/fonts/conf.d"
      # A system sans-serif alias can outrank the language in upstream's
      # fc-match query. Require kana/kanji coverage and use the JP face as a fallback.
      (writeText "meltype-japanese-font.conf" ''
        <?xml version="1.0"?>
        <!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">
        <fontconfig>
          <match target="pattern">
            <test name="family"><string>sans-serif</string></test>
            <test name="lang" compare="contains"><string>ja</string></test>
            <edit name="family" mode="append_last" binding="strong"><string>Noto Sans CJK JP</string></edit>
            <edit name="charset" mode="append">
              <charset><int>0x3042</int><int>0x65e5</int></charset>
            </edit>
          </match>
        </fontconfig>
      '')
    ];
  };
  common = {
    inherit version;
    strictDeps = true;
    nativeBuildInputs = [
      autoPatchelfHook
      makeWrapper
    ];
    buildInputs = [
      stdenv.cc.cc.lib
      fontconfig
      zlib
    ];
    # NativeAOT and Avalonia dlopen these at runtime. SkiaSharp and
    # HarfBuzzSharp are installed next to the executable for both variants.
    runtimeDependencies = map lib.getLib [
      icu
      openssl
      fontconfig
      dbus
      libglvnd
      libice
      libsm
      libx11
      libxcursor
      libxext
      libxfixes
      libxi
      libxrandr
      vulkan-loader
    ];
    appendRunpaths = [ "$ORIGIN" ];

    doInstallCheck = stdenv.buildPlatform.canExecute stdenv.hostPlatform;
    nativeInstallCheckInputs = [
      xvfb-run
      xdotool
    ];
    installCheckPhase = ''
      runHook preInstallCheck
      export HOME="$TMPDIR/home" XDG_DATA_HOME="$TMPDIR/data" XDG_RUNTIME_DIR="$TMPDIR/runtime"
      mkdir -p "$HOME"
      mkdir -m700 "$XDG_RUNTIME_DIR"
      FONTCONFIG_FILE=${fontsConf} ${fontconfig.bin}/bin/fc-match --format='%{lang}\n' sans-serif:lang=ja \
        | grep -qw ja
      # Open the settings before any IME engine has created the data directory.
      timeout 30 xvfb-run -a bash -e -c '
        "$1" &
        gui=$!
        trap "kill $gui 2>/dev/null || :; wait $gui || :" EXIT
        for i in {1..100}; do
          if xdotool search --onlyvisible --class "^MeltypeSettings$"; then
            exit 0
          fi
          kill -0 "$gui"
          sleep 0.1
        done
        exit 1
      ' smoke "$out/bin/meltype-settings"
      test ! -e "$XDG_DATA_HOME/Meltype/crash.log"
      runHook postInstallCheck
    '';

    meta = meta // {
      description = "Avalonia settings application for Meltype";
      mainProgram = "meltype-settings";
    };
  };
  installSettings = publishDir: executable: linuxDir: ''
    runHook preInstall
    dir="$out/lib/meltype-settings"
    install -Dm755 ${publishDir}/${executable} "$dir/MeltypeSettings"
    install -m755 ${publishDir}/lib{SkiaSharp,HarfBuzzSharp}.so "$dir/"
    install -Dm644 ${linuxDir}/icon.png "$out/share/meltype/icon.png"
    makeWrapper "$dir/MeltypeSettings" "$out/bin/meltype-settings" \
      --prefix PATH : ${
        lib.makeBinPath [
          fontconfig.bin
          xdg-utils
        ]
      } \
      --set-default FONTCONFIG_FILE ${fontsConf}
    mkdir -p "$out/share/applications"
    substitute ${linuxDir}/ibus-setup-meltype.desktop "$out/share/applications/ibus-setup-meltype.desktop" \
      --replace-fail '@DIR@/meltype-settings' "$out/bin/meltype-settings" \
      --replace-fail '@DIR@/icon.png' "$out/share/meltype/icon.png"
    install -Dm644 LICENSE "$out/share/licenses/meltype-settings/LICENSE"
    install -Dm644 THIRD-PARTY-NOTICES.md "$out/share/licenses/meltype-settings/THIRD-PARTY-NOTICES.md"
    runHook postInstall
  '';
in
{
  meltype-settings = buildDotnetModule (
    common
    // {
      pname = "meltype-settings";
      inherit src;
      projectFile = project;
      nugetDeps = ./settings-deps.json;
      dotnet-sdk = dotnetCorePackages.sdk_11_0;
      selfContainedBuild = true;
      nativeBuildInputs = common.nativeBuildInputs ++ [ clang ];
      env.GITHUB_REF_TYPE = "tag";
      buildPhase = ''
        runHook preBuild
        dotnet publish ${project} -c Release -r ${dotnetCorePackages.systemToDotnetRid stdenv.hostPlatform.system} \
          --no-restore -p:StripSymbols=true -o publish
        runHook postBuild
      '';
      installPhase = installSettings "publish" "MeltypeSettings" "linux";
    }
  );

  meltype-settings-bin = stdenvNoCC.mkDerivation (
    common
    // {
      pname = "meltype-settings-bin";
      src = release;
      nativeBuildInputs = common.nativeBuildInputs ++ [ unzip ];
      dontConfigure = true;
      dontBuild = true;
      installPhase = installSettings "." "meltype-settings" ".";
      meta = common.meta // {
        sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
      };
    }
  );
}
