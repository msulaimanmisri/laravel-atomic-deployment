# npm and Vite.

npm_build() {
    local release="$1"
    if [[ -z "$NPM_BUILD_SCRIPT" ]]; then
        info "Skipped (NPM_BUILD_SCRIPT is empty)"
        return 0
    fi
    [[ -f "$release/package-lock.json" ]] || die "package-lock.json is not in the repository."
    (
        cd "$release" || exit 1
        # Vite is a devDependency, so dev packages are needed to build.
        npm ci --include=dev --no-audit --no-fund
        npm run "$NPM_BUILD_SCRIPT"
    )
    [[ -s "$release/$BUILD_MANIFEST" ]] || die "The build did not create $BUILD_MANIFEST."
    if [[ "$KEEP_NODE_MODULES" != true ]]; then
        rm -rf -- "${release:?}/node_modules"
    fi
}
