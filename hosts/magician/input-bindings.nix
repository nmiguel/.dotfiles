# Pure input data shared by the Home Manager deployment, native screenshots,
# and scripts/test-magician-input.py. Homebrew owns both applications.
{ lib }:
let
  workspaces = map toString (lib.range 1 10);
  directions = {
    h = "left";
    j = "down";
    k = "up";
    l = "right";
  };
  privateModifiers = [
    "left_control"
    "left_option"
    "left_command"
  ];
  # Physical Cmd shortcuts and synthesized native Cmd shortcuts must be distinct:
  # Ctrl+L -> Cmd+L should reach the browser, not focus a window. Karabiner does
  # not recursively remap its output, so only physical WM chords get this layer.
  shortcut = key: modifiers: shifted: action: {
    inherit key modifiers action;
    outputModifiers = privateModifiers ++ lib.optional shifted "left_shift";
    aerospaceKey = "ctrl-alt-cmd-${lib.optionalString shifted "shift-"}${key}";
  };
  windowShortcuts =
    lib.concatLists (
      lib.mapAttrsToList (key: direction: [
        (shortcut key [ "command" ] false "focus --boundaries all-monitors-outer-frame ${direction}")
        (shortcut key [
          "command"
          "control"
        ] true "move --boundaries all-monitors-outer-frame ${direction}")
      ]) directions
    )
    ++ lib.concatMap (
      workspace:
      let
        key = if workspace == "10" then "0" else workspace;
      in
      [
        (shortcut key [ "command" ] false "workspace ${workspace}")
        (shortcut key [ "command" "control" ] true "move-node-to-workspace ${workspace}")
      ]
    ) workspaces
    ++ [
      (shortcut "m" [ "command" ] false "move-workspace-to-monitor --wrap-around next")
      (shortcut "m" [ "command" "control" ] true "move-node-to-monitor --wrap-around next")
      (
        (shortcut "tab" [ "command" "shift" ] false "focus-monitor --wrap-around next")
        // {
          physicalKey = "m";
        }
      )
      (shortcut "f" [ "command" ] false "fullscreen")
      (shortcut "space" [ "command" "shift" ] true "layout floating tiling")
      (shortcut "semicolon" [ "command" ] false "balance-sizes")
      (shortcut "enter" [ "command" ] false "exec-and-forget open -a Ghostty")
      (shortcut "b" [ "command" ] false "exec-and-forget open -a Firefox")
      (shortcut "e" [ "command" ] false "exec-and-forget open -a Finder")
      (shortcut "backspace" [ "command" ] false "close")
      (shortcut "r" [ "command" "control" ] true "reload-config")
    ];
  screenshotShortcut = shortcut "s" [ "command" "shift" ] true null;
  keyCode =
    key:
    {
      backspace = "delete_or_backspace";
      enter = "return_or_enter";
      space = "spacebar";
    }
    .${key} or key;
  from = key: modifiers: {
    key_code = keyCode key;
    modifiers = {
      mandatory = modifiers;
      optional = [ "caps_lock" ];
    };
  };
  basic = key: modifiers: events: {
    type = "basic";
    from = from key modifiers;
    to = events;
  };
  bridge =
    binding:
    basic (binding.physicalKey or binding.key) binding.modifiers [
      {
        key_code = keyCode binding.key;
        modifiers = binding.outputModifiers;
      }
    ];
  builtInKeyboard = {
    type = "device_if";
    identifiers = [ { is_built_in_keyboard = true; } ];
  };
  builtInModifier =
    source: target:
    (basic source [ ] [ { key_code = target; } ])
    // {
      from = {
        key_code = source;
        modifiers.optional = [ "any" ];
      };
      conditions = [ builtInKeyboard ];
    };
  fnSeenVariable = "magician_builtin_fn_seen";
  builtInModifierRules =
    lib.mapAttrsToList builtInModifier {
      left_command = "left_option";
      right_command = "right_option";
      left_option = "left_command";
      right_option = "right_command";
    }
    ++ [
      # Only a real Fn event from the built-in keyboard enables the other half
      # of the swap. If hardware/firmware hides Fn, Control stays usable. These
      # generated events are not remapped again (including Compose's Option).
      (
        (builtInModifier "fn" "left_control")
        // {
          to = [
            {
              set_variable = {
                name = fnSeenVariable;
                value = 1;
              };
            }
            { key_code = "left_control"; }
          ];
        }
      )
      (
        (builtInModifier "left_control" "fn")
        // {
          conditions = [
            builtInKeyboard
            {
              type = "variable_if";
              name = fnSeenVariable;
              value = 1;
            }
          ];
        }
      )
    ];
  terminalApps = [
    "^com\\.mitchellh\\.ghostty$"
    "^net\\.kovidgoyal\\.kitty$"
    "^com\\.apple\\.Terminal$"
    "^com\\.googlecode\\.iterm2$"
    "^org\\.alacritty$"
    "^com\\.github\\.wez\\.wezterm$"
  ];
  terminalCondition = type: {
    inherit type;
    bundle_identifiers = terminalApps;
  };
  nativeCommand =
    key: modifiers:
    basic key modifiers [
      {
        key_code = key;
        modifiers = [ "left_command" ];
      }
    ];
  # Paste is Ctrl+V even in terminals, as requested. Ctrl+Alt+V is an escape
  # hatch for raw Ctrl+V (Vim visual block / terminal quoted insert).
  pasteRules = [
    (
      (basic "v"
        [ "control" "option" ]
        [
          {
            key_code = "v";
            modifiers = [ "left_control" ];
          }
        ]
      )
      // {
        conditions = [ (terminalCondition "frontmost_application_if") ];
      }
    )
    (nativeCommand "v" [ "control" ])
    (nativeCommand "v" [
      "control"
      "shift"
    ])
    (
      (nativeCommand "c" [
        "control"
        "shift"
      ])
      // {
        conditions = [ (terminalCondition "frontmost_application_if") ];
      }
    )
  ];
  editingRules =
    map
      (
        key:
        (basic key
          [ "control" ]
          [
            {
              key_code = key;
              modifiers = [ "left_command" ];
            }
          ]
        )
        // {
          from = (from key [ "control" ]) // {
            modifiers = {
              mandatory = [ "control" ];
              optional = [
                "shift"
                "caps_lock"
              ];
            };
          };
          conditions = [ (terminalCondition "frontmost_application_unless") ];
        }
      )
      [
        "a"
        "b"
        "c"
        "f"
        "g"
        "i"
        "l"
        "n"
        "o"
        "p"
        "q"
        "r"
        "s"
        "t"
        "u"
        "w"
        "x"
        "z"
      ];
  wordDeletionRules = [
    (
      (basic "backspace"
        [ "control" ]
        [
          {
            key_code = "delete_or_backspace";
            modifiers = [ "left_option" ];
          }
        ]
      )
      // {
        conditions = [ (terminalCondition "frontmost_application_if") ];
      }
    )
    (basic "backspace"
      [ "control" ]
      [
        {
          key_code = "delete_or_backspace";
          modifiers = [ "right_option" ];
        }
      ]
    )
  ];
  composeVariable = "magician_compose";
  setCompose = value: {
    set_variable = {
      name = composeVariable;
      inherit value;
    };
  };
  composeCondition = value: {
    type = "variable_if";
    name = composeVariable;
    inherit value;
  };
  composeTimeout = {
    to_if_invoked = [ (setCompose 0) ];
    to_if_canceled = [ ];
  };
  composeKey =
    key: modifiers: events:
    (basic key modifiers events) // { conditions = [ (composeCondition 1) ]; };
  deadKey =
    key: modifiers: nativeKey:
    composeKey key modifiers [
      (setCompose 0)
      # Right Option remains native in Ghostty; left Option belongs to tmux.
      {
        key_code = nativeKey;
        modifiers = [ "right_option" ];
        repeat = false;
      }
    ];
  composeRules = [
    (
      (basic "caps_lock" [ ] [ (setCompose 1) ])
      // {
        to_delayed_action = composeTimeout;
        parameters."basic.to_delayed_action_delay_milliseconds" = 2000;
      }
    )
    (deadKey "quote" [ ] "e")
    (deadKey "grave_accent_and_tilde" [ ] "grave_accent_and_tilde")
    (deadKey "grave_accent_and_tilde" [ "shift" ] "n")
    (deadKey "6" [ "shift" ] "i")
    (deadKey "quote" [ "shift" ] "u")
    (
      (composeKey "comma" [ ] [ (setCompose 2) ])
      // {
        to_delayed_action = composeTimeout;
        parameters."basic.to_delayed_action_delay_milliseconds" = 2000;
      }
    )
    (
      (basic "c"
        [ ]
        [
          (setCompose 0)
          {
            key_code = "c";
            modifiers = [ "right_option" ];
          }
        ]
      )
      // {
        from = {
          key_code = "c";
          modifiers.optional = [ "shift" ];
        };
        conditions = [ (composeCondition 2) ];
      }
    )
  ]
  # Shift must not cancel Compose before typing ~, ^, or an uppercase cedilla.
  ++
    map
      (
        key:
        (basic key [ ] [ { from_event = true; } ])
        // {
          from = {
            key_code = key;
            modifiers.optional = [ "any" ];
          };
          conditions = [
            {
              type = "variable_unless";
              name = composeVariable;
              value = 0;
            }
          ];
          to_delayed_action = composeTimeout;
          parameters."basic.to_delayed_action_delay_milliseconds" = 2000;
        }
      )
      [
        "left_shift"
        "right_shift"
        "left_control"
        "right_control"
        "left_option"
        "right_option"
        "left_command"
        "right_command"
        "fn"
      ]
  ++ [
    # Unsupported sequences (including Escape) cancel without swallowing the key.
    # A native dead key already emitted by an accent is cancelled with Escape.
    {
      type = "basic";
      from = {
        any = "key_code";
        modifiers.optional = [ "any" ];
      };
      conditions = [
        {
          type = "variable_unless";
          name = composeVariable;
          value = 0;
        }
      ];
      to = [
        (setCompose 0)
        { from_event = true; }
      ];
    }
  ];
in
{
  # Cmd | Ctrl | Option | Shift. See shortcuts.nix for native symbolic hotkey 184.
  screenshotModifiers = 1966080;
  aerospace = {
    config-version = 2;
    start-at-login = false; # One Home Manager launchd agent owns startup.
    auto-reload-config = true;
    persistent-workspaces = workspaces;
    default-root-container-layout = "tiles";
    default-root-container-orientation = "auto";
    enable-normalization-flatten-containers = true;
    enable-normalization-opposite-orientation-for-nested-containers = true;
    automatically-unhide-macos-hidden-apps = true;
    on-focused-monitor-changed = [ "move-mouse monitor-lazy-center" ];
    gaps = {
      inner.horizontal = 2;
      inner.vertical = 2;
      outer = {
        left = 4;
        right = 4;
        top = 4;
        bottom = 4;
      };
    };
    # No force assignments: all ten workspaces can move freely between monitors.
    mode.main.binding = lib.listToAttrs (
      map (binding: {
        name = binding.aerospaceKey;
        value = binding.action;
      }) windowShortcuts
    );
  };
  karabiner = {
    global.show_in_menu_bar = true;
    profiles = [
      {
        name = "Magician";
        selected = true;
        virtual_hid_keyboard.keyboard_type_v2 = "ansi";
        complex_modifications.rules = [
          {
            description = "Built-in keyboard only: Command/Option swap; Fn/Control swap after Fn detection";
            # Modifier normalization must precede Compose's modifier passthrough.
            manipulators = builtInModifierRules;
          }
          {
            description = "Caps Lock Compose: Portuguese accents on U.S.";
            manipulators = composeRules;
          }
          {
            description = "Physical Command window-management shortcuts";
            manipulators = map bridge (windowShortcuts ++ [ screenshotShortcut ]);
          }
          {
            description = "Linux clipboard and editing shortcuts; preserve terminal controls";
            manipulators = pasteRules ++ editingRules;
          }
          {
            description = "Control-Backspace deletes the preceding word";
            manipulators = wordDeletionRules;
          }
        ];
      }
    ];
  };
}
