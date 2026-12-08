# Meltype for Nix

[Meltype](https://github.com/yksr-melt/Meltype) v1.8.0 を NixOS / Home Manager で使うための Flake です。
`x86_64-linux` と `aarch64-linux` 向けに、fcitx5 アドオン、IBus エンジン、Avalonia 設定アプリを提供します。

## 導入

[Yu-yu0202/nix-meltype](https://github.com/Yu-yu0202/nix-meltype) を利用側の `flake.nix` に追加します。

```nix
inputs.meltype = {
  url = "github:Yu-yu0202/nix-meltype";
  inputs.nixpkgs.follows = "nixpkgs";
};
```

### NixOS

- **Module:** `inputs.meltype.nixosModules.default`
- **Framework:** 既存の `i18n.inputMethod.type`（`fcitx5` / `ibus`）を使用。未設定なら fcitx5。
- **既存設定:** `fcitx5.addons` / `ibus.engines` に Meltype が追加されます。入力ソースの順序や既定値はそのままです。

`flake.nix` の `outputs = inputs@{ nixpkgs, ... }: { ... };` 内で、使う構成の `modules` に追加します。

```nix
nixosConfigurations.my-host = nixpkgs.lib.nixosSystem {
  modules = [
    ./configuration.nix
    inputs.meltype.nixosModules.default
  ];
};
```

**fcitx5 + Mozc** — `configuration.nix` の例:

```nix
{ pkgs, ... }:
{
  programs.meltype = {
    enable = true;
    framework = "fcitx5";
  };
  i18n.inputMethod.fcitx5.addons = [ pkgs.fcitx5-mozc ];
}
```

**IBus + 公式バイナリ版** — `configuration.nix` の別例:

```nix
{
  programs.meltype = {
    enable = true;
    framework = "ibus";
    variant = "binary"; # 既定は "source"
  };
}
```

既存の `i18n.inputMethod.type` を明示している場合は、`framework` と一致させてください。
`sudo nixos-rebuild switch --flake .#my-host` で適用します。

### Home Manager

- **Module:** `inputs.meltype.homeManagerModules.default`
- **Standalone:** `homeManagerConfiguration.modules` に追加します（下記参照）。
- **NixOS に組み込み済み:** 利用するユーザーの `home-manager.users.<name>.imports` に追加します。
  NixOS で IBus を使う場合は [NixOS モジュール](#nixos)で設定してください。

```nix
# flake.nix の outputs 内（inputs.home-manager は設定済みとする）
homeConfigurations.alice = inputs.home-manager.lib.homeManagerConfiguration {
  pkgs = nixpkgs.legacyPackages.x86_64-linux; # ARM64 では aarch64-linux
  modules = [
    ./home.nix
    inputs.meltype.homeManagerModules.default
  ];
};
```

**fcitx5** — 既存の `home.nix` に追加:

```nix
{
  programs.meltype.enable = true;
  # 既存の i18n.inputMethod.fcitx5.addons はそのまま利用できます。
}
```

**IBus（NixOS 以外の GNOME）** — `home.nix` の別例:

```nix
{
  programs.meltype = {
    enable = true;
    framework = "ibus";
  };
}
```

- **前提:** `org.freedesktop.IBus.session.GNOME.service` が `/usr/bin/ibus-daemon` を起動する環境。
- **統合:** `/usr/share/ibus/component` を残したまま Meltype を追加します。Home Manager 側の `i18n.inputMethod.enable` は無効のままにします。
- **設定画面:** ホームプロファイルの `share` が `XDG_DATA_DIRS` に含まれていれば、GNOME の入力ソースから開けます。

Standalone の例は `home-manager switch --flake .#alice` で適用します。

### Wayland

| デスクトップ | Framework | 設定 |
| --- | --- | --- |
| KDE Plasma | fcitx5 | システム設定 → **仮想キーボード** → **Fcitx 5** を選び、KWin に起動を任せます。 |
| GNOME | IBus（標準） | [NixOS](#nixos) または [Home Manager](#home-manager) の IBus 例を使います。 |
| その他、または GNOME + fcitx5 | fcitx5 | コンポジターに応じて [fcitx5 の Wayland ガイド](https://fcitx-im.org/wiki/Using_Fcitx_5_on_Wayland)を参照してください。 |

**fcitx5 の Wayland 設定** — NixOS の `configuration.nix` / Home Manager の `home.nix` 共通:

```nix
{
  programs.meltype = {
    enable = true;
    framework = "fcitx5";
  };
  i18n.inputMethod.fcitx5.waylandFrontend = true;
}
```

**KDE Plasma + Home Manager** — KWin に起動を任せる場合は、上記に加えて `home.nix` で次を設定します。

```nix
{
  i18n.inputMethod.fcitx5.systemd.enable = false;
}
```

**適用後（X11 / Wayland 共通）:** ログインし直し、fcitx5 の設定ツールまたはデスクトップの入力ソース一覧で **Meltype** を追加します
（IBus のエンジン ID: `meltype`）。

### パッケージと設定画面

`programs.meltype.variant` は既定が `"source"` で、NativeAOT コアと設定アプリをソースからビルドします。
`"binary"` を指定すると、両方を公式リリースから取得します。対応する Flake パッケージは
コアが `meltype` / `meltype-bin`、設定アプリが `meltype-settings` / `meltype-settings-bin` です。
両方とも公式リリースの Mozc Helper を使用します。これは Meltype 専用の標準入出力プロトコルを備え、
別の入力メソッドの Mozc サーバーとは独立して動作します。上流では固定の Mozc コミットを
Bazel と manylinux でビルドしています。ここではその成果物だけを固定ハッシュで取り出し、Nix 用に ELF を調整します。
fcitx5 の `.so` は、どちらのコアを選んでも利用者の `pkgs.fcitx5` に対してソースからビルドします。

`overlays.default` を `nixpkgs.overlays` に追加すると、同じパッケージを利用者の `pkgs` から直接参照できます。
モジュールはオーバーレイを要求しません。`programs.meltype.package` は完成したアドオンまたはエンジンを、
`programs.meltype.settingsPackage` は設定画面を差し替えるためのオプションです。
fcitx5 本体を独自のパッケージに差し替える場合は、アドオンも同じ本体でビルドしてください
（例: `pkgs.fcitx5-meltype.override { fcitx5 = myFcitx5; }`）。

`meltype-settings` はどちらの版でも、コマンド、アプリ一覧、または入力メソッドの Meltype の設定ボタンから開けます。
設定項目はアプリに組み込まれているので、エンジンをまだ起動していなくても設定できます。
設定アプリは X11 を使います。Wayland セッションでは XWayland が必要です。
日本語フォントは fontconfig で選択し、パッケージは Noto Sans CJK JP も提供します。
設定・学習データ・ユーザー辞書は `$XDG_DATA_HOME/Meltype`（既定は `~/.local/share/Meltype`）に保存されます。
モジュールは `config.json` を管理しないため、GUI で編集できます。

## Zenzai

```nix
programs.meltype.zenzai = {
  enable = true;
  acceleration = "vulkan"; # "cpu"（既定）、"cuda"、"vulkan"
};
```

既定では無効で、アドオン／エンジンの実行時クロージャーにサーバーもモデルも入りません。
有効にすると Meltype が公式の配置規則に沿って `zenzai/` のサーバーとモデルを見つけ、
必要になった時にローカルで起動します。実行時のダウンロードはありません。既存の `config.json` で
`UseZenzai` が `false` の場合は GUI でオンにし、`ZenzaiServerPath` と `ZenzaiModelPath` は空にすると
同梱のものが選ばれます。手動で記入したパスは上流の仕様どおり優先されます。

- **CPU**: GPU ドライバー不要。上流同様、対応する CPU バックエンドを実行時に選びます。
- **Vulkan**: NVIDIA、AMD、Intel などの Vulkan 対応ドライバーが必要です。NixOS では
  `hardware.graphics.enable = true;` と使用する GPU 用のドライバーを設定してください。
- **CUDA**: CUDA に対応する NVIDIA ドライバーと、利用者の nixpkgs で CUDA パッケージへの
  `allowUnfree` 設定が必要です。NixOS のドライバーは `/run/opengl-driver/lib` から解決します。
  `nixpkgs.config.cudaCapabilities` でビルド対象を絞れます。
  standalone Flake の `meltype-llama-server-cuda` は CUDA 依存の評価用に `allowUnfree` を有効にしています。

GPU 版は指定したバックエンドで既定の GPU オフロードを有効にします。
設定アプリで GPU を選択するか、`config.json` の `ZenzaiDevice` に `llama-server --list-devices` に出る名前を指定できます。
非 NixOS で GPU を使う場合は、ホスト側の Vulkan ICD または `libcuda.so.1` が Nix のプロセスから見える必要があります。

llama.cpp の版（`b11719`）とソースのハッシュ、モデルのリビジョン、配置名、ハッシュは
上流の `native/zenzai/zenzai.env` を参照します。リモートでは `ggml-model-Q5_K_M.gguf`、
インストール時は `zenz-v3.2-small-Q5_K_M.gguf` です。
v1.8.0 でもこれらの固定値とこの Flake の nixpkgs リビジョンは同じで、既存の Zenzai ビルドを再利用できます。

## ビルドと検証

```sh
nix flake show --all-systems
nix flake check -L
nix build -L --no-link .#meltype .#meltype-bin .#meltype-mozc-helper \
  .#fcitx5-meltype .#ibus-meltype .#meltype-settings .#meltype-settings-bin
```

ソース版は `buildDotnetModule` と nixpkgs の .NET 11 SDK（`dotnetCorePackages.sdk_11_0`）を使います。
NativeAOT 用の NuGet パック（ILCompiler、ランタイムなど）は SDK のローカルソースから解決し、
設定アプリの Avalonia などの依存関係は [`settings-deps.json`](settings-deps.json) に固定しています。
`nix flake check` は上流の fcitx5 テスト、IBus のキー処理・Mozc 変換テスト、IBus デーモン経由の
コンポーネント登録、両設定アプリの Xvfb での起動確認を実行します。自身の構成でのモジュール評価は
`nix eval --raw .#nixosConfigurations.<hostname>.config.programs.meltype.package.drvPath` または
`nix eval --raw .#homeConfigurations.<username>.activationPackage.drvPath` で確認できます。

```sh
core="$(nix build --no-link --print-out-paths .#meltype)"
ldd "$core/lib/meltype/libMeltypeNative.so"
nm -D --defined-only "$core/lib/meltype/libMeltypeNative.so" | grep -F meltype_start_key_count
nix run .#meltype-settings
nix run .#meltype-settings-bin
```

モデルを使った推論の確認（CPU の例。Zenzai を使う場合は、利用するバックエンドだけビルドしてください）:

```sh
model="$(nix build --no-link --print-out-paths .#zenzai-model)"
nix run .#meltype-llama-server -- \
  -m "$model/share/meltype/zenzai/zenz-v3.2-small-Q5_K_M.gguf" \
  --override-kv tokenizer.ggml.pre=str:gpt-2 \
  -c 1024 --parallel 1 --host 127.0.0.1 --port 8080 -ngl 0
# 別の端末から:
curl --fail http://127.0.0.1:8080/health
curl --fail http://127.0.0.1:8080/completion \
  -H 'Content-Type: application/json' \
  -d '{"prompt":"\uee00キョウハイイテンキデスネ\uee01","n_predict":24,"temperature":0}'
```

GPU では `.#meltype-llama-server-vulkan` または `.#meltype-llama-server-cuda` で `--list-devices` を確認し、
上のサーバー起動を `-ngl auto --device Vulkan0` または `-ngl auto --device CUDA0`（表示された名前）で試します。
`-lv 5` を付けると、どのデバイスにモデルが配置されたかをログで確認できます。
デスクトップでの確認は、Meltype に切り替えて日本語を変換し `llama-server` の起動を確認してください。
アドオン共存は、Meltype と既存の Mozc / Hazkey を同じプロファイルに登録し、両者で入力・切り替えを試せます。
Wayland のネイティブ入力経路は対象のコンポジター上で、設定画面の起動は GUI セッションで確認してください。
`x86_64-linux` ではソース版・公式バイナリ版のコアで fcitx5 / IBus のテストと打鍵数の保存を確認し、
両設定アプリを Xvfb と headless Weston（XWayland）で起動しました。
aarch64 端末は未所持のため、`aarch64-linux` は Flake 評価と公式 ELF の確認まで実施しています。
ビルド・実行は同アーキテクチャのマシンか Nix ビルダーで、上記と同じ `nix build` / `nix flake check` コマンドを実行してください。

## 出典とライセンス

この Flake は [Unlicense](LICENSE) です。[aster-void/nix-meltype](https://github.com/aster-void/nix-meltype)（Unlicense）の
`packagesFor`、コアと Mozc の配置・ELF 調整、フロントエンドの起動・テスト方法を再利用しています。原作者である aster-void 氏に感謝を申し上げます。
パッケージの Meltype、Mozc、llama.cpp、zenz モデルには各上流のライセンスが適用されます。
