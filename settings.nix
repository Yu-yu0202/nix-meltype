{
  lib,
  stdenvNoCC,
  python3,
  wrapGAppsHook4,
  gobject-introspection,
  gtk4,
  graphene,
  pango,
  src,
  version,
  meta,
  meltype,
}:
let
  python = python3.withPackages (ps: [ ps.pygobject3 ]);
in
stdenvNoCC.mkDerivation {
  pname = "meltype-settings";
  inherit src version;
  strictDeps = true;
  nativeBuildInputs = [
    python
    wrapGAppsHook4
    gobject-introspection
  ];
  buildInputs = [
    gtk4
    graphene
    pango
  ];
  dontConfigure = true;

  # Upstream writes the schema only on engine startup. Generate a read-only
  # fallback with the same code so the GUI also opens before first use.
  buildPhase = ''
    runHook preBuild
    export HOME="$TMPDIR" MELTYPE_DATA_DIR="$TMPDIR/meltype"
    python3 - <<'PY'
    import ctypes
    import os

    core = ctypes.CDLL("${meltype}/lib/meltype/libMeltypeNative.so")
    core.meltype_init.argtypes = [ctypes.c_char_p]
    core.meltype_shutdown.restype = None
    core.meltype_init(os.fsencode(os.environ["HOME"]))
    core.meltype_shutdown()
    PY
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    install -Dm644 "$MELTYPE_DATA_DIR/config.schema.json" "$out/share/meltype/config.schema.json"
    install -Dm644 linux/icon.png "$out/share/meltype/icon.png"
    install -Dm755 linux/meltype-settings "$out/bin/meltype-settings"
    substituteInPlace "$out/bin/meltype-settings" \
      --replace-fail '#!/usr/bin/env python3' '#!${python.interpreter}' \
      --replace-fail 'except FileNotFoundError as error:' 'except FileNotFoundError:' \
      --replace-fail 'raise SettingsError(f"{path} がありません。Meltype で一度文字を入力してから、設定画面を開き直してください") from error' \
                     "return json.loads(Path('$out/share/meltype/config.schema.json').read_text(encoding='utf-8'))"
    mkdir -p "$out/share/applications"
    substitute linux/ibus-setup-meltype.desktop "$out/share/applications/ibus-setup-meltype.desktop" \
      --replace-fail '@DIR@/meltype-settings' "$out/bin/meltype-settings" \
      --replace-fail '@DIR@/icon.png' "$out/share/meltype/icon.png"
    runHook postInstall
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    "$out/bin/meltype-settings" --help >/dev/null
    runHook postInstallCheck
  '';

  meta = meta // {
    description = "GTK 4 settings editor for Meltype";
    mainProgram = "meltype-settings";
  };
}
