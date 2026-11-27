#!/usr/bin/env bash
set -euo pipefail

destination=/Applications/Rex.app
requirement='anchor apple generic and identifier "com.superlogical.rex" and certificate leaf[subject.OU] = "AG92C3PT77"'
if [[ -e "$destination" ]]; then
    [[ -x "$destination/Contents/MacOS/Rex" ]] || { echo "Unexpected item at $destination" >&2; exit 1; }
    echo 'Rex is already installed.'
    exit 0
fi

read -r -s -p 'Rex invite URL, DMG download URL, or local DMG path: ' url
printf '\n'
case "$url" in
    https://www.superlogical.com/beta/join/*|https://superlogical.com/beta/join/*)
        /usr/bin/open "$url"
        echo 'Complete the invitation in your browser and download the macOS disk image.'
        read -r -p 'Path to the downloaded DMG: ' url ;;
esac

image=''
case "$url" in
    https://*)
        case "$url" in
            *[[:cntrl:]]*|*[\"\\]*|*[[:space:]]*) echo 'Invalid download URL.' >&2; exit 1 ;;
        esac ;;
    *)
        image="${url/#\~\//$HOME/}"
        [[ -f "$image" && -r "$image" ]] || { echo 'Cannot read the specified DMG.' >&2; exit 1; }
        [[ "$image" == /* ]] || image="$PWD/$image" ;;
esac

workspace="$(mktemp -d)"
mount="$workspace/mount"
stage=''
mounted=false
# shellcheck disable=SC2329 # Called by the EXIT trap.
cleanup() {
    if [[ "$mounted" == true ]]; then
        hdiutil detach "$mount" -quiet || return
    fi
    rm -rf "$workspace"
    if [[ -n "$stage" ]]; then rm -rf "$stage"; fi
}
trap cleanup EXIT
if [[ -z "$image" ]]; then
    image="$workspace/rex.dmg"
    printf 'url = "%s"\n' "$url" | curl --disable --config - --proto '=https' --proto-redir '=https' --fail --silent --location --output "$image" || {
        echo 'Rex download failed. Check the beta download link.' >&2
        exit 1
    }
fi
mkdir "$mount"
hdiutil attach -readonly -nobrowse -mountpoint "$mount" "$image" -quiet
mounted=true
stage="$(mktemp -d /Applications/.rex-install.XXXXXXXX)"
for app in "$mount"/*.app; do
    if [[ -d "$app" ]] && codesign --verify --deep --strict -R "=$requirement" "$app"; then
        ditto "$app" "$stage/Rex.app"
        codesign --verify --deep --strict -R "=$requirement" "$stage/Rex.app"
        [[ ! -e "$destination" ]] || exit 1
        mv "$stage/Rex.app" "$destination"
        echo 'Installed Rex.'
        exit 0
    fi
done
echo 'The disk image did not contain a signed Superlogical Rex app.' >&2
exit 1
