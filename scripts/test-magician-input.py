#!/usr/bin/env python3
"""Check generated Magician input rules without installing or activating apps."""

import importlib.util
import json
import os
import re
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parents[1]
KARABINER_CLI = Path(
    "/Library/Application Support/org.pqrs/Karabiner-Elements/bin/karabiner_cli"
)


class MagicianInputTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.data = json.loads(
            subprocess.check_output(
                [
                    "nix",
                    "eval",
                    "--impure",
                    "--json",
                    "--expr",
                    "let f = builtins.getFlake (toString ./.); in "
                    "import ./hosts/magician/input-bindings.nix { lib = f.inputs.nixpkgs.lib; }",
                ],
                cwd=ROOT,
                text=True,
            )
        )
        cls.aerospace = cls.data["aerospace"]
        cls.rules = cls.data["karabiner"]["profiles"][0]["complex_modifications"][
            "rules"
        ]
        cls.manipulators = [m for rule in cls.rules for m in rule["manipulators"]]

    def event(
        self, key, modifiers=(), app="org.mozilla.firefox", state=None, device=None
    ):
        """Model basic rule matching/output; real OS dead-key handling is manual."""
        state = {} if state is None else state
        device = {"is_built_in_keyboard": False} if device is None else device
        modifiers = set(modifiers)
        for m in self.manipulators:
            matches = True
            for condition in m.get("conditions", []):
                kind = condition["type"]
                if kind.startswith("variable_"):
                    equal = state.get(condition["name"], 0) == condition["value"]
                    matches &= equal if kind == "variable_if" else not equal
                elif kind.startswith("frontmost_application_"):
                    equal = any(
                        re.search(p, app) for p in condition["bundle_identifiers"]
                    )
                    matches &= equal if kind.endswith("_if") else not equal
                elif kind in ("device_if", "device_unless"):
                    equal = any(
                        all(device.get(k) == v for k, v in identifier.items())
                        for identifier in condition["identifiers"]
                    )
                    matches &= equal if kind == "device_if" else not equal
                else:
                    self.fail(f"Unmodelled condition: {kind}")
            source = m["from"]
            if not matches or source.get("key_code", key) != key:
                continue
            mandatory = set(source.get("modifiers", {}).get("mandatory", []))
            optional = set(source.get("modifiers", {}).get("optional", []))
            if not mandatory <= modifiers:
                continue
            if "any" not in optional and not modifiers <= mandatory | optional:
                continue
            output = []
            for item in m.get("to", []):
                if "set_variable" in item:
                    variable = item["set_variable"]
                    state[variable["name"]] = variable["value"]
                elif item.get("from_event"):
                    output.append((key, modifiers))
                elif "key_code" in item:
                    output.append(
                        (
                            item["key_code"],
                            set(item.get("modifiers", [])) | (modifiers - mandatory),
                        )
                    )
                else:
                    self.fail(f"Unmodelled event: {item}")
            return output
        return [(key, modifiers)]

    def command(self, key, modifiers):
        output = self.event(key, modifiers)
        self.assertEqual(len(output), 1)
        out_key, out_modifiers = output[0]
        key_alias = {
            "return_or_enter": "enter",
            "delete_or_backspace": "backspace",
            "spacebar": "space",
        }
        aliases = {
            "left_control": "ctrl",
            "left_option": "alt",
            "left_command": "cmd",
            "left_shift": "shift",
        }
        chord = "-".join(
            [
                aliases[m]
                for m in ("left_control", "left_option", "left_command", "left_shift")
                if m in out_modifiers
            ]
            + [key_alias.get(out_key, out_key)]
        )
        return self.aerospace["mode"]["main"]["binding"].get(chord)

    def test_ten_movable_global_workspaces(self):
        self.assertEqual(
            self.aerospace["persistent-workspaces"], list(map(str, range(1, 11)))
        )
        self.assertNotIn("workspace-to-monitor-force-assignment", self.aerospace)
        for number in range(1, 11):
            key = str(number % 10)
            self.assertEqual(self.command(key, ["command"]), f"workspace {number}")
            self.assertEqual(
                self.command(key, ["command", "control"]),
                f"move-node-to-workspace {number}",
            )

    def test_built_in_command_option_swap_only(self):
        swaps = {
            "left_command": "left_option",
            "right_command": "right_option",
            "left_option": "left_command",
            "right_option": "right_command",
        }
        for source, target in swaps.items():
            self.assertEqual(
                self.event(source, device={"is_built_in_keyboard": True}),
                [(target, set())],
            )
            self.assertEqual(
                self.event(source, ["shift"], device={"is_built_in_keyboard": True}),
                [(target, {"shift"})],
            )
            # An external Apple keyboard must not match merely by vendor.
            for device in ({"is_built_in_keyboard": False, "vendor_id": 1452}, {}):
                self.assertEqual(self.event(source, device=device), [(source, set())])

    def test_built_in_fn_control_swap_requires_observed_fn(self):
        builtin = {"is_built_in_keyboard": True}
        state = {}
        # Without a detectable Fn key, neither half of the swap is enabled.
        self.assertEqual(
            self.event("left_control", state=state, device=builtin),
            [("left_control", set())],
        )
        self.assertEqual(self.event("fn", state=state), [("fn", set())])
        self.assertNotIn("magician_builtin_fn_seen", state)
        self.assertEqual(
            self.event("fn", state=state, device=builtin), [("left_control", set())]
        )
        self.assertEqual(state["magician_builtin_fn_seen"], 1)
        self.assertEqual(
            self.event("left_control", state=state, device=builtin), [("fn", set())]
        )
        self.assertEqual(
            self.event("right_control", state=state, device=builtin),
            [("right_control", set())],
        )
        # Detection never changes any external keyboard's modifiers.
        for key in ("fn", "left_control", "right_control"):
            self.assertEqual(self.event(key, state=state), [(key, set())])

    def test_built_in_modifier_roles_feed_existing_shortcuts(self):
        builtin = {"is_built_in_keyboard": True}
        state = {}
        aliases = {
            "left_command": "command",
            "left_option": "option",
            "left_control": "control",
        }

        def modifier(key):
            output = self.event(key, state=state, device=builtin)
            return aliases[output[0][0]]

        command = modifier("left_option")
        control = modifier("fn")
        option = modifier("left_command")
        self.assertEqual(
            self.command("h", [command]),
            "focus --boundaries all-monitors-outer-frame left",
        )
        self.assertEqual(
            self.command("5", [command, control]), "move-node-to-workspace 5"
        )
        self.assertEqual(
            self.event("v", [control], device=builtin), [("v", {"left_command"})]
        )
        self.assertEqual(
            self.event(
                "delete_or_backspace",
                [control],
                "com.mitchellh.ghostty",
                device=builtin,
            ),
            [("h", {"left_control"})],
        )
        self.assertEqual(
            self.event("h", [option], "com.mitchellh.ghostty", device=builtin),
            [("h", {"option"})],
        )

        # Normalize modifiers even while a Compose sequence is pending, without
        # recursively turning the generated native accent back into Command.
        self.event("caps_lock", state=state, device=builtin)
        self.assertEqual(
            self.event("right_command", state=state, device=builtin),
            [("right_option", set())],
        )
        self.assertEqual(
            self.event("quote", state=state, device=builtin), [("e", {"right_option"})]
        )

    def test_monitor_commands(self):
        self.assertEqual(
            self.command("m", ["command"]),
            "move-workspace-to-monitor --wrap-around next",
        )
        self.assertEqual(
            self.command("m", ["command", "control"]),
            "move-node-to-monitor --wrap-around next",
        )
        self.assertEqual(
            self.command("m", ["command", "shift"]), "focus-monitor --wrap-around next"
        )

    def test_focus_move_and_clipboard_do_not_collide(self):
        for key, direction in zip("hjkl", ["left", "down", "up", "right"]):
            self.assertEqual(
                self.command(key, ["command"]),
                f"focus --boundaries all-monitors-outer-frame {direction}",
            )
            self.assertEqual(
                self.command(key, ["command", "control"]),
                f"move --boundaries all-monitors-outer-frame {direction}",
            )
        self.assertIsNone(self.command("l", ["control"]))
        self.assertEqual(self.event("l", ["control"]), [("l", {"left_command"})])
        self.assertEqual(self.event("v", ["control"]), [("v", {"left_command"})])
        self.assertEqual(self.event("v", ["command"]), [("v", {"command"})])
        self.assertIsNone(self.command("v", ["command"]))
        self.assertEqual(
            self.command("spacebar", ["command", "shift"]),
            self.data["windowActions"]["toggleFloating"],
        )

    def test_close_float_and_retile_use_one_shot_non_editing_keys(self):
        bindings = self.aerospace["mode"]["main"]["binding"]
        cases = [
            ("delete_or_backspace", ["command"], "f18", "close"),
            (
                "spacebar",
                ["command", "shift"],
                "f19",
                self.data["windowActions"]["toggleFloating"],
            ),
            (
                "spacebar",
                ["command", "control", "shift"],
                "f20",
                self.data["windowActions"]["tile"],
            ),
        ]
        for key, modifiers, internal, action in cases:
            self.assertEqual(self.command(key, modifiers), action)
            self.assertEqual(self.event(key, modifiers)[0][0], internal)
            source = next(
                m
                for m in self.manipulators
                if m["from"].get("key_code") == key
                and m["from"].get("modifiers", {}).get("mandatory") == modifiers
            )
            self.assertIs(source["to"][-1]["repeat"], False)
        self.assertNotIn("ctrl-alt-cmd-backspace", bindings)
        self.assertNotIn("ctrl-alt-cmd-shift-space", bindings)
        # Navigation is still intentionally repeatable, unlike close/toggles.
        navigation = next(
            m
            for m in self.manipulators
            if m["from"].get("key_code") == "h"
            and m["from"].get("modifiers", {}).get("mandatory") == ["command"]
        )
        self.assertIs(navigation["to"][-1]["repeat"], True)
        self.assertEqual(self.command("delete_or_backspace", ["command"]), "close")
        state = {"magician_compose": 1}
        self.assertEqual(
            self.event("delete_or_backspace", ["command"], state=state)[0][0], "f18"
        )
        self.assertEqual(state["magician_compose"], 0)

    def test_gui_word_line_and_document_navigation_and_selection(self):
        for key, source_mods, target, target_mods in [
            ("left_arrow", ["control"], "left_arrow", {"right_option"}),
            ("right_arrow", ["control"], "right_arrow", {"right_option"}),
            ("up_arrow", ["control"], "up_arrow", {"right_option"}),
            ("down_arrow", ["control"], "down_arrow", {"right_option"}),
            ("home", [], "left_arrow", {"left_command"}),
            ("end", [], "right_arrow", {"left_command"}),
            ("home", ["control"], "up_arrow", {"left_command"}),
            ("end", ["control"], "down_arrow", {"left_command"}),
            ("left_arrow", ["fn"], "left_arrow", {"left_command"}),
            ("right_arrow", ["fn"], "right_arrow", {"left_command"}),
            ("left_arrow", ["control", "fn"], "up_arrow", {"left_command"}),
            ("right_arrow", ["control", "fn"], "down_arrow", {"left_command"}),
        ]:
            self.assertEqual(self.event(key, source_mods), [(target, target_mods)])
            self.assertEqual(
                self.event(key, [*source_mods, "shift"]),
                [(target, target_mods | {"shift"})],
            )
            self.assertIsNone(self.command(key, source_mods))
        for key in (
            "left_arrow",
            "right_arrow",
            "up_arrow",
            "down_arrow",
            "page_up",
            "page_down",
        ):
            self.assertEqual(self.event(key), [(key, set())])
        # Don't steal Cmd-arrow or extra modifier combinations from applications.
        self.assertEqual(
            self.event("left_arrow", ["command"]), [("left_arrow", {"command"})]
        )
        self.assertEqual(
            self.event("home", ["control", "option"]), [("home", {"control", "option"})]
        )

    def test_floating_commands_pin_the_window_and_are_reversible(self):
        with tempfile.TemporaryDirectory(
            prefix="magician-window-actions-"
        ) as directory:
            root = Path(directory)
            fake = root / "aerospace"
            log = root / "calls.jsonl"
            fake.write_text(
                "#!"
                + sys.executable
                + "\n"
                + """
import json, os, sys
with open(os.environ["TEST_AERO_LOG"], "a") as log:
    log.write(json.dumps(sys.argv[1:]) + "\\n")
if sys.argv[1] == "list-windows":
    if os.environ.get("TEST_AERO_FAIL"):
        sys.exit(1)
    print(os.environ["TEST_AERO_SNAPSHOT"])
elif sys.argv[1] != "eval":
    sys.exit(2)
"""
            )
            fake.chmod(0o700)
            for action, snapshot, target in [
                ("toggleFloating", "42|h_tiles", "floating"),
                ("toggleFloating", "42|floating", "tiling"),
                ("toggleFloating", "42|v_accordion", "floating"),
                ("tile", "42|floating", "tiling"),
                ("tile", "42|h_tiles", "tiling"),
                ("toggleFloating", "", None),
                ("toggleFloating", "oops; close|h_tiles", None),
                ("toggleFloating", "42|macos-fullscreen", None),
                ("tile", "42|unknown", None),
            ]:
                with self.subTest(action=action, snapshot=snapshot):
                    log.write_text("")
                    command = self.data["windowActions"][action]
                    self.assertTrue(command.startswith("exec-and-forget "))
                    script = command.removeprefix("exec-and-forget ").replace(
                        "/opt/homebrew/bin/aerospace", str(fake)
                    )
                    self.assertNotIn("/opt/homebrew/bin/aerospace", script)
                    result = subprocess.run(
                        ["/bin/bash", "-c", script],
                        env=os.environ
                        | {"TEST_AERO_LOG": str(log), "TEST_AERO_SNAPSHOT": snapshot},
                        capture_output=True,
                        text=True,
                    )
                    calls = [json.loads(line) for line in log.read_text().splitlines()]
                    self.assertEqual(
                        calls[0],
                        [
                            "list-windows",
                            "--focused",
                            "--format",
                            "%{window-id}|%{window-layout}",
                        ],
                    )
                    if target is None:
                        self.assertNotEqual(result.returncode, 0)
                        self.assertEqual(len(calls), 1)
                    else:
                        self.assertEqual(result.returncode, 0, result.stderr)
                        self.assertEqual(
                            calls[1:],
                            [
                                [
                                    "eval",
                                    f"fullscreen --window-id 42 off; layout --window-id 42 {target}; focus --window-id 42",
                                ]
                            ],
                        )

    def test_focus_floating_cycles_floating_windows_only(self):
        self.assertEqual(
            self.command("d", ["command"]), self.data["windowActions"]["focusFloating"]
        )
        command = self.data["windowActions"]["focusFloating"]
        self.assertTrue(command.startswith("exec-and-forget "))
        with tempfile.TemporaryDirectory(prefix="magician-focus-floating-") as directory:
            root = Path(directory)
            fake = root / "aerospace"
            log = root / "calls.jsonl"
            fake.write_text(
                "#!"
                + sys.executable
                + "\n"
                + """
import json, os, sys
with open(os.environ["TEST_AERO_LOG"], "a") as log:
    log.write(json.dumps(sys.argv[1:]) + "\\n")
if sys.argv[1] == "list-windows":
    if "--focused" in sys.argv:
        print(os.environ["TEST_AERO_FOCUSED"])
    else:
        print(os.environ["TEST_AERO_WINDOWS"])
"""
            )
            fake.chmod(0o700)
            script = command.removeprefix("exec-and-forget ").replace(
                "/opt/homebrew/bin/aerospace", str(fake)
            )
            self.assertNotIn("/opt/homebrew/bin/aerospace", script)
            windows = "1|h_tiles\n7|floating\n3|v_tiles\n9|floating"
            for focused, listing, target in [
                ("1", windows, "7"),
                ("7", windows, "9"),
                ("9", windows, "7"),
                ("", windows, "7"),
                ("7", "1|h_tiles\n7|floating", "7"),
                ("1", "1|h_tiles\n3|v_tiles", None),
                ("", "", None),
                ("1", "oops; close|floating", None),
            ]:
                with self.subTest(focused=focused, listing=listing):
                    log.write_text("")
                    result = subprocess.run(
                        ["/bin/bash", "-c", script],
                        env=os.environ
                        | {
                            "TEST_AERO_LOG": str(log),
                            "TEST_AERO_FOCUSED": focused,
                            "TEST_AERO_WINDOWS": listing,
                        },
                        capture_output=True,
                        text=True,
                    )
                    self.assertEqual(result.returncode, 0, result.stderr)
                    calls = [json.loads(line) for line in log.read_text().splitlines()]
                    focus = [call for call in calls if call[0] == "focus"]
                    self.assertEqual(
                        focus, [] if target is None else [["focus", "--window-id", target]]
                    )

    def test_gui_deletion_redo_and_insert_clipboard(self):
        self.assertEqual(
            self.event("delete_or_backspace", ["control", "fn"]),
            [("delete_forward", {"right_option"})],
        )
        self.assertEqual(
            self.event("delete_or_backspace", ["shift", "fn"]),
            [("x", {"left_command"})],
        )
        self.assertEqual(
            self.event("delete_or_backspace", ["shift"]),
            [("delete_or_backspace", {"shift"})],
        )
        self.assertEqual(
            self.event("delete_forward", ["control"]),
            [("delete_forward", {"right_option"})],
        )
        self.assertEqual(
            self.event("y", ["control"]), [("z", {"left_command", "left_shift"})]
        )
        self.assertEqual(self.event("insert", ["control"]), [("c", {"left_command"})])
        self.assertEqual(self.event("insert", ["shift"]), [("v", {"left_command"})])
        self.assertEqual(
            self.event("delete_forward", ["shift"]), [("x", {"left_command"})]
        )
        self.assertEqual(self.event("insert"), [("insert", set())])
        self.assertEqual(self.event("delete_forward"), [("delete_forward", set())])

    def test_terminal_navigation_and_editing_sequences_are_not_rewritten(self):
        for app in (
            "com.mitchellh.ghostty",
            "net.kovidgoyal.kitty",
            "com.apple.Terminal",
        ):
            for key in ("left_arrow", "right_arrow", "up_arrow", "down_arrow"):
                for modifiers in (["control"], ["control", "shift"]):
                    self.assertEqual(
                        self.event(key, modifiers, app), [(key, set(modifiers))]
                    )
            for key, modifiers in [
                ("home", []),
                ("end", ["shift"]),
                ("home", ["control"]),
                ("end", ["control", "shift"]),
                ("delete_forward", ["control"]),
                ("y", ["control"]),
                ("insert", ["control"]),
                ("insert", ["shift"]),
                ("delete_forward", ["shift"]),
                ("left_arrow", ["fn"]),
                ("right_arrow", ["control", "shift", "fn"]),
                ("delete_or_backspace", ["control", "fn"]),
                ("delete_or_backspace", ["shift", "fn"]),
            ]:
                self.assertEqual(
                    self.event(key, modifiers, app), [(key, set(modifiers))]
                )

    def test_remote_text_and_clipboard_are_not_rewritten(self):
        for app in (
            "com.microsoft.rdc.macos",
            "com.apple.ScreenSharing",
            "com.vmware.fusion",
        ):
            for key, modifiers in [
                ("left_arrow", ["control"]),
                ("home", []),
                ("end", ["control", "shift"]),
                ("delete_forward", ["control"]),
                ("delete_or_backspace", ["control"]),
                ("c", ["control"]),
                ("v", ["control"]),
                ("v", ["control", "shift"]),
                ("z", ["control"]),
                ("left_arrow", ["fn"]),
                ("delete_or_backspace", ["control", "fn"]),
                ("y", ["control"]),
                ("insert", ["shift"]),
            ]:
                self.assertEqual(
                    self.event(key, modifiers, app), [(key, set(modifiers))]
                )

    def test_terminal_controls_and_paste(self):
        for app in (
            "com.mitchellh.ghostty",
            "net.kovidgoyal.kitty",
            "com.apple.Terminal",
            "com.googlecode.iterm2",
            "org.alacritty",
            "io.alacritty",
            "com.github.wez.wezterm",
        ):
            for key in "acfhlqrsuvwxz":
                self.assertEqual(
                    self.event(key, ["control"], app), [(key, {"control"})]
                )
            for key in "cv":
                self.assertEqual(
                    self.event(key, ["control", "shift"], app),
                    [(key, {"left_command"})],
                )
            self.assertEqual(
                self.event("v", ["control", "option"], app),
                [("v", {"control", "option"})],
            )
            for key in "svz":
                self.assertEqual(self.event(key, ["option"], app), [(key, {"option"})])

    def test_gui_paste_remains_native(self):
        for modifiers in (["control"], ["control", "shift"]):
            self.assertEqual(self.event("v", modifiers), [("v", {"left_command"})])
        self.assertEqual(
            self.event("v", ["control", "option"]),
            [("v", {"control", "option"})],
        )

    def test_word_deletion(self):
        self.assertEqual(
            self.event("delete_or_backspace", ["control"]),
            [("delete_or_backspace", {"right_option"})],
        )
        self.assertEqual(
            self.event("delete_or_backspace", ["control"], "com.mitchellh.ghostty"),
            [("h", {"left_control"})],
        )

    def test_compose_accents_and_uppercase_cedilla(self):
        for key, modifiers, native in [
            ("quote", [], "e"),
            ("grave_accent_and_tilde", [], "grave_accent_and_tilde"),
            ("grave_accent_and_tilde", ["shift"], "n"),
            ("6", ["shift"], "i"),
            ("quote", ["shift"], "u"),
        ]:
            state = {}
            self.assertEqual(self.event("caps_lock", state=state), [])
            self.assertEqual(
                self.event(key, modifiers, state=state), [(native, {"right_option"})]
            )
            self.assertEqual(state["magician_compose"], 0)
        for modifiers in ([], ["shift"]):
            state = {}
            self.event("caps_lock", state=state)
            self.event("comma", state=state)
            self.event("left_shift", state=state)
            self.assertEqual(state["magician_compose"], 2)
            self.assertEqual(
                self.event("c", modifiers, state=state),
                [("c", {"right_option"} | set(modifiers))],
            )
            self.assertEqual(state["magician_compose"], 0)

    def test_compose_cancellation_and_timeout(self):
        for next_key in ("escape", "x", "caps_lock"):
            state = {}
            self.event("caps_lock", state=state)
            self.event(next_key, state=state)
            self.assertEqual(
                state["magician_compose"], 1 if next_key == "caps_lock" else 0
            )
        timed = [m for m in self.manipulators if "to_delayed_action" in m]
        # Caps, comma, and modifier presses all arm/rearm the prefix timeout.
        self.assertEqual(len(timed), 11)
        for m in timed:
            self.assertEqual(
                m["to_delayed_action"]["to_if_invoked"][0]["set_variable"]["value"], 0
            )
            self.assertEqual(m["to_delayed_action"]["to_if_canceled"], [])

    def test_save_as_does_not_trigger_screenshot(self):
        physical = self.event("s", ["command", "shift"])
        self.assertEqual(
            physical,
            [("s", {"left_command", "left_control", "left_option", "left_shift"})],
        )
        self.assertEqual(
            self.data["screenshotModifiers"], 1048576 | 262144 | 524288 | 131072
        )
        self.assertEqual(
            self.event("s", ["control", "shift"]), [("s", {"left_command", "shift"})]
        )

    @unittest.skipUnless(KARABINER_CLI.is_file(), "Karabiner CLI is not installed")
    def test_native_karabiner_rule_schema(self):
        with tempfile.TemporaryDirectory(
            prefix="magician-karabiner-lint-"
        ) as directory:
            path = Path(directory) / "magician.json"
            path.write_text(
                json.dumps({"title": "Magician input", "rules": self.rules})
            )
            result = subprocess.run(
                [str(KARABINER_CLI), "--lint-complex-modifications", str(path)],
                capture_output=True,
                text=True,
            )
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)


class NativeShortcutsTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        spec = importlib.util.spec_from_file_location(
            "magician_native_shortcuts", ROOT / "hosts/magician/macos-shortcuts.py"
        )
        cls.module = importlib.util.module_from_spec(spec)
        previous = sys.dont_write_bytecode
        try:
            sys.dont_write_bytecode = True
            spec.loader.exec_module(cls.module)
        finally:
            sys.dont_write_bytecode = previous

    def test_only_conflicting_arrow_chords_are_disabled_and_values_preserved(self):
        preferences = {
            "AppleSymbolicHotKeys": {
                "32": {
                    "enabled": True,
                    "value": {"parameters": [65535, 126, 262144], "type": "standard"},
                },
                "33": {
                    "enabled": True,
                    "value": {"parameters": [65535, 125, 262144], "type": "standard"},
                },
                "34": {
                    "enabled": True,
                    "value": {"parameters": [65535, 48, 393216], "type": "standard"},
                },
                "35": {"enabled": False},
                "79": {
                    "enabled": True,
                    "value": {"parameters": [65535, 123, 262144], "type": "standard"},
                },
                "80": {"enabled": False},
                "81": {
                    "enabled": True,
                    "value": {"parameters": [65535, 124, 1048576], "type": "standard"},
                },
                "184": {"enabled": True, "value": {"parameters": [115, 1, 1966080]}},
            }
        }
        updates = self.module.arrow_shortcut_updates(preferences)
        self.assertEqual(set(updates), {"32", "33", "79", "82"})
        for key in ("32", "33", "79"):
            self.assertIs(updates[key]["enabled"], False)
            self.assertEqual(
                updates[key]["value"], preferences["AppleSymbolicHotKeys"][key]["value"]
            )
            self.assertIs(preferences["AppleSymbolicHotKeys"][key]["enabled"], True)

    def test_all_ctrl_arrow_chords_and_shift_variants_are_disabled(self):
        defaults = {
            "32": (126, 262144),
            "33": (125, 262144),
            "34": (126, 393216),
            "35": (125, 393216),
            "79": (123, 262144),
            "80": (123, 393216),
            "81": (124, 262144),
            "82": (124, 393216),
        }
        self.assertEqual(
            self.module.arrow_shortcut_updates({}),
            {key: {"enabled": False} for key in defaults},
        )
        # A customized native chord still conflicts if it uses another arrow.
        for key in defaults:
            for keycode, modifiers in defaults.values():
                with self.subTest(key=key, keycode=keycode, modifiers=modifiers):
                    entry = {
                        "enabled": True,
                        "value": {
                            "parameters": [65535, keycode, modifiers],
                            "type": "standard",
                        },
                    }
                    updates = self.module.arrow_shortcut_updates(
                        {"AppleSymbolicHotKeys": {key: entry}}
                    )
                    self.assertEqual(updates[key], {**entry, "enabled": False})

    def test_native_writes_merge_individual_entries(self):
        import plistlib

        preferences = {"AppleSymbolicHotKeys": {"184": {"enabled": True}}}
        with (
            mock.patch.object(self.module.subprocess, "run") as run,
            mock.patch("builtins.print"),
        ):
            run.return_value.stdout = plistlib.dumps(preferences)
            self.module.main()
        calls = run.call_args_list
        self.assertEqual(len(calls), 9)
        self.assertEqual(
            calls[0].args[0], [self.module.DEFAULTS, "export", self.module.DOMAIN, "-"]
        )
        for call in calls[1:]:
            command = call.args[0]
            self.assertEqual(
                command[:5],
                [
                    self.module.DEFAULTS,
                    "write",
                    self.module.DOMAIN,
                    "AppleSymbolicHotKeys",
                    "-dict-add",
                ],
            )
            self.assertIn(command[5], self.module.ARROW_SHORTCUTS)
            xml = ('<plist version="1.0">' + command[6] + "</plist>").encode()
            self.assertEqual(plistlib.loads(xml), {"enabled": False})


if __name__ == "__main__":
    unittest.main()
