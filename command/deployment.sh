# Release folders: create, switch, check, roll back, clean up.

BAD_MARK=".rolled-back"       # put in a release we rolled back from
NEW_RELEASE=""
SWITCHED=false

# Release names, oldest first. Only exact matches count, so
# website_shared or website_vue are never touched.
#
# Names use day-month-year (29122026), which does not sort by time: 01012027
# would come before 31122026. So sort on year-month-day, then the suffix.
releases() {
    local path name day format
    for path in "${APP_PATH}_v"*; do
        name="${path##*/}"
        [[ -d "$path" && ! -L "$path" ]] || continue
        [[ "${name#"${SITE_NAME}_v"}" =~ ^([0-9]{2})([0-9]{2})([0-9]{4})(_([0-9]+))?$ ]] || continue
        day="${BASH_REMATCH[3]}${BASH_REMATCH[2]}${BASH_REMATCH[1]}"; format=1
        # Folders from the first version of this tool are year-month-day
        # (20261229). Read as day-month-year their month would be 26.
        if (( 10#${BASH_REMATCH[2]} > 12 )); then
            day="${BASH_REMATCH[1]}${BASH_REMATCH[2]}${BASH_REMATCH[3]}"; format=0
        fi
        printf '%s %s %s %s\n' "$day" "$format" "${BASH_REMATCH[5]:-1}" "$name"
    done | sort -k1,1n -k2,2n -k3,3n | cut -d' ' -f4
}

live_release() { basename -- "$(readlink -- "$APP_PATH")"; }

# website_v29122026, then website_v29122026_2, _3 ...
next_release_name() {
    local base last
    base="${SITE_NAME}_v$(date +%d%m%Y)"
    last="$(releases | awk -v b="$base" '$0 == b || index($0, b "_") == 1' | tail -n 1)"
    if [[ -z "$last" ]]; then
        echo "$base"
    elif [[ "$last" == "$base" ]]; then
        echo "${base}_2"
    else
        echo "${base}_$(( ${last##*_} + 1 ))"
    fi
}

link_shared() {
    local release="$1" item
    for item in "${SHARED_PATHS[@]}"; do
        [[ -e "$SHARED_DIR/$item" ]] || die "$SHARED_DIR/$item does not exist."
        rm -rf -- "${release:?}/${item:?}"
        mkdir -p -- "$(dirname -- "$release/$item")"
        ln -s -- "$SHARED_DIR/$item" "$release/$item"
    done
}

# The atomic part. "ln -sfn" deletes and recreates the link, leaving a gap.
# Renaming a ready-made link over the old one is a single kernel operation.
switch_to() {
    local name="$1"
    rm -f -- "${APP_PATH:?}.next"
    ln -s -- "$SITE_DIR/$name" "$APP_PATH.next"
    mv -Tf -- "$APP_PATH.next" "$APP_PATH"
}

reload_services() {
    if [[ -n "$PHP_FPM_SERVICE" ]]; then
        sudo -n /usr/bin/systemctl reload "$PHP_FPM_SERVICE" \
            || warn "Could not reload $PHP_FPM_SERVICE (check the sudoers rule)."
    fi
    laravel_restart_queue
}

site_is_healthy() {
    local try code
    if [[ -z "$HEALTH_URL" ]]; then
        warn "HEALTH_URL is empty, so the site was not checked."
        return 0
    fi
    for try in 1 2 3 4 5; do
        code="$(curl -s -o /dev/null -w '%{http_code}' --noproxy '127.0.0.1,localhost' --max-time 10 \
            -H "Host: $HEALTH_HOST" -H 'X-Forwarded-Proto: https' "$HEALTH_URL" || true)"
        info "Try $try: HTTP $code"
        [[ "$code" == 200 ]] && return 0
        sleep 2
    done
    return 1
}

# Keep KEEP_RELEASES folders. Rolled-back releases go first, then the
# oldest. The live release is never removed.
prune_releases() {
    local live name bad=() good=() count=0 excess
    live="$(live_release)"
    while read -r name; do
        count=$(( count + 1 ))
        [[ "$name" == "$live" ]] && continue
        if [[ -e "$SITE_DIR/$name/$BAD_MARK" ]]; then bad+=("$name"); else good+=("$name"); fi
    done < <(releases)

    excess=$(( count - KEEP_RELEASES ))
    for name in "${bad[@]}" "${good[@]}"; do
        (( excess > 0 )) || break
        info "Deleting $name"
        rm -rf -- "${SITE_DIR:?}/${name:?}" || warn "Could not fully delete $name."
        excess=$(( excess - 1 ))
    done
}

# Runs on every exit, including Ctrl+C. A half-built release is removed.
cleanup_failed_build() {
    local status=$?
    if [[ "$status" -ne 0 && -n "$NEW_RELEASE" && "$SWITCHED" == false ]]; then
        printf '\nDEPLOY FAILED at: %s\n' "$CURRENT_STEP" >&2
        printf 'The live site was not switched. Still on: %s\n' "$(live_release)" >&2
        rm -rf -- "${SITE_DIR:?}/${NEW_RELEASE:?}"
        record "FAILED $NEW_RELEASE at: $CURRENT_STEP"
    fi
}

deploy_branch() {
    local branch="$1" previous release
    [[ "$KEEP_RELEASES" =~ ^[0-9]+$ && "$KEEP_RELEASES" -ge 2 ]] \
        || die "KEEP_RELEASES must be 2 or more, or there is nothing to roll back to."
    require_commands git composer node npm "$PHP_BIN" setfacl curl flock
    require_initialised
    take_lock
    previous="$(live_release)"

    step "Fetching $branch"
    fetch_branch "$branch"

    trap cleanup_failed_build EXIT
    trap 'exit 130' INT TERM HUP
    NEW_RELEASE="$(next_release_name)"
    release="$SITE_DIR/$NEW_RELEASE"

    step "Creating $NEW_RELEASE"
    mkdir -- "$release"
    export_branch "$branch" "$release"
    link_shared "$release"

    step "Composer";              composer_install "$release"
    step "npm and Vite";          npm_build "$release"
    step "Laravel caches";        laravel_prepare "$release"
    step "Database migrations";   laravel_migrate "$release"

    step "Switching $previous -> $NEW_RELEASE"
    SWITCHED=true
    switch_to "$NEW_RELEASE"
    reload_services

    step "Health check"
    if ! site_is_healthy; then
        warn "Unhealthy. Going back to $previous."
        switch_to "$previous"
        touch -- "$release/$BAD_MARK"
        reload_services
        record "AUTO-ROLLBACK $NEW_RELEASE -> $previous"
        warn "Database migrations were NOT undone."
        die "$NEW_RELEASE failed its health check. Kept in $release for inspection."
    fi
    record "DEPLOYED $NEW_RELEASE ($(cat "$release/REVISION"))"

    step "Cleaning up old releases (keeping $KEEP_RELEASES)"
    prune_releases

    printf '\nDONE. Live release: %s\n' "$NEW_RELEASE"
}

rollback_release() {
    local wanted="${1:-}" live name target=""
    require_commands "$PHP_BIN" curl flock
    require_initialised
    take_lock
    live="$(live_release)"

    if [[ -n "$wanted" ]]; then
        # Accept "29122026_2", "v29122026_2" or the full folder name.
        wanted="${wanted#"${SITE_NAME}_"}"; wanted="${SITE_NAME}_v${wanted#v}"
        while read -r name; do
            if [[ "$name" == "$wanted" ]]; then target="$name"; fi
        done < <(releases)
        [[ -n "$target" ]] || die "No such release: $wanted (see deploy:list)"
        [[ "$target" != "$live" ]] || die "$target is already live."
    else
        # Newest release older than the live one that was not itself bad.
        while read -r name; do
            [[ "$name" == "$live" ]] && break
            [[ -e "$SITE_DIR/$name/$BAD_MARK" ]] || target="$name"
        done < <(releases)
        [[ -n "$target" ]] || die "There is no older release to go back to."
    fi

    step "Switching $live -> $target"
    switch_to "$target"
    rm -f -- "${SITE_DIR:?}/${target:?}/${BAD_MARK:?}"
    # Only going back means the live release was bad; going forward does not.
    if [[ "$(releases | grep -Fx -e "$live" -e "$target" | sed -n 1p)" == "$target" ]]; then
        touch -- "$SITE_DIR/$live/$BAD_MARK"
    fi
    reload_services
    record "ROLLBACK $live -> $target"

    step "Health check"
    site_is_healthy || die "$target is live but NOT healthy. Check the logs now."
    warn "Only code was rolled back. Database migrations were not undone."
    printf '\nDONE. Live release: %s\n' "$target"
}

list_releases() {
    local live name note
    [[ -L "$APP_PATH" ]] || die "$APP_PATH is not a symlink yet. Run: sudo deploy:init"
    live="$(live_release)"
    while read -r name; do
        note=""
        if [[ -e "$SITE_DIR/$name/$BAD_MARK" ]]; then note="(rolled back)"; fi
        if [[ "$name" == "$live" ]]; then note="<- live"; fi
        printf '%-28s %-48s %s\n' "$name" \
            "$(cat "$SITE_DIR/$name/REVISION" 2>/dev/null || echo 'original folder')" "$note"
    done < <(releases)
}
