{ packagesFor, homeManager }:
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.programs.meltype;
  im = config.i18n.inputMethod;
  packages = packagesFor pkgs;
  framework =
    if cfg.framework == "auto" then (if im.type == null then "fcitx5" else im.type) else cfg.framework;
  # Home Manager has no i18n.inputMethod IBus backend. Extend the existing
  # GNOME daemon's component search path rather than replacing the daemon.
  gnomeIbus = homeManager && cfg.framework == "ibus";
  defaultFramework = if !homeManager && (im.enabled or null) != null then im.enabled else "fcitx5";
  llamaServers = {
    cpu = packages.meltype-llama-server;
    cuda = packages.meltype-llama-server-cuda;
    vulkan = packages.meltype-llama-server-vulkan;
  };
  frontend = if framework == "ibus" then packages.ibus-meltype else packages.fcitx5-meltype;
  installed = [ cfg.settingsPackage ];
in
{
  options.programs.meltype = {
    enable = lib.mkEnableOption "the Meltype Japanese input method";
    framework = lib.mkOption {
      type = lib.types.enum [
        "auto"
        "fcitx5"
        "ibus"
      ];
      default = "auto";
      description = "Input method framework. Auto uses the configured i18n.inputMethod.type or defaults to fcitx5.";
    };
    variant = lib.mkOption {
      type = lib.types.enum [
        "source"
        "binary"
      ];
      default = "source";
      description = "Build the NativeAOT core and settings application from source or use the official release binaries.";
    };
    package = lib.mkOption {
      type = lib.types.package;
      default = frontend.override {
        meltype = if cfg.variant == "binary" then packages.meltype-bin else packages.meltype;
        meltype-settings = cfg.settingsPackage;
        zenzaiServer = if cfg.zenzai.enable then llamaServers.${cfg.zenzai.acceleration} else null;
        zenzaiModel = if cfg.zenzai.enable then packages.zenzai-model else null;
        zenzaiAcceleration = cfg.zenzai.acceleration;
      };
      defaultText = lib.literalExpression "the Meltype addon or engine built with the selected options";
      description = "Override the complete fcitx5 addon or IBus engine.";
    };
    settingsPackage = lib.mkOption {
      type = lib.types.package;
      default =
        if cfg.variant == "binary" then packages.meltype-settings-bin else packages.meltype-settings;
      defaultText = lib.literalExpression "Meltype's Avalonia settings application for the selected variant";
      description = "Settings application to install and expose from the input method.";
    };
    zenzai = {
      enable = lib.mkEnableOption "the bundled Zenzai model and inference server";
      acceleration = lib.mkOption {
        type = lib.types.enum [
          "cpu"
          "cuda"
          "vulkan"
        ];
        default = "cpu";
        description = "Inference backend for the bundled Zenzai server.";
      };
    };
  };

  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      {
        assertions = [
          {
            assertion =
              if gnomeIbus then
                !im.enable
              else
                im.enable
                && im.type == framework
                && builtins.elem framework [
                  "fcitx5"
                  "ibus"
                ];
            message = "programs.meltype.framework must agree with i18n.inputMethod; Home Manager's GNOME IBus integration requires leaving i18n.inputMethod disabled.";
          }
        ]
        ++ lib.optional gnomeIbus {
          assertion = !config.submoduleSupport.enable;
          message = "Configure IBus with the Meltype NixOS module when using Home Manager as a NixOS module.";
        };
      }
      (lib.mkIf (!gnomeIbus) {
        i18n.inputMethod = {
          # Even a user's mkDefault should take precedence over these fallbacks.
          enable = lib.mkOverride 1100 true;
          type = lib.mkOverride 1100 (if cfg.framework == "auto" then defaultFramework else cfg.framework);
          fcitx5.addons = lib.mkIf (framework == "fcitx5") [ cfg.package ];
        };
      })
      (
        if homeManager then
          {
            home.packages = installed;
            # Desktop processes started by systemd need the same IM variables as
            # login shells. Do not propagate Qt plugin search paths to host apps.
            systemd.user.sessionVariables = lib.mkIf (framework == "fcitx5") (
              lib.mapAttrs (_: lib.mkDefault) (
                lib.getAttrs (lib.filter (name: config.home.sessionVariables ? ${name}) [
                  "GTK_IM_MODULE"
                  "QT_IM_MODULE"
                  "XMODIFIERS"
                  "SDL_IM_MODULE"
                  "GLFW_IM_MODULE"
                ]) config.home.sessionVariables
              )
            );
            xdg.configFile."systemd/user/org.freedesktop.IBus.session.GNOME.service.d/meltype.conf" =
              lib.mkIf gnomeIbus
                {
                  text = ''
                    [Service]
                    Environment=IBUS_COMPONENT_PATH=/usr/share/ibus/component:${cfg.package}/share/ibus/component
                    ExecStart=
                    ExecStart=/bin/sh -c 'if [ "$$XDG_SESSION_TYPE" = x11 ]; then set -- --xim; fi; exec /usr/bin/ibus-daemon --panel disable --cache=refresh "$$@"'
                  '';
                };
          }
        else
          {
            environment.systemPackages = installed;
            i18n.inputMethod.ibus.engines = lib.mkIf (framework == "ibus") [ cfg.package ];
          }
      )
    ]
  );
}
