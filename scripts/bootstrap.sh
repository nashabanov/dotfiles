#!/usr/bin/env bash
set -euo pipefail

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# shellcheck source=lib/terminal.sh
source "$DOTFILES_DIR/lib/terminal.sh"
terminal_choose "$@"

if ! command -v brew >/dev/null 2>&1; then
    echo "Installing Homebrew..."
    /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
fi

# Homebrew's installer does not update this process's PATH.
if ! command -v brew >/dev/null 2>&1; then
    for brew_path in /opt/homebrew/bin/brew /usr/local/bin/brew; do
        if [[ -x "$brew_path" ]]; then
            eval "$("$brew_path" shellenv)"
            break
        fi
    done
fi

if ! command -v mise >/dev/null 2>&1; then
    echo "Installing mise..."
    brew install mise
fi

if [[ "${INSTALL_REX_BETA:-0}" == 1 ]]; then
    bash "$DOTFILES_DIR/scripts/install-rex.sh"
fi

bash "$DOTFILES_DIR/scripts/install.sh"

if [[ "${INSTALL_REX_BETA:-0}" == 1 ]]; then
    /usr/bin/swift "$DOTFILES_DIR/scripts/rex-preferences.swift" "$DOTFILES_DIR/rex/preferences.plist"
    rex_cli="/Applications/Rex.app/Contents/Helpers/Rex Server.rex/Contents/MacOS/rex"
    "$rex_cli" skill setup --agent codex --session-naming
fi
