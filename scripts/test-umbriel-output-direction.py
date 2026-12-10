#!/usr/bin/env python3
"""Headless integration check. Usage: script /path/to/umbriel /path/to/foot."""

import json
import os
import signal
import subprocess
import sys
import tempfile
import time
from pathlib import Path

CONFIG = """
[general]
xwayland = false
show_cheatsheet = false
[animation]
enabled = false
[layout]
mode = "scrolling"
[layout.scrolling]
default_extent_fraction = 0.5
[output.HEADLESS-1]
position = [0, 0]
workspace_axis = "vertical"
workspaces = "global"
[output.HEADLESS-2]
position = [1280, 0]
workspace_axis = "horizontal"
workspaces = "global"
[[workspace]]
name = "MAIN"
home_output = "HEADLESS-1"
[[workspace]]
name = "PORTRAIT"
home_output = "HEADLESS-2"
"""


def wait_for(predicate, description):
    deadline = time.monotonic() + 10
    while time.monotonic() < deadline:
        if predicate():
            return
        time.sleep(0.05)
    raise AssertionError(f"Timed out: {description}")


def main():
    umbriel, foot = map(lambda arg: str(Path(arg).resolve()), sys.argv[1:])
    helper = Path(__file__).resolve().parents[1] / "stow/config/umbriel/helpers.py"
    with tempfile.TemporaryDirectory(
        prefix="umbriel-axis-", dir="/tmp/opencode"
    ) as directory:
        root = Path(directory)
        config = root / "config.toml"
        config.write_text(CONFIG)
        env = os.environ.copy()
        for key in ("DISPLAY", "WAYLAND_DISPLAY", "DBUS_SESSION_BUS_ADDRESS"):
            env.pop(key, None)
        env.update(
            HOME=directory,
            XDG_RUNTIME_DIR=directory,
            XDG_CONFIG_HOME=directory,
            XDG_STATE_HOME=str(root / "state"),
            DBUS_SYSTEM_BUS_ADDRESS=f"unix:path={root}/no-system-bus",
            WLR_BACKENDS="headless",
            WLR_HEADLESS_OUTPUTS="2",
            WLR_LIBINPUT_NO_DEVICES="1",
            UMBRIEL_CONFIG_WATCH="0",
            UMBRIEL_SOCKET=str(root / "umbriel-wayland-0.sock"),
        )
        processes = []
        with (root / "compositor.log").open("w+") as log:
            try:
                server = subprocess.Popen(
                    [umbriel, "-c", str(config)],
                    env=env,
                    stdout=log,
                    stderr=log,
                    start_new_session=True,
                )
                processes.append(server)
                wait_for(
                    lambda: Path(env["UMBRIEL_SOCKET"]).exists(), "compositor startup"
                )
                env["WAYLAND_DISPLAY"] = "wayland-0"

                def cli(*args):
                    return subprocess.check_output(
                        [umbriel, *args],
                        env=env,
                        text=True,
                        timeout=10,
                    )

                def msg(*args):
                    cli("msg", *args)

                def state(command):
                    return json.loads(cli(command, "--json"))

                def workspace(name):
                    return next(ws for ws in state("workspaces") if ws["name"] == name)

                identities = {
                    name: workspace(name)["id"] for name in ("MAIN", "PORTRAIT")
                }

                def check(name, output, horizontal):
                    def matches():
                        ws = workspace(name)
                        assert ws["id"] == identities[name]
                        assert ws["home_output"] == (
                            "HEADLESS-1" if name == "MAIN" else "HEADLESS-2"
                        )
                        windows = [
                            w for w in state("windows") if w["workspace"] == ws["id"]
                        ]
                        if ws["output"] != output or len(windows) != 2:
                            return False
                        a, b = windows
                        if a["column"] == b["column"] or any(
                            w["output"] != output for w in windows
                        ):
                            return False
                        dx, dy = abs(a["x"] - b["x"]), abs(a["y"] - b["y"])
                        return (
                            dx > 100 and dy < 2 if horizontal else dy > 100 and dx < 2
                        )

                    wait_for(matches, f"{name} on {output}, horizontal={horizontal}")

                for name, output, horizontal in (
                    ("MAIN", "HEADLESS-1", True),
                    ("PORTRAIT", "HEADLESS-2", False),
                ):
                    msg("workspace-switch", name)
                    for index in range(2):
                        title = f"{name}-{index}"
                        processes.append(
                            subprocess.Popen(
                                [
                                    foot,
                                    "--config=/dev/null",
                                    f"--title={title}",
                                    "sleep",
                                    "120",
                                ],
                                env=env,
                                stdout=log,
                                stderr=log,
                                start_new_session=True,
                            )
                        )
                        wait_for(
                            lambda: any(w["title"] == title for w in state("windows")),
                            f"map {title}",
                        )
                    check(name, output, horizontal)

                # Super+M's native transfer, then an unchanged config reload away from home.
                msg("workspace-move-to-output-next")
                check("PORTRAIT", "HEADLESS-1", True)
                msg("config-reload")
                check("PORTRAIT", "HEADLESS-1", True)
                msg("workspace-move-to-output-next")
                check("PORTRAIT", "HEADLESS-2", False)

                # Exercise the actual Super+S helper, in both directions.
                msg("workspace-switch", "MAIN")
                for swapped in (True, False):
                    subprocess.run(
                        [
                            sys.executable,
                            str(helper),
                            "swap-workspaces",
                            "HEADLESS-1",
                            "HEADLESS-2",
                        ],
                        env=env,
                        check=True,
                        timeout=10,
                    )
                    check(
                        "MAIN", "HEADLESS-2" if swapped else "HEADLESS-1", not swapped
                    )
                    check(
                        "PORTRAIT", "HEADLESS-1" if swapped else "HEADLESS-2", swapped
                    )

                # A changed monitor axis must also reorient an already transferred workspace.
                msg("workspace-switch", "PORTRAIT")
                msg("workspace-move-to-output-next")
                config.write_text(
                    CONFIG.replace(
                        'workspace_axis = "vertical"', 'workspace_axis = "horizontal"'
                    )
                )
                msg("config-reload")
                check("PORTRAIT", "HEADLESS-1", False)
                config.write_text(CONFIG)
                msg("config-reload")
                check("PORTRAIT", "HEADLESS-1", True)

                # Evacuation and restoration also resolve against the attached output.
                msg("workspace-move-to-output-next")
                check("PORTRAIT", "HEADLESS-2", False)
                config.write_text(
                    CONFIG.replace(
                        "[output.HEADLESS-2]", "[output.HEADLESS-2]\nenabled = false"
                    )
                )
                msg("config-reload")
                check("PORTRAIT", "HEADLESS-1", True)
                config.write_text(CONFIG)
                msg("config-reload")
                check("PORTRAIT", "HEADLESS-2", False)
                print(
                    "PASS: current-output direction on moves, swaps, reloads and output disable/enable; IDs and homes preserved"
                )
            except Exception:
                log.flush()
                log.seek(0)
                print(log.read()[-12000:], file=sys.stderr)
                raise
            finally:
                for process in reversed(processes):
                    if process.poll() is None:
                        os.killpg(process.pid, signal.SIGTERM)
                        try:
                            process.wait(timeout=5)
                        except subprocess.TimeoutExpired:
                            os.killpg(process.pid, signal.SIGKILL)
                            process.wait()


if __name__ == "__main__":
    main()
