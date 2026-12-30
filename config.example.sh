# Defaults for every project. Anything here can be overridden for one project
# in projects/<name>.sh. No passwords or tokens belong in this file.
# This file is executed as Bash: keep it owned by root.

# Each project is one folder in here: /var/www/portal is --project=portal
PROJECTS_DIR="/var/www"

# Linux user that runs deployments. Not root.
DEPLOY_USER="deploy"

# User that PHP-FPM (and the queue workers) run as.
WEB_USER="www-data"

# Read once, by deploy:init. Leave empty to reuse the "origin" URL of the existing folder.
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
NPM_BUILD_SCRIPT="build"         # empty = no front end, skip npm
BUILD_MANIFEST="public/build/manifest.json"
KEEP_NODE_MODULES=false          # true only if you use server-side rendering

# Reloaded after each switch. Leave empty to skip.
PHP_FPM_SERVICE="php8.5-fpm"

# Checked after each switch; anything but HTTP 200 rolls back by itself.
# It goes straight to Nginx, not through Cloudflare. Empty = no check.
HEALTH_URL="http://127.0.0.1/up"
HEALTH_HOST=""                   # set it in projects/<name>.sh

# If node/npm come from nvm, add their folder here:
# export PATH="/home/deploy/.nvm/versions/node/v22.0.0/bin:$PATH"
