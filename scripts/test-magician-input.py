#!/usr/bin/env python3
"""Check generated Magician input rules without installing or activating apps."""

import json
import re
import subprocess
import tempfile
import unittest
from pathlib import Path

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
            [("delete_or_backspace", {"left_option"})],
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
            self.command("spacebar", ["command", "shift"]), "layout floating tiling"
        )

    def test_terminal_controls_and_paste(self):
        app = "com.mitchellh.ghostty"
        for key in "acflqrsuwxz":
            self.assertEqual(self.event(key, ["control"], app), [(key, {"control"})])
        self.assertEqual(self.event("v", ["control"], app), [("v", {"left_command"})])
        self.assertEqual(
            self.event("c", ["control", "shift"], app), [("c", {"left_command"})]
        )
        self.assertEqual(
            self.event("v", ["control", "option"], app), [("v", {"left_control"})]
        )
        for key in "svz":
            self.assertEqual(self.event(key, ["option"], app), [(key, {"option"})])

    def test_word_deletion(self):
        self.assertEqual(
            self.event("delete_or_backspace", ["control"]),
            [("delete_or_backspace", {"right_option"})],
        )
        self.assertEqual(
            self.event("delete_or_backspace", ["control"], "com.mitchellh.ghostty"),
            [("delete_or_backspace", {"left_option"})],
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


if __name__ == "__main__":
    unittest.main()
