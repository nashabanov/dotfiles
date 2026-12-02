#!/usr/bin/env bash
set -euo pipefail
export DOTFILES_TERMINAL=both
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fixture="$(mktemp -d)"
# Exercise native dotfile deployment without loading the user's tool manifests.
export MISE_OFFLINE=1 MISE_JOBS=1 TOKIO_WORKER_THREADS=1 RAYON_NUM_THREADS=1
export MISE_CONFIG_DIR="$fixture/isolated-config" MISE_STATE_DIR="$fixture/mise-state"
export MISE_TRUSTED_CONFIG_PATHS="$fixture/repo"

trap 'rm -rf "$fixture"' EXIT
mkdir -p "$fixture/repo/mise/conf.d" "$fixture/repo/scripts" "$fixture/home"
cp "$ROOT/Brewfile" "$ROOT/mise.toml" "$fixture/repo/"
cp "$ROOT/scripts/doctor.sh" "$fixture/repo/scripts/"
cp "$ROOT/scripts/symlinks.sh" "$fixture/repo/scripts/"
cp "$ROOT/scripts/uninstall.sh" "$fixture/repo/scripts/"
cp -R "$ROOT/lib" "$fixture/repo/"
cp "$ROOT/mise/config.toml" "$fixture/repo/mise/"
printf '[tools]\n"npm:editor-fixture" = "latest" # doctor: editor-fixture-server\n' > "$fixture/repo/mise/conf.d/nvim.toml"
# shellcheck source=lib/common.sh
source "$ROOT/lib/common.sh"
printf '\nfresh-cli = "latest"\n"npm:example" = "latest" # doctor: example-server\n' >> "$fixture/repo/mise/config.toml"
printf '\nbrew "fresh-brew"\nbrew "renamed" # doctor: actual-command\n' >> "$fixture/repo/Brewfile"
commands="$(inventory "$fixture/repo" mise-binaries)"
[[ $'\n'"$commands"$'\n' == *$'\n'uv$'\n'* ]]
[[ $'\n'"$commands"$'\n' == *$'\n'uvx$'\n'* ]]
[[ $'\n'"$commands"$'\n' == *$'\n'fresh-cli$'\n'* ]]
[[ $'\n'"$commands"$'\n' == *$'\n'example-server$'\n'* ]]
[[ $'\n'"$commands"$'\n' == *$'\n'editor-fixture-server$'\n'* ]]
tools="$(inventory "$fixture/repo" mise-tools)"
[[ $'\n'"$tools"$'\n' == *$'\n'fresh-cli$'\n'* ]]
[[ $'\n'"$tools"$'\n' == *$'\n'npm:editor-fixture$'\n'* ]]
commands="$(inventory "$fixture/repo" brew-binaries)"
[[ $'\n'"$commands"$'\n' != *$'\n'uv$'\n'* ]]
[[ $'\n'"$commands"$'\n' == *$'\n'fresh-brew$'\n'* ]]
[[ $'\n'"$commands"$'\n' == *$'\n'actual-command$'\n'* ]]
# Homebrew's cask exclusions must also apply to doctor annotations.
[[ $'\n'"$commands"$'\n' == *$'\n'docker$'\n'* ]]
apps="$(inventory "$fixture/repo" brew-apps)"
[[ "$apps" == *WezTerm.app* ]]
[[ "$apps" == *Ghostty.app/Contents/MacOS/ghostty* ]]
commands="$(HOMEBREW_BUNDLE_CASK_SKIP='orbstack wezterm' inventory "$fixture/repo" brew-binaries)"
[[ $'\n'"$commands"$'\n' != *$'\n'docker$'\n'* ]]
[[ $'\n'"$commands"$'\n' == *$'\n'fresh-brew$'\n'* ]]
apps="$(HOMEBREW_BUNDLE_CASK_SKIP='orbstack wezterm ghostty' inventory "$fixture/repo" brew-apps)"
[[ -z "$apps" ]]
# A new link needs only one manifest edit for install, doctor and uninstall.
printf '"~/.extra" = "extra"\n' >> "$fixture/repo/mise.toml"
while IFS='|' read -r source _target _name; do
    [[ -z "$source" || "$source" == \#* ]] && continue
    [[ -e "$fixture/repo/$source" ]] && continue
    mkdir -p "$(dirname "$fixture/repo/$source")"
    printf 'fixture\n' > "$fixture/repo/$source"
done <<< "$(inventory "$fixture/repo" links)"
# mise abbreviates source paths when the checkout is inside HOME.
HOME="$(cd "$fixture" && pwd -P)" bash "$fixture/repo/scripts/symlinks.sh" --dry-run >/dev/null
HOME="$fixture/home" bash "$fixture/repo/scripts/symlinks.sh" >/dev/null
[[ -L "$fixture/home/.extra" ]]
[[ -L "$fixture/home/.config/git/config" && -L "$fixture/home/.config/git/ignore" ]]
output="$(HOME="$fixture/home" bash "$fixture/repo/scripts/doctor.sh" 2>&1)" || :
[[ "$output" == *"$fixture/home/.extra"* && "$output" == *fresh-cli* && "$output" == *actual-command* ]]
HOME="$fixture/home" bash "$fixture/repo/scripts/uninstall.sh" --links-only --yes >/dev/null
[[ ! -L "$fixture/home/.extra" ]]
# Validate even inactive variants before touching any valid target.
printf '"~/../outside" = {source = "extra", variants = [{profile = "ghostty"}]}\n' >> "$fixture/repo/mise.toml"
if HOME="$fixture/home" make -s -C "$fixture/repo" -f "$ROOT/Makefile" links >"$fixture/error" 2>&1; then
    echo 'FAIL: unsafe link accepted' >&2
    exit 1
fi
rg -q 'Invalid dotfile path' "$fixture/error"
[[ ! -e "$fixture/outside" && ! -L "$fixture/home/.extra" ]]
printf '\n[tools.table-cli]\nversion = "latest"\n' >> "$fixture/repo/mise/config.toml"
tools="$(inventory "$fixture/repo" mise-tools)"
[[ "$tools" == *table-cli* && "$tools" != *$'\n'version* ]]
printf 'fresh-cli = "latest"\n' >> "$fixture/repo/mise/conf.d/nvim.toml"
for mode in mise-tools mise-binaries; do
    if output="$(inventory "$fixture/repo" "$mode" 2>&1)"; then
        echo "FAIL: duplicate mise tool accepted by $mode" >&2
        exit 1
    fi
    [[ "$output" == *"fresh-cli is declared more than once"* ]]
done
echo 'PASS: inventories follow manifests, conf.d, renamed commands and TOML tables; reject duplicates'
