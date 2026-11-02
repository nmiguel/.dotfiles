{ ... }:
let
  usKeyboardLayout = {
    InputSourceKind = "Keyboard Layout";
    "KeyboardLayout ID" = 0;
    "KeyboardLayout Name" = "U.S.";
  };
in
{
  system.defaults = {
    # Manage the user's input source, not the macOS display language or locale.
    # Log out/in after activation so the input-source service reloads its cache.
    CustomUserPreferences."com.apple.HIToolbox" = {
      AppleEnabledInputSources = [
        usKeyboardLayout
        {
          "Bundle ID" = "com.apple.CharacterPaletteIM";
          InputSourceKind = "Non Keyboard Input Method";
        }
      ];
      AppleSelectedInputSources = [ usKeyboardLayout ];
      AppleInputSourceHistory = [ usKeyboardLayout ];
      AppleCurrentKeyboardLayoutInputSourceID = "com.apple.keylayout.US";
    };

    NSGlobalDomain = {
      # Approximate Tower's 200 ms delay and fast repeat; macOS uses its own scale.
      InitialKeyRepeat = 13;
      KeyRepeat = 1;
      ApplePressAndHoldEnabled = false;

      NSAutomaticCapitalizationEnabled = false;
      NSAutomaticSpellingCorrectionEnabled = false;
      NSAutomaticQuoteSubstitutionEnabled = false;
      NSAutomaticDashSubstitutionEnabled = false;
      NSAutomaticPeriodSubstitutionEnabled = false;
      NSAutomaticInlinePredictionEnabled = false;

      AppleShowAllExtensions = true;
      NSNavPanelExpandedStateForSaveMode = true;
      NSNavPanelExpandedStateForSaveMode2 = true;

      # Keep the laptop's brightness/media keys rather than defaulting to F1-F12.
      "com.apple.keyboard.fnState" = false;
    };

    finder = {
      AppleShowAllFiles = true;
      FXPreferredViewStyle = "Nlsv";
      _FXSortFoldersFirst = true;
      ShowPathbar = true;
      ShowStatusBar = true;
      NewWindowTarget = "Home";
      FXDefaultSearchScope = "SCcf";
    };

    # The Dock also hosts native desktop features, so hide it without disabling
    # its process or interfering with Mission Control and Spaces.
    dock = {
      autohide = true;
      show-recents = false;
      mru-spaces = false;
      expose-group-apps = true;
    };

    # Keep native fullscreen independent too. AeroSpace's global workspace pool
    # is separate from these native Spaces; use one native desktop per display.
    # Changing this preference requires logging out and back in.
    spaces.spans-displays = false;

    menuExtraClock = {
      Show24Hour = true;
      ShowSeconds = false;
      ShowDate = 1;
    };
    controlcenter.BatteryShowPercentage = true;

    screensaver = {
      askForPassword = true;
      askForPasswordDelay = 0;
    };

    # Leave appearance and trackpad preferences unchanged. The native screenshot
    # shortcut lives in shortcuts.nix; input/window bindings live in input-bindings.nix.
  };
}
