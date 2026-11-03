"""Free Ctrl-arrow for apps without replacing unrelated native shortcuts."""

import plistlib
import subprocess

DEFAULTS = "/usr/bin/defaults"
DOMAIN = "com.apple.symbolichotkeys"
SPACE_SHORTCUTS = {
    "79": (123, 262144),  # Ctrl+Left
    "80": (123, 393216),  # Ctrl+Shift+Left
    "81": (124, 262144),  # Ctrl+Right
    "82": (124, 393216),  # Ctrl+Shift+Right
}


def space_shortcut_updates(preferences):
    shortcuts = preferences.get("AppleSymbolicHotKeys", {})
    updates = {}
    for key, (keycode, modifiers) in SPACE_SHORTCUTS.items():
        entry = shortcuts.get(key, {})
        if not isinstance(entry, dict):
            raise ValueError(f"Native shortcut {key} is not a dictionary")
        parameters = entry.get("value", {}).get("parameters")
        # An explicitly customized chord that no longer conflicts should stay.
        if parameters is not None and (
            len(parameters) != 3 or parameters[1:] != [keycode, modifiers]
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
    for key, entry in space_shortcut_updates(preferences).items():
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
        print(f"Disabled conflicting native Space shortcut {key}")


if __name__ == "__main__":
    main()
