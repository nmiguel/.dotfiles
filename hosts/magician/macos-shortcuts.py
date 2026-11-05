"""Free Ctrl-arrow for apps without replacing unrelated native shortcuts."""

import plistlib
import subprocess

DEFAULTS = "/usr/bin/defaults"
DOMAIN = "com.apple.symbolichotkeys"
ARROW_SHORTCUTS = {
    "32": (126, 262144),  # Ctrl+Up: Mission Control
    "33": (125, 262144),  # Ctrl+Down: App Exposé
    "34": (126, 393216),  # Ctrl+Shift+Up: slow Mission Control
    "35": (125, 393216),  # Ctrl+Shift+Down: slow App Exposé
    "79": (123, 262144),  # Ctrl+Left
    "80": (123, 393216),  # Ctrl+Shift+Left
    "81": (124, 262144),  # Ctrl+Right
    "82": (124, 393216),  # Ctrl+Shift+Right
}


def arrow_shortcut_updates(preferences):
    shortcuts = preferences.get("AppleSymbolicHotKeys", {})
    updates = {}
    for key in ARROW_SHORTCUTS:
        entry = shortcuts.get(key, {})
        if not isinstance(entry, dict):
            raise ValueError(f"Native shortcut {key} is not a dictionary")
        parameters = entry.get("value", {}).get("parameters")
        # An explicitly customized chord that no longer conflicts should stay.
        if parameters is not None and (
            len(parameters) != 3
            or tuple(parameters[1:]) not in ARROW_SHORTCUTS.values()
        ):
            continue
        if entry.get("enabled") is not False:
            updates[key] = {**entry, "enabled": False}
    return updates


def plist_fragment(value):
    xml = plistlib.dumps(value).decode()
    return xml.split('<plist version="1.0">', 1)[1].rsplit("</plist>", 1)[0].strip()


def main():
    exported = subprocess.run(
        [DEFAULTS, "export", DOMAIN, "-"], check=True, capture_output=True
    )
    preferences = plistlib.loads(exported.stdout)
    for key, entry in arrow_shortcut_updates(preferences).items():
        # Merge one entry, retaining any saved parameters and all other keys.
        subprocess.run(
            [
                DEFAULTS,
                "write",
                DOMAIN,
                "AppleSymbolicHotKeys",
                "-dict-add",
                key,
                plist_fragment(entry),
            ],
            check=True,
        )
        print(f"Disabled conflicting native Ctrl-arrow shortcut {key}")


if __name__ == "__main__":
    main()
