#!/usr/bin/env bash
# Tests for ./macsetup: pure helpers directly, orchestration against stubbed
# sudo/nix/brew/mas. No real sudo, no network, no nix evaluation -- safe to
# run anywhere:
#   scripts/test-macsetup.sh
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../macsetup
# shellcheck disable=SC1091  # checked separately; only dispatches when executed
source "$here/../macsetup"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

fails=0
pass() { echo "  ok   $1"; }
fail() { echo "  FAIL $1"; echo "       expected: $2"; echo "       actual:   $3"; fails=$((fails + 1)); }
assert_eq() { if [[ "$2" == "$3" ]]; then pass "$1"; else fail "$1" "$2" "$3"; fi; }
assert_contains() { if [[ "$3" == *"$2"* ]]; then pass "$1"; else fail "$1" "...$2..." "$3"; fi; }
assert_true()  { if "$@"; then pass "$*"; else fail "$*" "exit 0" "non-zero"; fi; }
assert_false() { if "$@"; then fail "$*" "non-zero" "exit 0"; else pass "$*"; fi; }

# ---------------------------------------------------------------------------
echo "lock_diff"
# ---------------------------------------------------------------------------
cat > "$tmp/old.lock" <<'JSON'
{"nodes":{"nixpkgs":{"locked":{"rev":"35e212742ceab4ae1dcfbfd9039a39215c816e8e"}},
          "home-manager":{"locked":{"rev":"a3dfb887d40d134af29fa8e924ba85a3e3a99194"}},
          "nix-darwin":{"locked":{"rev":"4cff07de74b50e64bdd68cd4e722ab5b6b35ee48"}},
          "root":{"inputs":{"nixpkgs":"nixpkgs"}}}}
JSON
cat > "$tmp/new.lock" <<'JSON'
{"nodes":{"nixpkgs":{"locked":{"rev":"b6c8664de9b6cc07fe5666a29f91884ba81197c4"}},
          "home-manager":{"locked":{"rev":"cf22324a27249bf67d4eb0a38d8b6fd426efd5c2"}},
          "nix-darwin":{"locked":{"rev":"4cff07de74b50e64bdd68cd4e722ab5b6b35ee48"}},
          "root":{"inputs":{"nixpkgs":"nixpkgs"}}}}
JSON
assert_eq "lists only changed inputs, sorted, short revs" \
  $'home-manager: a3dfb88 -> cf22324\nnixpkgs: 35e2127 -> b6c8664' \
  "$(lock_diff "$tmp/old.lock" "$tmp/new.lock")"
assert_eq "identical locks print nothing" "" "$(lock_diff "$tmp/old.lock" "$tmp/old.lock")"

# ---------------------------------------------------------------------------
echo "dry_run_local_builds"
# ---------------------------------------------------------------------------
cat > "$tmp/dryrun1.txt" <<'TXT'
warning: Git tree '/Users/arash/Documents/Workspace/macsetup' has uncommitted changes
these 83 derivations will be built:
  /nix/store/09021br9iqmhnczgcb58cm27fnbfspdf-hm_Usersarash.localstate.keep.drv
  /nix/store/0g762hh8bh1fbcz8by417f91mam6q0li-brew.drv
  /nix/store/1aa185pnxcnqv8a3dr97ldm8wj5hkg3k-darwin-option.drv
  /nix/store/61nx1wmw356i1lws2hx9625w017ajk23-direnv-2.37.1.drv
  /nix/store/gi8zqa7cj42civ4ll8nqxn7l9ir1xb1x-pre-commit-4.6.2.drv
  /nix/store/hx6p5vp9wdiiqic59gnc27dzx2g762dh-etc-zshrc.drv
  /nix/store/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa-brew-7.0.4-patched.drv
  /nix/store/bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb-org.nixos.activate-system.plist.drv
  /nix/store/cccccccccccccccccccccccccccccccc-darwin-system-26.11.drv
these 457 paths will be fetched (1.3 GiB download, 4.9 GiB unpacked):
  /nix/store/dddddddddddddddddddddddddddddddd-clang-21.1.8
  /nix/store/eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee-boost-1.89.0
TXT
assert_eq "keeps versioned packages, drops glue, brew patch and fetched paths" \
  $'direnv-2.37.1\npre-commit-4.6.2' \
  "$(dry_run_local_builds "$tmp/dryrun1.txt")"

cat > "$tmp/dryrun2.txt" <<'TXT'
this derivation will be built:
  /nix/store/ffffffffffffffffffffffffffffffff-dotnet-stage0-vmr-8.0.31.drv
this path will be fetched (0.1 MiB download, 0.3 MiB unpacked):
  /nix/store/gggggggggggggggggggggggggggggggg-hello-2.12.1
TXT
assert_eq "singular wording is parsed too" "dotnet-stage0-vmr-8.0.31" "$(dry_run_local_builds "$tmp/dryrun2.txt")"

cat > "$tmp/dryrun3.txt" <<'TXT'
these 2 paths will be fetched (0.1 MiB download, 0.3 MiB unpacked):
  /nix/store/gggggggggggggggggggggggggggggggg-hello-2.12.1
  /nix/store/hhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhh-cowsay-3.8.4
TXT
assert_eq "nothing to build prints nothing" "" "$(dry_run_local_builds "$tmp/dryrun3.txt")"
assert_eq "empty output prints nothing" "" "$(dry_run_local_builds /dev/null)"

# ---------------------------------------------------------------------------
echo "heavy_builds"
# ---------------------------------------------------------------------------
assert_eq "flags known multi-hour toolchain builds" \
  $'dotnet-stage0-vmr-8.0.31\nllvm-20.1.8\nclang-21.1.8\nnodejs-22.20.0\ncargo-1.90.0\nopenjdk-21.0.4' \
  "$(printf '%s\n' direnv-2.37.1 dotnet-stage0-vmr-8.0.31 llvm-20.1.8 clang-21.1.8 nodejs-22.20.0 cargo-edit-0.13.0 cargo-1.90.0 openjdk-21.0.4 pre-commit-4.6.2 | heavy_builds)"
assert_eq "no heavy builds prints nothing" "" "$(printf '%s\n' direnv-2.37.1 pre-commit-4.6.2 | heavy_builds)"

# ---------------------------------------------------------------------------
echo "is_transient_nix_error"
# ---------------------------------------------------------------------------
printf 'error:\n       … while calling derivationStrict\n       error: polling file descriptor: Invalid argument\n' > "$tmp/log1.txt"
printf 'error: builder for /nix/store/x-foo.drv failed with exit code 1\n' > "$tmp/log2.txt"
assert_true  is_transient_nix_error "$tmp/log1.txt"
assert_false is_transient_nix_error "$tmp/log2.txt"
assert_false is_transient_nix_error /dev/null

# ---------------------------------------------------------------------------
echo "version_lt"
# ---------------------------------------------------------------------------
assert_true  version_lt 3.16.0 3.22.0
assert_true  version_lt 3.9.9 3.22.0
assert_false version_lt 3.22.5 3.22.0
assert_false version_lt 3.22.0 3.22.0
assert_true  version_lt 2.99.0 3.0.0

# ---------------------------------------------------------------------------
echo "parse_determinate_versions"
# ---------------------------------------------------------------------------
cat > "$tmp/dn1.txt" <<'TXT'
Determinate Nixd daemon version: 3.16.0
Determinate Nixd client version: 3.16.0
Latest version: 3.22.5

A new version of Determinate Nix is available. Please update Determinate Nix using the command line:

    sudo determinate-nixd upgrade
TXT
assert_eq "outdated: prints daemon and latest" "3.16.0 3.22.5" "$(parse_determinate_versions "$tmp/dn1.txt")"
printf 'Determinate Nixd daemon version: 3.22.5\nDeterminate Nixd client version: 3.22.5\n' > "$tmp/dn2.txt"
assert_eq "current: latest falls back to daemon version" "3.22.5 3.22.5" "$(parse_determinate_versions "$tmp/dn2.txt")"

# ---------------------------------------------------------------------------
echo "brew_tail_matches"
# ---------------------------------------------------------------------------
# Cut down from Homebrew's bin/brew (7.0.x) and nix-homebrew's brew.tail.sh.
cat > "$tmp/bin-brew-7" <<'TXT'
#!/bin/bash
HOMEBREW_PREFIX="$(cd "$(dirname "$0")/.." && pwd)"
HOMEBREW_LIBRARY="${HOMEBREW_REPOSITORY}/Library"

PATH="/usr/bin:/bin:/usr/sbin:/sbin"
export_homebrew_env_file "/etc/homebrew/brew.env"
exec "${HOMEBREW_LIBRARY}/Homebrew/brew.sh" "$@"
TXT
# 6.0.x still exported HOMEBREW_ORIGINAL_BREW_FILE, which 7.0 dropped.
cat > "$tmp/bin-brew-6" <<'TXT'
#!/bin/bash
HOMEBREW_LIBRARY="${HOMEBREW_REPOSITORY}/Library"

PATH="/usr/bin:/bin:/usr/sbin:/sbin"
export HOMEBREW_ORIGINAL_BREW_FILE="$0"
export_homebrew_env_file "/etc/homebrew/brew.env"
exec "${HOMEBREW_LIBRARY}/Homebrew/brew.sh" "$@"
TXT
cat > "$tmp/brew.tail.sh" <<'TXT'
# -----
# The following is copied from upstream bin/brew
# Copyright (c) 2009-present, Homebrew contributors
# -----

# nix-homebrew:
# Run scripts/update-brew-tail.sh to update this

PATH="@runtimePath@:/usr/bin:/bin:/usr/sbin:/sbin"
export_homebrew_env_file "/etc/homebrew/brew.env"
exec "${HOMEBREW_LIBRARY}/Homebrew/brew.sh" "$@"
TXT
assert_true  brew_tail_matches "$tmp/bin-brew-7" "$tmp/brew.tail.sh"
assert_false brew_tail_matches "$tmp/bin-brew-6" "$tmp/brew.tail.sh"
assert_false brew_tail_matches "$tmp/no-such-bin-brew" "$tmp/brew.tail.sh"
sed 's|^# The following is copied.*|# Copied from bin/brew|' "$tmp/brew.tail.sh" > "$tmp/brew.tail-new-header.sh"
assert_true  brew_tail_matches "$tmp/bin-brew-7" "$tmp/brew.tail-new-header.sh"

# ---------------------------------------------------------------------------
echo "outdated_names / name_list / brew_dsl_errors"
# ---------------------------------------------------------------------------
cat > "$tmp/outdated.json" <<'JSON'
{"formulae":[{"name":"jq","installed_versions":["1.8.0"],"current_version":"1.8.1","pinned":false,"pinned_version":null},
             {"name":"harfbuzz","installed_versions":["14.5.1"],"current_version":"14.6.0","pinned":false,"pinned_version":null},
             {"name":"terraform","installed_versions":["1.5.7"],"current_version":"1.14.0","pinned":true,"pinned_version":"1.5.7"}],
 "casks":[{"name":"slack","installed_versions":["4.52.171"],"current_version":"4.52.182","pinned":false,"pinned_version":null}]}
JSON
assert_eq "the formulae brew upgrade acts on, sorted; pinned ones left out" \
  $'harfbuzz\njq' "$(outdated_names "$tmp/outdated.json" formulae)"
assert_eq "the casks" "slack" "$(outdated_names "$tmp/outdated.json" casks)"
assert_eq "not JSON: nothing" "" "$(echo 'Error: oops' > "$tmp/not.json"; outdated_names "$tmp/not.json" casks)"

assert_eq "short list in full" "a, b, c" "$(printf 'a\nb\nc\n' | name_list 8)"
assert_eq "long list capped" "a, b and 3 more" "$(printf 'a\nb\nc\nd\ne\n' | name_list 2)"
assert_eq "one package" "1 package" "$(packages 1)"
assert_eq "more packages" "61 packages" "$(packages 61)"

cat > "$tmp/brew-upgrade.log" <<'TXT'
==> Upgrading 2 outdated packages:
Error: homebrew/core/zlib-ng-compat: undefined method 'new' for an instance of Symbol
Error: Download failed on Cask 'microsoft-outlook' with message: Download failed: https://go.microsoft.com/fwlink/?linkid=525137
Error: Cask 'gcloud-cli' is unreadable: unknown keyword: :network_access
Error: homebrew/core/zlib-ng-compat: undefined method 'new' for an instance of Symbol
TXT
assert_eq "Ruby rejecting newer DSL (2026-10-21, 2026-08-13) is told apart from a failed download" \
  "Error: homebrew/core/zlib-ng-compat: undefined method 'new' for an instance of Symbol"$'\n'"Error: Cask 'gcloud-cli' is unreadable: unknown keyword: :network_access" \
  "$(brew_dsl_errors "$tmp/brew-upgrade.log")"
assert_eq "a log with only a failed download: none" "" \
  "$(grep 'Download failed' "$tmp/brew-upgrade.log" > "$tmp/download.log"; brew_dsl_errors "$tmp/download.log")"

# ---------------------------------------------------------------------------
echo "unavailable_package"
# ---------------------------------------------------------------------------
# shellcheck disable=SC2016  # the backticks are brew's own text
printf '%s\n' 'Warning: Calling HOMEBREW_NO_REQUIRE_TAP_TRUST is deprecated! Use `brew trust`.' \
  'Error: No available formula with the name "azure-cli". Did you mean azure-dev or vue-cli?' > "$tmp/unavail-formula.err"
printf '%s\n' "Error: Cask 'ledger-wallet' is unavailable: No Cask with this name exists." > "$tmp/unavail-cask.err"
printf '%s\n' "Error: homebrew/core/ansible: undefined method 'manifest_sha256' for an instance of BottleSpecification" > "$tmp/unavail-dsl.err"
assert_eq "a formula the taps do not have" "azure-cli" "$(unavailable_package "$tmp/unavail-formula.err")"
assert_eq "a cask the taps do not have" "ledger-wallet" "$(unavailable_package "$tmp/unavail-cask.err")"
assert_eq "a definition brew cannot parse is not one" "" "$(unavailable_package "$tmp/unavail-dsl.err")"
assert_eq "no such log: nothing" "" "$(unavailable_package "$tmp/no-such.err")"

# ---------------------------------------------------------------------------
echo "tags_newer_than / brew_src_tag / set_brew_src_tag"
# ---------------------------------------------------------------------------
assert_eq "tags after the pin, newest first, numerically (7.0.100 is after 7.0.18); the pin itself, older ones and non-releases are dropped" \
  $'8.0.0\n7.1.0\n7.0.100\n7.0.18\n7.0.13' \
  "$(printf '%s\n' 4.5.0 7.0.9 7.0.18 7.0.12 7.0.13 7.1.0 7.0.100 8.0.0 7.0.18-dev 7.0.19rc1 latest | tags_newer_than 7.0.12)"
assert_eq "nothing newer: nothing" "" "$(printf '%s\n' 7.0.11 7.0.12 | tags_newer_than 7.0.12)"
assert_eq "no tags at all: nothing" "" "$(printf '' | tags_newer_than 7.0.12)"

cat > "$tmp/tagged.lock" <<'JSON'
{"nodes":{"brew-src":{"original":{"type":"github","owner":"Homebrew","repo":"brew","ref":"7.0.12"}}}}
JSON
cat > "$tmp/revpinned.lock" <<'JSON'
{"nodes":{"brew-src":{"original":{"type":"github","owner":"Homebrew","repo":"brew","rev":"8f10429b56be28a25032b87463fffc95e556b5bc"}}}}
JSON
cat > "$tmp/branchpinned.lock" <<'JSON'
{"nodes":{"brew-src":{"original":{"type":"github","owner":"Homebrew","repo":"brew","ref":"master"}}}}
JSON
assert_eq "the release brew-src is pinned to" "7.0.12" "$(brew_src_tag "$tmp/tagged.lock")"
assert_eq "pinned to a revision: no tag" "" "$(brew_src_tag "$tmp/revpinned.lock")"
assert_eq "pinned to a branch: no tag" "" "$(brew_src_tag "$tmp/branchpinned.lock")"
assert_eq "no brew-src at all: no tag" "" "$(brew_src_tag "$tmp/old.lock")"

# The comment above the url names old releases too; only the url line may change.
cat > "$tmp/flake-brew.nix" <<'NIX'
{
  inputs = {
    nix-homebrew = {
      url = "github:zhaofengli/nix-homebrew";
      inputs.brew-src.follows = "brew-src";
    };

    # 7.0.10 -> 7.0.12 (see url = "github:Homebrew/brew/7.0.12" below)
    brew-src = {
      url = "github:Homebrew/brew/7.0.12";
      flake = false;
    };
  };
}
NIX
cp "$tmp/flake-brew.nix" "$tmp/flake-brew-new.nix"
assert_true set_brew_src_tag "$tmp/flake-brew-new.nix" 7.0.18
assert_eq "only the brew-src url line changes" \
  '<       url = "github:Homebrew/brew/7.0.12";'$'\n''>       url = "github:Homebrew/brew/7.0.18";' \
  "$(diff "$tmp/flake-brew.nix" "$tmp/flake-brew-new.nix" | grep '^[<>]')"
assert_false set_brew_src_tag "$tmp/flake-brew-new.nix" 7.0.19-rc1
assert_false set_brew_src_tag "$tmp/flake-brew-new.nix" 'x|y'
assert_contains "a tag that is not X.Y.Z changes nothing" 'url = "github:Homebrew/brew/7.0.18";' "$(cat "$tmp/flake-brew-new.nix")"
echo '{ inputs = { }; }' > "$tmp/flake-none.nix"
cp "$tmp/flake-none.nix" "$tmp/flake-none-copy.nix"
assert_false set_brew_src_tag "$tmp/flake-none-copy.nix" 7.0.18
assert_true cmp "$tmp/flake-none.nix" "$tmp/flake-none-copy.nix"
{ cat "$tmp/flake-brew.nix"; echo '      url = "github:Homebrew/brew/7.0.9";'; } > "$tmp/flake-two.nix"
cp "$tmp/flake-two.nix" "$tmp/flake-two-copy.nix"
assert_false set_brew_src_tag "$tmp/flake-two-copy.nix" 7.0.18
assert_true cmp "$tmp/flake-two.nix" "$tmp/flake-two-copy.nix"
# What cmd_update will edit in production: the real flake.nix has exactly one such line.
cp "$here/../flake.nix" "$tmp/flake-real.nix"
real_tag="$(sed -n 's|^[[:space:]]*url = "github:Homebrew/brew/\([^"]*\)";.*|\1|p' "$here/../flake.nix")"
assert_true set_brew_src_tag "$tmp/flake-real.nix" "$real_tag"
assert_true cmp "$here/../flake.nix" "$tmp/flake-real.nix"
assert_true set_brew_src_tag "$tmp/flake-real.nix" 99.0.0
assert_eq "the real flake.nix: bumping touches one line" 1 "$(diff "$here/../flake.nix" "$tmp/flake-real.nix" | grep -c '^>')"

# ---------------------------------------------------------------------------
# Stubs for the external commands the orchestration helpers drive. Each stub
# appends what it was asked to do to $CALLS, so a test can check exactly which
# commands ran, in what order, and whether they went through sudo. The point
# of most of these tests: one approval per run. Every sudo call must happen
# directly in macsetup's own terminal session (inside `script` or under
# activation it runs in a new session and asks again), and nothing that needs
# that approval may run after `brew` starts (brew revokes it).
# ---------------------------------------------------------------------------
stubs="$tmp/stubs"
mkdir -p "$stubs"
orig_path="$PATH"
export CALLS="$tmp/calls.log"

cat > "$stubs/sudo" <<'STUB'
#!/bin/bash
echo "sudo $*" >> "$CALLS"
case "$1" in -v|-k|-n) exit 0 ;; esac
exec "$@"
STUB

cat > "$stubs/script" <<'STUB'
#!/bin/bash
# script -q -t 0 LOG CMD...
echo "script $*" >> "$CALLS"
shift 3
log="$1"
shift
"$@" > "$log" 2>&1
STUB

# Like the real one, `upgrade` returns before launchd restarts the daemon: the
# new version only shows up DN_RESTART_POLLS `version` calls later.
cat > "$stubs/determinate-nixd" <<'STUB'
#!/bin/bash
case "$1" in
  version)
    if [ -f "$DN_VERSION_FILE.pending" ]; then
      left="$(cat "$DN_VERSION_FILE.countdown")"
      if [ "$left" -le 0 ]; then
        mv "$DN_VERSION_FILE.pending" "$DN_VERSION_FILE"
        rm -f "$DN_VERSION_FILE.countdown"
        echo "daemon restarted" >> "$CALLS"
      else
        echo $((left - 1)) > "$DN_VERSION_FILE.countdown"
      fi
    fi
    cat "$DN_VERSION_FILE"
    ;;
  upgrade)
    echo "determinate-nixd upgrade" >> "$CALLS"
    [ -z "${DN_UPGRADE_FAIL:-}" ] || exit 1
    printf 'Determinate Nixd daemon version: %s\nDeterminate Nixd client version: %s\n' \
      "$DN_LATEST" "$DN_LATEST" > "$DN_VERSION_FILE.pending"
    echo "${DN_RESTART_POLLS:-0}" > "$DN_VERSION_FILE.countdown"
    ;;
esac
STUB

# `nix flake prefetch --json github:OWNER/REPO/REV` answers with the store path
# $PREFETCH_ROOT/REPO (or $PREFETCH_ROOT/REPO@REV, when that exists) when
# PREFETCH_ROOT is set. `nix flake update` replaces ./flake.lock with
# $NIX_UPDATE_LOCK when that is set; `nix flake update brew-src` instead
# points the lock's brew-src at the release flake.nix names. `nix build --out-link
# LINK` points LINK at $NIX_BUILD_RESULT (the built system) when that is set.
cat > "$stubs/nix" <<'STUB'
#!/bin/bash
echo "nix $*" >> "$CALLS"
if [ "${1:-} ${2:-} ${3:-}" = "flake prefetch --json" ] && [ -n "${PREFETCH_ROOT:-}" ]; then
  repo="${4#github:*/}"
  dir="$PREFETCH_ROOT/${repo%%/*}"
  [ ! -d "$PREFETCH_ROOT/${repo/\//@}" ] || dir="$PREFETCH_ROOT/${repo/\//@}"
  printf '{"storePath":"%s"}\n' "$dir"
fi
relock_brew_src=false
for arg in "$@"; do [ "$arg" != brew-src ] || relock_brew_src=true; done
if [ "${1:-} ${2:-}" = "flake update" ] && [ "$relock_brew_src" = true ]; then
  # `nix flake update brew-src`: the lock follows the url in flake.nix.
  tag="$(sed -n 's|^[[:space:]]*url = "github:Homebrew/brew/\([^"]*\)";.*|\1|p' flake.nix)"
  jq --arg t "$tag" '.nodes."brew-src".original.ref = $t' flake.lock > flake.lock.new
  mv flake.lock.new flake.lock
elif [ "${1:-} ${2:-}" = "flake update" ] && [ -n "${NIX_UPDATE_LOCK:-}" ]; then
  cp "$NIX_UPDATE_LOCK" flake.lock
fi
# NIX_BUILD_FAIL_TAG: building fails while flake.nix pins brew-src to that release.
if [ "${1:-}" = build ] && [ -n "${NIX_BUILD_FAIL_TAG:-}" ] && grep -q "Homebrew/brew/$NIX_BUILD_FAIL_TAG\"" flake.nix 2>/dev/null; then
  echo "error: builder for brew-patched failed" >&2
  exit 1
fi
prev=""
for arg in "$@"; do
  if [ "$prev" = --out-link ] && [ -n "${NIX_BUILD_RESULT:-}" ]; then
    ln -sfn "$NIX_BUILD_RESULT" "$arg"
  fi
  prev="$arg"
done
STUB

cat > "$stubs/nix-env" <<'STUB'
#!/bin/bash
echo "nix-env $*" >> "$CALLS"
STUB

cat > "$stubs/nix-collect-garbage" <<'STUB'
#!/bin/bash
echo "nix-collect-garbage $*" >> "$CALLS"
STUB

# mas outdated prints $MAS_OUTDATED; everything else is logged.
cat > "$stubs/mas" <<'STUB'
#!/bin/bash
case "$1" in
  outdated) [ -z "${MAS_OUTDATED:-}" ] || echo "$MAS_OUTDATED" ;;
  *) echo "mas $*" >> "$CALLS" ;;
esac
STUB

cat > "$stubs/darwin-rebuild" <<'STUB'
#!/bin/bash
echo "darwin-rebuild $*" >> "$CALLS"
if [ -n "${DR_FAIL_FIRST:-}" ] && [ ! -e "$DR_FAIL_FIRST" ]; then
  : > "$DR_FAIL_FIRST"
  printf 'error:\n       … while calling the '"'"'derivationStrict'"'"' builtin\n       error: polling file descriptor: Invalid argument\n'
  exit 1
fi
STUB

# `brew outdated --json=v2` prints $BREW_STATE: what is outdated right now.
# `brew upgrade --formulae` / `--casks` upgrades every unpinned package of
# that kind in it, unless BREW_FAIL names the kind. Failing formulae fail the
# way 2026-10-21 did (brew older than the taps: it dies before upgrading
# anything); failing casks the way a broken download does (only that cask is
# left behind).
cat > "$stubs/brew" <<'STUB'
#!/bin/bash
echo "brew $*" >> "$CALLS"
case "$1" in
  outdated)
    if [ -n "${BREW_OUTDATED_FAIL:-}" ]; then
      echo "config.rb:36:in 'fetch': key not found: \"HOMEBREW_ORIGINAL_BREW_FILE\" (KeyError)" >&2
      exit 1
    fi
    cat "$BREW_STATE"
    ;;
  upgrade)
    [ "${HOMEBREW_NO_ASK:-}" = 1 ] || echo "brew stops at: Do you want to proceed with the upgrade? [y/n]" >> "$CALLS"
    kind="${2#--}"
    case " ${BREW_FAIL:-} " in
      *" $kind "*)
        if [ "$kind" = formulae ]; then
          echo "Error: homebrew/core/zlib-ng-compat: undefined method 'new' for an instance of Symbol" >&2
        else
          echo "==> Upgrading microsoft-outlook"
          echo "Error: Download failed on Cask 'microsoft-outlook' with message: Download failed: https://go.microsoft.com/fwlink/?linkid=525137" >&2
          jq '.casks |= map(select(.name == "microsoft-outlook"))' "$BREW_STATE" > "$BREW_STATE.new"
          mv "$BREW_STATE.new" "$BREW_STATE"
        fi
        exit 1
        ;;
    esac
    jq --arg kind "$kind" '.[$kind] |= map(select(.pinned))' "$BREW_STATE" > "$BREW_STATE.new"
    mv "$BREW_STATE.new" "$BREW_STATE"
    ;;
esac
STUB

chmod +x "$stubs"/*

# in_stubs CMD... -- run CMD in a subshell with the stubs first on PATH (or
# $STUB_PATH instead), an empty call log and errexit on, as in macsetup itself.
# stdout -> $tmp/out, stderr -> $tmp/err; prints CMD's exit status.
in_stubs() {
  : > "$CALLS"
  set +e
  ( set -e; PATH="${STUB_PATH:-$stubs:$PATH}"; "$@" ) >"$tmp/out" 2>"$tmp/err"
  local rc=$?
  set -e
  echo "$rc"
}

# dn_version DAEMON [LATEST] -- write a `determinate-nixd version` fixture.
export DN_VERSION_FILE="$tmp/dn-version.txt" DN_LATEST=3.23.0
dn_version() {
  {
    printf 'Determinate Nixd daemon version: %s\nDeterminate Nixd client version: %s\n' "$1" "$1"
    if [ -n "${2:-}" ]; then
      printf 'Latest version: %s\n\nA new version of Determinate Nix is available. Please update Determinate Nix using the command line:\n\n    sudo determinate-nixd upgrade\n' "$2"
    fi
    printf '\nThe following features are enabled:\n\n * lazy-trees\n'
  } > "$DN_VERSION_FILE"
}

# ---------------------------------------------------------------------------
echo "upgrade_determinate_nix"
# ---------------------------------------------------------------------------
# shellcheck disable=SC2034  # read by wait_for_determinate_nix, sourced from ./macsetup
NIX_DAEMON_POLL_SECONDS=0

dn_version 3.16.0 3.23.0
rc="$(in_stubs upgrade_determinate_nix)"
assert_eq "behind: upgrades once through sudo, then waits for the new daemon to answer" \
  $'sudo determinate-nixd upgrade\ndeterminate-nixd upgrade\ndaemon restarted\nnix store info' "$(cat "$CALLS")"
assert_eq "behind: succeeds" 0 "$rc"

# 2026-10-05: the daemon came back 21 s after `upgrade` returned, and the
# `nix flake update` that had already started died with it.
dn_version 3.16.0 3.23.0
export DN_RESTART_POLLS=3
rc="$(in_stubs upgrade_determinate_nix)"
unset DN_RESTART_POLLS
assert_eq "slow daemon restart: keeps polling, only talks to the store once the new daemon is up" \
  $'sudo determinate-nixd upgrade\ndeterminate-nixd upgrade\ndaemon restarted\nnix store info' "$(cat "$CALLS")"
assert_eq "slow daemon restart: succeeds" 0 "$rc"

dn_version 3.16.0 3.23.0
export DN_RESTART_POLLS=1000
# shellcheck disable=SC2034
NIX_DAEMON_WAIT_TRIES=3
rc="$(in_stubs upgrade_determinate_nix)"
# shellcheck disable=SC2034
NIX_DAEMON_WAIT_TRIES=90
unset DN_RESTART_POLLS
rm -f "$DN_VERSION_FILE.pending" "$DN_VERSION_FILE.countdown"
assert_eq "daemon never comes back: gives up instead of hanging, and does not fail the update" 0 "$rc"
assert_contains "daemon never comes back: says so" "WARNING" "$(cat "$tmp/err")"

dn_version 3.23.0
rc="$(in_stubs upgrade_determinate_nix)"
assert_eq "current: no upgrade and no sudo" "" "$(cat "$CALLS")"
assert_eq "current: succeeds" 0 "$rc"

dn_version 3.16.0 3.23.0
export DN_UPGRADE_FAIL=1
rc="$(in_stubs upgrade_determinate_nix)"
unset DN_UPGRADE_FAIL
assert_eq "failed upgrade (offline, server trouble) does not stop the update" 0 "$rc"
assert_contains "failed upgrade is reported" "WARNING" "$(cat "$tmp/err")"

mkdir -p "$tmp/stubs-no-dn"
cp "$stubs/sudo" "$tmp/stubs-no-dn/"
STUB_PATH="$tmp/stubs-no-dn:/usr/bin:/bin:/usr/sbin:/sbin"
rc="$(in_stubs upgrade_determinate_nix)"
unset STUB_PATH
assert_eq "no determinate-nixd (plain Nix install): nothing to do" "" "$(cat "$CALLS")"
assert_eq "no determinate-nixd: succeeds" 0 "$rc"

# ---------------------------------------------------------------------------
echo "sudo_start / sudo_stop"
# ---------------------------------------------------------------------------
sudo_cycle() {
  sudo_start
  local pid="$SUDO_KEEPALIVE_PID"
  sudo_stop
  if kill -0 "$pid" 2>/dev/null; then echo "keep-alive running"; else echo "keep-alive stopped"; fi
}
rc="$(in_stubs sudo_cycle)"
assert_eq "asks once up front, revokes the approval on stop" $'sudo -v\nsudo -k' "$(cat "$CALLS")"
assert_eq "keep-alive loop is gone after stop" "keep-alive stopped" "$(tail -n1 "$tmp/out")"
assert_eq "cycle succeeds" 0 "$rc"

# Homebrew may ask for its own approval after macsetup's is revoked; the
# EXIT trap runs sudo_stop again and must revoke that one too.
sudo_stop_twice() { sudo_start; sudo_stop; sudo_stop; }
rc="$(in_stubs sudo_stop_twice)"
assert_eq "a later stop (the EXIT trap) revokes again" $'sudo -v\nsudo -k\nsudo -k' "$(cat "$CALLS")"

rc="$(in_stubs sudo_stop)"
assert_eq "never started (doctor, list, ...): leaves the user's own approval alone" "" "$(cat "$CALLS")"

# ---------------------------------------------------------------------------
echo "run_logged sudo-tty"
# ---------------------------------------------------------------------------
rc="$(in_stubs run_logged sudo-tty "$tmp/switch.log" darwin-rebuild switch --flake ".#test")"
assert_eq "sudo is outermost, so it runs in this session and reuses the approval" \
  "sudo script -q -t 0 $tmp/switch.log darwin-rebuild switch --flake .#test" "$(head -n1 "$CALLS")"
assert_eq "command runs and succeeds" $'darwin-rebuild switch --flake .#test\n0' \
  "$(grep '^darwin-rebuild' "$CALLS")"$'\n'"$rc"

export DR_FAIL_FIRST="$tmp/dr-failed-once"
rc="$(in_stubs run_logged sudo-tty "$tmp/switch.log" darwin-rebuild switch --flake ".#test")"
unset DR_FAIL_FIRST
assert_eq "retries the transient daemon-socket error" 2 "$(grep -c '^darwin-rebuild' "$CALLS")"
assert_eq "succeeds on the retry" 0 "$rc"

# Activated-system fixture: the `brew bundle` line nix-darwin writes (copied
# from a real activate script), pointing at a fixture Brewfile and a mas dir.
masdir="$tmp/store/l7c8zj12kzc4fv3rkz2nzw0czkvlxksz-mas-7.0.0/bin"
mkdir -p "$tmp/system" "$masdir"
# Only activation's mas exists, as on the real machine (it is not on PATH).
mv "$stubs/mas" "$masdir/mas"
cat > "$tmp/Brewfile" <<'TXT'
# Taps
tap "homebrew/homebrew-core"
# Formulae
brew "jq"
# Casks
cask "ledger-wallet", trusted: true
cask "microsoft-outlook", trusted: true
# Mac App Store
mas "1Password for Safari", id: 1569813296
mas "Amphetamine", id: 937984704
TXT
write_activate() {
  cat > "$tmp/system/activate" <<TXT
# Homebrew Bundle
echo >&2 "Homebrew bundle..."
if [ -f "/opt/homebrew/bin/brew" ]; then
  PATH="/opt/homebrew/bin:$masdir:\$PATH" sudo --preserve-env=PATH --user=arash --set-home env brew bundle --file='$tmp/Brewfile' --no-upgrade --zap --force-cleanup
else
  echo -e "\e[1;31merror: Homebrew is not installed, skipping...\e[0m" >&2
fi
TXT
}
write_activate
# shellcheck disable=SC2034  # read by the sourced ./macsetup functions
CURRENT_SYSTEM="$tmp/system"
# shellcheck disable=SC2034
HOMEBREW_BIN="$stubs/brew"

# ---------------------------------------------------------------------------
echo "homebrew_upgrade"
# ---------------------------------------------------------------------------
# Two outdated formulae, two outdated casks, and a pinned formula that
# `brew upgrade` leaves alone.
export BREW_STATE="$tmp/brew-state.json"
outdated_state() { jq '.casks += [{"name":"microsoft-outlook","installed_versions":["16.101"],"current_version":"16.102","pinned":false,"pinned_version":null}]' "$tmp/outdated.json" > "$BREW_STATE"; }
upgrade_and_shortfall() { homebrew_upgrade; echo "shortfall: ${HOMEBREW_SHORTFALL:-none}"; }
# The kept logs land in the real per-user temp dir (macOS mktemp -t ignores TMPDIR).
remove_kept_logs() { rm -rf "$(sed -n 's/^WARNING: Homebrew logs: //p' "$tmp/err")"; }
# The brew-src pin the advice names, as in today's flake.lock.
mkdir -p "$tmp/brewrepo"
echo '{"nodes":{"brew-src":{"original":{"type":"github","owner":"Homebrew","repo":"brew","ref":"7.0.4"}}}}' \
  > "$tmp/brewrepo/flake.lock"
# shellcheck disable=SC2034  # read by the sourced ./macsetup functions
REPO_ROOT="$tmp/brewrepo"

outdated_state
rc="$(in_stubs upgrade_and_shortfall)"
assert_eq "formulae, then casks, one brew process each, counted before and after" \
  $'brew outdated --json=v2\nbrew upgrade --formulae\nbrew upgrade --casks\nbrew outdated --json=v2' "$(cat "$CALLS")"
assert_eq "never stops at brew's 'Do you want to proceed?' (nobody is there to answer)" \
  "" "$(grep 'stops at' "$CALLS" || true)"
assert_contains "says up front how much each process has to do, and which one may ask for sudo" \
  $'==> Upgrading Homebrew formulae (2 outdated)...\n==> Upgrading Homebrew casks (2 outdated; Homebrew asks for sudo itself if one needs root)...' \
  "$(grep '^==> Upgrading' "$tmp/out")"
assert_contains "says everything was upgraded (the pinned formula does not count)" \
  "Homebrew: upgraded 4 packages, nothing left outdated." "$(cat "$tmp/out")"
assert_eq "nothing left for the closing line" "shortfall: none" "$(tail -n1 "$tmp/out")"
assert_eq "succeeds" 0 "$rc"

# 2026-10-21: brew 7.0.4 could not load zlib-ng-compat from the new
# homebrew-core and died before upgrading anything -- apps included.
outdated_state
export BREW_FAIL=formulae
rc="$(in_stubs upgrade_and_shortfall)"
unset BREW_FAIL
assert_contains "the casks (apps) still upgrade after the formulae's brew dies" \
  $'brew upgrade --formulae\nbrew upgrade --casks' "$(cat "$CALLS")"
assert_contains "says plainly what was not upgraded" \
  "Homebrew upgraded 2 of 4 outdated packages. Not upgraded: harfbuzz, jq." "$(cat "$tmp/err")"
assert_contains "names the cause" \
  "Cause: Homebrew/brew/7.0.4 (brew-src in flake.nix) is older than the taps it reads:" "$(cat "$tmp/err")"
assert_contains "quotes brew's error" \
  "    Error: homebrew/core/zlib-ng-compat: undefined method 'new' for an instance of Symbol" "$(cat "$tmp/err")"
assert_contains "names the fix" \
  "Fix: pin brew-src to the latest Homebrew/brew release, then run: macsetup rebuild" "$(cat "$tmp/err")"
assert_eq "the closing line hears about it" \
  "shortfall: 2 of 4 outdated packages not upgraded" "$(tail -n1 "$tmp/out")"
assert_eq "does not fail the run (the system is already switched)" 0 "$rc"
remove_kept_logs

outdated_state
export BREW_FAIL=casks
rc="$(in_stubs upgrade_and_shortfall)"
unset BREW_FAIL
assert_contains "a failed download leaves only that cask behind" \
  "Homebrew upgraded 3 of 4 outdated packages. Not upgraded: microsoft-outlook." "$(cat "$tmp/err")"
assert_contains "and suggests a plain retry" "Retry with: brew upgrade" "$(cat "$tmp/err")"
assert_eq "no brew-src advice for a failed download" "" "$(grep 'brew-src' "$tmp/err" || true)"
assert_eq "does not fail the run" 0 "$rc"
remove_kept_logs

outdated_state
jq '.casks = []' "$BREW_STATE" > "$BREW_STATE.new" && mv "$BREW_STATE.new" "$BREW_STATE"
export BREW_FAIL=formulae
rc="$(in_stubs upgrade_and_shortfall)"
unset BREW_FAIL
assert_contains "nothing upgraded is said in so many words" \
  "Homebrew upgraded nothing: 2 packages still outdated." "$(cat "$tmp/err")"
assert_eq "no casks outdated: no casks process" "" "$(grep -e '--casks' "$CALLS" || true)"
assert_eq "the closing line hears about it" "shortfall: nothing was upgraded" "$(tail -n1 "$tmp/out")"
remove_kept_logs

echo '{"formulae":[],"casks":[]}' > "$BREW_STATE"
rc="$(in_stubs upgrade_and_shortfall)"
assert_eq "nothing outdated: brew upgrade is not run" "brew outdated --json=v2" "$(cat "$CALLS")"
assert_contains "and it says so" "Homebrew packages are all up to date." "$(cat "$tmp/out")"
assert_eq "nothing outdated: succeeds" 0 "$rc"

outdated_state
export BREW_OUTDATED_FAIL=1
rc="$(in_stubs upgrade_and_shortfall)"
unset BREW_OUTDATED_FAIL
assert_eq "brew outdated fails: upgrades both kinds anyway" \
  $'brew outdated --json=v2\nbrew upgrade --formulae\nbrew upgrade --casks' "$(cat "$CALLS")"
assert_contains "and says it could not count" "cannot tell what gets upgraded" "$(cat "$tmp/err")"
assert_eq "brew outdated fails: succeeds" 0 "$rc"

printf '#!/bin/sh\n# configuration without Homebrew\n' > "$tmp/system/activate"
rc="$(in_stubs homebrew_upgrade)"
write_activate
assert_eq "activation does not manage Homebrew: brew is not run" "" "$(cat "$CALLS")"
assert_eq "activation does not manage Homebrew: succeeds" 0 "$rc"

# ---------------------------------------------------------------------------
echo "closing line"
# ---------------------------------------------------------------------------
rc="$(in_stubs finished Update)"
assert_eq "clean run" "==> Update complete." "$(cat "$tmp/out")"
# shellcheck disable=SC2034  # read by the sourced ./macsetup functions
HOMEBREW_SHORTFALL="2 of 4 outdated packages not upgraded"
rc="$(in_stubs finished Update)"
HOMEBREW_SHORTFALL=""
assert_eq "a partial Homebrew upgrade does not read as a clean one" \
  "WARNING: Update complete, except Homebrew: 2 of 4 outdated packages not upgraded (details above)." \
  "$(cat "$tmp/err")"

# ---------------------------------------------------------------------------
echo "unquarantine_kotlin_lsp"
# Real files and the real xattr, in a throwaway Homebrew prefix.
real_brew_bin="$HOMEBREW_BIN"
HOMEBREW_BIN="$tmp/qprefix/bin/brew"
assert_eq "kotlin-lsp not installed: nothing to do" 0 "$(in_stubs unquarantine_kotlin_lsp)"
assert_eq "kotlin-lsp not installed: silent" "" "$(cat "$tmp/err")"
mkdir -p "$tmp/qprefix/Caskroom/kotlin-lsp/1.0/bin" "$tmp/qprefix/Caskroom/other"
for f in kotlin-lsp/1.0/bin/intellij-server other/app; do
  : > "$tmp/qprefix/Caskroom/$f"
  xattr -w com.apple.quarantine "0181;0;;" "$tmp/qprefix/Caskroom/$f"
done
assert_eq "succeeds" 0 "$(in_stubs unquarantine_kotlin_lsp)"
assert_false xattr -p com.apple.quarantine "$tmp/qprefix/Caskroom/kotlin-lsp/1.0/bin/intellij-server"
assert_true xattr -p com.apple.quarantine "$tmp/qprefix/Caskroom/other/app"
assert_contains "runs after the Homebrew upgrades, which set the flag again" \
  $'homebrew_upgrade;\n    unquarantine_kotlin_lsp' "$(declare -f finish_switch)"
HOMEBREW_BIN="$real_brew_bin"

# ---------------------------------------------------------------------------
echo "appstore_upgrade"
# ---------------------------------------------------------------------------
export MAS_OUTDATED="937984704  Amphetamine  (5.3.2 -> 5.3.3)"
rc="$(in_stubs appstore_upgrade)"
assert_eq "updates the Brewfile's App Store apps with activation's mas, directly (mas reuses the approval)" \
  "mas update 1569813296 937984704" "$(cat "$CALLS")"
assert_eq "succeeds" 0 "$rc"
unset MAS_OUTDATED

rc="$(in_stubs appstore_upgrade)"
assert_eq "nothing outdated: mas update is not run" "" "$(cat "$CALLS")"
assert_eq "nothing outdated: succeeds" 0 "$rc"

# ---------------------------------------------------------------------------
echo "check_brew_src_pin"
# ---------------------------------------------------------------------------
# flake.nix pins brew 7.0.10 while nix-homebrew's own lock still says 7.0.4.
export PREFETCH_ROOT="$tmp/prefetch"
mkdir -p "$tmp/pinrepo" "$PREFETCH_ROOT/brew/bin" "$PREFETCH_ROOT/nix-homebrew/modules"
cat > "$tmp/pinrepo/flake.lock" <<'JSON'
{"nodes":{"brew-src":{"locked":{"type":"github","owner":"Homebrew","repo":"brew","rev":"8f10429b56be28a25032b87463fffc95e556b5bc"},
                      "original":{"type":"github","owner":"Homebrew","repo":"brew","ref":"7.0.10"}},
          "nix-homebrew":{"locked":{"type":"github","owner":"zhaofengli","repo":"nix-homebrew","rev":"c11cccfdd36dd69b5323d70d354b2853379c2426"}}}}
JSON
cat > "$PREFETCH_ROOT/nix-homebrew/flake.lock" <<'JSON'
{"nodes":{"brew-src":{"original":{"type":"github","owner":"Homebrew","repo":"brew","ref":"7.0.4"}}}}
JSON
cp "$tmp/brew.tail.sh" "$PREFETCH_ROOT/nix-homebrew/modules/brew.tail.sh"
# shellcheck disable=SC2034  # read by the sourced ./macsetup functions
REPO_ROOT="$tmp/pinrepo"

cp "$tmp/bin-brew-7" "$PREFETCH_ROOT/brew/bin/brew"
rc="$(in_stubs check_brew_src_pin)"
assert_eq "newer tag than nix-homebrew's pin, same bin/brew tail: passes" 0 "$rc"
assert_contains "names both releases" \
  "brew-src Homebrew/brew/7.0.10 matches the bin/brew tail nix-homebrew vendors (from Homebrew/brew/7.0.4)" \
  "$(cat "$tmp/out")"

cp "$tmp/bin-brew-6" "$PREFETCH_ROOT/brew/bin/brew"
rc="$(in_stubs check_brew_src_pin)"
assert_eq "different bin/brew tail (the 2026-09-22 KeyError): fails" 1 "$rc"
assert_contains "names the release to pin instead" "pin brew-src to Homebrew/brew/7.0.4" "$(cat "$tmp/err")"

rm -rf "$PREFETCH_ROOT/brew"
rc="$(in_stubs check_brew_src_pin)"
assert_eq "brew-src cannot be fetched (offline): skips instead of blocking" 0 "$rc"
unset PREFETCH_ROOT

# ---------------------------------------------------------------------------
echo "brew_release_tags / newer_brew_release"
# ---------------------------------------------------------------------------
# git ls-remote, with this user's git config out of it (it rewrites
# https://github.com/ to ssh, which asks the SSH agent for a public read).
mkdir -p "$tmp/gitstub"
cat > "$tmp/gitstub/git" <<'STUB'
#!/bin/bash
echo "git $* [config=${GIT_CONFIG_GLOBAL:-} prompt=${GIT_TERMINAL_PROMPT:-}]" >> "$CALLS"
[ -z "${LS_REMOTE_FAIL:-}" ] || exit 128
for t in ${LS_REMOTE_TAGS:-7.0.12 7.0.18 7.0.18-dev 4.5.0 latest}; do printf 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\trefs/tags/%s\n' "$t"; done
STUB
chmod +x "$tmp/gitstub/git"
export STUB_PATH="$tmp/gitstub:$stubs:$orig_path"
rc="$(in_stubs brew_release_tags)"
assert_eq "only X.Y.Z release tags" $'7.0.12\n7.0.18\n4.5.0' "$(cat "$tmp/out")"
assert_contains "asked of Homebrew/brew, tags only" "git ls-remote --tags --refs https://github.com/Homebrew/brew" "$(cat "$CALLS")"
assert_contains "without the user's git config (no ssh rewrite) and without prompting" "[config=/dev/null prompt=0]" "$(cat "$CALLS")"
export LS_REMOTE_FAIL=1
rc="$(in_stubs brew_release_tags)"
unset LS_REMOTE_FAIL STUB_PATH
assert_eq "offline: no tags, and no failure" "0:" "$rc:$(cat "$tmp/out")"

# nix-homebrew vendors the 7.0.x tail; 7.1.0 is a release with a different one.
export PREFETCH_ROOT="$tmp/prefetch2"
mkdir -p "$PREFETCH_ROOT/nix-homebrew/modules" "$PREFETCH_ROOT/brew@7.0.11/bin" "$PREFETCH_ROOT/brew@7.0.13/bin" \
  "$PREFETCH_ROOT/brew@7.0.18/bin" "$PREFETCH_ROOT/brew@7.1.0/bin" "$tmp/tagsrepo"
cp "$tmp/brew.tail.sh" "$PREFETCH_ROOT/nix-homebrew/modules/brew.tail.sh"
cp "$tmp/bin-brew-7" "$PREFETCH_ROOT/brew@7.0.11/bin/brew"
cp "$tmp/bin-brew-7" "$PREFETCH_ROOT/brew@7.0.13/bin/brew"
cp "$tmp/bin-brew-7" "$PREFETCH_ROOT/brew@7.0.18/bin/brew"
cp "$tmp/bin-brew-6" "$PREFETCH_ROOT/brew@7.1.0/bin/brew"
cat > "$tmp/tagsrepo/flake.lock" <<'JSON'
{"nodes":{"nix-homebrew":{"locked":{"type":"github","owner":"zhaofengli","repo":"nix-homebrew","rev":"52bc87da3f30c2261a6d1cfef3c892097b53daeb"}}}}
JSON
saved_repo_root="$REPO_ROOT"
# shellcheck disable=SC2034  # read by the sourced ./macsetup functions
REPO_ROOT="$tmp/tagsrepo"
export STUB_PATH="$tmp/gitstub:$stubs:$orig_path"
release_tags() { export LS_REMOTE_TAGS="$*"; }

release_tags 7.0.10 7.0.11 7.0.13 7.0.18 4.5.0
rc="$(in_stubs newer_brew_release 7.0.12)"
assert_eq "the newest release after the pin with nix-homebrew's bin/brew tail" "0:7.0.18" "$rc:$(cat "$tmp/out")"
assert_eq "the first one checked is the one taken (newest first)" 1 "$(grep -c '^nix flake prefetch --json github:Homebrew/brew/' "$CALLS")"

release_tags 7.0.11 7.0.13 7.1.0 4.5.0
rc="$(in_stubs newer_brew_release 7.0.12)"
assert_eq "a newer release with a different bin/brew tail is skipped for the next one" "0:7.0.13" "$rc:$(cat "$tmp/out")"
assert_eq "...after looking at both" 2 "$(grep -c '^nix flake prefetch --json github:Homebrew/brew/' "$CALLS")"

# shellcheck disable=SC2034  # read by the sourced ./macsetup functions
BREW_BUMP_CANDIDATES=1
rc="$(in_stubs newer_brew_release 7.0.12)"
# shellcheck disable=SC2034
BREW_BUMP_CANDIDATES=6
assert_eq "only BREW_BUMP_CANDIDATES releases are looked at" "1:" "$rc:$(cat "$tmp/out")"

release_tags 7.0.11 7.0.12
rc="$(in_stubs newer_brew_release 7.0.12)"
assert_eq "nothing newer than the pin: none" "1:" "$rc:$(cat "$tmp/out")"

release_tags 7.0.19 7.0.13
rc="$(in_stubs newer_brew_release 7.0.12)"
assert_eq "a release that cannot be fetched is passed over" "0:7.0.13" "$rc:$(cat "$tmp/out")"

export LS_REMOTE_FAIL=1
rc="$(in_stubs newer_brew_release 7.0.12)"
unset LS_REMOTE_FAIL
assert_eq "no tags (offline): none" "1:" "$rc:$(cat "$tmp/out")"

rm -rf "$PREFETCH_ROOT/nix-homebrew"
release_tags 7.0.13
rc="$(in_stubs newer_brew_release 7.0.12)"
assert_eq "nix-homebrew cannot be fetched: none (nothing can be compared)" "1:" "$rc:$(cat "$tmp/out")"
unset PREFETCH_ROOT STUB_PATH LS_REMOTE_TAGS
# shellcheck disable=SC2034
REPO_ROOT="$saved_repo_root"

# ---------------------------------------------------------------------------
echo "brewfile_names"
# ---------------------------------------------------------------------------
cat > "$tmp/hbfile" <<'TXT'
# Created by `nix-darwin`'s `homebrew` module

# Taps
tap "homebrew/homebrew-core"
tap "theboredteam/boring-notch"

# Brews
brew "jq", trusted: true
brew "ripgrep"
brew "ariga/tap/atlas", trusted: true
# brew "terraform", trusted: true

# Casks
cask "ledger-wallet", trusted: true
cask "temurin@25", trusted: true
cask "theboredteam/boring-notch/boring-notch", trusted: true

# Mac App Store
mas "Amphetamine", id: 937984704
TXT
assert_eq "formulae: plain and tap-qualified, in order; no comments, taps or App Store apps" \
  $'jq\nripgrep\nariga/tap/atlas' "$(brewfile_names "$tmp/hbfile" brew)"
assert_eq "casks: versioned and tap-qualified names stay whole" \
  $'ledger-wallet\ntemurin@25\ntheboredteam/boring-notch/boring-notch' "$(brewfile_names "$tmp/hbfile" cask)"
assert_eq "a Brewfile that is not there: nothing" "" "$(brewfile_names "$tmp/no-such-file" cask)"

# ---------------------------------------------------------------------------
echo "nix_homebrew_parts / scratch_homebrew"
# ---------------------------------------------------------------------------
# What a built system holds: its activate script runs nix-homebrew's
# setup-homebrew, whose symlink lines name the Homebrew code, the taps and the
# brew wrapper this configuration installs (copied from a real one).
hb="$tmp/hbstore"
mkdir -p "$hb/code/Library/Homebrew" "$hb/taps-env" "$tmp/hbsys" "$tmp/nobrewsys" "$tmp/nosetupsys" \
  "$tmp/live/bin" "$tmp/live/Cellar" "$tmp/live/Caskroom"
# Stands in for nix-homebrew's brew wrapper: logs what it is asked and fails
# with $FAKE_BREW_ERR when asked about $FAKE_BREW_KIND (formula | cask).
cat > "$hb/brew-wrapper" <<'WRAPPER'
#!/bin/bash
export HOMEBREW_PREFIX="/opt/homebrew"
export HOMEBREW_LIBRARY="/opt/homebrew/Library"
export HOMEBREW_REPOSITORY="$HOMEBREW_LIBRARY/.homebrew-is-managed-by-nix"
export HOMEBREW_BREW_FILE="/nix/store/d71ww3xw72mp0qi6ap54nias8qzd8ci9-brew"
echo "scratch-brew prefix=$HOMEBREW_PREFIX noask=${HOMEBREW_NO_ASK:-} notrust=${HOMEBREW_NO_REQUIRE_TAP_TRUST:-} args=$*" >> "$CALLS"
case " $* " in
  *" --${FAKE_BREW_KIND:-none} "*)
    echo "$FAKE_BREW_ERR" >&2
    exit 1
    ;;
esac
# Like brew, stop at the first package in the arguments that cannot be loaded:
# FAKE_BREW_MISSING is one the taps no longer have, FAKE_BREW_BAD_NAME one whose
# definition brew cannot parse (FAKE_BREW_BAD_ERR).
for a in "$@"; do
  if [ "$a" = "${FAKE_BREW_MISSING:-}" ]; then
    case " $* " in
      *" --cask "*) echo "Error: Cask '$a' is unavailable: No Cask with this name exists." >&2 ;;
      *)            echo "Error: No available formula with the name \"$a\"." >&2 ;;
    esac
    exit 1
  fi
  if [ "$a" = "${FAKE_BREW_BAD_NAME:-}" ]; then
    echo "$FAKE_BREW_BAD_ERR" >&2
    exit 1
  fi
done
# FAKE_BREW_NEEDS: this brew only reads the packages once the lock pins brew-src to that release.
if [ -n "${FAKE_BREW_NEEDS:-}" ] && [ "$(jq -r '.nodes."brew-src".original.ref' "$FAKE_BREW_LOCK")" != "$FAKE_BREW_NEEDS" ]; then
  echo "$FAKE_BREW_ERR" >&2
  exit 1
fi
echo '{"formulae":[],"casks":[]}'
WRAPPER
chmod +x "$hb/brew-wrapper"
cat > "$hb/c4vi-setup-homebrew" <<TXT
#!/bin/bash
HOMEBREW_PREFIX="/opt/homebrew"
HOMEBREW_LIBRARY="/opt/homebrew/Library"
/bin/ln -shf "$hb/code/Library/Homebrew" "\$HOMEBREW_LIBRARY/Homebrew"
/bin/ln -shf "$hb/taps-env" "\$HOMEBREW_LIBRARY/Taps"
BIN_BREW="\$HOMEBREW_PREFIX/bin/brew"
/bin/ln -shf "$hb/brew-wrapper" "\$BIN_BREW"
TXT
cat > "$tmp/hbsys/activate" <<TXT
>&2 echo "setting up Homebrew prefixes..."
$hb/c4vi-setup-homebrew

# Homebrew Bundle
echo >&2 "Homebrew bundle..."
if [ -f "/opt/homebrew/bin/brew" ]; then
  PATH="/opt/homebrew/bin:\$PATH" sudo --preserve-env=PATH --user=arash --set-home env brew bundle --file='$tmp/hbfile' --no-upgrade --zap --force-cleanup
fi
TXT
echo 'echo no homebrew module in this configuration' > "$tmp/nobrewsys/activate"
sed '/setup-homebrew/d' "$tmp/hbsys/activate" > "$tmp/nosetupsys/activate"

assert_eq "the new Homebrew code, taps and brew wrapper, from the built system's setup-homebrew" \
  "$hb/code"$'\n'"$hb/taps-env"$'\n'"$hb/brew-wrapper" "$(nix_homebrew_parts "$tmp/hbsys")"
assert_false nix_homebrew_parts "$tmp/nosetupsys"
assert_false nix_homebrew_parts "$tmp/nobrewsys"

scratch_homebrew "$tmp/scratch" "$hb/code" "$hb/taps-env" "$hb/brew-wrapper" "$tmp/live"
sp="$tmp/scratch/prefix"
assert_eq "Library/Homebrew and Taps are the NEW build's" \
  "$hb/code/Library/Homebrew"$'\n'"$hb/taps-env" "$(readlink "$sp/Library/Homebrew")"$'\n'"$(readlink "$sp/Library/Taps")"
assert_true test -e "$sp/Library/.homebrew-is-managed-by-nix/.git/HEAD"
assert_eq "the wrapper copy is rewired to the scratch prefix" \
  "export HOMEBREW_PREFIX=\"$sp\""$'\n'"export HOMEBREW_LIBRARY=\"$sp/Library\""$'\n'"export HOMEBREW_BREW_FILE=\"$sp/bin/brew\"" \
  "$(grep -E '^export HOMEBREW_(PREFIX|LIBRARY|BREW_FILE)=' "$sp/bin/brew")"
assert_true test -x "$sp/bin/brew"
assert_contains "the original wrapper still points at the real prefix" 'HOMEBREW_PREFIX="/opt/homebrew"' "$(cat "$hb/brew-wrapper")"
assert_eq "what is installed on this Mac is visible (brew falls back to an installed package's own copy of its definition)" \
  "$tmp/live/Cellar"$'\n'"$tmp/live/Caskroom" "$(readlink "$sp/Cellar")"$'\n'"$(readlink "$sp/Caskroom")"
assert_false test -e "$sp/opt"

# ---------------------------------------------------------------------------
echo "preflight_homebrew"
# ---------------------------------------------------------------------------
# 2026-11-03: homebrew-cask began writing `zap :not_required`; brew <= 7.0.10
# died on it while activation was already running.
ZAP_ERROR="Error: Cask 'kotlin-lsp' definition is invalid: invalid 'zap' stanza: wrong number of arguments (given 2, expected 1)"
# shellcheck disable=SC2034  # read by the sourced ./macsetup functions
preflight() { local HOMEBREW_BIN="$tmp/live/bin/brew"; preflight_homebrew "${1:-$tmp/hbsys}"; }
# A failed check keeps Homebrew's output, and a failed update its work dir, in
# the real per-user temp dir (macOS mktemp -t ignores TMPDIR): remove them.
remove_kept_dirs() {
  { sed -n -e "s/^WARNING: Homebrew's output is kept in //p" -e 's/.* Logs: //p' "$tmp/err" || true; } \
    | while IFS= read -r d; do rm -rf "$d"; done
}

rc="$(in_stubs preflight)"
assert_eq "reads every formula, then every cask, with the new build's brew in a scratch prefix" 2 "$(grep -c '^scratch-brew' "$CALLS")"
assert_contains "formulae first" "args=info --json=v2 --formula jq ripgrep ariga/tap/atlas" "$(cat "$CALLS")"
assert_contains "then casks" "args=info --json=v2 --cask ledger-wallet temurin@25 theboredteam/boring-notch/boring-notch" "$(cat "$CALLS")"
assert_eq "never against the real /opt/homebrew prefix" "" "$(grep 'prefix=/opt/homebrew' "$CALLS" || true)"
assert_contains "without brew's 'proceed?' prompt" "noask=1" "$(cat "$CALLS")"
assert_contains "tap trust is bundle's job (brew bundle records it later), so a new tap does not read as a failure" \
  "notrust=1" "$(cat "$CALLS")"
assert_contains "says what was checked" "==> Homebrew: the new brew reads all of the Brewfile's packages (3 formulae, 3 casks)." "$(cat "$tmp/out")"
assert_eq "succeeds" 0 "$rc"

export FAKE_BREW_KIND=cask FAKE_BREW_ERR="$ZAP_ERROR"
rc="$(in_stubs preflight)"
unset FAKE_BREW_KIND FAKE_BREW_ERR
remove_kept_dirs
assert_eq "brew older than the taps (the 2026-11-03 zap error): fails, before anything is activated" 1 "$rc"
assert_contains "shows the error brew gave" "$ZAP_ERROR" "$(cat "$tmp/err")"
assert_contains "names the cause" "Cause: Homebrew/brew/7.0.10 (brew-src in flake.nix) is older than the taps it reads" "$(cat "$tmp/err")"
assert_contains "and the fix, ending in the command to re-run" \
  "Fix: pin brew-src to the latest Homebrew/brew release, then run: macsetup update" "$(cat "$tmp/err")"

export FAKE_BREW_KIND=formula FAKE_BREW_ERR="Error: homebrew/core/zlib-ng-compat: undefined method 'new' for an instance of Symbol"
rc="$(in_stubs preflight)"
unset FAKE_BREW_KIND FAKE_BREW_ERR
remove_kept_dirs
assert_eq "formulae count too (the 2026-10-21 error)" 1 "$rc"
assert_eq "a failing formula check does not hide casks: both are still read" 2 "$(grep -c '^scratch-brew' "$CALLS")"

# Not the pin's fault: the lock cannot fix it, and refusing to update over it
# would block every update, so it warns and carries on.
export FAKE_BREW_KIND=cask FAKE_BREW_ERR="Error: Cask 'ledger-wallet' is unavailable: No Cask with this name exists."
rc="$(in_stubs preflight)"
unset FAKE_BREW_KIND FAKE_BREW_ERR
assert_eq "a package missing from the taps is not a too-old brew: warns, does not block" 0 "$rc"
assert_contains "but says it could not check" "could not finish the Homebrew check" "$(cat "$tmp/err")"
assert_contains "and shows brew's words" "Cask 'ledger-wallet' is unavailable" "$(cat "$tmp/err")"

# brew stops at the first package it cannot load, so a package the taps dropped
# (azure-cli, tflint on 2026-12-02) must not hide the ones after it.
export FAKE_BREW_MISSING=ripgrep
rc="$(in_stubs preflight)"
unset FAKE_BREW_MISSING
assert_eq "a formula the taps dropped: set aside, the rest still read, and the check passes" 0 "$rc"
assert_eq "...the formulae are read again without it" \
  $'args=info --json=v2 --formula jq ripgrep ariga/tap/atlas\nargs=info --json=v2 --formula jq ariga/tap/atlas' \
  "$(grep '^scratch-brew' "$CALLS" | grep -e '--formula' | sed 's/.* args=/args=/')"
assert_contains "...and it says which one the taps no longer have" \
  "reads the Brewfile's packages (3 formulae, 3 casks), except those the taps no longer have: ripgrep." "$(cat "$tmp/out")"

export FAKE_BREW_MISSING=ripgrep FAKE_BREW_BAD_NAME=ariga/tap/atlas FAKE_BREW_BAD_ERR="Error: ariga/tap/atlas: undefined method 'manifest_sha256' for an instance of BottleSpecification"
rc="$(in_stubs preflight)"
unset FAKE_BREW_MISSING FAKE_BREW_BAD_NAME FAKE_BREW_BAD_ERR
remove_kept_dirs
assert_eq "a definition brew cannot parse AFTER a dropped package is still found" 1 "$rc"
assert_contains "...and reported" "undefined method 'manifest_sha256'" "$(cat "$tmp/err")"

export FAKE_BREW_MISSING=ledger-wallet
rc="$(in_stubs preflight)"
unset FAKE_BREW_MISSING
assert_eq "a cask the taps dropped is set aside too" 0 "$rc"
assert_contains "...and named" "except those the taps no longer have: ledger-wallet." "$(cat "$tmp/out")"

rc="$(in_stubs preflight "$tmp/nobrewsys")"
assert_eq "a configuration without Homebrew: nothing to check" "" "$(cat "$CALLS")$(cat "$tmp/err")"
assert_eq "...and it succeeds" 0 "$rc"

rc="$(in_stubs preflight "$tmp/nosetupsys")"
assert_eq "a system whose setup-homebrew cannot be found: skips instead of blocking" 0 "$rc"
assert_contains "and says it skipped" "skipping the Homebrew check" "$(cat "$tmp/err")"
assert_eq "without running brew" 0 "$(grep -c '^scratch-brew' "$CALLS" || true)"

# ---------------------------------------------------------------------------
echo "rebuild: order of everything after activation"
# ---------------------------------------------------------------------------
mkdir -p "$tmp/repo"
dn_version 3.23.0
export MAS_OUTDATED="937984704  Amphetamine  (5.3.2 -> 5.3.3)"
# shellcheck disable=SC2034
REPO_ROOT="$tmp/repo"
outdated_state
rc="$(in_stubs cmd_rebuild)"
unset MAS_OUTDATED
assert_eq "one approval up front; App Store + gc use it; it is revoked; Homebrew (which revokes it too) goes last" \
  $'sudo -v\nsudo script\nmas update\nsudo nix-env\nsudo nix-collect-garbage\nsudo -k\nbrew outdated\nbrew upgrade\nbrew upgrade\nbrew outdated' \
  "$(grep -E '^(sudo|mas|brew) ' "$CALLS" | cut -d' ' -f1-2)"
assert_eq "rebuild succeeds" 0 "$rc"
assert_eq "and says so last" "==> Rebuild complete." "$(tail -n1 "$tmp/out")"

# ---------------------------------------------------------------------------
echo "rebuild / update: Homebrew preflight before activation"
# ---------------------------------------------------------------------------
# darwin-rebuild builds and activates in one go, so both commands build the
# system first (cached, so the switch does not build it twice) and let the new
# brew read the Brewfile before anything is activated.
cat > "$stubs/gh" <<'STUB'
#!/bin/bash
exit 1
STUB
chmod +x "$stubs/gh"
export NIX_BUILD_RESULT="$tmp/hbsys"
# The EXIT trap macsetup installs is not inherited by in_stubs' subshell, and
# an early exit would leave sudo_start's keep-alive loop running.
update_traced() { trap sudo_stop EXIT; cmd_update "$@"; }

export FAKE_BREW_KIND=cask FAKE_BREW_ERR="$ZAP_ERROR"
rc="$(in_stubs cmd_rebuild)"
unset FAKE_BREW_KIND FAKE_BREW_ERR
remove_kept_dirs
assert_eq "rebuild: a brew too old for the taps stops it" 1 "$rc"
assert_eq "rebuild: before sudo is asked for and before anything is activated" "" \
  "$(grep -E '^(sudo|darwin-rebuild|mas|brew) ' "$CALLS" || true)"
assert_contains "rebuild: says nothing was changed" "nothing was changed on this Mac" "$(cat "$tmp/err")"
assert_contains "rebuild: and what to fix" "Fix: pin brew-src to the latest Homebrew/brew release, then run: macsetup rebuild" "$(cat "$tmp/err")"

outdated_state
rc="$(in_stubs cmd_rebuild)"
assert_eq "rebuild: when brew can read everything, the check comes first and then the switch" \
  $'scratch-brew\nscratch-brew\ndarwin-rebuild' "$(grep -E '^(scratch-brew|darwin-rebuild)' "$CALLS" | cut -d' ' -f1)"
assert_eq "rebuild: succeeds" 0 "$rc"

mkdir -p "$tmp/uprepo"
echo '{"nodes":{"nixpkgs":{"locked":{"rev":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"}}}}' > "$tmp/uprepo/lock.old"
echo '{"nodes":{"nixpkgs":{"locked":{"rev":"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"}}}}' > "$tmp/uprepo/lock.new"
echo '{ outputs = _: { }; }' > "$tmp/uprepo/flake.nix"
# shellcheck disable=SC2034
REPO_ROOT="$tmp/uprepo"
export NIX_UPDATE_LOCK="$tmp/uprepo/lock.new"

cp "$tmp/uprepo/lock.old" "$tmp/uprepo/flake.lock"
export FAKE_BREW_KIND=cask FAKE_BREW_ERR="$ZAP_ERROR"
rc="$(in_stubs update_traced)"
unset FAKE_BREW_KIND FAKE_BREW_ERR
remove_kept_dirs
assert_eq "update: a brew too old for the new taps stops it" 1 "$rc"
assert_eq "update: the previous flake.lock is back" "$(cat "$tmp/uprepo/lock.old")" "$(cat "$tmp/uprepo/flake.lock")"
assert_eq "update: nothing was activated, upgraded or updated" "" \
  "$(grep -E '^(darwin-rebuild|sudo script|mas |brew )' "$CALLS" || true)"
assert_contains "update: names the cause" "Cause: the pinned Homebrew (brew-src in flake.nix) is older than the taps it reads" "$(cat "$tmp/err")"
assert_contains "update: and what to do, ending in the command to re-run" \
  "Fix: pin brew-src to the latest Homebrew/brew release, then run: macsetup update" "$(cat "$tmp/err")"
assert_contains "update: and that the lock went back" "flake.lock restored to the previous pins" "$(cat "$tmp/err")"

cp "$tmp/uprepo/lock.old" "$tmp/uprepo/flake.lock"
outdated_state
rc="$(in_stubs update_traced)"
assert_eq "update: when brew can read everything, the check comes after the build and before the switch" \
  $'scratch-brew\nscratch-brew\ndarwin-rebuild' "$(grep -E '^(scratch-brew|darwin-rebuild)' "$CALLS" | cut -d' ' -f1)"
assert_eq "update: the new pins stay" "$(cat "$tmp/uprepo/lock.new")" "$(cat "$tmp/uprepo/flake.lock")"
assert_eq "update: succeeds" 0 "$rc"
unset NIX_BUILD_RESULT NIX_UPDATE_LOCK

# ---------------------------------------------------------------------------
echo "update: the taps outran the pinned Homebrew (brew-src bump)"
# ---------------------------------------------------------------------------
# 2026-12-02: homebrew-core's ansible needed `manifest_sha256`, which brew
# 7.0.12 lacks. The fifth time: update now pins a newer release itself, builds
# with it and lets that brew read the Brewfile, or puts everything back.
MANIFEST_ERROR="Error: homebrew/core/ansible: undefined method 'manifest_sha256' for an instance of BottleSpecification"
mkdir -p "$tmp/bumprepo" "$tmp/prefetch3/nix-homebrew/modules" "$tmp/prefetch3/brew/bin" \
  "$tmp/prefetch3/brew@7.0.13/bin" "$tmp/prefetch3/brew@7.0.18/bin"
cp "$tmp/brew.tail.sh" "$tmp/prefetch3/nix-homebrew/modules/brew.tail.sh"
for d in brew brew@7.0.13 brew@7.0.18; do cp "$tmp/bin-brew-7" "$tmp/prefetch3/$d/bin/brew"; done
bump_lock() {  # NIXPKGS_REV -- a flake.lock as before/after `nix flake update`
  cat <<JSON
{"nodes":{"nixpkgs":{"locked":{"rev":"$1"}},
          "brew-src":{"locked":{"type":"github","owner":"Homebrew","repo":"brew","rev":"8f10429b56be28a25032b87463fffc95e556b5bc"},
                      "original":{"type":"github","owner":"Homebrew","repo":"brew","ref":"7.0.12"}},
          "nix-homebrew":{"locked":{"type":"github","owner":"zhaofengli","repo":"nix-homebrew","rev":"52bc87da3f30c2261a6d1cfef3c892097b53daeb"}}}}
JSON
}
bump_lock aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa > "$tmp/bumprepo/lock.old"
bump_lock bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb > "$tmp/bumprepo/lock.new"
cp "$tmp/flake-brew.nix" "$tmp/bumprepo/flake.nix.orig"
reset_bumprepo() { cp "$tmp/bumprepo/lock.old" "$tmp/bumprepo/flake.lock"; cp "$tmp/bumprepo/flake.nix.orig" "$tmp/bumprepo/flake.nix"; }
# shellcheck disable=SC2034  # read by the sourced ./macsetup functions
REPO_ROOT="$tmp/bumprepo"
export PREFETCH_ROOT="$tmp/prefetch3" NIX_BUILD_RESULT="$tmp/hbsys" NIX_UPDATE_LOCK="$tmp/bumprepo/lock.new"
export STUB_PATH="$tmp/gitstub:$stubs:$orig_path" LS_REMOTE_TAGS="4.5.0 7.0.12 7.0.13 7.0.18"
export FAKE_BREW_ERR="$MANIFEST_ERROR" FAKE_BREW_LOCK="$tmp/bumprepo/flake.lock"

# Fails on 7.0.12, reads fine once the lock pins 7.0.18.
export FAKE_BREW_NEEDS=7.0.18
reset_bumprepo
outdated_state
rc="$(in_stubs update_traced)"
assert_eq "bump: succeeds" 0 "$rc"
assert_eq "bump: flake.nix pins the newest release; only that line changed" \
  '<       url = "github:Homebrew/brew/7.0.12";'$'\n''>       url = "github:Homebrew/brew/7.0.18";' \
  "$(diff "$tmp/bumprepo/flake.nix.orig" "$tmp/bumprepo/flake.nix" | grep '^[<>]')"
assert_eq "bump: the lock holds the new pins AND the new brew-src" \
  "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb 7.0.18" \
  "$(jq -r '"\(.nodes.nixpkgs.locked.rev) \(.nodes."brew-src".original.ref)"' "$tmp/bumprepo/flake.lock")"
assert_eq "bump: build, check, relock brew-src only, build again, check again, and only then activate" \
  "build check relock build check switch" \
  "$(awk '
      /^nix build --out-link/              { ev = "build" }
      /^scratch-brew/                      { ev = "check" }
      /^nix flake update .*brew-src/       { ev = "relock" }
      /^darwin-rebuild/                    { ev = "switch" }
      ev != "" && ev != last               { out = out (out == "" ? "" : " ") ev; last = ev }
      { ev = "" }
      END { print out }
    ' "$CALLS")"
assert_eq "bump: built twice (before and after the bump)" 2 "$(grep -c '^nix build --out-link' "$CALLS")"
assert_eq "bump: nothing was relocked but brew-src" 1 "$(grep -c '^nix flake update .*brew-src' "$CALLS")"
assert_contains "bump: says what it is doing" "Looking for a Homebrew/brew release newer than 7.0.12" "$(cat "$tmp/out")"
assert_contains "bump: and what it chose" "Pinning brew-src to Homebrew/brew/7.0.18 in flake.nix (was 7.0.12)" "$(cat "$tmp/out")"
assert_contains "bump: and that the second check passed" "the new brew reads all of the Brewfile's packages" "$(cat "$tmp/out")"
assert_contains "bump: says flake.nix changed, since lock updates get committed by hand" \
  "commit flake.nix together with flake.lock" "$(cat "$tmp/out")"
assert_contains "bump: names the cause the first time" "Cause: Homebrew/brew/7.0.12 (brew-src in flake.nix) is older than the taps it reads" "$(cat "$tmp/err")"
assert_eq "bump: no 'fix it yourself' advice when it fixed it itself" 0 "$(grep -c 'Fix: ' "$tmp/err" || true)"
assert_eq "bump: ends well" "==> Update complete." "$(tail -n1 "$tmp/out")"

# --build-only: nothing is activated, but the pins (both files) stay.
reset_bumprepo
rc="$(in_stubs update_traced --build-only)"
assert_eq "bump, --build-only: succeeds" 0 "$rc"
assert_eq "bump, --build-only: the bump stays" 7.0.18 "$(jq -r '.nodes."brew-src".original.ref' "$tmp/bumprepo/flake.lock")"
assert_contains "bump, --build-only: and says flake.nix changed" "commit flake.nix together with flake.lock" "$(cat "$tmp/out")"
assert_eq "bump, --build-only: nothing activated" "" "$(grep -E '^(darwin-rebuild|sudo script)' "$CALLS" || true)"

# The newest release does not help either: everything goes back, byte for byte.
export FAKE_BREW_NEEDS=9.9.9
reset_bumprepo
rc="$(in_stubs update_traced)"
remove_kept_dirs
assert_eq "bump that does not help: stops" 1 "$rc"
assert_true cmp "$tmp/bumprepo/flake.nix.orig" "$tmp/bumprepo/flake.nix"
assert_true cmp "$tmp/bumprepo/lock.old" "$tmp/bumprepo/flake.lock"
assert_contains "bump that does not help: says so" "Homebrew/brew/7.0.18, the newest release nix-homebrew can vendor, cannot read them either" "$(cat "$tmp/err")"
assert_contains "bump that does not help: flake.nix is restored too" "flake.nix restored too" "$(cat "$tmp/err")"
assert_contains "bump that does not help: and so is the lock" "flake.lock restored to the previous pins" "$(cat "$tmp/err")"
assert_eq "bump that does not help: nothing activated, upgraded or updated" "" \
  "$(grep -E '^(darwin-rebuild|sudo script|mas |brew )' "$CALLS" || true)"

# The newer Homebrew does not build into this configuration.
export FAKE_BREW_NEEDS=7.0.18 NIX_BUILD_FAIL_TAG=7.0.18
reset_bumprepo
rc="$(in_stubs update_traced)"
unset NIX_BUILD_FAIL_TAG
remove_kept_dirs
assert_eq "bump that does not build: stops" 1 "$rc"
assert_true cmp "$tmp/bumprepo/flake.nix.orig" "$tmp/bumprepo/flake.nix"
assert_true cmp "$tmp/bumprepo/lock.old" "$tmp/bumprepo/flake.lock"
assert_contains "bump that does not build: says so" "do not build with Homebrew/brew/7.0.18" "$(cat "$tmp/err")"
assert_eq "bump that does not build: nothing activated" "" "$(grep -E '^(darwin-rebuild|sudo script|mas |brew )' "$CALLS" || true)"

# No release newer than the pin has nix-homebrew's bin/brew tail (or none exists).
export LS_REMOTE_TAGS="4.5.0 7.0.11 7.0.12"
reset_bumprepo
rc="$(in_stubs update_traced)"
remove_kept_dirs
assert_eq "nothing to bump to: stops" 1 "$rc"
assert_true cmp "$tmp/bumprepo/flake.nix.orig" "$tmp/bumprepo/flake.nix"
assert_true cmp "$tmp/bumprepo/lock.old" "$tmp/bumprepo/flake.lock"
assert_contains "nothing to bump to: says so" "There is no newer Homebrew/brew release to pin" "$(cat "$tmp/err")"
assert_contains "nothing to bump to: and what to do instead" "update the other inputs only: macsetup update nixpkgs home-manager nix-darwin" "$(cat "$tmp/err")"
assert_eq "nothing to bump to: brew-src was never relocked" 0 "$(grep -c '^nix flake update .*brew-src' "$CALLS" || true)"

# A pin that is not a release tag cannot be bumped by macsetup.
export LS_REMOTE_TAGS="4.5.0 7.0.12 7.0.13 7.0.18"
reset_bumprepo
jq 'del(.nodes."brew-src".original.ref) | .nodes."brew-src".original.rev = "8f10429b56be28a25032b87463fffc95e556b5bc"' \
  "$tmp/bumprepo/lock.new" > "$tmp/bumprepo/lock.new-rev"
jq 'del(.nodes."brew-src".original.ref) | .nodes."brew-src".original.rev = "8f10429b56be28a25032b87463fffc95e556b5bc"' \
  "$tmp/bumprepo/lock.old" > "$tmp/bumprepo/flake.lock"
cp "$tmp/bumprepo/flake.lock" "$tmp/bumprepo/lock.old-rev"
export NIX_UPDATE_LOCK="$tmp/bumprepo/lock.new-rev"
rc="$(in_stubs update_traced)"
remove_kept_dirs
assert_eq "pin is a revision, not a release: stops" 1 "$rc"
assert_contains "pin is a revision: says macsetup cannot pick" "not pinned to a release tag" "$(cat "$tmp/err")"
assert_contains "pin is a revision: gives the manual fix" "Fix: pin brew-src to the latest Homebrew/brew release, then run: macsetup update" "$(cat "$tmp/err")"
assert_true cmp "$tmp/bumprepo/lock.old-rev" "$tmp/bumprepo/flake.lock"
assert_true cmp "$tmp/bumprepo/flake.nix.orig" "$tmp/bumprepo/flake.nix"

unset PREFETCH_ROOT NIX_BUILD_RESULT NIX_UPDATE_LOCK STUB_PATH LS_REMOTE_TAGS FAKE_BREW_ERR FAKE_BREW_LOCK FAKE_BREW_NEEDS

# ---------------------------------------------------------------------------
echo
if [[ $fails -eq 0 ]]; then echo "all tests passed"; else echo "$fails test(s) FAILED"; exit 1; fi
