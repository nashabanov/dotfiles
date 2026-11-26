#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fixture="$(mktemp -d)"
# Exercise native dotfile deployment without loading the user's tool manifests.
export MISE_OFFLINE=1 MISE_JOBS=1 TOKIO_WORKER_THREADS=1 RAYON_NUM_THREADS=1
export MISE_CONFIG_DIR="$fixture/isolated-config" MISE_STATE_DIR="$fixture/mise-state"
export MISE_TRUSTED_CONFIG_PATHS="$ROOT"

trap 'rm -rf "$fixture"' EXIT
mkdir -p "$fixture/bin" "$fixture/home/.cache/nvim" "$fixture/home/.local/share/nvim"
export CLEANUP_LOG="$fixture/commands"
cat > "$fixture/bin/brew" <<'STUB'
#!/usr/bin/env bash
case "$*" in
    'list --formula') printf 'git\nmise\nuv\nunrelated\n' ;;
    'list --cask') printf 'wezterm\norbstack\nunrelated-app\n' ;;
    'bundle list --formula '*) printf 'git\nmise\n' ;;
    'bundle list --cask '*) printf 'wezterm\norbstack\n' ;;
    uninstall*) printf 'brew %s\n' "$*" >> "$CLEANUP_LOG"; [[ "${FAIL_BREW:-0}" != 1 ]] ;;
    *) exit 2 ;;
esac
STUB
TEST_MISE="$(type -P mise)"
export TEST_MISE
cat > "$fixture/bin/mise" <<'STUB'
#!/usr/bin/env bash
if [[ "${3:-}" == dot ]]; then exec "$TEST_MISE" "$@"; fi
if [[ "$1" == trust ]]; then exit 0; fi
printf 'mise %s\n' "$*" >> "$CLEANUP_LOG"
[[ "${FAIL_MISE:-0}" != 1 ]]
STUB
chmod +x "$fixture/bin/brew" "$fixture/bin/mise"
export PATH="$fixture/bin:$PATH"
export HOME="$fixture/home"
unset XDG_CACHE_HOME XDG_DATA_HOME XDG_STATE_HOME
bash "$ROOT/scripts/symlinks.sh" >/dev/null
printf 'keep\n' > "$HOME/.local/share/nvim/undo"
make -s -C "$ROOT" uninstall UNINSTALL_FLAGS="--dry-run --purge-data" >/dev/null
[[ ! -e "$CLEANUP_LOG" && -L "$HOME/.zshrc" && -e "$HOME/.local/share/nvim/undo" ]]
printf 'n\n' | bash "$ROOT/scripts/uninstall.sh" >/dev/null
[[ ! -e "$CLEANUP_LOG" && -L "$HOME/.zshrc" ]]
bash "$ROOT/scripts/uninstall.sh" --yes >/dev/null
[[ ! -L "$HOME/.config/mise/config.toml" && ! -L "$HOME/.zshrc" ]]
[[ ! -d "$HOME/.cache/nvim" && -e "$HOME/.local/share/nvim/undo" ]]
rg -q 'uninstall --all .*go.*node.*python.*rust' "$CLEANUP_LOG"
rg -q 'uninstall --all .*uv' "$CLEANUP_LOG"
rg -q '^brew uninstall --formula git mise$' "$CLEANUP_LOG"
if rg -q 'unrelated|--zap|--ignore-dependencies' "$CLEANUP_LOG"; then exit 1; fi
[[ "$(head -1 "$CLEANUP_LOG")" == mise* ]]
bash "$ROOT/scripts/symlinks.sh" >/dev/null
bash "$ROOT/scripts/uninstall.sh" --yes --purge-data >/dev/null
[[ ! -d "$HOME/.local/share/nvim" ]]
rg -q 'brew uninstall --cask --zap wezterm orbstack' "$CLEANUP_LOG"
mkdir -p "$HOME/.local/share/nvim"
printf 'recover\n' > "$HOME/.local/share/nvim/undo"
bash "$ROOT/scripts/symlinks.sh" >/dev/null
: > "$CLEANUP_LOG"
if FAIL_BREW=1 bash "$ROOT/scripts/uninstall.sh" --yes --purge-data >/dev/null 2>&1; then exit 1; fi
[[ -e "$HOME/.local/share/nvim/undo" && -L "$HOME/.zshrc" ]]
if rg -q 'brew uninstall --formula' "$CLEANUP_LOG"; then exit 1; fi
: > "$CLEANUP_LOG"
if FAIL_MISE=1 bash "$ROOT/scripts/uninstall.sh" --yes --purge-data >/dev/null 2>&1; then exit 1; fi
[[ -e "$HOME/.local/share/nvim/undo" && -L "$HOME/.config/mise/config.toml" ]]
if rg -q '^brew ' "$CLEANUP_LOG"; then exit 1; fi
# Broken managed links are removed even if their source no longer exists.
mkdir -p "$fixture/orphan-repo/scripts"
cp "$ROOT/scripts/uninstall.sh" "$fixture/orphan-repo/scripts/"
cp "$ROOT/mise.toml" "$fixture/orphan-repo/"
cp -R "$ROOT/lib" "$fixture/orphan-repo/"
rm "$HOME/.config/nvim"
ln -s "$fixture/orphan-repo/nvim" "$HOME/.config/nvim"
bash "$fixture/orphan-repo/scripts/uninstall.sh" --yes --links-only >/dev/null
[[ ! -L "$HOME/.config/nvim" ]]
# A cleanup directory must never enclose the repository or HOME, even via aliases.
safety="$fixture/safety/nvim/repo"
mkdir -p "$safety/scripts"
cp "$ROOT/scripts/uninstall.sh" "$safety/scripts/"
cp "$ROOT/mise.toml" "$ROOT/Brewfile" "$safety/"
cp -R "$ROOT/lib" "$ROOT/mise" "$safety/"
: > "$CLEANUP_LOG"
if XDG_DATA_HOME="$fixture/safety" bash "$safety/scripts/uninstall.sh" --yes --purge-data >/dev/null 2>&1; then exit 1; fi
[[ -e "$safety/scripts/uninstall.sh" && ! -s "$CLEANUP_LOG" ]]
mkdir "$fixture/safety/nvim/user-home"
if HOME="$fixture/safety/nvim/user-home" XDG_DATA_HOME="$fixture/safety" bash "$ROOT/scripts/uninstall.sh" --yes --purge-data >/dev/null 2>&1; then exit 1; fi
[[ -d "$fixture/safety/nvim/user-home" && ! -s "$CLEANUP_LOG" ]]
ln -s "$fixture/safety" "$fixture/xdg-alias"
if XDG_DATA_HOME="$fixture/xdg-alias" bash "$safety/scripts/uninstall.sh" --yes --purge-data >/dev/null 2>&1; then exit 1; fi
[[ -e "$safety/scripts/uninstall.sh" && ! -s "$CLEANUP_LOG" ]]
echo 'PASS: uninstall stops on failures and protects repository/HOME ancestors'
