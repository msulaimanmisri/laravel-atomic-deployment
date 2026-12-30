# One-time conversion of the existing folder. Run as root.
# Everything that can fail is checked before anything is moved.

git_in_live() { sudo -u "$(stat -c %U "$APP_PATH/.git")" -H git -C "$APP_PATH" "$@"; }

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

init_site() {
    local item url first answer extra
    [[ "$EUID" -eq 0 ]] || die "Run this one as root: sudo deploy:init"
    [[ ! -L "$APP_PATH" ]] || die "$APP_PATH is already a symlink. Nothing to do."
    [[ -d "$APP_PATH/.git" ]] || die "$APP_PATH is not a Git checkout."
    [[ "$DEPLOY_USER" != root ]] || die "DEPLOY_USER must not be root."
    id "$DEPLOY_USER" >/dev/null || die "Create the user first: adduser $DEPLOY_USER"
    id "$WEB_USER" >/dev/null || die "WEB_USER '$WEB_USER' does not exist."
    require_commands git setfacl sudo

    step "Checking (nothing is changed yet)"
    for item in "${SHARED_PATHS[@]}"; do
        [[ -e "$APP_PATH/$item" ]] || die "$APP_PATH/$item does not exist. Fix SHARED_PATHS."
        if [[ -L "$APP_PATH/$item" ]]; then
            [[ "$(readlink -- "$APP_PATH/$item")" == "$SHARED_DIR/$item" ]] \
                || die "$APP_PATH/$item is already a symlink. Sort that out by hand first."
        elif [[ -e "$SHARED_DIR/$item" ]]; then
            die "$SHARED_DIR/$item already exists. Move it away first."
        elif [[ "$(stat -c %d "$APP_PATH/$item")" != "$(stat -c %d "$SITE_DIR")" ]]; then
            die "$APP_PATH/$item is on another disk, so it cannot be moved instantly."
        fi
    done

    url="${REPO_URL:-$(git_in_live remote get-url origin)}"
    sudo -u "$DEPLOY_USER" -H env GIT_TERMINAL_PROMPT=0 \
        git ls-remote --heads -- "$url" >/dev/null \
        || die "$DEPLOY_USER cannot read the repository. Give that user a read-only deploy key."
    info "$DEPLOY_USER can read the repository."

    if [[ -d /etc/nginx ]] && ! grep -RqsF 'realpath_root' /etc/nginx; then
        warn "Nginx does not use \$realpath_root. Change it before the first deploy (see README)."
    fi

    first="$(next_release_name)"
    extra="$(list_files_git_does_not_have)"
    if [[ -n "$extra" ]]; then
        warn "These are changed or missing in Git, so new releases will NOT have them:"
        printf '%s\n' "$extra"
        info "If any is an upload folder, answer no and add it to SHARED_PATHS."
    fi

    printf '\n    Plan:\n'
    for item in "${SHARED_PATHS[@]}"; do info "move  $APP_PATH/$item -> $SHARED_DIR/$item"; done
    info "move  $APP_PATH -> $SITE_DIR/$first"
    info "link  $APP_PATH -> $SITE_DIR/$first"
    info "own   $first is given to $DEPLOY_USER:$WEB_USER"
    info "allow $DEPLOY_USER to create and rename items in $SITE_DIR"
    read -r -p "    Continue? Type yes: " answer || true
    [[ "$answer" == yes ]] || die "Cancelled. Nothing was changed."

    step "Creating $SHARED_DIR"
    install -d -o "$DEPLOY_USER" -g "$WEB_USER" -m 0750 "$SHARED_DIR"
    if [[ ! -d "$REPO_DIR" ]]; then
        sudo -u "$DEPLOY_USER" -H git init --quiet --bare "$REPO_DIR"
        chmod 0700 "$REPO_DIR"
        sudo -u "$DEPLOY_USER" -H git -C "$REPO_DIR" remote add origin "$url"
    fi
    setfacl -m "u:$DEPLOY_USER:rwx" -- "$SITE_DIR"

    step "Moving shared files"
    for item in "${SHARED_PATHS[@]}"; do
        [[ -L "$APP_PATH/$item" ]] && continue
        # Permissions first, so the site can write during and after the move.
        if [[ -d "$APP_PATH/$item" ]]; then
            allow_web_writes "$APP_PATH/$item"
        else
            chown "$DEPLOY_USER:$WEB_USER" -- "$APP_PATH/$item"
            chmod 0640 -- "$APP_PATH/$item"
        fi
        if [[ "$item" == */* ]]; then
            sudo -u "$DEPLOY_USER" mkdir -p -- "$(dirname -- "$SHARED_DIR/$item")"
        fi
        ln -s -- "$SHARED_DIR/$item" "$APP_PATH/$item.next"
        mv -T -- "$APP_PATH/$item" "$SHARED_DIR/$item"
        mv -T -- "$APP_PATH/$item.next" "$APP_PATH/$item"
        info "$item"
    done

    step "Turning $APP_PATH into a symlink"
    if [[ -d "$APP_PATH/bootstrap/cache" ]]; then allow_web_writes "$APP_PATH/bootstrap/cache"; fi
    chown -hR "$DEPLOY_USER:$WEB_USER" -- "$APP_PATH"
    chmod -R g+rX -- "$APP_PATH"
    ln -s -- "$SITE_DIR/$first" "$APP_PATH.next"
    mv -T -- "$APP_PATH" "$SITE_DIR/$first"
    mv -T -- "$APP_PATH.next" "$APP_PATH"

    printf '\nDONE. %s -> %s\nOpen the site and check it, then run deploy:main\n' "$APP_PATH" "$first"
}
