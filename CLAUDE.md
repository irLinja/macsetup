# CLAUDE.md

## Project Overview

macsetup is a declarative macOS setup automation tool using Nix. It takes a fresh Mac from bare macOS to a fully configured development environment with a single command. Uses nix-darwin + Home Manager for reproducible, idempotent configuration across multiple machines and identities.

Users clone the repo, run the bootstrap wizard, answer a few questions, and get a configured Mac. Personal data lives in a gitignored `user.nix` file -- never in shared config files. Adding a new machine is as simple as adding a `.nix` file to `hosts/`.

## Stack

- **Nix 2.33.x** via Determinate Systems installer (flakes enabled by default)
- **nix-darwin** (master branch, tracks nixpkgs-unstable) -- system-level macOS config
- **Home Manager** (master branch) -- user-level config, integrated as nix-darwin module
- **nixpkgs-unstable** -- package repository, pinned via flake.lock
- **nix-homebrew** -- declarative Homebrew for GUI apps (casks) and fast-moving CLI tools
- **mas** -- Mac App Store CLI (from nixpkgs, not Homebrew)

## Key Commands

```bash
# Apply configuration (auto-detects hostname-based config or falls back to .#macsetup)
macsetup rebuild

# Or directly (installs/removes Homebrew packages but never upgrades them):
sudo darwin-rebuild switch --flake .#macsetup

# Update all dependencies: upgrade Determinate Nix if behind -> nix flake
# update -> preflight -> build as the user -> Homebrew check -> darwin-rebuild
# switch -> App Store + Homebrew upgrades. If the new inputs fail to evaluate
# or build, or the new brew cannot read the new taps (the Homebrew check lets
# it read every Brewfile formula and cask before anything is activated),
# flake.lock is restored and nothing changes on the machine. When that Homebrew
# is simply too old for the taps, update bumps `brew-src` in flake.nix to the
# newest compatible release first (see Pitfalls); commit flake.nix with
# flake.lock afterwards. Asks for sudo once, at the
# start; Homebrew may ask once more at the very end, only when an app with a
# root installer updates. Ends with "Update complete." only when every
# outdated Homebrew package was upgraded; otherwise it says what was not.
macsetup update                      # alias: macsetup upgrade
macsetup update nixpkgs home-manager # only these inputs
macsetup update --build-only         # update + build, apply later with rebuild
macsetup update --allow-heavy-builds # permit multi-hour toolchain compiles

# Check for the usual causes of failed rebuilds (Determinate Nix version,
# brew-src pin vs nix-homebrew, half-activated generation, uncached builds)
macsetup doctor

# Validate without applying
nix flake check

# Unit tests for the CLI's helper functions (no sudo, no nix)
scripts/test-macsetup.sh

# First-time setup on a new Mac
macsetup bootstrap

# Audit current Mac and import unmanaged items
macsetup capture
```

## Architecture

- `flake.nix` -- entry point, inputs, darwinConfigurations with auto-discovery
- `user.nix` -- personal configuration (gitignored, staged with `git add -f`)
- `user.nix.example` -- template for new users (committed to repo)
- `hosts/` -- per-machine configs (auto-discovered by flake.nix)
- `hosts/shared.nix` -- legacy shared config (used by `.#macsetup` entry)
- `hosts/example.nix` -- reference host template for new machines
- `profiles/personal/` -- personal profile (base layer with default packages)
- `profiles/work/` -- work profile (base layer with work-oriented packages)
- `modules/darwin/` -- nix-darwin system modules (defaults, packages, security, services)
- `modules/home/` -- Home Manager user modules (shell, git, programs, dotfiles)
- `modules/optional/` -- opt-in feature modules (1password)
- `scripts/bootstrap.sh` -- interactive wizard: bare macOS -> first successful build
- `scripts/capture.sh` -- audit tool with host config generation
- `macsetup` -- CLI wrapper for rebuild, update (fail-safe pipeline, Determinate Nix + Homebrew upgrades, one sudo approval per run), doctor, rollback, capture; must stay bash 3.2 compatible (`/bin/bash` on a bare Mac)
- `scripts/test-macsetup.sh` -- unit tests for the CLI's pure helpers (sources `macsetup`, which only dispatches when executed)

### Responsibility Boundary

- **nix-darwin**: system packages, macOS defaults, launchd services, security, fonts, Nix daemon
- **Home Manager**: dotfiles, shell config, user packages, program configs, git, XDG dirs
- **user.nix**: all personal data (username, email, git signing, feature toggles)
- **profiles**: base-layer package sets and module selections
- **hosts/**: per-machine overrides on top of profiles

Always set `home-manager.useGlobalPkgs = true` and `home-manager.useUserPackages = true`.

### userConfig Threading

Personal data flows from `user.nix` through the entire module tree:

1. `flake.nix` imports `user.nix` as `userConfig`
2. `specialArgs = { inherit inputs userConfig; }` passes it to all darwin modules
3. `home-manager.extraSpecialArgs = { inherit inputs userConfig; }` passes it to all Home Manager modules
4. Every module receives `{ userConfig, ... }` and uses `userConfig.username`, `userConfig.email`, etc.
5. Optional features use `lib.mkIf userConfig.features."1password"` guards

## User Configuration

### user.nix

The `user.nix` file holds all personal values. It is gitignored to keep personal data out of the shared repo but staged with `git add -f` so the Nix flake can see it.

The `macsetup rebuild` command automatically stages `user.nix` before each build.

**Structure:**
```nix
{
  username = "yourname";
  fullName = "Your Name";
  email = "you@example.com";

  git = {
    signing = {
      key = null;            # SSH public key or null
      signByDefault = false;
      format = "ssh";
      signer = null;         # 1Password path or null
    };
    allowedSigners = null;   # "email ssh-type key..." or null
  };

  features = {
    "1password" = false;     # Enable 1Password SSH agent + git signing
  };
}
```

### Workflow

1. New user runs `macsetup bootstrap`
2. Wizard prompts for name, email, 1Password preference, signing key
3. Generates `user.nix` from `user.nix.example`
4. Stages with `git add -f user.nix` and applies `skip-worktree`
5. Builds with `macsetup rebuild`

After editing `user.nix`, run `macsetup rebuild` (which auto-stages) or manually `git add -f user.nix` before `darwin-rebuild switch`.

## Multi-Machine Setup

### Host Auto-Discovery

`flake.nix` auto-discovers host files in `hosts/`:
- Each `.nix` file (excluding `default.nix`, `example.nix`, `shared.nix`) becomes a `darwinConfiguration`
- The config name matches the filename (without `.nix`)
- A legacy `macsetup` entry points to `hosts/shared.nix` for backward compatibility

### Adding a New Machine

1. Run `macsetup capture --gen-host` to create `hosts/$(hostname -s).nix` from `example.nix`
2. Edit the file: choose a profile (`../profiles/personal` or `../profiles/work`), add host-specific packages
3. `git add hosts/yourhostname.nix`
4. `macsetup rebuild`

The `macsetup` CLI and `bootstrap.sh` automatically detect hostname-based config files.

### Profile System

Profiles are base-layer configurations that define default packages and module imports:

- `profiles/personal/` -- personal development setup with curated packages
- `profiles/work/` -- work-oriented setup (can add work-specific taps and tools)

Host configs import a profile and can override any setting with `lib.mkForce` or add packages on top.

## Critical nix-darwin Requirements

- `system.primaryUser` must be set to the username running darwin-rebuild
- `system.stateVersion = 6` for new installations
- All activation runs as root (`sudo darwin-rebuild switch`)
- `nix.enable = false` when using Determinate Systems installer
- `programs.zsh.enable = true` in BOTH nix-darwin and Home Manager

## Homebrew Enforcement

- `cleanup = "zap"` in `modules/darwin/homebrew.nix` -- any Homebrew formulae, casks, or mas apps NOT declared in config are **removed** on every `darwin-rebuild switch`
- `mutableTaps = false` in `hosts/shared.nix` -- undeclared taps are also removed
- Always add new Homebrew packages to the config **before** running rebuild, or they will be uninstalled
- `onActivation.upgrade = false`: activation only installs and removes. `macsetup rebuild` / `update` upgrade after activation (`finish_switch`): App Store apps first (`mas update` on the Brewfile's IDs, with the mas from `/run/current-system/activate`; mas reuses macsetup's sudo approval), then gc, then the approval is revoked, then Homebrew as two `brew upgrade` processes, formulae then casks, between two `brew outdated --json=v2` counts that say what was left behind. Two, not one: brew abandons the whole run at the first formula it cannot load, so on 2026-10-21 one unreadable formula also kept every app (cask) from upgrading. A bare `darwin-rebuild switch` never upgrades Homebrew or App Store packages

### nix-homebrew Tap Rules

- All taps require flake inputs in `flake.nix` with `flake = false` (homebrew-core, homebrew-cask, plus custom taps)
- Tap keys in `nix-homebrew.taps` use GitHub repo name format: `"peonping/homebrew-tap"` (not short `"peonping/tap"`)
- **Custom taps** (peonping, tfversion) must NOT appear in `homebrew.taps` -- Homebrew will try to `git clone` over nix-managed symlinks
- **Standard taps** (`homebrew/homebrew-core`, `homebrew/homebrew-cask`) MUST be in `homebrew.taps` -- otherwise `cleanup = "zap"` tries to untap them
- Tap trust comes from the Brewfile: nix-darwin writes every `brews`/`casks` entry as `trusted: true`, and `brew bundle` records the fully-qualified ones in `~/.homebrew/trust.json` before loading anything (`--force-cleanup` rewrites the file to match the Brewfile). Do not set `HOMEBREW_NO_REQUIRE_TAP_TRUST`: brew 7 deprecated it (a warning on every run), and it turned the check off for every tap (the one exception is `preflight_homebrew`'s read-only scratch run, see `brew-src` under Pitfalls)

## 1Password

- Must be installed via **Homebrew cask** (not NixCasks) -- requires `/Applications/` for SSH agent and browser integration
- Git SSH signing path: `/Applications/1Password.app/Contents/MacOS/op-ssh-sign` (configured via `userConfig.git.signing.signer`)
- Enabled via `userConfig.features."1password" = true` in `user.nix`
- Integration module: `modules/optional/1password.nix`

## Pitfalls

- Flakes silently ignore files not tracked by git -- always `git add` new .nix files before rebuild
- `user.nix` must be staged with `git add -f user.nix` for flake visibility (the CLI does this automatically)
- After editing `user.nix`, run `macsetup rebuild` (auto-stages) or `git add -f user.nix` manually
- Existing dotfiles block Home Manager activation -- back up before first run
- Never run `activateSettings -u` in activation -- it desyncs Magic Mouse gesture state (smart zoom dies until toggled in System Settings). `killall Dock` after cask installs is all the post-activation refresh needed; other defaults reach new processes via cfprefsd
- mas requires user to be signed into App Store (not fully unattended)
- Old `~/.gitconfig` overrides Home Manager's `~/.config/git/config` -- remove it if Home Manager manages git
- `darwin-rebuild switch --flake .` uses hostname as config name -- use `--flake .#macsetup` explicitly or let the CLI auto-detect
- `error: polling file descriptor: Invalid argument` (often under a `derivationStrict` / `activationScripts` trace) is a Determinate Nix < 3.22.0 client bug, not a config error: it polls the daemon socket with `select()`, which macOS rejects once a file descriptor reaches 1024, and Nix raises its own fd limit so any big evaluation can hit it. Fix: Determinate Nix >= 3.22.0 -- `macsetup update` upgrades it first thing whenever `determinate-nixd version` reports a newer release (or run `sudo determinate-nixd upgrade`). The CLI retries the affected step up to 3 times and warns while the daemon is below `DETERMINATE_NIX_MIN_OK`
- sudo approvals are per terminal session (`timestamp_type=tty` records the tty, session ID and session-leader start time), and sudo >= 1.9.14 runs every command in a new pseudo-terminal (`use_pty`). Anything calling sudo from inside `script`, activation, or another sudo therefore asks again. `macsetup` asks once (`sudo_start`), keeps that approval alive, runs `sudo script ...` (never `script ... sudo ...`), and revokes it with `sudo -k` when done and again on exit. Do NOT cut prompts with `timestamp_type=global` or NOPASSWD rules: rejected, because any process running as the user (including AI agents) could then use sudo without asking
- Homebrew revokes sudo approvals itself: each `brew` process runs `sudo --reset-timestamp` before its first sudo use (`utils/sudo.sh` since brew 7.0.8; earlier `brew.sh` did it at every start), no opt-out, and `brew bundle` starts a separate `brew upgrade --cask X` per cask, so each cask with a root installer (pkg casks, apps with root-owned files) asks again -- the real source of the "approve sudo 20 times" complaint. Rules: nothing that needs macsetup's approval may run after a `brew` start (`finish_switch` order: mas, gc, revoke, then Homebrew); Homebrew runs as two `brew upgrade` processes -- formulae, which never use sudo, then all casks in one -- so it asks at most once. Do not patch the reset out of brew (lets any formula/cask run sudo silently)
- brew 7 asks "Do you want to proceed with the upgrade? [y/n]" by default whenever stdin and stdout are terminals (ask mode). Every `brew` that macsetup runs goes through `brew_noninteractive`, which sets `HOMEBREW_NO_ASK=1`, so the end of an unattended run cannot hang on it
- `determinate-nixd upgrade` returns before launchd restarts the daemon (2026-10-05: 21 s later, killing the `nix flake update` already in flight). `upgrade_determinate_nix` waits until `determinate-nixd version` reports the new version and `nix store info` answers
- `kotlin-lsp` is signed but `bin/intellij-server` is not notarized, so Gatekeeper blocks it whenever Homebrew sets the quarantine flag. Activation clears the flag (`defaults.nix`), but upgrades run after activation and set it again, so `finish_switch` clears it once more at the very end (`unquarantine_kotlin_lsp`). A manual `brew upgrade` outside macsetup still needs `xattr -dr com.apple.quarantine /opt/homebrew/Caskroom/kotlin-lsp`
- mas 7 needs root for `update`/`install` and reuses the current session's sudo approval (mas README), so App Store updates must run before any `brew` start
- `macsetup update` keeps every failure log in a `macsetup-update.XXXXXX` temp dir it prints on failure, including `flake.lock.before` / `flake.lock.after` for bisecting which input broke the build. Only evaluation, build and Homebrew-check failures (see `brew-src` below) restore `flake.lock`; an activation failure keeps the new pins because the build itself was good (retry with `macsetup rebuild`)
- `macsetup update` refuses to start multi-hour local builds (dotnet, llvm, clang, gcc, rustc, go, nodejs, python, openjdk, ...) -- they mean the binary cache has not caught up with the new nixpkgs. Wait a day, update other inputs only, or pass `--allow-heavy-builds`
- `brew-src` in `flake.nix` pins Homebrew itself, which must understand the taps' DSL: when formulae or casks show up as "unreadable" (`unknown keyword`; `undefined method 'new' for an instance of Symbol` on 2026-10-21, when homebrew-core's `resource "x", :test do` needed brew >= 7.0.9; `invalid 'zap' stanza: wrong number of arguments (given 2, expected 1)` on 2026-11-03, when homebrew-cask began writing `zap :not_required`, needing brew >= 7.0.11), bump it to the latest Homebrew/brew release (`manifest_sha256` on 2026-12-02: `undefined method 'manifest_sha256' for an instance of BottleSpecification`, homebrew-core's ansible needing a brew newer than 7.0.12, which has no `manifest_sha256`; 7.0.18 has it; 7.0.12 -> 7.0.18). `macsetup update` now does this itself (`bump_brew_src`): when `preflight_homebrew` reports DSL errors it takes the newest `X.Y.Z` tag newer than the pin (`git ls-remote`, with your git config left out: it rewrites https to ssh) whose `bin/brew` tail still matches nix-homebrew's (`newer_brew_release`, at most `BREW_BUMP_CANDIDATES` tags, newest first), rewrites only the `url = "github:Homebrew/brew/..."` line in flake.nix, relocks `brew-src` alone, rebuilds, and lets that brew read the Brewfile. Success leaves flake.nix **and** flake.lock changed (commit both); any failure (no newer compatible tag, the build, the second check) restores both from `flake.nix.before` / `flake.lock.before` in the work dir. One bump per run, `update` only: `rebuild` still just prints the fix. A pin that is not an `X.Y.Z` tag is never touched. nix-homebrew copies the tail of its own release's `bin/brew` into its wrapper (`modules/brew.tail.sh`), so the pinned release must have the same tail, but its tag may be newer than nix-homebrew's own pin. `macsetup doctor`, `update` and `rebuild` regenerate the tail from the pin, compare, and stop before activating when they differ. `macsetup update` and `rebuild` also build the system first and then run `preflight_homebrew`: the NEW brew reads every `brew`/`cask` in the new Brewfile through `brew info --json=v2` in a scratch prefix (`scratch_homebrew`: the new build's `Library/Homebrew` and taps plus nix-homebrew's wrapper, with the real Cellar/Caskroom/opt lent, which made brew <= 7.0.12 load an installed package from its keg's own copy after a tap dropped it; 7.0.18 no longer does, so the check sets a package the taps no longer have (`unavailable_package`) aside, reads the rest, and names it -- that means the Brewfile is stale; nothing is installed, ~2 s). A DSL error (`brew_dsl_errors`) aborts before sudo or activation and restores `flake.lock`; any other brew error only warns, since the lock cannot fix it. It sets `HOMEBREW_NO_REQUIRE_TAP_TRUST` for that read-only run only, because trust is recorded by `brew bundle`. When a `brew upgrade` fails on such DSL errors, macsetup names this cause and fix too
- A formula homebrew-core drops stays in the Brewfile as a dead entry: installed Macs keep working (`brew bundle check` is satisfied), a fresh Mac fails on it. On 2026-12-02 `azure-cli` (migrated to a cask: `tap_migrations.json`) and `tflint` (in no tap) were moved to nixpkgs (`modules/home/packages.nix`); both are cached. Do not just swap such a formula for its cask: brew skips linking a cask's binary while the old formula still owns the link (`:skip_formula`), then cleanup removes the formula, and `az` is gone from PATH. Check where a dropped formula went with `tap_migrations.json` in the taps (`nix flake prefetch github:homebrew/homebrew-core/<rev>`), then `nix eval .#darwinConfigurations.<host>.pkgs.<name>.version`
- `Warning: Your Homebrew installation is managed by Nix.` plus a closing "This is a Tier 3 configuration" block appears on every brew 7 install/upgrade under nix-homebrew (`check_for_nix_homebrew`, a support-tier notice with no opt-out). It is expected, not a fault
- `macsetup update` authenticates `nix flake update` with `gh auth token` when `gh` is logged in, so repeated runs no longer hit GitHub's 60/hour anonymous API limit across the dozen `github:` inputs
- `brew bundle` warning `Formulae dependency graph sorting found a circular dependency: libtiff, webp` on every activation is harmless but never self-heals -- an installed keg's `INSTALL_RECEIPT.json` still lists a dependency homebrew-core has since dropped (receipts are baked into bottles at build time; `brew bundle` only re-pours outdated versions). Fix: compare each named keg's receipt `runtime_dependencies` with the tap formula's `depends_on` and `brew reinstall` the stale one (`brew reinstall webp` fixed the 2026-09 case after homebrew-core flipped the webp/libtiff dependency). Only works once a bottle built after the change exists for this Mac's OS tag. Skip the suggested `brew update` (taps are flake inputs -- `macsetup update` is the equivalent) and expect `brew reinstall` to also upgrade the keg's outdated dependents unless `HOMEBREW_NO_INSTALLED_DEPENDENTS_CHECK=1` is set
- Homebrew disables casks that fail Gatekeeper (`disable!`, a wave on 2026-09-01) and deletes them from the tap within a year. An installed disabled cask keeps working, even after the tap drops it (brew falls back to the copy saved under `/opt/homebrew/Caskroom/<token>/.metadata`), but brew refuses to install one (`CaskCannotBeInstalledError`), so a fresh Mac's activation fails on it. `shadowsocksx-ng` is kept that way on purpose; `ytmdesktop-youtube-music` moved to nixpkgs
- GUI apps from nixpkgs (`environment.systemPackages` in `modules/darwin/packages.nix`) are rsync-copied into `/Applications/Nix Apps` on every switch (Dock entries point there), which undoes any change made to the copy. That is why `defaults.nix` re-signs YTMDesktop in postActivation every time, and why `codesign` needs a regular bundle layout, which `packages.nix` restores

## Repository

- Remote: `git@github.com:irLinja/macsetup.git`
- Branch: `master`
