#!/usr/bin/env bash
#
# Entry point. It only decides WHAT to run; the work is in command/*.sh.
#
#   deploy:main     --project=portal             build and release branch "main"
#   deploy:rollback --project=portal [version]   go back one release, or to a given one
#   deploy:list     --project=portal             show the releases of the project
#   deploy:init     --project=portal             one-time conversion of the folder
#
# --project is always required. It is the folder name in PROJECTS_DIR.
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
for file in common project github composer npm laravel deployment init; do
    # shellcheck source=/dev/null
    source "$ROOT_DIR/command/$file.sh"
done

# "deploy:main" -> "main". Calling "bash.sh main" directly also works.
name="$(basename -- "$0")"
if [[ "$name" == deploy:* ]]; then
    ACTION="${name#deploy:}"
else
    ACTION="${1:-}"
    shift || true
fi
if [[ -z "$ACTION" || "$ACTION" == -* ]]; then
    die "Usage: deploy:<branch>|rollback|list|init --project=<name>"
fi

parse_arguments "$@"
set -- "${ARGUMENTS[@]}"
if [[ "$ACTION" == rollback ]]; then allowed=1; else allowed=0; fi
[[ $# -le "$allowed" ]] || die "Unexpected argument: ${!#}. Nothing was changed."
load_project

# Leave the caller's folder: the deploy user may not be able to read it.
cd /

case "$ACTION" in
    init)     init_site ;;
    list)     list_releases ;;
    rollback) as_deploy_user "$@"; rollback_release "${1:-}" ;;
    *)        as_deploy_user; deploy_branch "$ACTION" ;;
esac
