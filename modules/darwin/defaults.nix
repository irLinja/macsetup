{ config, ... }:
let
  username = config.system.primaryUser;
in
{
  # ── Dock ───────────────────────────────────────────────────────────
  # Only settings that differ from stock macOS defaults.
  # Omitted: position, magnification, minimize-effect,
  # launch-animation (all at macOS defaults per user decision).
  system.defaults.dock = {
    autohide = true;                # stock: false
    tilesize = 64;                  # stock: ~48
    minimize-to-application = true; # stock: false
    show-recents = true;
    persistent-apps = [
      "/System/Applications/Messages.app"
      "/Applications/Dia.app"
      "/System/Applications/Mail.app"
      "/Applications/Telegram.app"
      "/Applications/Notion.app"
      "/System/Applications/Calendar.app"
      "/Applications/Slack.app"
      "/Applications/Ghostty.app"
      "/Applications/Spotify.app"
      "/Applications/Nix Apps/YouTube Music Desktop App.app"
    ];
  };

  # ── Keyboard / Input ──────────────────────────────────────────────
  system.defaults.NSGlobalDomain = {
    KeyRepeat = 5;              # stock: 6 (lower = faster)
    InitialKeyRepeat = 20;      # stock: 25 (higher = longer delay before repeat)

    AppleMetricUnits = 1;

    # ── Appearance ─────────────────────────────────────────────────
    # Automatic light/dark switching based on time of day ("Auto" mode).
    # Do NOT also set AppleInterfaceStyle = "Dark" — that creates ambiguous state.
    # Omitted: accent color, highlight color, font smoothing, menu bar,
    # scroll bars, sidebar size (all at macOS defaults per user decision).
    AppleInterfaceStyleSwitchesAutomatically = true;  # stock: false
  };

  # ── Language & Region (extended) ─────────────────────────────────
  system.defaults.CustomUserPreferences.".GlobalPreferences" = {
    AppleLanguages = [ "en-US" "fa-US" ];
    AppleLocale = "en_US";
    AppleMeasurementUnits = "Centimeters";
    AppleMetricSystem = true;
    AppleTemperatureUnit = "Celsius";
    AppleICUForce24HourTime = false;
    AppleFirstWeekday = { gregorian = 2; };   # Monday
    AppleICUDateFormatStrings = { "1" = "d/M/yy"; };  # short date: 20/2/26
  };

  # ── Input Sources ────────────────────────────────────────────────
  system.defaults.CustomUserPreferences."com.apple.HIToolbox" = {
    AppleEnabledInputSources = [
      {
        InputSourceKind = "Keyboard Layout";
        "KeyboardLayout ID" = 0;
        "KeyboardLayout Name" = "U.S.";
      }
      {
        InputSourceKind = "Keyboard Layout";
        "KeyboardLayout ID" = -2901;
        "KeyboardLayout Name" = "Persian-ISIRI 2901";
      }
    ];
  };

  # ── Finder ─────────────────────────────────────────────────────────
  # Intentionally omitted. No non-default Finder settings to declare
  # (user decision — see DFLT-02).

  # ── Software Update ────────────────────────────────────────────────
  system.defaults.SoftwareUpdate.AutomaticallyInstallMacOSUpdates = true;

  system.defaults.CustomUserPreferences."com.apple.SoftwareUpdate" = {
    AutomaticCheckEnabled = true;
    ScheduleFrequency = 1;        # check daily
    AutomaticDownload = 1;        # download in background
    CriticalUpdateInstall = 1;    # install critical updates immediately
  };

  # ── Login window ──────────────────────────────────────────────────
  system.defaults.loginwindow = {
    GuestEnabled = false;
    DisableConsoleAccess = true;
  };

  # ── Screen saver / lock ──────────────────────────────────────────
  system.defaults.screensaver = {
    askForPassword = true;
    askForPasswordDelay = 0;      # require password immediately
  };

  # ── Screenshots ───────────────────────────────────────────────────
  system.defaults.screencapture = {
    type = "png";
    disable-shadow = true;
  };

  # ── Post-activation ────────────────────────────────────────────────
  # Runs after all activation steps (including Homebrew cask installs).
  # killall Dock refreshes icons so persistent-apps resolve correctly
  # even on first run when casks are installed during this same switch.
  #
  # Do NOT add `activateSettings -u` here. It re-applies preference state
  # out-of-band (and as root, since activation lost its user context) and
  # kills Magic Mouse smart zoom on every switch until the setting is
  # toggled in System Settings — same improper-handshake failure mode as
  # the CustomUserPreferences mouse writes removed in 75d3d7f/d4fbc6e
  # (confirmed by isolated repro, 2026-07-03). Nothing declared here needs
  # it: cfprefsd serves new values to newly launched processes, and
  # loginwindow reads its domain at next login.
  system.activationScripts.postActivation.text = ''
    killall Dock 2>/dev/null || true

    # Strip the quarantine flag from Headlamp, which fails Gatekeeper checks.
    if [[ -d "/Applications/Headlamp.app" ]]; then
      xattr -dr com.apple.quarantine "/Applications/Headlamp.app" 2>/dev/null || true
    fi

    # YTMDesktop (nixpkgs, packages.nix) is only linker-signed: Info.plist
    # not bound, no sealed resources, the same defect the old Homebrew build
    # had. That keeps Electron Safe Storage out of the keychain, so encrypted
    # cookies can't persist and the app logs out on every relaunch. Ad-hoc
    # re-signing fixes this. nix-darwin's rsync puts the unsigned files back
    # on every switch, so this runs every time; the signature comes out the
    # same, so the keychain grant lasts until ytmdesktop itself changes.
    ytmd="/Applications/Nix Apps/YouTube Music Desktop App.app"
    if [[ -d "$ytmd" ]] && ! codesign --force --deep --sign - "$ytmd" 2>/dev/null; then
      echo "warning: could not re-sign $ytmd; it will log out on every relaunch" >&2
    fi

    # kotlin-lsp (JetBrains Kotlin Language Server) is a CLI cask under
    # /opt/homebrew/Caskroom, not an .app. It ships signed but unnotarized,
    # so Gatekeeper blocks bin/intellij-server on first launch ("could not
    # verify ... free of malware") whenever Homebrew re-adds the quarantine
    # bit on (re)install or upgrade. Strip it from the whole versioned tree.
    # This covers installs; upgrades run after activation, so ./macsetup does
    # the same again after them (unquarantine_kotlin_lsp).
    if [[ -d /opt/homebrew/Caskroom/kotlin-lsp ]]; then
      xattr -dr com.apple.quarantine /opt/homebrew/Caskroom/kotlin-lsp 2>/dev/null || true
    fi

    # Clean up dangling symlinks in Homebrew's zsh completions directory
    # (stale _brew, _brew_cask, or formula leftovers cause compinit errors)
    if [[ -d /opt/homebrew/share/zsh/site-functions ]]; then
      find /opt/homebrew/share/zsh/site-functions -maxdepth 1 -type l ! -exec test -e {} \; -delete 2>/dev/null || true
      /opt/homebrew/bin/brew completions link 2>/dev/null || true
    fi
  '';
}
