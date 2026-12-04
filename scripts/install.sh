#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=lib/terminal.sh
source "$ROOT/lib/terminal.sh"
terminal_choose "$@"
bash "$ROOT/scripts/brew.sh"
mise trust "$ROOT/mise.toml"
bash "$ROOT/scripts/symlinks.sh"
mise -C "$ROOT" install
mise -C "$ROOT" run zsh-completions-sync

terminal_skip_casks
if [[ " ${HOMEBREW_BUNDLE_CASK_SKIP:-} " != *' rex-app '* ]]; then
    swift "$ROOT/scripts/rex-preferences.swift" "$ROOT/rex/preferences.plist"
    "$(brew --prefix)/bin/rex" skill setup --agent codex --session-naming
fi
