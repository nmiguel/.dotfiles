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
    repeat = false;
    outputModifiers = privateModifiers ++ lib.optional shifted "left_shift";
    aerospaceKey = "ctrl-alt-cmd-${lib.optionalString shifted "shift-"}${key}";
  };
  # Capture focus/layout once, then target that exact window in a single server
  # request. Floating a window must not make a second step act on a newly
  # focused neighbour. Unknown/native-fullscreen windows are left untouched.
  windowLayoutCommand = forceTile: ''
    exec-and-forget aerospace=/opt/homebrew/bin/aerospace
    snapshot="$("$aerospace" list-windows --focused --format '%{window-id}|%{window-layout}')" || exit 1
    IFS='|' read -r window layout <<< "$snapshot"
    case "$window" in ""|*[!0-9]*) exit 1 ;; esac
    case "$layout" in
      floating) target=tiling ;;
      h_tiles|v_tiles|h_accordion|v_accordion) target=${if forceTile then "tiling" else "floating"} ;;
      *) exit 1 ;;
    esac
    "$aerospace" eval "fullscreen --window-id $window off; layout --window-id $window $target; focus --window-id $window"
  '';
  # Floating dialogs are awkward to reach directionally and can end up behind a
  # tiled window. Focus the workspace's floating window; repeat to cycle through
  # several. No floating window is a no-op.
  focusFloatingCommand = ''
    exec-and-forget aerospace=/opt/homebrew/bin/aerospace
    current="$("$aerospace" list-windows --focused --format '%{window-id}' 2>/dev/null)"
    windows="$("$aerospace" list-windows --workspace focused --format '%{window-id}|%{window-layout}')" || exit 1
    next="$(printf '%s\n' "$windows" | /usr/bin/awk -F'|' -v current="$current" '
      $2 != "floating" || $1 !~ /^[0-9]+$/ { next }
      first == "" { first = $1 }
      pick { target = $1; exit }
      $1 == current { pick = 1 }
      END { print (target != "" ? target : first) }
    ')"
    [ -n "$next" ] || exit 0
    "$aerospace" focus --window-id "$next"
  '';
  windowActions = {
    toggleFloating = windowLayoutCommand false;
    tile = windowLayoutCommand true;
    focusFloating = focusFloatingCommand;
  };
  windowShortcuts =
    lib.concatLists (
      lib.mapAttrsToList (key: direction: [
        (
          (shortcut key [ "command" ] false "focus --boundaries all-monitors-outer-frame ${direction}")
          // {
            repeat = true;
          }
        )
        (
          (shortcut key [
            "command"
            "control"
          ] true "move --boundaries all-monitors-outer-frame ${direction}")
          // {
            repeat = true;
          }
        )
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
      # Don't synthesize editing-sensitive Backspace/Space chords. Dedicated
      # internal F-keys also prevent accidental key-repeat toggles/close chains.
      (
        (shortcut "f19" [ "command" "shift" ] false windowActions.toggleFloating)
        // {
          physicalKey = "space";
        }
      )
      (
        (shortcut "f20" [ "command" "control" "shift" ] false windowActions.tile)
        // {
          physicalKey = "space";
        }
      )
      (shortcut "semicolon" [ "command" ] false "balance-sizes")
      (shortcut "enter" [ "command" ] false "exec-and-forget open -a Ghostty")
      (shortcut "b" [ "command" ] false "exec-and-forget open -a Firefox")
      (shortcut "e" [ "command" ] false "exec-and-forget open -a Finder")
      (shortcut "d" [ "command" ] false windowActions.focusFloating)
      ((shortcut "f18" [ "command" ] false "close") // { physicalKey = "backspace"; })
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
      (setCompose 0)
      {
        key_code = keyCode binding.key;
        modifiers = binding.outputModifiers;
        inherit (binding) repeat;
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
    "^io\\.alacritty$"
    "^com\\.github\\.wez\\.wezterm$"
  ];
  terminalCondition = type: {
    inherit type;
    bundle_identifiers = terminalApps;
  };
  # These apps must receive native/remote key sequences, not host text editing.
  remoteApps = [
    "^com\\.microsoft\\.rdc(\\.(mac|macos|osx)(\\..*)?)?$"
    "^com\\.microsoft\\.windowsapp(\\..*)?$"
    "^com\\.realvnc\\.vncviewer$"
    "^com\\.tigervnc\\.vncviewer$"
    "^com\\.apple\\.ScreenSharing$"
    "^com\\.vmware\\.(fusion|horizon|view|proxyApp)(\\..*)?$"
    "^com\\.parallels\\.(desktop|vm|winapp)(\\..*)?$"
    "^org\\.virtualbox\\.app\\.VirtualBoxVM$"
  ];
  guiEditingCondition = {
    type = "frontmost_application_unless";
    bundle_identifiers = terminalApps ++ remoteApps;
  };
  localEditingCondition = {
    type = "frontmost_application_unless";
    bundle_identifiers = remoteApps;
  };
  nativeCommand =
    key: modifiers:
    basic key modifiers [
      {
        key_code = key;
        modifiers = [ "left_command" ];
      }
    ];
  # Terminals keep raw Ctrl+V (Vim visual block / quoted insert); paste there
  # uses Ctrl+Shift+V. GUI apps retain the usual Linux Ctrl+V shortcut.
  pasteRules = [
    ((nativeCommand "v" [ "control" ]) // { conditions = [ guiEditingCondition ]; })
    (
      (nativeCommand "v" [
        "control"
        "shift"
      ])
      // {
        conditions = [ localEditingCondition ];
      }
    )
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
          conditions = [ guiEditingCondition ];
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
    # Fish and Vim already map Ctrl+H (the legacy Linux Ctrl+Backspace byte)
    # to backward word deletion. Alt+Backspace instead sends a Meta sequence.
    (
      (basic "backspace"
        [ "control" ]
        [
          {
            key_code = "h";
            modifiers = [ "left_control" ];
          }
        ]
      )
      // {
        conditions = [ (terminalCondition "frontmost_application_if") ];
      }
    )
    (
      (basic "backspace"
        [ "control" ]
        [
          {
            key_code = "delete_or_backspace";
            modifiers = [ "right_option" ];
          }
        ]
      )
      // {
        conditions = [ localEditingCondition ];
      }
    )
  ];
  # Use native Cocoa navigation only in GUI apps. Terminals retain Ctrl-arrow,
  # Home/End and selection escape sequences for Fish, tmux, Vim, etc. Native
  # Mission Control/App Exposé/Spaces Ctrl-arrow shortcuts are disabled
  # separately so they can reach apps.
  navigation =
    key: modifiers: target: targetModifiers:
    (basic key modifiers [
      {
        key_code = target;
        modifiers = targetModifiers;
      }
    ])
    // {
      from = (from key modifiers) // {
        modifiers = {
          mandatory = modifiers;
          optional = [
            "shift"
            "caps_lock"
          ];
        };
      };
      conditions = [ guiEditingCondition ];
    };
  navigationRules = [
    (navigation "left_arrow" [ "control" ] "left_arrow" [ "right_option" ])
    (navigation "right_arrow" [ "control" ] "right_arrow" [ "right_option" ])
    (navigation "up_arrow" [ "control" ] "up_arrow" [ "right_option" ])
    (navigation "down_arrow" [ "control" ] "down_arrow" [ "right_option" ])
    (navigation "home" [ ] "left_arrow" [ "left_command" ])
    (navigation "end" [ ] "right_arrow" [ "left_command" ])
    (navigation "home" [ "control" ] "up_arrow" [ "left_command" ])
    (navigation "end" [ "control" ] "down_arrow" [ "left_command" ])
    # The built-in keyboard produces Fn-arrow rather than physical Home/End.
    (navigation "left_arrow" [ "fn" ] "left_arrow" [ "left_command" ])
    (navigation "right_arrow" [ "fn" ] "right_arrow" [ "left_command" ])
    (navigation "left_arrow" [ "control" "fn" ] "up_arrow" [ "left_command" ])
    (navigation "right_arrow" [ "control" "fn" ] "down_arrow" [ "left_command" ])
    (
      (basic "backspace"
        [ "control" "fn" ]
        [
          {
            key_code = "delete_forward";
            modifiers = [ "right_option" ];
          }
        ]
      )
      // {
        conditions = [ guiEditingCondition ];
      }
    )
    (
      (basic "backspace"
        [ "shift" "fn" ]
        [
          {
            key_code = "x";
            modifiers = [ "left_command" ];
          }
        ]
      )
      // {
        conditions = [ guiEditingCondition ];
      }
    )
    (
      (basic "delete_forward"
        [ "control" ]
        [
          {
            key_code = "delete_forward";
            modifiers = [ "right_option" ];
          }
        ]
      )
      // {
        conditions = [ guiEditingCondition ];
      }
    )
    (
      (basic "y"
        [ "control" ]
        [
          {
            key_code = "z";
            modifiers = [
              "left_command"
              "left_shift"
            ];
          }
        ]
      )
      // {
        conditions = [ guiEditingCondition ];
      }
    )
    # On HID keyboards Insert is named insert; no overwrite-mode emulation.
    (
      (nativeCommand "insert" [ "control" ])
      // {
        to = [
          {
            key_code = "c";
            modifiers = [ "left_command" ];
          }
        ];
        conditions = [ guiEditingCondition ];
      }
    )
    (
      (nativeCommand "insert" [ "shift" ])
      // {
        to = [
          {
            key_code = "v";
            modifiers = [ "left_command" ];
          }
        ];
        conditions = [ guiEditingCondition ];
      }
    )
    (
      (nativeCommand "delete_forward" [ "shift" ])
      // {
        to = [
          {
            key_code = "x";
            modifiers = [ "left_command" ];
          }
        ];
        conditions = [ guiEditingCondition ];
      }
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
  inherit windowActions;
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
    focus-follows-mouse.enabled = true;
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
            description = "Physical Command window-management shortcuts";
            # Explicit WM actions cancel Compose. In particular, never let its
            # fallback pass Cmd+Backspace through as native delete-to-line-start.
            manipulators = map bridge (windowShortcuts ++ [ screenshotShortcut ]);
          }
          {
            description = "Caps Lock Compose: Portuguese accents on U.S.";
            manipulators = composeRules;
          }
          {
            description = "Linux clipboard and editing shortcuts; preserve terminal controls";
            manipulators = pasteRules ++ editingRules;
          }
          {
            description = "Control-Backspace deletes the preceding word";
            manipulators = wordDeletionRules;
          }
          {
            description = "Linux GUI cursor movement, selection, word deletion, redo and Insert clipboard shortcuts";
            manipulators = navigationRules;
          }
        ];
      }
    ];
  };
}
