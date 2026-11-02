{ ... }:
{
  # Homebrew must already be installed. Native GUI apps have a single owner;
  # Home Manager supplies their configuration, not another copy of these apps.
  homebrew = {
    enable = true;
    taps = [ "nikitabobko/tap" ];
    casks = [
      "ghostty"
      "firefox"
      "google-chrome"
      "1password"
      "nikitabobko/tap/aerospace"
      "karabiner-elements"
    ];
    onActivation = {
      cleanup = "none";
      autoUpdate = false;
      upgrade = false;
    };
  };
}
