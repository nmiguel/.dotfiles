# Umbriel is a separate session; all of its integration is gated by this flag.
{
  inputs,
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.systemSettings.umbriel;
  toml = pkgs.formats.toml { };
  bind = command: {
    action = "spawn ${command}";
    repeat = false;
  };

  # Keep the same pinned Dux and Qt runtime as the ordinary Dux module. Only
  # Umbriel needs the workspace label/navigation fixes; Hyprland uses the original
  # package. Patch installed QML because upstream's source root is core/.
  duxPackage = (inputs.dux-shell.lib.mkDmsShell pkgs).override {
    duxQtBase = config.programs.dank-material-shell.duxQtBase.package;
  };
in
{
  imports = [ inputs.umbriel.nixosModules.default ];

  options.systemSettings.umbriel.enable = lib.mkEnableOption "the Umbriel Wayland compositor";

  config = lib.mkIf cfg.enable {
    programs.umbriel.enable = true;
    services.displayManager.defaultSession = lib.mkDefault "umbriel";
    programs.umbriel.package =
      inputs.umbriel.packages.${pkgs.stdenv.hostPlatform.system}.default.overrideAttrs
        (old: {
          patches = (old.patches or [ ]) ++ [ ./umbriel/scrolling-direction-follows-output.patch ];
        });

    # start-umbriel owns environment publication, graphical-session.target,
    # Xwayland and the portals. Dux/Noctalia already run as session services.
    environment.etc."umbriel/shell.toml".source = toml.generate "umbriel-shell.toml" {
      keybinds =
        lib.optionalAttrs config.systemSettings.dux.enable {
          "Mod+Space" = bind "dms ipc call spotlight toggle";
          "Mod+Comma" = bind "dms ipc call settings focusOrToggle";
          "Mod+R" = bind "dms ipc call powermenu toggle";
          "Mod+Shift+V" = bind "dms ipc call clipboard toggle";
          "Mod+T" = bind "dms ipc call widget toggle volumeMixer";
          "Ctrl+Shift+Escape" = bind "dms ipc call processlist focusOrToggle";
        }
        // lib.optionalAttrs config.systemSettings.noctalia.enable {
          "Mod+Space" = bind "noctalia msg panel-toggle launcher";
          "Mod+Comma" = bind "noctalia msg settings-toggle";
          "Mod+R" = bind "noctalia msg panel-toggle session";
          "Mod+Shift+V" = bind "noctalia msg panel-toggle clipboard";
          "Mod+T" = bind "noctalia msg panel-toggle control-center audio";
        };
    };

    programs.dank-material-shell.package = lib.mkIf config.systemSettings.dux.enable (
      duxPackage.overrideAttrs (old: {
        postInstall = old.postInstall + ''
          # Numeric names are the global workspace numbers shown in the bar/OSD.
          # Retain the per-output position separately for clicks and scrolling.
          substituteInPlace "$out/share/quickshell/dms/Common/WorkspaceModel.js" \
            --replace-fail \
              'idx: ws.index,' \
              'idx: ws.named === true && /^[0-9]+$/.test(ws.name) ? Number(ws.name) : ws.index, position: ws.index,'
          substituteInPlace "$out/share/quickshell/dms/Services/CompositorService.qml" \
            --replace-fail \
              'UmbrielService.action("workspace-switch", String(record.idx), "--output", record.output);' \
              'UmbrielService.action("workspace-switch", "--index", String(record.position), "--output", record.output);'
        '';
      })
    );

    environment.systemPackages = [
      (pkgs.writeShellScriptBin "umbriel-tower" ''
        exec ${pkgs.python3}/bin/python3 ${../../stow/config/umbriel/helpers.py} "$@"
      '')
      (pkgs.writeShellApplication {
        name = "umbriel-screenshot";
        runtimeInputs = with pkgs; [
          grim
          slurp
          satty
          coreutils
        ];
        text = ''
          geometry=$(slurp -d) || exit 0
          mkdir -p "$HOME/Pictures/Screenshots"
          grim -g "$geometry" - | satty -f - -o "$HOME/Pictures/Screenshots/%Y%m%d_%H%M%S.png"
        '';
      })
    ];
  };
}
