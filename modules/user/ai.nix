# Shared AI tools: Claude Code settings/status line and OpenCode quota sidebar configuration.
{
  config,
  inputs,
  pkgs,
  lib,
  ...
}:
let
  # Quota 5 uses the OpenCode 2 server and TUI plugin APIs.
  quotaPlugin = "@slkiser/opencode-quota@5.0.2";
  opencodeSettings = builtins.fromJSON (builtins.readFile ../../stow/config/opencode/opencode.json);
  jsonFormat = pkgs.formats.json { };

  # Claude Code status line, mirroring what the OpenCode sidebar + quota plugin showed:
  # session name │ model │ context used │ 5h/7d quota │ session cost.
  claudeStatusLine = pkgs.writeShellApplication {
    name = "claude-statusline";
    runtimeInputs = with pkgs; [
      jq
      coreutils
    ];
    text = ''
      input=$(cat)
      get() { jq -r "$1 // empty" <<<"$input"; }

      dim=$'\e[2m' reset=$'\e[0m'
      blue=$'\e[34m' cyan=$'\e[36m'
      green=$'\e[32m' yellow=$'\e[33m' red=$'\e[31m'
      sep=" ''${dim}│''${reset} "

      # Colour a percentage green/yellow/red.
      pct() {
        local v=''${1%.*}
        local c=$green
        if [ "$v" -ge 80 ]; then c=$red; elif [ "$v" -ge 50 ]; then c=$yellow; fi
        printf '%s%s%%%s' "$c" "$v" "$reset"
      }

      out=""
      add() { out+="''${out:+$sep}$1"; }

      name=$(get '.session_name')
      [ -n "$name" ] && add "''${blue}''${name}''${reset}"

      model=$(get '.model.display_name')
      effort=$(get '.effort.level')
      [ -n "$model" ] && add "''${cyan}''${model}''${reset}''${effort:+ ''${dim}(''${effort})''${reset}}"

      ctx=$(get '.context_window.used_percentage')
      [ -n "$ctx" ] && add "''${dim}ctx''${reset} $(pct "$ctx")"

      # Time until an epoch-seconds reset, e.g. " (2h13m)" or " (3d4h)".
      resets_in() {
        [ -n "$1" ] || return 0
        local d=$(( ''${1%.*} - $(date +%s) ))
        [ "$d" -gt 0 ] || d=0
        local days=$(( d / 86400 )) hours=$(( d % 86400 / 3600 )) mins=$(( d % 3600 / 60 ))
        if [ "$days" -gt 0 ]; then printf ' %s(%dd%dh)%s' "$dim" "$days" "$hours" "$reset"
        elif [ "$hours" -gt 0 ]; then printf ' %s(%dh%dm)%s' "$dim" "$hours" "$mins" "$reset"
        else printf ' %s(%dm)%s' "$dim" "$mins" "$reset"
        fi
      }

      quota=""
      for w in five_hour:5h seven_day:7d; do
        used=$(get ".rate_limits.''${w%%:*}.used_percentage")
        [ -n "$used" ] || continue
        resets=$(get ".rate_limits.''${w%%:*}.resets_at")
        quota+="''${quota:+ }''${dim}''${w#*:}''${reset} $(pct "$used")$(resets_in "$resets")"
      done
      [ -n "$quota" ] && add "$quota"

      cost=$(get '.cost.total_cost_usd')
      [ -n "$cost" ] && add "''${dim}$(printf '$%.2f' "$cost")''${reset}"

      printf '%s' "$out"
    '';
  };
in
{
  config = lib.mkIf config.userSettings.packages.cli.enable {
    home.packages = with pkgs; [
      codex
    ];

    programs.claude-code = {
      enable = true;
      # Latest release from the claude-code flake input (see flake.nix).
      package = inputs.claude-code.packages.${pkgs.stdenv.hostPlatform.system}.claude-code;
      # Merge into a writable ~/.claude/settings.json so /config, /model, etc. keep working.
      mutableSettings = true;
      settings = {
        statusLine = {
          type = "command";
          command = lib.getExe claudeStatusLine;
          padding = 0;
        };
        # No Claude attribution in commits or PRs.
        attribution = {
          commit = "";
          pr = "";
        };
        includeCoAuthoredBy = false;
      };
      # Keep this an attrset: a path would take over all of ~/.claude/skills,
      # which Claude Code also writes synced skills into.
      skills = {
        discreet = ./claude/skills/discreet;
        workspaces = ./claude/skills/workspaces;
      };
    };

    assertions = [
      {
        assertion =
          !(lib.any (
            file:
            file.target == lib.removePrefix "${config.home.homeDirectory}/" "${config.xdg.configHome}/opencode"
          ) (lib.attrValues config.home.file));
        message = "OpenCode needs a writable config directory. Manage its individual config files with programs.opencode; do not symlink .config/opencode as a whole directory.";
      }
    ];

    programs.opencode = {
      enable = true;
      settings = lib.mkMerge [
        opencodeSettings
        { plugins = [ quotaPlugin ]; }
      ];
    };

    xdg.configFile."opencode/cli.json".source = ../../stow/config/opencode/cli.json;

    xdg.configFile."opencode/themes/one-dark-transparent.json".source =
      ../../stow/config/opencode/themes/one-dark-transparent.json;

    xdg.configFile."opencode/opencode-quota/quota-toast.json".source =
      jsonFormat.generate "quota-toast.json"
        {
          enabledProviders = "auto";
          formatStyle = "allWindows";
          tuiSidebarPanel.enabled = true;
          enableToast = false;
          tuiCompactStatus.enabled = false;
        };
  };
}
