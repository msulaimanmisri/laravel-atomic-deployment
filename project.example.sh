# Settings for one project. Copy to projects/<name>.sh, where <name> is the
# folder name in /var/www: projects/portal.sh is for /var/www/portal.
#
# Only write what differs from config.sh. No passwords or tokens in this file.
# It is executed as Bash: keep it owned by root.

# Required: the server_name of this project in Nginx.
HEALTH_HOST=""

# Needed when the project has its own deploy key (see README). Read by deploy:init.
# REPO_URL="git@github-portal:your-org/portal.git"

# Replaces the whole list, so keep .env and storage in it.
# SHARED_PATHS=(".env" "storage" "public/uploads")

# Another PHP version. Change both.
# PHP_BIN="php8.2"
# PHP_FPM_SERVICE="php8.2-fpm"

# No front end to build, for example an API.
# NPM_BUILD_SCRIPT=""
