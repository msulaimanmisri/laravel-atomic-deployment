# One-time conversion of the existing folder. Run as root.
# Everything that can fail is checked before anything is moved.

# The new structure is prepared here, next to the project, so that putting it
# in place is only a few renames on the same disk.
STAGE_DIR=""
FIRST_RELEASE=""

# Links to these keep the old paths working until Nginx, Supervisor and cron
# use the new ones.
OLD_PATH_LINKS=(public artisan storage)

# Read only: without the option, "git status" may rewrite the index.
git_in_live() { sudo -u "$(stat -c %U "$PROJECT_DIR/.git")" -H git --no-optional-locks -C "$PROJECT_DIR" "$@"; }

# Files on the server that are not in Git will not be in new releases.
list_files_git_does_not_have() {
    local line path item skip
    git_in_live -c core.quotePath=false status --porcelain --ignored | while IFS= read -r line; do
        path="${line:3}"; path="${path%/}"; skip=false
        for item in "${SHARED_PATHS[@]}" vendor node_modules public/build public/hot \
                    public/storage bootstrap/cache; do
            if [[ "$path" == "$item" || "$path" == "$item"/* ]]; then skip=true; fi
        done
        [[ "$skip" == true ]] || printf '      %s\n' "$line"
    done
}

# Warn about Nginx files that serve this project without $realpath_root.
check_nginx() {
    local file found=false
    [[ -d /etc/nginx ]] || return 0
    while IFS= read -r file; do
        found=true
        grep -qF 'realpath_root' "$file" \
            || warn "$file does not use \$realpath_root (ignore this if an included snippet does; see README)."
    done < <(grep -RlE "${PROJECT_DIR//./\\.}/(current/)?public([^A-Za-z0-9_-]|\$)" /etc/nginx 2>/dev/null \
                | while IFS= read -r file; do readlink -f -- "$file"; done | sort -u)
    [[ "$found" == true ]] || warn "No file in /etc/nginx mentions $PROJECT_DIR/public."
}

prepare_stage() {
    local url="$1" item
    install -d -o "$DEPLOY_USER" -g "$WEB_USER" -m 0755 "$STAGE_DIR" "$STAGE_DIR/releases"
    install -d -o "$DEPLOY_USER" -g "$WEB_USER" -m 0750 "$STAGE_DIR/shared" "$STAGE_DIR/.deploy"
    sudo -u "$DEPLOY_USER" -H git init --quiet --bare "$STAGE_DIR/.deploy/repo.git"
    chmod 0700 "$STAGE_DIR/.deploy/repo.git"
    sudo -u "$DEPLOY_USER" -H git -C "$STAGE_DIR/.deploy/repo.git" remote add origin "$url"

    for item in "${SHARED_PATHS[@]}"; do
        if [[ "$item" == */* ]]; then
            sudo -u "$DEPLOY_USER" mkdir -p -- "$(dirname -- "$STAGE_DIR/shared/$item")"
        fi
    done

    ln -s -- "releases/$FIRST_RELEASE" "$STAGE_DIR/current"
    chown -h "$DEPLOY_USER:$WEB_USER" -- "$STAGE_DIR/current"
    for item in "${OLD_PATH_LINKS[@]}"; do
        if [[ -e "$PROJECT_DIR/$item" ]]; then ln -s -- "current/$item" "$STAGE_DIR/$item"; fi
    done
}

# The code goes to the deploy user, readable by the web user. Shared items are
# handled apart: the site is writing to them.
set_permissions() {
    local item skip=()
    for item in "${SHARED_PATHS[@]}"; do skip+=(-path "$PROJECT_DIR/$item" -o); done
    find "$PROJECT_DIR" \( "${skip[@]}" -false \) -prune -o \
        -exec chown -h "$DEPLOY_USER:$WEB_USER" -- {} +
    find "$PROJECT_DIR" \( "${skip[@]}" -false \) -prune -o \
        ! -type l -exec chmod g+rX -- {} +

    for item in "${SHARED_PATHS[@]}"; do
        if [[ -d "$PROJECT_DIR/$item" ]]; then
            allow_web_writes "$PROJECT_DIR/$item"
        else
            chown "$DEPLOY_USER:$WEB_USER" -- "$PROJECT_DIR/$item"
            chmod 0640 -- "$PROJECT_DIR/$item"
        fi
    done
    if [[ -d "$PROJECT_DIR/bootstrap/cache" ]]; then allow_web_writes "$PROJECT_DIR/bootstrap/cache"; fi
}

# From the first rename to the last, the site has no folder.
swap_in_stage() {
    local release="$STAGE_DIR/releases/$FIRST_RELEASE" item
    mv -T -- "$PROJECT_DIR" "$release"
    for item in "${SHARED_PATHS[@]}"; do
        mv -T -- "$release/$item" "$STAGE_DIR/shared/$item"
        ln -s -- "$SHARED_DIR/$item" "$release/$item"
    done
    mv -T -- "$STAGE_DIR" "$PROJECT_DIR"
}

# Runs on every exit, including Ctrl+C. After a finished swap the stage folder
# is gone and there is nothing to undo.
undo_unfinished_swap() {
    local status=$? release="$STAGE_DIR/releases/$FIRST_RELEASE" item
    [[ -d "$STAGE_DIR" ]] || return 0
    trap '' INT TERM HUP
    printf '\nINIT FAILED at: %s\n' "$CURRENT_STEP" >&2

    if [[ -d "$release" ]]; then
        for item in "${SHARED_PATHS[@]}"; do
            [[ -e "$STAGE_DIR/shared/$item" ]] || continue
            # Only our own link can be here; the real item is in shared/.
            if [[ -L "$release/$item" ]]; then unlink "$release/$item" || true; fi
            mv -T -- "$STAGE_DIR/shared/$item" "$release/$item" || true
        done
        mv -T -- "$release" "$PROJECT_DIR" || true
    fi

    # Delete the stage only once every original file is back in the project.
    if [[ -d "$release" || ! -d "$PROJECT_DIR/.git" ]]; then
        printf 'COULD NOT RESTORE %s. Its files are safe in %s\n' "$PROJECT_DIR" "$STAGE_DIR" >&2
        exit "$status"
    fi
    for item in "${SHARED_PATHS[@]}"; do
        if [[ -e "$STAGE_DIR/shared/$item" ]]; then
            printf 'COULD NOT RESTORE %s. It is safe in %s\n' "$item" "$STAGE_DIR/shared" >&2
            exit "$status"
        fi
    done
    rm -rf -- "${PROJECTS_DIR:?}/.${PROJECT:?}.deploy-init"
    printf 'The original folder is in place: %s\n' "$PROJECT_DIR" >&2
    exit "$status"
}

# The original folder has a new path. Fix what remembers the old one.
repair_moved_release() {
    local release="$RELEASES_DIR/$FIRST_RELEASE" name link target
    # Cached config and routes contain full paths. Laravel works without them.
    for name in config events routes-v7; do
        rm -f -- "${release:?}/bootstrap/cache/${name:?}.php"
    done
    # For example public/storage -> /var/www/portal/storage/app/public
    while IFS= read -r link; do
        target="$(readlink -- "$link")"
        if [[ "$target" == "$PROJECT_DIR"/* && "$target" != "$SHARED_DIR"/* ]]; then
            ln -sfnT -- "$release/${target#"$PROJECT_DIR"/}" "$link"
        fi
    done < <(find "$release/public" -maxdepth 1 -type l 2>/dev/null)

    # PHP-FPM and the queue workers still remember files at the old path.
    if [[ -n "$PHP_FPM_SERVICE" ]]; then
        systemctl reload "$PHP_FPM_SERVICE" || warn "Could not reload $PHP_FPM_SERVICE. Reload it now."
    fi
    if [[ "$RESTART_QUEUE" == true ]]; then
        # shellcheck disable=SC2016
        sudo -u "$DEPLOY_USER" -H sh -c 'cd "$1" && "$2" artisan queue:restart --no-interaction' \
            sh "$APP_PATH" "$PHP_BIN" || warn "queue:restart failed. Restart the workers by hand."
    fi
}

init_site() {
    local item url answer extra disk
    [[ "$EUID" -eq 0 ]] || die "Run this one as root: sudo deploy:init --project=$PROJECT"
    [[ ! -L "$PROJECT_DIR" ]] || die "$PROJECT_DIR is a symlink. It must be the real project folder."
    [[ ! -L "$APP_PATH" ]] || die "$PROJECT is already converted. Nothing to do."
    [[ -d "$PROJECT_DIR/.git" ]] || die "$PROJECT_DIR is not a Git checkout."
    [[ "$DEPLOY_USER" != root ]] || die "DEPLOY_USER must not be root."
    id "$DEPLOY_USER" >/dev/null || die "Create the user first: adduser $DEPLOY_USER"
    id "$WEB_USER" >/dev/null || die "WEB_USER '$WEB_USER' does not exist."
    require_commands git setfacl sudo curl "$PHP_BIN"

    step "Checking $PROJECT (nothing is changed yet)"
    STAGE_DIR="$PROJECTS_DIR/.$PROJECT.deploy-init"
    [[ ! -e "$STAGE_DIR" ]] \
        || die "$STAGE_DIR is left over from an earlier attempt. Check it for your files first."
    disk="$(stat -c %d "$PROJECTS_DIR")"
    [[ "$(stat -c %d "$PROJECT_DIR")" == "$disk" ]] \
        || die "$PROJECT_DIR is on another disk, so it cannot be moved instantly."
    for item in "${SHARED_PATHS[@]}"; do
        [[ -e "$PROJECT_DIR/$item" ]] || die "$PROJECT_DIR/$item does not exist. Fix SHARED_PATHS."
        [[ ! -L "$PROJECT_DIR/$item" ]] \
            || die "$PROJECT_DIR/$item is already a symlink. Sort that out by hand first."
        [[ "$(stat -c %d "$PROJECT_DIR/$item")" == "$disk" ]] \
            || die "$PROJECT_DIR/$item is on another disk, so it cannot be moved instantly."
    done

    url="${REPO_URL:-$(git_in_live remote get-url origin)}"
    sudo -u "$DEPLOY_USER" -H env GIT_TERMINAL_PROMPT=0 \
        git ls-remote --heads -- "$url" >/dev/null \
        || die "$DEPLOY_USER cannot read the repository. Give that user a read-only deploy key."
    info "$DEPLOY_USER can read the repository."
    check_nginx

    FIRST_RELEASE="$(next_release_name)"
    extra="$(list_files_git_does_not_have)"
    if [[ -n "$extra" ]]; then
        warn "These are changed or missing in Git, so new releases will NOT have them:"
        printf '%s\n' "$extra"
        info "If any is an upload folder, answer no and add it to SHARED_PATHS."
    fi

    printf '\n    Plan:\n'
    info "own   the code is given to $DEPLOY_USER:$WEB_USER"
    info "move  $PROJECT_DIR -> $RELEASES_DIR/$FIRST_RELEASE"
    for item in "${SHARED_PATHS[@]}"; do info "move  $PROJECT_DIR/$item -> $SHARED_DIR/$item"; done
    info "link  $APP_PATH -> releases/$FIRST_RELEASE"
    info "link  the old public, artisan and storage paths, until Nginx is updated"
    info "clear the cached config and routes, reload PHP-FPM, restart the queue"
    info "The site is unavailable for a moment during the moves."
    read -r -p "    Continue? Type yes: " answer || true
    [[ "$answer" == yes ]] || die "Cancelled. Nothing was changed."

    trap undo_unfinished_swap EXIT
    trap 'exit 130' INT TERM HUP

    step "Preparing the new structure"
    prepare_stage "$url"

    step "Setting permissions"
    set_permissions

    step "Moving $PROJECT into the new structure"
    swap_in_stage
    repair_moved_release

    step "Health check"
    site_is_healthy || warn "The site is NOT healthy. Check the logs; README explains how to undo this."

    printf '\nDONE. %s -> releases/%s\n' "$APP_PATH" "$FIRST_RELEASE"
    printf '\nNow update these paths:\n'
    info "Nginx root          $APP_PATH/public"
    info "Supervisor, cron    $APP_PATH/artisan"
    printf '\nThen remove the temporary links to the old paths:\n'
    info "cd $PROJECT_DIR && sudo unlink public; sudo unlink artisan; sudo unlink storage"
    printf '\nCheck the site, then run: deploy:main --project=%s\n' "$PROJECT"
}
