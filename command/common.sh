# Shared paths and small helpers.

SITE_DIR="$(dirname -- "$APP_PATH")"          # /var/www
SITE_NAME="$(basename -- "$APP_PATH")"        # website
SHARED_DIR="${APP_PATH}_shared"               # /var/www/website_shared
REPO_DIR="$SHARED_DIR/repo.git"

CURRENT_STEP="starting"

step() { CURRENT_STEP="$*"; printf '\n==> %s\n' "$*"; }
info() { printf '    %s\n' "$*"; }
warn() { printf '    WARNING: %s\n' "$*" >&2; }
die()  { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

# Root is switched to the deploy user, so Composer and npm scripts
# never run as root. Any other user is refused.
as_deploy_user() {
    [[ "$(id -un)" == "$DEPLOY_USER" ]] && return 0
    [[ "$EUID" -eq 0 ]] || die "Run this as '$DEPLOY_USER' or root."
    [[ "$DEPLOY_USER" != root ]] || die "DEPLOY_USER must not be root."
    exec sudo -u "$DEPLOY_USER" -H -- "$ROOT_DIR/bash.sh" "$@"
}

# Only one deploy or rollback at a time.
take_lock() {
    exec 9>"$SHARED_DIR/deploy.lock"
    flock -n 9 || die "Another deploy or rollback is already running."
}

require_commands() {
    local cmd
    for cmd in "$@"; do
        command -v "$cmd" >/dev/null || die "'$cmd' not found for user $(id -un)."
    done
}

require_initialised() {
    [[ -L "$APP_PATH" ]] || die "$APP_PATH is not a symlink yet. Run: sudo deploy:init"
    [[ -d "$REPO_DIR" ]] || die "$REPO_DIR is missing. Run: sudo deploy:init"
    [[ -w "$SITE_DIR" ]] || die "$(id -un) cannot write to $SITE_DIR."
}

record() {
    printf '%s %s\n' "$(date '+%F %T')" "$*" >>"$SHARED_DIR/history.log"
}

# Let both the web user and the deploy user write to a path.
allow_web_writes() {
    local path="$1" rule="u:$WEB_USER:rwX,u:$DEPLOY_USER:rwX"
    setfacl -R -m "$rule" -- "$path"
    if [[ -d "$path" ]]; then
        find "$path" -type d -exec setfacl -d -m "$rule" -- {} +
    fi
}
