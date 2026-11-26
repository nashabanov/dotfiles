#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fixture="$(mktemp -d)"
trap 'rm -rf "$fixture"' EXIT
mkdir -p "$fixture/bin" "$fixture/scripts" "$fixture/home"
cp -R "$ROOT/lib" "$fixture/"
export HOME="$fixture/home"
unset DOTFILES_TERMINAL
unset XDG_STATE_HOME
export BOOTSTRAP_FIXTURE="$fixture"

# Simulate the installer without accessing the network or real Homebrew.
cat > "$fixture/bin/curl" <<'MOCK'
#!/bin/bash
cat <<'INSTALL'
mkdir -p "$BOOTSTRAP_PREFIX/bin"
cp "$BOOTSTRAP_FIXTURE/brew" "$BOOTSTRAP_PREFIX/bin/brew"
chmod +x "$BOOTSTRAP_PREFIX/bin/brew"
INSTALL
MOCK
cat > "$fixture/brew" <<'MOCK'
#!/bin/bash
case "$1" in
    shellenv) printf 'export PATH="%s/bin:$PATH"\n' "$BOOTSTRAP_PREFIX" ;;
    install) [[ "$2" == mise ]]; cp "$BOOTSTRAP_FIXTURE/mise" "$BOOTSTRAP_PREFIX/bin/mise" ;;
    *) exit 1 ;;
esac
MOCK
cat > "$fixture/scripts/install.sh" <<'MOCK'
#!/bin/bash
set -eu
command -v brew >/dev/null
command -v mise >/dev/null
touch "$BOOTSTRAP_FIXTURE/bootstrapped"
MOCK
printf '#!/bin/bash\nexit 1\n' > "$fixture/mise"
chmod +x "$fixture/bin/curl" "$fixture/mise"

# Substitute standard prefixes in a copy so the test stays fully isolated.
sed -e "s|/opt/homebrew|$fixture/arm|g" \
    -e "s|/usr/local|$fixture/intel|g" \
    "$ROOT/scripts/bootstrap.sh" > "$fixture/scripts/bootstrap.sh"
for architecture in arm intel; do
    export BOOTSTRAP_PREFIX="$fixture/$architecture"
    PATH="$fixture/bin:/usr/bin:/bin" /bin/bash "$fixture/scripts/bootstrap.sh" </dev/null >/dev/null
    [[ -f "$fixture/bootstrapped" ]]
    rm -rf "$BOOTSTRAP_PREFIX"
    rm "$fixture/bootstrapped"
done

echo 'PASS: fresh bootstrap activates Homebrew on Apple Silicon and Intel'
