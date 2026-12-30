# Composer: start from the live release's vendor folder, so only
# packages that changed in composer.lock are downloaded.

composer_install() {
    local release="$1"
    [[ -f "$release/composer.lock" ]] || die "composer.lock is not in the repository."
    if [[ -d "$APP_PATH/vendor" ]]; then
        mkdir -p "$release/vendor"
        cp -a --reflink=auto "$APP_PATH/vendor/." "$release/vendor/"
    fi
    (
        cd "$release"
        composer install --no-dev --prefer-dist --optimize-autoloader \
            --no-interaction --no-progress
    )
}
