# Settings for the one project on this server. Several projects on the same
# server are not supported yet. No passwords or tokens belong in this file.
# This file is executed as Bash: keep it owned by root.

# The path Nginx, Supervisor and cron use. It becomes a symlink.
APP_PATH="/var/www/website"

# Linux user that runs deployments. Not root.
DEPLOY_USER="deploy"

# User that PHP-FPM (and the queue workers) run as.
WEB_USER="www-data"

# Leave empty to reuse the "origin" URL of the existing folder.
REPO_URL=""

# Things that must survive every release. Paths are relative to the app.
# Add any folder where users' uploads land outside storage/,
# for example "public/uploads".
SHARED_PATHS=(".env" "storage")

# Total release folders to keep: the live one + 2 to roll back to.
KEEP_RELEASES=3

# Laravel
PHP_BIN="php"
RUN_MIGRATIONS=true
RESTART_QUEUE=true

# Front end. The build must create BUILD_MANIFEST or the deploy stops.
NPM_BUILD_SCRIPT="build"
BUILD_MANIFEST="public/build/manifest.json"
KEEP_NODE_MODULES=false          # true only if you use server-side rendering

# Reloaded after each switch. Leave empty to skip.
PHP_FPM_SERVICE="php8.5-fpm"

# Checked after each switch; anything but HTTP 200 rolls back by itself.
# It goes straight to Nginx, not through Cloudflare. Empty = no check.
HEALTH_URL="http://127.0.0.1/up"
HEALTH_HOST="example.com"        # your server_name

# If node/npm come from nvm, add their folder here:
# export PATH="/home/deploy/.nvm/versions/node/v22.0.0/bin:$PATH"
