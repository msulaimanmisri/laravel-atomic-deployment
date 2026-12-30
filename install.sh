#!/usr/bin/env bash
# Usage: sudo ./install.sh [branch ...]      (default: main)
# Safe to run again after an update; your config.sh and projects/ are kept.
set -euo pipefail

[[ "$EUID" -eq 0 ]] || { echo "Run with sudo." >&2; exit 1; }

source_dir="$(dirname -- "$(readlink -f -- "$0")")"
target="/usr/local/bin/atomic-deploy"
[[ $# -gt 0 ]] || set -- main

install -d -o root -g root -m 0755 "$target" "$target/command" "$target/projects"
install -o root -g root -m 0755 "$source_dir/bash.sh" "$target/bash.sh"
install -o root -g root -m 0644 "$source_dir"/command/*.sh "$target/command/"
install -o root -g root -m 0644 "$source_dir/config.example.sh" "$source_dir/project.example.sh" "$target/"
[[ -e "$target/config.sh" ]] || install -o root -g root -m 0644 "$source_dir/config.example.sh" "$target/config.sh"

for name in init list rollback "$@"; do
    ln -sfn "$target/bash.sh" "/usr/local/bin/deploy:$name"
    echo "Installed deploy:$name"
done

echo
echo "Next:"
echo "  1. Check the defaults in $target/config.sh"
echo "  2. Add each project: sudo cp $target/project.example.sh $target/projects/<name>.sh"
