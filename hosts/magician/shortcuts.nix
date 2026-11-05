{ lib, pkgs, ... }:
let
  bindings = import ./input-bindings.nix { inherit lib; };
  # Native "Screenshot and recording options" (normally Command+Shift+5).
  # Karabiner sends physical Cmd+Shift+S through the private WM chord so a
  # translated Ctrl+Shift+S remains available to apps as Save As.
  screenshotShortcut = ''
    <dict>
      <key>enabled</key><true/>
      <key>value</key>
      <dict>
        <key>type</key><string>standard</string>
        <key>parameters</key>
        <array>
          <integer>115</integer>
          <integer>1</integer>
          <integer>${toString bindings.screenshotModifiers}</integer>
        </array>
      </dict>
    </dict>
  '';
in
{
  home.activation.screenshotShortcut = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    # Match Tower's physical Super+Shift+S through Karabiner's private chord.
    # Merge only entry 184; writing AppleSymbolicHotKeys through CustomUserPreferences
    # would replace the whole dictionary and discard unrelated keyboard shortcuts.
    run /usr/bin/defaults write com.apple.symbolichotkeys AppleSymbolicHotKeys \
      -dict-add 184 ${lib.escapeShellArg screenshotShortcut}

    # Let terminal Ctrl-arrow / Ctrl-Shift-arrow escape sequences reach Fish,
    # tmux and Vim instead of Mission Control, App Exposé or desktop switching.
    # Preserve custom chords and each entry's saved parameters, and never replace
    # the whole dictionary.
    run ${lib.getExe pkgs.python3} ${./macos-shortcuts.py}

    # Reload native shortcuts where supported; logging out/in is the fallback.
    activateSettings=/System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings
    if [[ -x "$activateSettings" ]]; then
      run "$activateSettings" -u
    fi
  '';
}
