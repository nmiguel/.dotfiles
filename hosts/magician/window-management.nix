{
  config,
  lib,
  pkgs,
  ...
}:
let
  bindings = import ./input-bindings.nix { inherit lib; };
  karabinerConfig = (pkgs.formats.json { }).generate "magician-karabiner.json" bindings.karabiner;
  karabinerTarget = "${config.xdg.configHome}/karabiner/karabiner.json";
in
{
  # Do not install Nix copies or register AeroSpace's own login item as well.
  xdg.configFile."aerospace/aerospace.toml" = {
    source = (pkgs.formats.toml { }).generate "magician-aerospace.toml" bindings.aerospace;
    onChange = ''
      if /opt/homebrew/bin/aerospace list-modes --current >/dev/null 2>&1; then
        run /opt/homebrew/bin/aerospace reload-config --no-gui
      fi
    '';
  };

  launchd.agents.aerospace = {
    enable = true;
    config = {
      ProgramArguments = [ "/Applications/AeroSpace.app/Contents/MacOS/AeroSpace" ];
      RunAtLoad = true;
      ProcessType = "Interactive";
      # Explicit Quit must work for recovery; do not immediately respawn the app.
      KeepAlive = false;
    };
  };

  # Karabiner cannot reliably watch a symlinked JSON file. Deploy an atomic,
  # user-owned regular file instead, preserving any differing configuration first.
  # Nix is authoritative: edits made in Karabiner's GUI are backed up and replaced
  # at the next activation. Other files in its config directory are untouched.
  home.activation.karabinerConfig = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    target=${lib.escapeShellArg karabinerTarget}
    if ! /usr/bin/cmp -s ${karabinerConfig} "$target"; then
      if [[ -v DRY_RUN ]]; then
        echo "Would back up and install Karabiner configuration at $target"
      else
        /bin/mkdir -p "$(/usr/bin/dirname "$target")"
        if [[ -e "$target" || -L "$target" ]]; then
          backup="$(/usr/bin/mktemp "$target.backup.XXXXXX")"
          /bin/cp -pL "$target" "$backup"
          echo "Saved previous Karabiner configuration to $backup"
        fi
        candidate="$(/usr/bin/mktemp "$target.new.XXXXXX")"
        /usr/bin/install -m 600 ${karabinerConfig} "$candidate"
        /bin/mv -f "$candidate" "$target"
      fi
    fi
  '';
}
