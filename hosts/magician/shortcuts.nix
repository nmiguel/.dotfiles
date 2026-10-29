{ lib, ... }:
let
  # Native "Screenshot and recording options" (normally Command+Shift+5).
  # Parameters are the unmodified character, macOS S keycode, and Cmd|Shift mask.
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
          <integer>1179648</integer>
        </array>
      </dict>
    </dict>
  '';
in
{
  home.activation.screenshotShortcut = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    # Match Tower's Super+Shift+S without installing a global hotkey service.
    # Merge only entry 184; writing AppleSymbolicHotKeys through CustomUserPreferences
    # would replace the whole dictionary and discard unrelated keyboard shortcuts.
    run /usr/bin/defaults write com.apple.symbolichotkeys AppleSymbolicHotKeys \
      -dict-add 184 ${lib.escapeShellArg screenshotShortcut}

    # Reload native shortcuts where supported; logging out/in is the fallback.
    activateSettings=/System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings
    if [[ -x "$activateSettings" ]]; then
      run "$activateSettings" -u
    fi
  '';
}
