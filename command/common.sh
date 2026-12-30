# Small helpers. The paths they use are set by load_project.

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
    exec sudo -u "$DEPLOY_USER" -H -- \
        "$ROOT_DIR/bash.sh" "$ACTION" "--project=$PROJECT" "$@"
}

# Only one deploy or rollback at a time per project.
take_lock() {
    exec 9>"$STATE_DIR/deploy.lock"
    flock -n 9 || die "Another deploy or rollback of $PROJECT is already running."
}

require_commands() {
    local cmd
    for cmd in "$@"; do
        command -v "$cmd" >/dev/null || die "'$cmd' not found for user $(id -un)."
    done
}

require_initialised() {
    [[ -L "$APP_PATH" ]] || die "$PROJECT is not converted yet. Run: sudo deploy:init --project=$PROJECT"
    [[ -d "$REPO_DIR" ]] || die "$REPO_DIR is missing. Run: sudo deploy:init --project=$PROJECT"
    [[ -w "$PROJECT_DIR" && -w "$RELEASES_DIR" ]] || die "$(id -un) cannot write to $PROJECT_DIR."
}

record() {
    printf '%s %s\n' "$(date '+%F %T')" "$*" >>"$STATE_DIR/history.log"
}

# Let both the web user and the deploy user write to a path.
allow_web_writes() {
    local path="$1" rule="u:$WEB_USER:rwX,u:$DEPLOY_USER:rwX"
    setfacl -R -m "$rule" -- "$path"
    if [[ -d "$path" ]]; then
        find "$path" -type d -exec setfacl -d -m "$rule" -- {} +
    fi
}
