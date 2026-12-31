# Git and Jujutsu share a per-host commit identity.
{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.userSettings.vcs;
  identity = {
    name = cfg.name;
    email = cfg.email;
  };
in
{
  options.userSettings.vcs = {
    enable = lib.mkEnableOption "the shared Git and Jujutsu configuration" // {
      default = config.userSettings.packages.cli.enable;
    };

    name = lib.mkOption {
      type = lib.types.str;
      default = "Nuno Ramos";
      description = "Author name used by both Git and Jujutsu.";
    };

    email = lib.mkOption {
      type = lib.types.str;
      default = "nmiguel123@gmail.com";
      description = "Author email used by both Git and Jujutsu.";
    };

    credentialHelper = lib.mkOption {
      type = lib.types.str;
      default = "store";
      description = ''
        Git credential helper for HTTPS logins. The default writes them to
        ~/.git-credentials in plain text, so hosts with a keyring should set
        their own.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    programs.git = {
      enable = true;
      settings = {
        user = identity;
        init.defaultBranch = "master";
        alias.readd = "update-index --again";
        rerere.enabled = true;
        credential = {
          helper = cfg.credentialHelper;
          "https://github.com".helper = [
            ""
            "!${lib.getExe pkgs.gh} auth git-credential"
            # Fall back to the global helper when gh has no login.
            cfg.credentialHelper
          ];
        };
      };
    };

    programs.jujutsu = {
      enable = true;
      settings = {
        user = identity;
        revset-aliases = {
          open = "heads(mine()) ~ ::trunk()";
          "branch(to)" = "heads(::to & bookmarks())";
          "closest_bookmark(to)" = "heads(::to & bookmarks())";
          "closest_pushable(to)" = "heads(::to & ~description(exact:'') & (~empty() | merges()))";
        };
        revsets.log = "builtin_log() & (::@ | ancestors(heads(mutable()), 3) | immutable())";
        revsets.bookmark-advance-to = "closest_pushable(@)";
        ui = {
          default-command = "log";
        };
        aliases = {
          e = [ "edit" ];
          nb = [
            "bookmark"
            "create"
            "-r @-"
          ]; # New bookmark.
          r = [ "rebase" ];
          rb = [
            "rebase"
            "-b"
            "@"
            "--onto"
            "trunk()"
          ];
          s = [ "squash" ];
          si = [
            "squash"
            "--interactive"
          ];
          w = [ "workspace" ];
        };
      };
    };

    # jjui from upstream main (see flake.nix). Git from the log view:
    #   shift+f         fetch all from the default remote (below); on a focused
    #                   bookmark (h/l or `i b`) it fetches only that bookmark
    #   shift+g         push the focused bookmark / change id / tag
    #   g               remotes line: f fetch, t fetch tracked,
    #                   shift+p push tracked, shift+d push deleted
    #   esc / shift+w   dismiss sticky or error messages / message history
    programs.jjui = {
      enable = true;
      package = inputs.jjui.packages.${pkgs.stdenv.hostPlatform.system}.jjui;
      settings = {
        preview = {
          show_at_start = true;
        };
        actions = [
          {
            name = "user.git_fetch";
            desc = "fetch all";
            scope = "revisions";
            key = "shift+f";
            lua = ''
              flash("jj git fetch")
              jj_async({ "git", "fetch" })
              jjui.builtin.revisions.refresh()
            '';
          }
        ];
      };
    };
  };
}
