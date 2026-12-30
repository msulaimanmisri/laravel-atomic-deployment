# Laravel commands. Each one runs inside the given release folder.

artisan() {
    local release="$1"; shift
    ( cd "$release" && "$PHP_BIN" artisan "$@" --no-interaction )
}

laravel_prepare() {
    local release="$1" views="$1/bootstrap/cache/views"
    # Compiled views live inside the release. In the shared storage folder,
    # view:cache would wipe the views the live site is using.
    mkdir -p "$views"
    artisan "$release" storage:link --force
    VIEW_COMPILED_PATH="$views" artisan "$release" optimize
    allow_web_writes "$release/bootstrap/cache"
}

laravel_migrate() {
    local release="$1"
    if [[ "$RUN_MIGRATIONS" == true ]]; then
        artisan "$release" migrate --force
    else
        info "Skipped (RUN_MIGRATIONS=false)"
    fi
}

# Workers finish their current job, exit, and Supervisor starts them
# again from the new release.
laravel_restart_queue() {
    [[ "$RESTART_QUEUE" == true ]] || return 0
    artisan "$APP_PATH" queue:restart || warn "queue:restart failed; workers still run the old code."
}
