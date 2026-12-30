# Git: works the same for GitHub and Bitbucket.
#
# One bare copy of the repository is kept in <project>/.deploy/repo.git.
# Each deploy fetches only the new commits, then exports a clean folder.

fetch_branch() {
    local branch="$1"
    git check-ref-format --branch "$branch" >/dev/null 2>&1 \
        || die "Invalid branch name: $branch"
    git -C "$REPO_DIR" fetch --quiet origin "+refs/heads/$branch:refs/heads/$branch"
    info "$(git -C "$REPO_DIR" log -1 --format='%h %s' "refs/heads/$branch")"
}

export_branch() {
    local branch="$1" release="$2" commit
    commit="$(git -C "$REPO_DIR" rev-parse "refs/heads/$branch")"
    git -C "$REPO_DIR" archive "$commit" | tar -x -C "$release"
    printf '%s %s\n' "$branch" "$commit" >"$release/REVISION"
}
