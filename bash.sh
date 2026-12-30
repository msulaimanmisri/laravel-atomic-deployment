#!/usr/bin/env bash
#
# Entry point. It only decides WHAT to run; the work is in command/*.sh.
#
#   deploy:main                 build and release the branch "main"
#   deploy:rollback [version]   go back one release, or to a given one
#   deploy:list                 show the releases on this server
#   deploy:init                 one-time conversion of the existing folder
#
# Each deploy:<name> in /usr/local/bin is a symlink to this file.

set -Eeuo pipefail
umask 022

ROOT_DIR="$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")"

[[ -r "$ROOT_DIR/config.sh" ]] || {
    echo "Missing or unreadable $ROOT_DIR/config.sh (copy config.example.sh)" >&2
    exit 1
}

# shellcheck source=/dev/null
source "$ROOT_DIR/config.sh"
for file in common github composer npm laravel deployment init; do
    # shellcheck source=/dev/null
    source "$ROOT_DIR/command/$file.sh"
done

# "deploy:main" -> "main". Calling "bash.sh main" directly also works.
name="$(basename -- "$0")"
if [[ "$name" == deploy:* ]]; then
    action="${name#deploy:}"
else
    action="${1:-}"
    shift || true
fi

# Leave the caller's folder: the deploy user may not be able to read it.
cd /

case "$action" in
    "")       die "Usage: deploy:<branch> | deploy:rollback [version] | deploy:list | deploy:init" ;;
    init)     init_site ;;
    list)     list_releases ;;
    rollback) as_deploy_user rollback "$@"; rollback_release "${1:-}" ;;
    *)        as_deploy_user "$action"; deploy_branch "$action" ;;
esac
