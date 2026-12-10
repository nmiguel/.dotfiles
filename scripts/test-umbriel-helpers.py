"""Offline checks for Tower's compound Umbriel actions; no compositor or Nix."""

import contextlib
import copy
import importlib.util
import io
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location(
    "umbriel_helpers", ROOT / "stow/config/umbriel/helpers.py"
)
helpers = importlib.util.module_from_spec(spec)
spec.loader.exec_module(helpers)


class Session:
    def __init__(self):
        # Names deliberately differ from per-monitor indices (Dux's old bug).
        self.workspaces = [
            dict(
                id="main",
                name="5",
                index=3,
                output="DP-3",
                named=True,
                active=True,
                focused=True,
                layout="scrolling",
            ),
            dict(
                id="aux",
                name="6",
                index=3,
                output="DP-2",
                named=True,
                active=True,
                focused=False,
                layout="scrolling",
            ),
        ]
        self.windows = [
            dict(id="a", workspace="main", column=0),
            dict(id="b", workspace="main", column=0),
            dict(id="c", workspace="main", column=1),
            dict(id="float", workspace="main", column=-1, floating=True),
            dict(id="pin", workspace="main", column=2, pinned=True),
            dict(id="full", workspace="main", column=3, fullscreen=True),
            dict(id="other", workspace="aux", column=0),
        ]
        # Tower's portrait monitor: a 1138 px lane in a 1994 px viewport.
        self.outputs = [
            dict(name="DP-2", usable_area=dict(x=0, y=40, width=1152, height=2008))
        ]
        self.settings = {
            "layout.gap": 4,
            "appearance.border_width": 3,
            "appearance.outer_border_width": 0,
            "layout.struts": dict(left=0, right=0, top=0, bottom=0),
        }
        self.focus = "b"
        self.sizes = {}
        self.actions = []
        self.fail_resize = False
        self.fail_second_move = False

    def show_pip(self, *more, pip_x=7):
        """Put Firefox and a PiP on DP-2's strip, with the pointer there."""
        for workspace in self.workspaces:
            workspace["focused"] = workspace["output"] == "DP-2"
        lane = dict(workspace="aux", output="DP-2", row=0)
        self.windows = [
            dict(lane, id="firefox", column=0, x=7, y=47),
            dict(lane, id="pip", column=1, x=pip_x, y=1049),
            *(dict(lane, **window) for window in more),
        ]
        self.focus = "firefox"

    def __call__(self, cmd, **fields):
        if cmd == "workspaces":
            return copy.deepcopy(self.workspaces)
        if cmd == "windows":
            return copy.deepcopy(self.windows)
        if cmd == "outputs":
            return copy.deepcopy(self.outputs)
        if cmd == "config-get":
            return {"value": copy.deepcopy(self.settings[fields["args"][0]])}
        if cmd == "focused-window":
            return {"id": self.focus}
        if cmd != "action":
            raise AssertionError(cmd)
        self.actions.append(fields)
        action = fields["action"]
        if action == "window-focus":
            self.focus = fields["window"]
        elif action == "window-set-primary-extent":
            if self.fail_resize:
                raise RuntimeError("window closed during resize")
            self.sizes[self.focus] = fields["fraction"]
        elif action == "column-move-to-first":
            focused = next(w for w in self.windows if w["id"] == self.focus)
            moved = focused["column"]
            for window in self.windows:
                if window["workspace"] != focused["workspace"]:
                    continue
                if window["column"] == moved:
                    window["column"] = 0
                elif 0 <= window["column"] < moved:
                    window["column"] += 1
        elif action == "workspace-move-to-output":
            if self.fail_second_move and fields["workspace"] == "6":
                raise RuntimeError("monitor disappeared")
            workspace = next(
                ws for ws in self.workspaces if ws["name"] == fields["workspace"]
            )
            workspace["output"] = fields["destination"]
            # A move changes the index: following operations must use names.
            workspace["index"] = 1
        elif action == "workspace-switch":
            selected = next(
                ws for ws in self.workspaces if ws["name"] == fields["workspace"]
            )
            for ws in self.workspaces:
                ws["focused"] = ws is selected
                if ws["output"] == selected["output"]:
                    ws["active"] = ws is selected
        elif action not in ("window-cycle-primary-extent", "window-toggle-maximize"):
            raise AssertionError(action)


class CompoundActions(unittest.TestCase):
    def test_equalizes_columns_not_rows_and_preserves_focus(self):
        session = Session()
        helpers.equalize(session)
        self.assertEqual(session.sizes, {"a": 0.5, "c": 0.5})
        self.assertEqual(session.focus, "b")

    def test_vertical_strip_uses_same_column_indices(self):
        session = Session()
        for workspace in session.workspaces:
            workspace["focused"] = workspace["output"] == "DP-2"
        session.focus = "other"
        helpers.equalize(session)
        self.assertEqual(session.sizes, {"other": 1.0})
        self.assertEqual(session.focus, "other")

    def test_resizing_failure_restores_original_focus(self):
        session = Session()
        session.fail_resize = True
        with self.assertRaises(RuntimeError):
            helpers.equalize(session)
        self.assertEqual(session.focus, "b")

    def test_many_columns_respect_protocol_minimum(self):
        session = Session()
        session.windows = [
            dict(id=str(i), workspace="main", column=i) for i in range(12)
        ]
        session.focus = "0"
        helpers.equalize(session)
        self.assertEqual(set(session.sizes.values()), {0.1})
        self.assertEqual(session.focus, "0")

    def test_empty_and_non_scrolling_workspace_do_not_change_focus(self):
        for layout, windows in (("scrolling", []), ("dwindle", Session().windows)):
            with self.subTest(layout=layout):
                session = Session()
                session.workspaces[0]["layout"] = layout
                session.windows = windows
                helpers.equalize(session)
                self.assertEqual(session.actions, [])

    def test_swap_moves_workspace_identities_and_keeps_window_membership(self):
        session = Session()
        before = copy.deepcopy(session.windows)
        helpers.swap_workspaces("DP-3", "DP-2", session)
        self.assertEqual(session.workspaces[0]["output"], "DP-2")
        self.assertEqual(session.workspaces[1]["output"], "DP-3")
        self.assertTrue(all(ws["active"] for ws in session.workspaces))
        self.assertTrue(session.workspaces[0]["focused"])
        self.assertEqual(session.windows, before)

    def test_swap_on_disconnected_output_is_noop(self):
        session = Session()
        session.workspaces.pop()
        helpers.swap_workspaces("DP-3", "DP-2", session)
        self.assertEqual(session.actions, [])

    def test_partial_swap_failure_restores_first_workspace(self):
        session = Session()
        session.fail_second_move = True
        with self.assertRaises(RuntimeError):
            helpers.swap_workspaces("DP-3", "DP-2", session)
        self.assertEqual(session.workspaces[0]["output"], "DP-3")

    def test_width_key_maximizes_only_non_scrolling_layouts(self):
        for layout, expected in (
            ("scrolling", "window-cycle-primary-extent"),
            ("dwindle", "window-toggle-maximize"),
        ):
            with self.subTest(layout=layout):
                session = Session()
                session.workspaces[0]["layout"] = layout
                helpers.cycle_or_maximize(session)
                self.assertEqual(session.actions, [{"action": expected}])

    def test_pip_lane_fits_its_video_and_the_neighbour_takes_the_rest(self):
        session = Session()
        session.show_pip()
        helpers.fill_beside_pip("pip", session)

        def pixels(fraction):  # Umbriel's lane size, with 10 px between lanes.
            return round(fraction * (1994 + 10)) - 10

        self.assertEqual(pixels(session.sizes["pip"]), 640)  # 1138 px wide: 16:9
        self.assertEqual(pixels(session.sizes["firefox"]) + 10 + 640, 1994)
        self.assertEqual(session.focus, "firefox")
        # It opened below Firefox and ends up above it.
        columns = {window["id"]: window["column"] for window in session.windows}
        self.assertEqual(columns, {"pip": 0, "firefox": 1})

    def test_pip_that_is_already_on_top_is_not_moved(self):
        session = Session()
        session.show_pip()
        for window in session.windows:
            window["column"] = 1 - window["column"]
        helpers.fill_beside_pip("pip", session)
        self.assertNotIn({"action": "column-move-to-first"}, session.actions)
        self.assertEqual(set(session.sizes), {"pip", "firefox"})

    def test_pip_is_left_alone_unless_it_shares_a_vertical_strip_with_one_lane(self):
        cases = {
            "horizontal strip": dict(pip_x=1280),
            "third lane": dict(more=[dict(id="third", column=2, x=7, y=1700)]),
            "shared lane": dict(more=[dict(id="beside", column=1, row=1, x=580)]),
            "pointer on the other output": dict(refocus="DP-3"),
        }
        for name, case in cases.items():
            with self.subTest(name):
                session = Session()
                session.show_pip(*case.get("more", []), pip_x=case.get("pip_x", 7))
                for workspace in session.workspaces:
                    if "refocus" in case:
                        workspace["focused"] = workspace["output"] == case["refocus"]
                helpers.fill_beside_pip("pip", session)
                self.assertEqual(session.actions, [])

    def test_watch_fills_once_when_a_pip_joins_the_strip(self):
        session = Session()
        session.show_pip()
        firefox = dict(id="firefox", title="Mozilla Firefox", column=0)
        pip = dict(id="pip", title="Picture-in-Picture", column=1)
        listed = dict(pip, column=-1)  # Announced before it is tiled.
        helpers.watch([[firefox], [firefox, listed], [firefox, pip], [pip]], session)
        resized = [a for a in session.actions if "fraction" in a]
        self.assertEqual(len(resized), 2)

    def test_watch_outlives_a_failed_fill(self):
        session = Session()
        session.show_pip()
        session.fail_resize = True
        pip = dict(id="pip", title="Picture-in-Picture", column=1)
        with contextlib.redirect_stderr(io.StringIO()) as errors:
            helpers.watch([[pip]], session)
        self.assertIn("window closed during resize", errors.getvalue())
        self.assertEqual(session.focus, "firefox")


if __name__ == "__main__":
    unittest.main()
