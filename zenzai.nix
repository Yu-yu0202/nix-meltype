{
  pkgs,
  src,
  meta,
}:
let
  inherit (pkgs) lib;
  # Read the literal KEY=value settings shared by the official builds.
  upstream = builtins.listToAttrs (
    lib.concatMap (
      line:
      let
        parts = builtins.match "([A-Z0-9_]+)=([^[:space:]]+)" line;
      in
      lib.optional (parts != null) {
        name = lib.elemAt parts 0;
        value = lib.elemAt parts 1;
      }
    ) (lib.splitString "\n" (builtins.readFile "${src}/native/zenzai/zenzai.env"))
  );
  # This is the remote filename in native/build-core-linux.sh. ZENZ_NAME is
  # the filename upstream uses after downloading the model.
  modelRepo = "https://huggingface.co/Miwa-Keita/zenz-v3.2-small-gguf";
  llamaSrc = pkgs.fetchurl {
    url = "https://github.com/ggml-org/llama.cpp/archive/refs/tags/${upstream.LLAMA_BUILD}.tar.gz";
    hash = "sha256:${upstream.LLAMA_SOURCE_SHA256}";
  };
  llamaServer =
    acceleration:
    let
      cuda = acceleration == "cuda";
      vulkan = acceleration == "vulkan";
      inherit (pkgs) cudaPackages;
      stdenv = if cuda then cudaPackages.backendStdenv else pkgs.stdenv;
    in
    stdenv.mkDerivation {
      pname = "meltype-llama-server" + lib.optionalString (acceleration != "cpu") "-${acceleration}";
      version = upstream.LLAMA_BUILD;
      src = llamaSrc;
      strictDeps = true;
      nativeBuildInputs = [
        pkgs.cmake
        pkgs.ninja
        pkgs.patchelf
      ]
      ++ lib.optionals cuda [
        cudaPackages.cuda_nvcc
        pkgs.autoAddDriverRunpath
      ]
      ++ lib.optional vulkan pkgs.shaderc;
      buildInputs =
        lib.optionals cuda (
          with cudaPackages;
          [
            cccl
            cuda_cudart
            libcublas
          ]
        )
        ++ lib.optionals vulkan (
          with pkgs;
          [
            spirv-headers
            vulkan-headers
            vulkan-loader
          ]
        );

      cmakeFlags =
        with lib;
        [
          (cmakeBool "BUILD_SHARED_LIBS" true)
          (cmakeBool "GGML_NATIVE" false)
          (cmakeBool "GGML_BACKEND_DL" true)
          (cmakeBool "GGML_CPU_ALL_VARIANTS" true)
          (cmakeBool "GGML_OPENMP" false)
          (cmakeBool "GGML_CUDA" cuda)
          (cmakeBool "GGML_VULKAN" vulkan)
          (cmakeBool "LLAMA_OPENSSL" false)
          (cmakeBool "LLAMA_BUILD_UI" false)
          (cmakeBool "LLAMA_USE_PREBUILT_UI" false)
          (cmakeBool "LLAMA_BUILD_TESTS" false)
          (cmakeBool "LLAMA_BUILD_EXAMPLES" false)
          (cmakeBool "LLAMA_BUILD_SERVER" true)
          (cmakeBool "CMAKE_BUILD_WITH_INSTALL_RPATH" true)
          (cmakeFeature "CMAKE_INSTALL_RPATH" "$ORIGIN")
          (cmakeFeature "LLAMA_BUILD_NUMBER" (lib.removePrefix "b" upstream.LLAMA_BUILD))
        ]
        ++ lib.optional cuda (
          lib.cmakeFeature "CMAKE_CUDA_ARCHITECTURES" cudaPackages.flags.cmakeCudaArchitecturesString
        );

      ninjaFlags = [ "llama-server" ];
      # Same private layout as native/zenzai/build-llama-server.sh: the
      # executable and the dynamically loaded backends live together.
      installPhase = ''
        runHook preInstall
        dir="$out/libexec/meltype-llama"
        install -Dm755 bin/llama-server "$dir/llama-server"
        for library in bin/*.so; do
          soname="$(patchelf --print-soname "$library")"
          install -m755 "$library" "$dir/''${soname:-$(basename "$library")}"
        done
        mkdir -p "$out/bin"
        ln -s "$dir/llama-server" "$out/bin/llama-server"
        install -Dm644 ../LICENSE "$out/share/licenses/llama.cpp/LICENSE"
        runHook postInstall
      '';
      meta = meta // {
        description = "Meltype's pinned llama-server with ${acceleration} inference";
        homepage = "https://github.com/ggml-org/llama.cpp";
        license = lib.licenses.mit;
        mainProgram = "llama-server";
      };
    };
in
{
  zenzai-model = pkgs.stdenvNoCC.mkDerivation {
    pname = "zenzai-model";
    version = upstream.ZENZ_COMMIT;
    src = pkgs.fetchurl {
      url = "${modelRepo}/resolve/${upstream.ZENZ_COMMIT}/ggml-model-Q5_K_M.gguf";
      hash = "sha256:${upstream.ZENZ_SHA256}";
    };
    dontUnpack = true;
    installPhase = ''
      runHook preInstall
      install -Dm644 "$src" "$out/share/meltype/zenzai/${upstream.ZENZ_NAME}"
      install -Dm644 ${
        pkgs.fetchurl {
          url = "https://www.apache.org/licenses/LICENSE-2.0.txt";
          hash = "sha256:cfc7749b96f63bd31c3c42b5c471bf756814053e847c10f3eb003417bc523d30";
        }
      } "$out/share/licenses/zenzai-model/LICENSE"
      runHook postInstall
    '';
    meta = meta // {
      description = "Zenz-v3.2-small Q5_K_M GGUF model for Meltype's Zenzai";
      homepage = modelRepo;
      license = lib.licenses.asl20;
    };
  };
  meltype-llama-server = llamaServer "cpu";
  meltype-llama-server-cuda = llamaServer "cuda";
  meltype-llama-server-vulkan = llamaServer "vulkan";
}
