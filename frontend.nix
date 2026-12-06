# The layouts, fcitx5 tests and IBus wrapper are adapted from
# aster-void/nix-meltype (Unlicense).
{
  lib,
  stdenv,
  cmake,
  ctestCheckHook,
  fcitx5,
  ibus,
  python3,
  dbus,
  gobject-introspection,
  wrapGAppsNoGuiHook,
  makeWrapper,
  xdg-utils,
  src,
  version,
  meta,
  framework,
  meltype,
  meltype-settings,
  zenzaiServer ? null,
  zenzaiModel ? null,
  zenzaiAcceleration ? "cpu",
}:
let
  isFcitx = framework == "fcitx5";
  python = python3.withPackages (ps: [ ps.pygobject3 ]);
  # IBus.Property(type=...) and other convenience constructors need these.
  ibusOverrides = "${ibus}/${python3.sitePackages}";
  coreDir = "${meltype}/lib/meltype";
  runtimeDir = "${placeholder "out"}/lib/meltype";
in
assert (zenzaiServer == null) == (zenzaiModel == null);
stdenv.mkDerivation {
  pname = "${framework}-meltype";
  inherit version src;
  strictDeps = true;
  patches = [ ./xdg-data-home.patch ];
  nativeBuildInputs = [
    makeWrapper
  ]
  ++ (
    if isFcitx then
      [ cmake ]
    else
      [
        gobject-introspection
        wrapGAppsNoGuiHook
      ]
  );
  buildInputs = [ (if isFcitx then fcitx5 else ibus) ];
  dontWrapGApps = true;

  dontConfigure = !isFcitx;
  dontBuild = !isFcitx;
  cmakeDir = "../linux/fcitx5";
  cmakeFlags = [
    (lib.cmakeFeature "MELTYPE_DIR" runtimeDir)
    (lib.cmakeBool "BUILD_TESTING" true)
  ];
  postPatch =
    if isFcitx then
      ''
        substituteInPlace linux/fcitx5/CMakeLists.txt \
          --replace-fail /usr/share/fcitx5/addon/keyboard.conf ${fcitx5}/share/fcitx5/addon/keyboard.conf
      ''
    else
      ''
        # These tests assert Mozc's results, even in builds that bundle Zenzai.
        substituteInPlace linux/tests/test_integration.py \
          --replace-fail '"LiveConversion": False, "SigilWordsDirect": False,' \
                         '"LiveConversion": False, "SigilWordsDirect": False, "UseZenzai": False,'
      '';
  doCheck = isFcitx;
  nativeCheckInputs = lib.optional isFcitx ctestCheckHook;
  preCheck = lib.optionalString isFcitx ''
    # Upstream's test cases expect kana conversion without the Mozc helper.
    export HOME="$TMPDIR" MELTYPE_DATA_DIR="$TMPDIR/test-data"
    export MELTYPE_DIR="$TMPDIR/meltype-nomozc"
    mkdir -p "$MELTYPE_DIR"
    ln -s ${coreDir}/libMeltypeNative.so "$MELTYPE_DIR/"
  '';

  installPhase = ''
    runHook preInstall
    dir="$out/lib/meltype"
    ${if isFcitx then "cd .." else ""}
    install -Dm644 linux/icon.png "$dir/icon.png"
    ln -s ${coreDir}/libMeltypeNative.so ${coreDir}/mozc ${lib.getExe meltype-settings} "$dir/"
  ''
  + lib.optionalString (zenzaiServer != null) ''
    mkdir -p "$dir/zenzai"
    ln -s ${zenzaiModel}/share/meltype/zenzai/*.gguf "$dir/zenzai/"
    ${
      if zenzaiAcceleration == "cpu" then
        ''
          ln -s ${lib.getExe zenzaiServer} "$dir/zenzai/llama-server"
        ''
      else
        ''
          # With no named device upstream passes "-ngl 0". The selected GPU build
          # should offload by default; a device explicitly selected by the user
          # is still passed through to llama-server.
          makeWrapper ${lib.getExe zenzaiServer} "$dir/zenzai/llama-server" \
            --append-flags "-ngl auto"
        ''
    }
  ''
  + (
    if isFcitx then
      ''
        install -Dm755 build/meltype.so "$out/lib/fcitx5/meltype.so"
        install -Dm644 linux/fcitx5/meltype-addon.conf "$out/share/fcitx5/addon/meltype.conf"
        mkdir -p "$out/share/fcitx5/inputmethod"
        substitute linux/fcitx5/meltype.conf "$out/share/fcitx5/inputmethod/meltype.conf" \
          --replace-fail @DIR@ "$dir"
      ''
    else
      ''
        install -Dm755 linux/ibus-engine-meltype "$dir/ibus-engine-meltype"
        mkdir -p "$out/share/ibus/component"
        substitute linux/meltype.xml "$out/share/ibus/component/meltype.xml" \
          --replace-fail '@DIR@/ibus-engine-meltype' "$out/libexec/ibus-engine-meltype" \
          --replace-fail '@DIR@' "$dir" \
          --replace-fail '@VERSION@' '${version}'
      ''
  )
  + ''
    runHook postInstall
  '';

  postFixup = lib.optionalString (!isFcitx) ''
    makeWrapper ${python.interpreter} "$out/libexec/ibus-engine-meltype" \
      "''${gappsWrapperArgs[@]}" \
      --prefix PYTHONPATH : ${ibusOverrides} \
      --suffix PATH : ${lib.makeBinPath [ xdg-utils ]} \
      --add-flags "$out/lib/meltype/ibus-engine-meltype"
  '';

  doInstallCheck = !isFcitx;
  nativeInstallCheckInputs = lib.optionals (!isFcitx) [
    python
    ibus
    dbus
  ];
  installCheckPhase = lib.optionalString (!isFcitx) ''
    runHook preInstallCheck
    export HOME="$TMPDIR" XDG_RUNTIME_DIR="$TMPDIR/runtime" XDG_DATA_HOME="$TMPDIR/data"
    export PYTHONPATH=${ibusOverrides}
    export GI_TYPELIB_PATH=${lib.getLib ibus}/lib/girepository-1.0''${GI_TYPELIB_PATH:+:$GI_TYPELIB_PATH}
    mkdir -m700 "$XDG_RUNTIME_DIR"

    "$out/libexec/ibus-engine-meltype" --version | grep -F "Meltype ${version}"
    python3 linux/tests/test_virtual_key.py
    timeout 120 python3 linux/tests/test_integration.py "$out/lib/meltype"

    export IBUS_ADDRESS="unix:path=$TMPDIR/ibus.socket"
    export IBUS_COMPONENT_PATH="$out/share/ibus/component"
    timeout 60 dbus-run-session --config-file=${dbus}/share/dbus-1/session.conf -- bash -eu -c '
      ibus-daemon -s -p disable -c disable -E disable -a "$IBUS_ADDRESS" --cache=none &
      daemon=$!
      trap "kill $daemon || :; wait $daemon || :" EXIT
      for i in {1..50}; do
        test -S "$TMPDIR/ibus.socket" && break
        sleep 0.1
      done
      python3 ${./check-ibus.py}
    '
    test -s "$XDG_DATA_HOME/Meltype/config.schema.json"
    runHook postInstallCheck
  '';

  meta =
    meta
    // {
      description = "Meltype Japanese input method for ${framework}";
    }
    // lib.optionalAttrs (!isFcitx) {
      isIbusEngine = true;
    };
}
