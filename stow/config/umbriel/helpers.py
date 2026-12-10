"""Tower's compound actions, using the Umbriel 1.0.0 JSON IPC protocol."""

import argparse
import contextlib
import json
import os
import socket
import sys

PIP_TITLE = "Picture-in-Picture"
PIP_ASPECT = 16 / 9


def connect(timeout=None):
    # Never guess a socket from a different compositor/session.
    path = os.environ.get("UMBRIEL_SOCKET")
    if not path:
        raise RuntimeError("UMBRIEL_SOCKET is unset; run this inside Umbriel")
    connection = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    try:
        connection.settimeout(timeout)
        connection.connect(path)
    except OSError:
        connection.close()
        raise
    return connection


def request(cmd, **fields):
    with connect(timeout=3) as connection:
        connection.sendall((json.dumps({"cmd": cmd, **fields}) + "\n").encode())
        with connection.makefile("rb") as stream:
            reply = json.loads(stream.readline())
    if "err" in reply:
        raise RuntimeError(reply["err"])
    return reply["ok"]


def subscribe(*events):
    """Yield each snapshot of the given event families until Umbriel exits."""
    with connect() as connection:
        connection.sendall(
            (json.dumps({"cmd": "subscribe", "events": events}) + "\n").encode()
        )
        with connection.makefile("rb") as stream:
            for line in stream:
                message = json.loads(line)
                if "err" in message:
                    raise RuntimeError(message["err"])
                yield message["data"]


def focused_workspace(ipc):
    return next((ws for ws in ipc("workspaces") if ws["focused"]), None)


def tiled_columns(ipc, workspace):
    """Group a workspace's tiled windows by column, in strip order.

    Floating, pinned, fullscreen and minimized windows are left out. Column
    indices work for both horizontal and vertical strips.
    """
    columns = {}
    for window in ipc("windows"):
        if (
            window["workspace"] == workspace["id"]
            and window["column"] >= 0
            and not any(
                window.get(flag, False)
                for flag in ("floating", "pinned", "fullscreen", "minimized")
            )
        ):
            columns.setdefault(window["column"], []).append(window)
    return [columns[column] for column in sorted(columns)]


@contextlib.contextmanager
def restoring_focus(ipc):
    """Umbriel resizes and moves only the focused window; put focus back after."""
    original = ipc("focused-window")["id"]
    try:
        yield
    finally:
        ipc("action", action="window-focus", window=original)


def resize(ipc, window, fraction):
    """Focus a window and set its column's primary extent."""
    ipc("action", action="window-focus", window=window)
    ipc("action", action="window-set-primary-extent", fraction=fraction)


def cycle_or_maximize(ipc=request):
    workspace = focused_workspace(ipc)
    if workspace is None:
        return
    action = (
        "window-cycle-primary-extent"
        if workspace["layout"] == "scrolling"
        else "window-toggle-maximize"
    )
    ipc("action", action=action)


def equalize(ipc=request):
    workspace = focused_workspace(ipc)
    if workspace is None or workspace["layout"] != "scrolling":
        return
    columns = tiled_columns(ipc, workspace)
    if not columns:
        return
    # Umbriel has a minimum extent of 10%; beyond ten columns scrolling remains.
    fraction = max(0.1, 1.0 / len(columns))
    with restoring_focus(ipc):
        for members in columns:
            resize(ipc, members[0]["id"], fraction)


def pip_fraction(ipc, output):
    """The extent that makes a full-width lane of a vertical strip 16:9."""
    area = next((o["usable_area"] for o in ipc("outputs") if o["name"] == output), None)
    if area is None:
        return None

    def setting(key):
        return ipc("config-get", args=[key])["value"]

    gap = setting("layout.gap")
    border = setting("appearance.border_width") + setting(
        "appearance.outer_border_width"
    )
    struts = setting("layout.struts")
    # Umbriel pads the strip by gap + border, leaves gap + 2 * border between
    # lanes, and gives a lane fraction * (viewport + between) - between pixels.
    edge, between = gap + border, gap + 2 * border
    width = area["width"] - struts["left"] - struts["right"] - 2 * edge
    viewport = area["height"] - struts["top"] - struts["bottom"] - 2 * edge
    return (round(width / PIP_ASPECT) + between) / (viewport + between)


def fill_beside_pip(pip_id, ipc=request):
    """Put a Picture-in-Picture lane on top, sized for its video; the neighbour fills.

    This is the Hyprland config's window-open callback. It applies to a vertical
    strip holding the PiP and one other lane; the two half-width columns of a
    horizontal strip already fill it.
    """
    workspace = focused_workspace(ipc)
    if workspace is None or workspace["layout"] != "scrolling":
        return
    columns = tiled_columns(ipc, workspace)
    if len(columns) != 2:
        return
    lane = next((c for c in columns if any(w["id"] == pip_id for w in c)), None)
    if lane is None or len(lane) != 1:
        return
    pip = lane[0]
    other = min(
        next(c for c in columns if c is not lane), key=lambda window: window["row"]
    )
    # Lanes of a vertical strip start at the same x; columns of a horizontal one do not.
    if pip["x"] != other["x"]:
        return
    fraction = pip_fraction(ipc, pip["output"])
    if fraction is None or not 0.1 <= fraction <= 0.9:
        return
    with restoring_focus(ipc):
        resize(ipc, pip["id"], fraction)
        if pip["column"] > other["column"]:
            # Umbriel opens a lane below the focused one; Hyprland's strip grows upwards.
            ipc("action", action="column-move-to-first")
        resize(ipc, other["id"], 1 - fraction)


def watch(events=None, ipc=request):
    """Run the actions that follow a window opening; Umbriel has no hook for them."""
    handled = set()
    for windows in subscribe("windows") if events is None else events:
        # A window is acted on once, when it has joined a scrolling strip.
        pips = {
            window["id"]
            for window in windows
            if window["title"] == PIP_TITLE and window["column"] >= 0
        }
        for window in pips - handled:
            try:
                fill_beside_pip(window, ipc)
            except (OSError, RuntimeError, ValueError, KeyError) as error:
                print(f"umbriel-tower: {error}", file=sys.stderr)
        handled = pips


def swap_workspaces(main, auxiliary, ipc=request):
    if main == auxiliary:
        return
    workspaces = ipc("workspaces")
    active = {ws["output"]: ws for ws in workspaces if ws["active"]}
    if main not in active or auxiliary not in active:
        return
    first, second = active[main], active[auxiliary]
    # Tower uses named workspaces. Names survive moves; positional indices do not.
    if not first["named"] or not second["named"]:
        raise RuntimeError("workspace swapping requires named workspaces")
    focused = next((ws for ws in workspaces if ws["focused"]), None)

    ipc(
        "action",
        action="workspace-move-to-output",
        destination=auxiliary,
        workspace=first["name"],
    )
    try:
        ipc(
            "action",
            action="workspace-move-to-output",
            destination=main,
            workspace=second["name"],
        )
    except Exception:
        # If the second monitor disappeared mid-swap, try to put the first back.
        ipc(
            "action",
            action="workspace-move-to-output",
            destination=main,
            workspace=first["name"],
        )
        raise

    # Activate both incoming workspaces, then return focus to the same workspace
    # the user was on. Native workspace-swap would only exchange their contents.
    for workspace in (first, second):
        ipc("action", action="workspace-switch", workspace=workspace["name"])
    if focused is not None and focused["named"]:
        ipc("action", action="workspace-switch", workspace=focused["name"])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("cycle-or-maximize")
    commands.add_parser("equalize")
    commands.add_parser("watch")
    swap = commands.add_parser("swap-workspaces")
    swap.add_argument("main")
    swap.add_argument("auxiliary")
    args = parser.parse_args()
    try:
        if args.command == "swap-workspaces":
            swap_workspaces(args.main, args.auxiliary)
        elif args.command == "equalize":
            equalize()
        elif args.command == "watch":
            watch()
        else:
            cycle_or_maximize()
    except (OSError, RuntimeError, ValueError, KeyError) as error:
        print(f"umbriel-tower: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
