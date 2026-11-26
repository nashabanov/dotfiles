#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd -P "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
# shellcheck source=lib/terminal.sh
source "$ROOT/lib/terminal.sh"
terminal_load
export MISE_ENV="$terminal"
preview=()
case "${1:-}" in
    --dry-run) preview=(--dry-run) ;;
    '') ;;
    *) echo 'Usage: bash scripts/symlinks.sh [--dry-run]' >&2; exit 2 ;;
esac

# Use the CLT Python before bootstrap installs the managed Python runtime.
# Only apply entries from this checkout, even if other configs declare files.
targets="$(mise -C "$ROOT" dot status --json |
    /usr/bin/python3 -IB "$ROOT/lib/inventory.py" "$ROOT" link-targets)"
pending=()
failed=0
while IFS= read -r target; do
    [[ -n "$target" ]] || continue
    if [[ -e "$target" && ! -L "$target" ]]; then
        if [[ "${preview[0]:-}" == --dry-run ]]; then
            printf 'Would ask before replacing %s\n' "$target"
            continue
        fi
        printf 'Replace %s with the configured link? [y/N] ' "$target" >&2
        read -r answer <&3 || answer=''
        if [[ "$answer" == y ]]; then
            mise -C "$ROOT" dot apply --force --yes "$target"
        else
            failed=1
        fi
    else
        pending+=("$target")
    fi
done 3<&0 <<< "$targets"
if [[ -n "${pending[0]:-}" ]]; then
    mise -C "$ROOT" dot apply --yes ${preview[@]+"${preview[@]}"} "${pending[@]}"
fi
exit "$failed"
