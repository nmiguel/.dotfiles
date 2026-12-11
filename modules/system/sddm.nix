# SDDM display manager.
#
# Two-layer module: declares `systemSettings.sddm.enable` and stays inert
# until a host flips it on.
{
  config,
  pkgs,
  lib,
  ...
}:
let
  cfg = config.systemSettings.sddm;
  xkb = config.services.xserver.xkb;
  mouse = config.services.libinput.mouse;

  # NixOS's default greeter command (Weston kiosk) plus [output] sections that
  # switch the listed outputs off. Kiosk puts the greeter on the first output
  # Weston enumerates, so turning the others off pins it to the one left on.
  # Written by hand: pkgs.formats.ini cannot repeat the [output] section.
  westonIni = pkgs.writeText "sddm-weston.ini" (
    lib.concatStringsSep "\n" (
      [
        "[libinput]"
        "enable-tap=${lib.boolToString mouse.tapping}"
        "left-handed=${lib.boolToString mouse.leftHanded}"
        ""
        "[keyboard]"
        "keymap_model=${xkb.model}"
        "keymap_layout=${xkb.layout}"
        "keymap_variant=${xkb.variant}"
        "keymap_options=${xkb.options}"
      ]
      ++ lib.concatMap (name: [
        ""
        "[output]"
        "name=${name}"
        "mode=off"
      ]) cfg.disabledOutputs
    )
    + "\n"
  );
in
{
  options.systemSettings.sddm = {
    enable = lib.mkEnableOption "the SDDM display manager";
    disabledOutputs = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [ "DP-2" ];
      description = "Connectors the greeter turns off, so it shows on the remaining one.";
    };
  };

  config = lib.mkIf cfg.enable {
    services.displayManager.sddm = {
      enable = true;
      wayland.enable = true;
      wayland.compositorCommand = lib.mkIf (cfg.disabledOutputs != [ ]) (
        "${lib.getExe pkgs.weston} --shell=kiosk -c ${westonIni}"
      );

      autoNumlock = true;

      extraPackages = with pkgs; [
        sddm-astronaut
      ];

      theme = "sddm-astronaut-theme";
      settings = {
        Theme = {
          Current = "sddm-astronaut-theme";
        };
      };
    };

    environment.systemPackages = with pkgs; [
      (sddm-astronaut.override {
        embeddedTheme = "pixel_sakura";
      })
    ];
  };
}
