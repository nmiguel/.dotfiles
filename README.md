Just a place for my dotfiles.

# Nix bootstrap

For a normal Nix installation on macOS or Linux:

```sh
./scripts/bootstrap-nix.sh
```

The script only installs official multi-user Nix and enables flakes. The official installer selects the appropriate build for the operating system and architecture. Open a new login shell after bootstrapping.

Nix Portable is available as a separate Linux-only bootstrap:

```sh
./scripts/bootstrap-nix-portable.sh
```

The script selects the download matching the Linux architecture and creates a `/nix` symlink, using `sudo` once, so Nix store paths remain available outside the portable sandbox.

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

Run only the command for the current machine.

## Magician (macOS)

Magician uses nix-darwin with integrated Home Manager, not a standalone Home
Manager profile. It expects an Apple Silicon Mac, the existing `nomig` account,
and this checkout at `/Users/nomig/projects/personal/.dotfiles`.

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

Run these on Magician. New configuration files must be tracked by Git for Git
flake references to include them. If activation reports conflicting system files,
inspect and back up those specific files before following its migration advice.
Home Manager backs up conflicting user files with a `.backup` suffix and does not
overwrite existing backups.

Subsequent switches update both the system and home configuration:

```sh
sudo darwin-rebuild switch --flake .#magician
```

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
- The Dock auto-hides; its process remains enabled for native desktop features.
  Appearance, trackpad, window management, and screenshot capture preferences are
  left unchanged. **Command+Shift+S** replaces Command+Shift+5 for the native
  screenshot/recording toolbar, taking precedence over application shortcuts such
  as Save As. All other symbolic shortcuts are preserved.
- Core GUI apps (Ghostty, Firefox, Chrome, 1Password) belong to Homebrew. Other
  Nix-managed app bundles remain in `~/Applications/Home Manager Apps`. Remove any
  old duplicate bundles only after checking which installation owns them.

### Verification and recovery

Check Spotlight app discovery, CommitMono, Fish/tmux, left-Option tmux bindings,
clipboard integration, Touch ID for `sudo` inside tmux, Git/Jujutsu work identity,
Keychain/GitHub authentication, the screenshot shortcut, and sleep/wake behavior.
Right Option remains available for native accented-character input. Caps Lock is
not remapped; personal sync/VPN and gaming services are not enabled.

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

# Hosts

| Host       | Configuration                                | Description       |
| ---------- | -------------------------------------------- | ----------------- |
| `tower`    | NixOS                                        | Main desktop      |
| `chariot`  | NixOS                                        | Home server       |
| `magician` | nix-darwin + Home Manager (`aarch64-darwin`) | macOS work laptop |
| `hermit`   | Home Manager (`x86_64-linux`)                | Headless VM       |
