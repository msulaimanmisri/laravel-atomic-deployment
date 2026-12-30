# Which project to work on. There is no default on purpose: a command
# without --project must never touch a site.

PROJECT=""
ARGUMENTS=()                  # what is left after --project is taken out

parse_arguments() {
    local value
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --project=*) value="${1#--project=}" ;;
            --project)   value="${2:-}"; [[ $# -lt 2 ]] || shift ;;
            -*)          die "Unknown option: $1. Nothing was changed." ;;
            *)           ARGUMENTS+=("$1"); shift; continue ;;
        esac
        shift
        [[ -n "$value" ]] || die_with_projects "--project needs a name. Nothing was changed."
        [[ -z "$PROJECT" ]] || die "--project was given twice. Nothing was changed."
        PROJECT="$value"
    done
    [[ -n "$PROJECT" ]] || die_with_projects "No project given. Nothing was changed."
}

# Projects that have both a settings file and a folder.
list_projects() {
    local file name found=false
    for file in "$ROOT_DIR"/projects/*.sh; do
        name="$(basename -- "$file" .sh)"
        [[ -f "$file" && -d "$PROJECTS_DIR/$name" ]] || continue
        printf '    %s\n' "$name"
        found=true
    done
    if [[ "$found" == false ]]; then
        printf '    (none yet: copy project.example.sh to projects/<name>.sh)\n'
    fi
}

die_with_projects() {
    {
        printf 'ERROR: %s\n' "$1"
        printf 'Usage: deploy:%s --project=<name>\n' "$ACTION"
        printf 'Projects on this server:\n'
        list_projects
    } >&2
    exit 1
}

# Check the project, load its settings over the defaults, and set the paths
# every other file uses.
load_project() {
    # No slashes and no leading dot, so the name cannot leave PROJECTS_DIR.
    [[ "$PROJECT" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] \
        || die "Invalid project name: $PROJECT. Nothing was changed."

    PROJECT_DIR="$PROJECTS_DIR/$PROJECT"          # /var/www/portal
    [[ -d "$PROJECT_DIR" ]] \
        || die_with_projects "$PROJECT_DIR does not exist. Nothing was changed."
    [[ -r "$ROOT_DIR/projects/$PROJECT.sh" ]] \
        || die_with_projects "Missing or unreadable $ROOT_DIR/projects/$PROJECT.sh. Nothing was changed."

    # shellcheck source=/dev/null
    source "$ROOT_DIR/projects/$PROJECT.sh"

    # Without the right host, Nginx may answer 200 from another project.
    [[ -z "$HEALTH_URL" || -n "$HEALTH_HOST" ]] \
        || die "Set HEALTH_HOST in $ROOT_DIR/projects/$PROJECT.sh. Nothing was changed."

    APP_PATH="$PROJECT_DIR/current"               # symlink to the live release
    RELEASES_DIR="$PROJECT_DIR/releases"
    SHARED_DIR="$PROJECT_DIR/shared"              # .env, storage
    STATE_DIR="$PROJECT_DIR/.deploy"              # Git cache, lock, history
    REPO_DIR="$STATE_DIR/repo.git"
}
