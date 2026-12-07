#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fixture="$(mktemp -d)"
# Exercise native dotfile deployment without loading the user's tool manifests.
export MISE_OFFLINE=1 MISE_JOBS=1 TOKIO_WORKER_THREADS=1 RAYON_NUM_THREADS=1
export MISE_CONFIG_DIR="$fixture/isolated-config" MISE_STATE_DIR="$fixture/mise-state"
export MISE_TRUSTED_CONFIG_PATHS="$ROOT"

trap 'rm -rf "$fixture"' EXIT
export HOME="$fixture/home" XDG_STATE_HOME="$fixture/state"
unset DOTFILES_TERMINAL HOMEBREW_BUNDLE_CASK_SKIP
mkdir -p "$HOME" "$fixture/bin"
export PATH="$fixture/bin:$PATH" TERMINAL_LOG="$fixture/log"
cat > "$fixture/bin/brew" <<'MOCK'
#!/bin/bash
printf '%s|%s\n' "$*" "${HOMEBREW_BUNDLE_CASK_SKIP:-}" >> "$TERMINAL_LOG"
if [[ "$1" == --prefix ]]; then dirname "$(dirname "$0")"; fi
MOCK
TEST_MISE="$(type -P mise)"
export TEST_MISE
cat > "$fixture/bin/mise" <<'MOCK'
#!/bin/bash
if [[ "${3:-}" == dot ]]; then exec "$TEST_MISE" "$@"; fi
if [[ "$1" == trust ]]; then exit 0; fi
[[ "$1" == -C ]] || exit 1
shift 2
[[ "$*" == install || "$*" == 'run zsh-completions-sync' ]]
MOCK
chmod +x "$fixture/bin/brew" "$fixture/bin/mise"
# shellcheck source=lib/terminal.sh
source "$ROOT/lib/terminal.sh"
terminal_load
[[ "$terminal" == ghostty && ! -e "$XDG_STATE_HOME" ]]
terminal_choose </dev/null >/dev/null
[[ "$(cat "$terminal_state")" == ghostty ]]
for choice in none rex ghostty wezterm all both; do
    unset DOTFILES_TERMINAL HOMEBREW_BUNDLE_CASK_SKIP
    terminal_choose --terminal "$choice" >/dev/null
    unset DOTFILES_TERMINAL
    terminal_load
    [[ "$terminal" == "$choice" ]]
    terminal_skip_casks
    home_for_choice="$fixture/home-$choice"
    mkdir -p "$home_for_choice"
    HOME="$home_for_choice" bash "$ROOT/scripts/symlinks.sh" >/dev/null
    output="$(HOME="$home_for_choice" bash "$ROOT/scripts/doctor.sh" 2>&1)" || :
    case "$choice" in
        none) selected='' ;;
        both) selected='ghostty wezterm' ;;
        all) selected='ghostty wezterm rex' ;;
        *) selected="$choice" ;;
    esac
    while read -r app cask target; do
        if [[ " $selected " == *" $app "* ]]; then
            [[ " ${HOMEBREW_BUNDLE_CASK_SKIP:-} " != *" $cask "* ]]
            [[ -L "$home_for_choice/$target" && "$output" == *"$home_for_choice/$target"* ]]
        else
            [[ " $HOMEBREW_BUNDLE_CASK_SKIP " == *" $cask "* ]]
            [[ ! -L "$home_for_choice/$target" && "$output" != *"$home_for_choice/$target"* ]]
        fi
    done <<'TERMINALS'
ghostty ghostty .config/ghostty/config.ghostty
wezterm wezterm .wezterm.lua
rex rex-app .config/rex/init.lua
TERMINALS
done
# Switching choices preserves previously created links.
DOTFILES_TERMINAL=none HOME="$fixture/home-all" bash "$ROOT/scripts/symlinks.sh" >/dev/null
[[ -L "$fixture/home-all/.wezterm.lua" && -L "$fixture/home-all/.config/ghostty/config.ghostty" && -L "$fixture/home-all/.config/rex/init.lua" ]]
for args in '--terminal invalid' '--terminal' '--unknown'; do
    # Intentional splitting supplies separate CLI arguments.
    # shellcheck disable=SC2086
    if terminal_choose $args >/dev/null 2>&1; then exit 1; fi
    [[ "$(cat "$terminal_state")" == both ]]
done
unset DOTFILES_TERMINAL HOMEBREW_BUNDLE_CASK_SKIP
printf 'invalid\n' > "$terminal_state"
if terminal_load 2>/dev/null; then exit 1; fi
terminal_choose --terminal ghostty >/dev/null
# Menu retries invalid answers, supports names/numbers, and accepts the default.
for pair in '1 ghostty' '2 wezterm' '3 rex' '4 none' '5 all' 'rex rex' 'all all' 'both both'; do
    read -r answer expected <<< "$pair"
    result="$(printf 'bad\n%s\n' "$answer" | { terminal_menu >/dev/null; echo "$terminal"; })"
    [[ "$result" == "$expected" ]]
done
[[ "$(printf '\n' | { terminal_menu >/dev/null; echo "$terminal"; })" == ghostty ]]
if terminal_menu </dev/null >/dev/null; then exit 1; fi
make -s -C "$ROOT" bootstrap BOOTSTRAP_FLAGS="--terminal wezterm" >/dev/null
[[ "$(cat "$terminal_state")" == wezterm ]]
[[ "$(cat "$TERMINAL_LOG")" == *'|rex-app ghostty' ]]
: > "$TERMINAL_LOG"
HOMEBREW_BUNDLE_CASK_SKIP=orbstack bash "$ROOT/scripts/brew.sh" >/dev/null
[[ "$(cat "$TERMINAL_LOG")" == *'|orbstack rex-app ghostty' ]]

# The cask supplies the CLI even outside a Rex session. Stub all preference writes.
for cmd in swift rex; do
    cat > "$fixture/bin/$cmd" <<'MOCK'
#!/bin/bash
printf '%s %s\n' "${0##*/}" "$*" >> "$TERMINAL_LOG"
if [[ ${0##*/} == swift ]]; then exit "${SWIFT_STATUS:-0}"; fi
MOCK
    chmod +x "$fixture/bin/$cmd"
done
for selection in rex all; do
    : > "$TERMINAL_LOG"
    DOTFILES_TERMINAL="$selection" bash "$ROOT/scripts/install.sh" </dev/null >/dev/null
    rg -Fxq "swift $ROOT/scripts/rex-preferences.swift $ROOT/rex/preferences.plist" "$TERMINAL_LOG"
    rg -Fxq 'rex skill setup --agent codex --session-naming' "$TERMINAL_LOG"
    if rg '^bundle .*rex-app' "$TERMINAL_LOG"; then exit 1; fi
done
: > "$TERMINAL_LOG"
DOTFILES_TERMINAL=rex SWIFT_STATUS=75 bash "$ROOT/scripts/install.sh" </dev/null >/dev/null
rg -Fxq 'rex skill setup --agent codex --session-naming' "$TERMINAL_LOG"
: > "$TERMINAL_LOG"
if DOTFILES_TERMINAL=rex SWIFT_STATUS=1 bash "$ROOT/scripts/install.sh" </dev/null >/dev/null; then exit 1; fi
if rg '^rex skill setup' "$TERMINAL_LOG"; then exit 1; fi
: > "$TERMINAL_LOG"
DOTFILES_TERMINAL=rex HOMEBREW_BUNDLE_CASK_SKIP=rex-app bash "$ROOT/scripts/install.sh" >/dev/null
if rg '^(swift|rex) ' "$TERMINAL_LOG"; then exit 1; fi
echo 'PASS: terminal defaults, saved choice, menu, validation, links, doctor and bootstrap'
