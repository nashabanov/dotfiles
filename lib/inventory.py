"""Read package inventories without activating configs or installing tools."""

from __future__ import annotations

import argparse
import json
import os
import re
import sys
from pathlib import Path

try:
    import tomllib
except ModuleNotFoundError:
    # Apple CLT Python 3.9 includes tomli with pip during fresh bootstrap.
    from pip._vendor import tomli as tomllib

MODES = ("links", "link-targets", "mise-tools", "mise-binaries", "brew-binaries", "brew-files", "brew-apps")
MISE_DECLARATION = re.compile(r'^\s*("[^"]+"|[\w-]+)\s*=.*?# doctor:\s*(.+)$')
BREW_DECLARATION = re.compile(r'^\s*(brew|cask)\s+"([^"]+)"(.*)$')


def link_inventory(root: Path, profile: str | None = None):
    """Read checkout-relative symlink sources and home-relative destinations."""
    entries = tomllib.loads((root / "mise.toml").read_text(encoding="utf-8"))["dotfiles"]
    if not isinstance(entries, dict):
        raise TypeError("Expected a [dotfiles] table")
    for key, entry in entries.items():
        if isinstance(entry, dict) and entry.keys() - {"source", "variants"}:
            raise ValueError(f"Unsupported symlink declaration: {key}")
        source = entry if isinstance(entry, str) else entry["source"]
        if not key.startswith("~/"):
            raise ValueError(f"Expected a home-relative dotfile target: {key}")
        target = key[2:]
        for path in (source, target):
            if not Path(path).parts or Path(path).is_absolute() or ".." in Path(path).parts or any(
                char in path for char in "|\r\n"
            ):
                raise ValueError(f"Invalid dotfile path: {path}")
        variants = entry.get("variants", []) if isinstance(entry, dict) else []
        if not isinstance(variants, list) or any(
            not isinstance(v, dict) or set(v) != {"profile"}
            or not isinstance(v["profile"], str) for v in variants
        ):
            raise ValueError(f"Expected profile-only variants: {key}")
        if profile and variants and not any(v["profile"] == profile for v in variants):
            continue
        yield source, target


def link_targets(root: Path):
    """Verify mise's effective plan against the manifest before applying any link."""
    declared = {
        f"~/{target}": root / source
        for source, target in link_inventory(root, os.environ["MISE_ENV"])
    }
    targets = []
    for entry in json.load(sys.stdin)["files"]:
        if Path(entry["origin"]["config"]).resolve() != root / "mise.toml":
            continue
        key = entry["target"]
        source = declared.pop(key, None)
        if source != Path(entry["source"]).expanduser() or entry["mode"] != "symlink":
            raise ValueError(f"Unexpected resolved symlink: {key}")
        if not source.exists():
            raise ValueError(f"Missing symlink source: {source}")
        targets.append(str(Path.home() / key[2:]))
    if declared:
        raise ValueError(f"Missing symlink in mise plan: {', '.join(declared)}")
    return targets


def mise_config_paths(root: Path) -> list[Path]:
    """Return mise config files managed by this repository."""
    base = root / "mise"
    paths = [base / "config.toml"]
    conf_d = base / "conf.d"

    if conf_d.is_dir():
        paths.extend(
            path
            for path in sorted(conf_d.glob("*.toml"))
            if not path.name.startswith(".")
        )

    return paths


def mise_inventory(root: Path, mode: str) -> list[str]:
    """Read TOML tool names and command overrides from adjacent comments."""
    tools: list[str] = []
    seen_tools: set[str] = set()
    overrides: dict[str, list[str]] = {}

    for path in mise_config_paths(root):
        text = path.read_text(encoding="utf-8")
        data = tomllib.loads(text)

        declared_tools = data.get("tools", {})
        if not isinstance(declared_tools, dict):
            raise TypeError(f"{path.relative_to(root)}: tools must be a table")

        for tool in declared_tools:
            if tool in seen_tools:
                raise ValueError(
                    f"{tool} is declared more than once in mise configuration"
                )

            seen_tools.add(tool)
            tools.append(tool)

        for line in text.splitlines():
            match = MISE_DECLARATION.match(line)
            if match:
                tool = match[1].strip('"')
                overrides[tool] = match[2].split()

    if mode == "mise-tools":
        return tools

    binaries: list[str] = []
    for tool in tools:
        commands = overrides.get(tool)

        if commands is None:
            if ":" in tool:
                raise ValueError(
                    f"Add # doctor: <commands> to the declaration of {tool}"
                )
            commands = [tool]

        binaries.extend(command for command in commands if command != "-")

    return binaries


def brew_inventory(root: Path, mode: str) -> list[str]:
    """Read the Brewfile's package declarations and doctor annotations."""
    entries: list[str] = []
    text = (root / "Brewfile").read_text(encoding="utf-8")
    skipped_casks = set(os.environ.get("HOMEBREW_BUNDLE_CASK_SKIP", "").split())
    for line in text.splitlines():
        declaration = BREW_DECLARATION.match(line)

        if declaration is None:
            continue

        kind, package, suffix = declaration.groups()
        if kind == "cask" and package in skipped_casks:
            continue
        files = re.search(r"# doctor-file:\s*(.+)", suffix)
        commands = re.search(r"# doctor:\s*(.+)", suffix)
        apps = re.search(r"# doctor-app:\s*(.+)", suffix)
        if mode == "brew-apps":
            if apps:
                entries.append(apps[1])

        elif mode == "brew-files":
            if files:
                entries.extend(files[1].split())

        elif commands:
            entries.extend(command for command in commands[1].split() if command != "-")

        elif kind == "brew" and files is None:
            entries.append(package.rsplit("/", 1)[-1])

    return entries


def main() -> int:
    """Validate CLI arguments and print a complete inventory or a concise error."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root", type=Path, help="Dotfiles repository directory")
    parser.add_argument("mode", choices=MODES)
    args = parser.parse_args()

    try:
        if args.mode == "links":
            entries = ["|".join(pair) for pair in link_inventory(args.root)]
        elif args.mode == "link-targets":
            entries = link_targets(args.root.resolve())
        elif args.mode.startswith("mise-"):
            entries = mise_inventory(args.root, args.mode)
        else:
            entries = brew_inventory(args.root, args.mode)
    except (KeyError, OSError, TypeError, ValueError) as error:
        print(f"Inventory error: {error}", file=sys.stderr)
        return 1

    for entry in entries:
        print(entry)
    return 0


if __name__ == "__main__":
    sys.exit(main())
