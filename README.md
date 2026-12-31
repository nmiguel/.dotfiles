Just a place for my dotfiles.

# Hosts

| Host       | Configuration                                | Description       |
| ---------- | -------------------------------------------- | ----------------- |
| `tower`    | NixOS                                        | Main desktop      |
| `chariot`  | NixOS                                        | Home server       |
| `magician` | nix-darwin + Home Manager (`aarch64-darwin`) | macOS work laptop |
| `hermit`   | Home Manager (`x86_64-linux`)                | Headless VM       |

# Nix bootstrap

For a normal Nix installation on macOS or Linux:

```sh
./scripts/bootstrap-nix.sh
```

The script only installs official multi-user Nix and enables flakes. The official
installer selects the appropriate build for the operating system and architecture.
Open a new login shell after bootstrapping.

Nix Portable is available as a separate Linux-only bootstrap:

```sh
./scripts/bootstrap-nix-portable.sh
```

The script selects the download matching the Linux architecture and creates a
`/nix` symlink, using `sudo` once, so Nix store paths remain available outside the
portable sandbox.

# After bootstrapping

Open a new login shell, return to this repository, and initialize its
submodules:

```sh
git submodule update --init --recursive
```

For a NixOS machine, apply its complete system configuration:

```sh
sudo nixos-rebuild switch --flake .#tower
sudo nixos-rebuild switch --flake .#chariot
```

Run only the command for the current machine. Chariot needs
[a one-time upgrade](#one-time-upgrade-to-postgresql-17) first.

Nix ignores files that Git doesn't track, so run `git add -N <file>` on new ones
before building.

## Tower

`systemSettings` in `hosts/tower/configuration.nix` has an `enable` flag for each
compositor and desktop shell:

| Part       | In use     | Fallback   |
| ---------- | ---------- | ---------- |
| Compositor | `umbriel`  | `hyprland` |
| Shell      | `noctalia` | `dux`      |

To switch, turn one flag of the pair off and the other on, rebuild, then log out
and back in. Turning on both of a pair is an error.

### Umbriel

Umbriel is pinned to a release tag in `flake.nix`, because
`modules/system/umbriel.nix` patches its source. To update it, change the tag and
build the system: the build fails if the patch no longer applies.

```sh
nix build --no-link .#nixosConfigurations.tower.config.system.build.toplevel
```

After logging in to the new version, check it with:

```sh
umbriel --version
umbriel config validate
umbriel outputs
systemctl --user status noctalia.service # dms.service with Dux
```

### Umbriel configuration and compatibility

`stow/config/umbriel/` is linked by the existing dotfile module. The monitor
layout, numbered workspaces, input, appearance, application rules and shortcuts
follow Hyprland. Niri contributes non-conflicting overview, cheatsheet and
floating-focus shortcuts. `/etc/umbriel/shell.toml` supplies bindings for the
selected desktop shell.

Dux's bar numbers workspaces by their position on each monitor.
`modules/system/umbriel.nix` patches a copy of Dux, used only with Umbriel, to show
their global numbers instead. Dux changed the patched code in December 2026, so Dux
doesn't build with Umbriel until that patch is updated.

Known translation differences:

- `Super+S` moves the two active **workspaces**, preserving their names and window
  membership; Umbriel's native swap action would only swap their contents.
- An Umbriel-only source patch makes scrolling direction follow the current
  monitor, including workspace moves, swaps and config reloads: horizontal on
  AORUS (DP-3), vertical on DP-2. Home assignments and workspace identities are
  preserved. Updating this patch requires a rebuild and an Umbriel session restart.
- `Super+semicolon` equalizes tiled columns/lanes and restores focus. Floating,
  pinned and fullscreen windows are excluded; more than ten columns hit
  Umbriel's 10% minimum extent.
- Startup placement matches the first 60 seconds, rather than Hyprland's 30.
- Picture-in-Picture opens as a tile, as in Hyprland. Umbriel has no window-open
  hook, so `umbriel-tower watch`, started with the session, follows window events
  instead: on DP-2 it moves the PiP lane above its only neighbour, sizes it for a
  16:9 video and gives the neighbour the rest, as Hyprland's callback and upward
  strip do. Cursor-relative dialog positioning has no direct configuration
  equivalent.
- Umbriel ignores restored maximize at startup, but does not offer Hyprland's
  blanket maximize-event suppression or fullscreen idle-inhibit window rule.
  Applications' Wayland idle inhibitors are still honored while visible.
- Blur, gaps and animation curves are translated to Umbriel's rendering model;
  opening `popin` also fades in Umbriel even with opacity transitions disabled.

The compound actions have lightweight, offline checks:

```sh
python3 -B scripts/test-umbriel-helpers.py
```

## Chariot

### One-time upgrade to PostgreSQL 17

Do this if `/mnt/data/services/gitea-postgresql-17/PG_VERSION` doesn't exist on
chariot yet. Don't use `nixos-rebuild switch` (or `nx-switch`) before that:
PostgreSQL and Gitea would stay stopped.

`~/chariot-postgres-17.sh` is not part of this repository. It backs up Gitea and the
media services, moves Gitea's database over and restarts into the new system. The
`--option` lines are only needed this once, because the caches they name come with
the new configuration. Without them, chariot compiles Ollama itself.

```sh
sudo nixos-rebuild build --flake .#chariot \
  --option extra-substituters "https://cache.nixos-cuda.org https://nix-community.cachix.org" \
  --option extra-trusted-public-keys "cache.nixos-cuda.org:74DUi4Ye579gUqzH4ziL9IyiJBlDpMRn9MBN8oNan9M= nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
sudo bash ~/chariot-postgres-17.sh ./result
```

Delete the `result` link once chariot has restarted. Otherwise it keeps this build
on disk for good.

### Alerts

Chariot sends a notification when a disk or a backup fails. The one-time setup is at
the top of `hosts/chariot/alerts.nix`.

## Magician (macOS)

Magician uses nix-darwin with integrated Home Manager, not a standalone Home
Manager profile. It expects an Apple Silicon Mac, the existing `nuno` account,
and this checkout at `/Users/nuno/projects/personal/.dotfiles`.

The repository directory and flake target remain `magician`. macOS displays
`Nuno's MacBook Air`, with `nunos-macbook-air` as the hostname and
`nunos-macbook-air.local` for Bonjour. The `nx-switch` abbreviation explicitly
targets `.#magician`, independently of the hostname.

Before the first switch:

- Install native Apple Silicon [Homebrew](https://brew.sh) under `/opt/homebrew`.
  nix-darwin manages its app list but does not install Homebrew itself.
- Keep a backup of your current dotfiles and standalone Home Manager generations.
  Review existing apps with `brew list --cask`; unlisted apps will not be removed.
- Optionally back up keyboard shortcuts before changing the screenshot binding:

  ```sh
  defaults export com.apple.symbolichotkeys "$HOME/magician-shortcuts-before.plist"
  ```

Build without activation, then use the locked nix-darwin input for the first switch:

```sh
nix build --no-link .#darwinConfigurations.magician.system
sudo nix run --inputs-from . nix-darwin#darwin-rebuild -- switch --flake .#magician
```

Run these on Magician. If activation reports conflicting system files, inspect and
back up those specific files before following its migration advice.
Home Manager backs up conflicting user files with a `.backup` suffix and does not
overwrite existing backups.

Subsequent switches update both the system and home configuration:

```sh
sudo darwin-rebuild switch --flake .#magician
```

After switching, verify the device name in Tailscale. If it retains an old name
or has an explicit hostname override, update the existing device without
logging out or registering a new one:

```sh
sudo tailscale set --hostname=nunos-macbook-air
```

An administratively overridden machine name in Tailscale's admin console must
also be updated there. If Tailscale reports `NeedsLogin`, authenticate before
checking its advertised name.

Do not also run `home-manager switch` for Magician. Retain the previous standalone
generation until the integrated configuration is verified; inspect the old profile
before manually removing obsolete packages or profile entries.

### One-time macOS setup

- Log out and back in after the first switch so keyboard and environment changes
  take effect. Optionally select Fish as the login shell after it is registered:

  ```sh
  chsh -s /run/current-system/sw/bin/fish
  ```

  tmux already uses Fish regardless of the account's login shell.

- Select the English/US input source and Firefox as the default browser manually.
- Sign into 1Password, enable its browser extensions and CLI integration, and
  complete any app-management/privacy prompts in the graphical session.
- Verify FileVault/recovery, a short idle-lock interval, and normal security/app
  updates. No encryption, SIP, Gatekeeper, or sleep settings are weakened.
- Open Karabiner-Elements and complete its background-service, input-monitoring,
  Accessibility and virtual-keyboard/DriverKit approval prompts as requested.
  A managed work Mac may require IT approval. Select the **Magician** profile if
  needed. Open AeroSpace and grant Accessibility permission; if its initial
  launch exits before approval, reopen it afterward. Permissions are not granted
  automatically, and SIP remains enabled.
- The Dock auto-hides; its process remains enabled for native desktop features.
  Appearance and trackpad preferences remain unchanged. Native Spaces stay
  independent per display, with automatic rearrangement disabled. Use **one
  native desktop per display**, and AeroSpace's ten workspaces for daily use.
  Arrange displays so each has an exposed bottom-left or bottom-right corner
  where AeroSpace can park inactive windows without exposing them on another
  display. Grouping windows by application improves Mission Control's overview.
- **Command+Shift+S** still opens the native screenshot/recording toolbar.
  Karabiner translates that physical shortcut to an internal chord, so
  **Control+Shift+S** can mean Save As in applications. System Settings shows the
  internal screenshot chord (Control+Option+Command+Shift+S). Native Space
  switching on **Control+Left/Right** and Mission Control/App Exposé on
  **Control+Up/Down** (including Shift variants) are disabled so apps receive
  navigation/selection keys. Customized chords that no longer use these
  combinations and all unrelated symbolic shortcuts are preserved.
- Core GUI apps (Ghostty, Firefox, Chrome, 1Password, AeroSpace, Karabiner-Elements)
  belong to Homebrew. Other
  Nix-managed app bundles remain in `~/Applications/Home Manager Apps`. Remove any
  old duplicate bundles only after checking which installation owns them.

### Docker

Magician installs the Docker CLI, Compose (`docker compose` and `docker-compose`),
and Colima as the macOS container runtime. Docker Desktop is not required.
After switching the configuration, start the runtime when needed:

```sh
colima start --vm-type vz
docker run --rm hello-world
docker compose version
```

Colima selects its Docker context automatically. Use `colima stop` to shut down
the VM; it is not started automatically at login.

### Window management and Linux-style input

Bindings live in `hosts/magician/input-bindings.nix`, deployed by
`hosts/magician/window-management.nix`. Home Manager owns AeroSpace's single
login agent; leave AeroSpace's own **Start at login** disabled. Karabiner uses
its installer-provided services. Neither application requires disabling SIP.

#### Built-in keyboard modifier layout

Only the laptop's **built-in keyboard** swaps these keys, on both sides where
present:

| Keycap       | Acts as                                                |
| ------------ | ------------------------------------------------------ |
| Command      | Option / Alt                                           |
| Option       | Command / Super                                        |
| Fn / Globe   | Left Control                                           |
| Left Control | Fn / Globe, once the built-in Fn key has been detected |

Tap **Fn once after Karabiner starts** to enable the paired Fn/Control swap.
This verifies that the built-in Fn key actually emits an event: if hardware or
firmware hides it, Left Control remains Control instead of becoming unusable.
Right Control is not swapped. The detection is runtime state, so tap Fn again
after restarting Karabiner if needed. External keyboards—including external
Apple keyboards—retain their original modifier layout.

The shortcuts below use **logical modifier names**, not the built-in keycaps.
For example, on the built-in keyboard **Option+H** focuses left,
**Fn+V** pastes in GUI apps (**Fn+Shift+V** in terminals), **Fn+Backspace**
deletes a word, and **Command+H** is Alt+H for tmux. Native right-Option accents
use the key labelled **right Command**.
The modifier swaps do not change synthesized Compose accents or application
shortcuts back into their physical counterparts.

| Shortcut                    | Action                                                       |
| --------------------------- | ------------------------------------------------------------ |
| Command+1…9 / Command+0     | Select global workspace 1…9 / 10                             |
| Command+Control+1…9 / 0     | Send window to that workspace, without following             |
| Command+H/J/K/L             | Focus left/down/up/right, including across displays          |
| Command+Control+H/J/K/L     | Move window left/down/up/right, including across displays    |
| Command+M                   | Move current workspace to the next monitor; focus follows    |
| Command+Control+M           | Send window to the next monitor, without following           |
| Command+Shift+M             | Focus next monitor                                           |
| Command+F                   | Toggle AeroSpace fullscreen (does not create a native Space) |
| Command+Shift+Space         | Toggle floating; **Command+V is not a WM shortcut**          |
| Command+Control+Shift+Space | Force focused window back into tiling                        |
| Command+D                   | Focus the floating window (dialog); repeat to cycle          |
| Command+;                   | Balance tile sizes                                           |
| Command+Enter / B / E       | Open Ghostty / Firefox / Finder                              |
| Command+Backspace           | Close focused window                                         |
| Command+Control+R           | Reload AeroSpace configuration                               |

The ten workspaces are shared across monitors, with no forced monitor
assignments. For example, monitor 1 can show workspace 1 while monitor 2 shows
workspace 5. Selecting workspace 5 focuses its current monitor; Command+M moves
the workspace itself to another monitor. Native Mission Control Spaces are
separate from AeroSpace workspaces.

Physical WM shortcuts are translated into private internal chords before
AeroSpace handles them. This allows **Command+L** to focus right while
**Control+L** still becomes the browser's native Command+L address-bar shortcut.
Do not add direct Command-letter AeroSpace bindings that collide with translated
application shortcuts.

Close and floating use dedicated internal function-key chords, not synthetic
Backspace/Space editing combinations. These and other non-navigation WM actions
are **one-shot**, so holding a key does not repeatedly toggle floating or close
multiple windows. WM shortcuts cancel a pending Compose prefix instead of
falling through to a native editing shortcut. Directional focus/movement still
repeat when held.

Floating reads the focused window ID/layout once, targets that same window for
the change, clears AeroSpace fullscreen, and retains focus on it. Use
**Command+Control+Shift+Space** to explicitly re-tile a window. Native macOS
fullscreen, minimized windows and unrecognized layouts are not forced into
tiling; exit native fullscreen or restore the window first. On the built-in
keyboard, close is **Option+Backspace**, float is **Option+Shift+Space**, and
force-tile is **Option+Fn+Shift+Space** after Fn detection.

#### Text editing

- **Control+V** pastes in local GUI apps. In terminals it stays raw Control+V
  for Vim visual block or quoted insert; **Control+Shift+V** pastes and
  **Control+Shift+C** copies. Control+Shift+V also pastes in local GUI apps.
- Outside terminals, Control+A/B/C/F/G/I/L/N/O/P/Q/R/S/T/U/W/X/Z (and their Shift
  variants) become the corresponding native Command shortcuts. Menus continue
  to display the native Command labels. Terminal Control+C, Control+A,
  Control+R, Control+Z, etc. are deliberately preserved for shell/editor use.
- **Control+Backspace** deletes the preceding word: native Option+Backspace in
  GUI apps, Control+H in terminals for the existing Fish insert-mode and Vim
  insert-mode mappings. Left Option still serves tmux; right Option remains
  available for native macOS accents.

Additional **GUI-only** editing shortcuts:

| Shortcut                                  | Action                                      |
| ----------------------------------------- | ------------------------------------------- |
| Control+Left/Right                        | Move one word                               |
| Control+Up/Down                           | Move by paragraph                           |
| Home / End                                | Start / end of line                         |
| Control+Home / End                        | Start / end of document                     |
| Shift with the navigation shortcuts above | Extend selection                            |
| Control+Delete (forward delete)           | Delete the next word                        |
| Control+Y                                 | Redo; Control+Shift+Z remains available too |
| Control+Insert / Shift+Insert             | Copy / paste                                |
| Shift+Delete (forward delete)             | Cut                                         |

Logical **Fn+Left/Right** also act as Home/End, including the Control/Shift
variants; logical **Fn+Backspace** is forward delete for Control+Delete and
Shift+Delete. With the built-in swaps, logical Fn is the **physical Control**
key after Fn detection. Plain Insert, Page Up/Down, unmodified arrows, and
extra-modifier combinations are not reassigned. Application menus still show
their native Mac shortcut names.

These mappings apply across GUI apps, not only when a text field has focus,
as chosen for consistency. **Home/End can therefore invoke browser Back/Forward
when focus is on the page rather than an editor.** Focus the text field for
line navigation; use Page Up/Down for page scrolling.

Terminals keep their own Ctrl-arrow, Home/End, selection and forward-delete
escape sequences instead of receiving GUI Command-arrow/Option-arrow events.
This preserves Fish, tmux and Vim controls (including terminal Control+Y yank);
clipboard and Control+Backspace retain the explicit behavior described above.
The standard native Mission Control, App Exposé and Space-switching Ctrl-arrow
shortcuts (including Shift variants) are disabled during activation by
`hosts/magician/macos-shortcuts.py`; it merges only the affected entries and
preserves their stored parameters. Those native shortcuts can be restored in
System Settings > Keyboard > Keyboard Shortcuts > Mission Control if needed.

Text/clipboard remapping is bypassed in the configured Windows App/RDP, VNC,
Screen Sharing, VMware and Parallels clients so the guest gets its original
keys. Host window-management shortcuts still operate on the remote client's
window. Add other remote-client bundle IDs to `remoteApps` in
`hosts/magician/input-bindings.nix` if needed.

#### Portuguese Compose sequences

Keep the **U.S.** input source. Press and release **Caps Lock** as Compose, then
type the accent and letter separately (do not hold Caps Lock):

| Sequence         | Examples  |
| ---------------- | --------- |
| Caps, `'`, vowel | á é í ó ú |
| Caps, `~`, a/o   | ã õ       |
| Caps, `^`, a/e/o | â ê ô     |
| Caps, `` ` ``, a | à         |
| Caps, `,`, c     | ç         |
| Caps, `"`, vowel | ü, etc.   |

Shift the final letter for uppercase, e.g. Caps, `~`, Shift+A → **Ã**, or Caps,
`,`, Shift+C → **Ç**. On U.S. keys, `~` is Shift+backtick and `^` is Shift+6.
This is a small Portuguese-focused Compose layer backed by native macOS dead
keys, not the entire Linux Compose database. Escape cancels composition; an
unsupported prefix passes the next key through. The initial prefix and cedilla
prefix time out after two seconds of inactivity. Caps Lock no longer toggles
capitalization. Ordinary quotes and punctuation remain unchanged without Caps.

#### Input configuration ownership and recovery

Karabiner needs a **regular, user-owned** `~/.config/karabiner/karabiner.json`
to notice updates reliably. Activation writes it atomically, saving a differing
previous file as `karabiner.json.backup.XXXXXX`. GUI changes are backed up and
replaced on the next rebuild; edit the Nix definitions instead. Other Karabiner
files are left alone. AeroSpace configuration is managed at
`~/.config/aerospace/aerospace.toml`.

If shortcuts malfunction, quit **both** AeroSpace and Karabiner from their menu
bars to restore native application shortcuts. AeroSpace's launch agent does not
immediately respawn an explicitly quit app. Reopen the apps to resume. Restore
the native screenshot shortcut through System Settings if removing Karabiner.
Removing Nix declarations alone does not reset macOS preferences or uninstall
Homebrew apps because cleanup is disabled.

### Verification and recovery

Check Spotlight app discovery, CommitMono, Fish/tmux, left-Option tmux bindings,
clipboard integration, Touch ID for `sudo` inside tmux, Git/Jujutsu work identity,
Keychain/GitHub authentication, the screenshot shortcut, and sleep/wake behavior.
Also test all ten workspace shortcuts, different visible workspaces on two
monitors, sending a window/workspace to the other monitor, GUI Ctrl+V versus
terminal Ctrl+V/Ctrl+Shift+V, Ctrl+Backspace, terminal Ctrl+C/tmux keys, and
**á À â ã õ ç Ç** in a browser and Ghostty. Test the built-in modifier swaps,
including Fn detection/fallback, and confirm an external keyboard retains its
modifier layout. Test word/line/document navigation and Shift-selection in a GUI
text field, and verify that terminal Ctrl-arrow reaches the shell/TUI without
opening Mission Control/App Exposé or changing native desktops.

Check a single Cmd+Backspace closes only one disposable window, that holding
the key does not close more, and that floating toggles both ways on the same
window. Also check force-tile and a pending Compose prefix followed by a WM
shortcut. Check docking/undocking and native fullscreen on one display while the
other remains usable. Personal sync/VPN and gaming services are not enabled.

Use `darwin-rebuild --help` for generation/rollback commands. An older Nix
generation does **not** undo every macOS preference or restore Homebrew app
versions. Homebrew cleanup and bulk upgrades are disabled during activation;
keep browser/security-app self-updates enabled and upgrade other apps explicitly.
Removing a preference from Nix does not reset its stored macOS value. Restore
individual settings through System Settings as needed; the screenshot shortcut
can be restored there under Keyboard > Keyboard Shortcuts > Screenshots.

## Hermit (standalone Home Manager)

Use `nix run` for the first activation:

```sh
nix run home-manager -- switch --flake .#hermit -b backup
```

Again, run only the command for the current machine. The backup flag preserves
files that conflict with the managed dotfiles. After the first activation, use
the installed `home-manager` command:

```sh
home-manager switch --flake .#hermit
```

Home Manager can't set up the nix-community cache here, as the other hosts do in
`modules/shared/nix-community-cache.nix`. To download the Neovim nightly build
instead of compiling it, add these to either command:

```sh
--option extra-substituters https://nix-community.cachix.org \
--option extra-trusted-public-keys nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs=
```

A multi-user Nix ignores them unless you are a trusted user. In that case, put both
settings in `/etc/nix/nix.conf`.
