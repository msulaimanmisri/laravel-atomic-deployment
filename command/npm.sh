# npm and Vite.

npm_build() {
    local release="$1"
    [[ -f "$release/package-lock.json" ]] || die "package-lock.json is not in the repository."
    (
        cd "$release"
        # Vite is a devDependency, so dev packages are needed to build.
        npm ci --include=dev --no-audit --no-fund
        npm run "$NPM_BUILD_SCRIPT"
    )
    [[ -s "$release/$BUILD_MANIFEST" ]] || die "The build did not create $BUILD_MANIFEST."
    if [[ "$KEEP_NODE_MODULES" != true ]]; then
        rm -rf -- "${release:?}/node_modules"
    fi
}
