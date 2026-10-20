# OpenRGB server and declarative startup profiles, deferred until after boot.
{
  config,
  lib,
  ...
}:
let
  cfg = config.systemSettings.openrgb;
  openrgb = lib.getExe config.services.hardware.openrgb.package;
in
{
  options.systemSettings.openrgb = {
    enable = lib.mkEnableOption "OpenRGB lighting control";

    startupProfile = lib.mkOption {
      type = lib.types.enum [
        "all-off"
        "all-light-blue"
      ];
      default = "all-light-blue";
      description = "OpenRGB profile to apply when the service starts.";
    };

    profileMode = lib.mkOption {
      type = lib.types.str;
      default = "static";
      description = ''
        Mode used to generate the solid-color profiles. Must be supported by
        every detected controller. Use Direct for controllers without Static mode.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    services.hardware.openrgb = {
      enable = true;
      startupProfile = cfg.startupProfile;
    };

    systemd.services.openrgb = {
      # UWSM waits for graphical.target. RGB detection must not hold that target
      # (or multi-user.target and LogiOps) up while generating profiles.
      wantedBy = lib.mkForce [ ];
      after = [ config.systemd.defaultUnit ];
      preStart = ''
        # Restore the repeated hardware/color updates on every start. Loading
        # only the cached profile could leave a RAM stick the wrong color.
        # Generate blue last, then let the server apply the selected profile.
        ${openrgb} --noautoconnect --config /var/lib/OpenRGB --mode ${lib.escapeShellArg cfg.profileMode} --color 000000 --save-profile all-off
        ${openrgb} --noautoconnect --config /var/lib/OpenRGB --mode ${lib.escapeShellArg cfg.profileMode} --color 57A3FF --save-profile all-light-blue

        # OpenRGB 1.0 stores JSON under profiles/; older versions used .orp files.
        profile_exists() {
          test -s "/var/lib/OpenRGB/profiles/$1.json" || test -s "/var/lib/OpenRGB/$1.orp"
        }

        profile_exists all-off
        profile_exists all-light-blue
      '';
    };

    # Start with the host's boot target (multi-user.target on headless hosts),
    # without making that target wait for the service.
    # OnActiveSec also works when the timer is first enabled by nixos-rebuild.
    systemd.timers.openrgb = {
      description = "Start OpenRGB without delaying boot";
      wantedBy = [ config.systemd.defaultUnit ];
      timerConfig = {
        OnActiveSec = "1s";
        AccuracySec = "1s";
        Unit = "openrgb.service";
      };
    };
  };
}
