#!/usr/bin/env python3
"""Check generated Magician input rules without installing or activating apps."""

import json
import re
import subprocess
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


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

    def event(self, key, modifiers=(), app="org.mozilla.firefox", state=None):
        """Model basic rule matching/output; real OS dead-key handling is manual."""
        state = {} if state is None else state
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
        key_alias = {"return_or_enter": "enter", "delete_or_backspace": "backspace"}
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
            self.command("space", ["command", "shift"]), "layout floating tiling"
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


if __name__ == "__main__":
    unittest.main()
