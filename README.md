# atomic-deploy

Bash scripts that deploy Laravel projects to your own Linux server, without
taking the site down while a new version is being built.

Running `git pull`, `composer install` and `npm run build` inside a live folder
means visitors can hit a half-updated site, and a failed build leaves it broken.
atomic-deploy builds each version in its own folder instead. The live site is
untouched until the new version is ready, then a single symlink is switched to it.

- **Failed builds never go live.** If a step fails before the switch, the site
  stays on the current code. Migrations that already ran are not undone.
- **Automatic rollback.** If the new version fails its health check, the site
  goes back to the previous one.
- **Quick manual rollback.** Recent releases are kept on the server, so going back
  needs no rebuild.
- **One or many projects.** The same install and commands work for a production
  server with one project and a staging server with several.

It needs Nginx, PHP-FPM, Git, Composer and, for projects with a front end, Node.js
and npm. Each project must be a Git checkout in `/var/www`.

## Commands

| Command | What it does |
|---|---|
| `deploy:main --project=portal` | Build branch `main` in a new folder, then switch to it |
| `deploy:rollback --project=portal` | Go back one release |
| `deploy:rollback --project=portal v29122026_2` | Go to a specific release |
| `deploy:list --project=portal` | Show releases and which one is live |
| `sudo deploy:init --project=portal` | One-time conversion of the existing folder |

`--project` is always required and there is no default, even with one project on
the server. Its value is the folder name in `/var/www`. Without it, or with a
project that does not exist, nothing is changed and the known projects are listed.

```
/var/www/
├── portal/
│   ├── current -> releases/v30122026   live release (Nginx uses this)
│   ├── releases/
│   │   ├── v29122026/
│   │   ├── v29122026_2/                second release that day
│   │   └── v30122026/
│   ├── shared/                         .env and storage, kept between releases
│   └── .deploy/                        Git cache, lock, history.log
└── inventory/
    └── (same structure)
```

Projects share nothing: each has its own releases, `.env`, `storage`, lock and history.

## Before you start

There are two parts:

| Part | How often | What it does |
|---|---|---|
| [Part A](#part-a-set-up-the-server) | Once per server | Installs the `deploy:...` commands |
| [Part B](#part-b-add-a-project) | Once per project | Makes one project ready for those commands |

A staging server with three projects needs Part A once and Part B three times.
Do it on staging first.

**Where to run the commands.** On the server, unless a step says otherwise. Log in
over SSH with your own account, which must be allowed to use `sudo`. You can be in
**any folder**: the commands use full paths, so no `cd` is needed. You do not need
to log in as `root` or as `deploy`.

**Names used in the examples.** Replace them with your own:

| Example | Meaning |
|---|---|
| `portal` | Folder name of the project in `/var/www`. Use exactly the same name everywhere |
| `portal.example.com` | Domain of the project (`server_name` in Nginx) |
| `your-user@your-server` | Your login name and the address of the server |
| `your-org/portal` | The project's repository on GitHub |
| `php8.5` | PHP version of the project. Check with `ls /etc/php` |

**Where things are on the server:**

| Path | What it is |
|---|---|
| `~/laravel-atomic-deployment` | The download of this repository, used to install and update |
| `/var/www/portal` | Your Laravel project |
| `/usr/local/bin/atomic-deploy/config.sh` | Default settings for all projects |
| `/usr/local/bin/atomic-deploy/projects/portal.sh` | Settings for `portal` only |
| `/home/deploy/.ssh/` | Keys the `deploy` user uses to read GitHub |

## Part A: Set up the server

Once per server.

### A1. Log in to your server and download atomic-deploy

atomic-deploy is installed **on the server**, not on your own computer. Open a
terminal on your computer and log in to the server:

```bash
ssh your-user@your-server
```

Everything from here on is typed in that server session. Install Git, then download
this repository into your home folder on the server:

```bash
sudo apt update && sudo apt install git
git clone https://github.com/msulaimanmisri/laravel-atomic-deployment.git ~/laravel-atomic-deployment
```

The files are now in `~/laravel-atomic-deployment`. Later steps use that folder.

This only downloads the files. The commands are installed in A5.

### A2. Create the `deploy` user

This Linux user builds the releases, so that Composer and npm never run as root.

```bash
sudo apt install acl
sudo adduser --disabled-password --gecos "" deploy
```

### A3. Let `deploy` reload PHP-FPM

PHP-FPM must be reloaded after each deploy. This gives `deploy` that one permission
and nothing else. Open a new rules file:

```bash
sudo visudo -f /etc/sudoers.d/atomic-deploy
```

Add one line for each PHP version your projects use, then save:

```
deploy ALL=(root) NOPASSWD: /usr/bin/systemctl reload php8.5-fpm
```

### A4. Let running requests finish during a reload

Open the PHP-FPM settings:

```bash
sudo nano /etc/php/8.5/fpm/php-fpm.conf
```

Find `process_control_timeout`, remove the `;` in front of it, and set:

```ini
process_control_timeout = 30s
```

Restart PHP-FPM at a quiet time. Repeat this step for each PHP version.

```bash
sudo systemctl restart php8.5-fpm
```

### A5. Install the commands

`main` is the branch you want to deploy. This creates the `deploy:main` command.

```bash
sudo bash ~/laravel-atomic-deployment/install.sh main
```

To deploy other branches too, list them all: `install.sh main staging` also creates
`deploy:staging`. You can run the installer again later; your settings are kept.

### A6. Check the default settings

```bash
sudo nano /usr/local/bin/atomic-deploy/config.sh
```

Check at least `PHP_FPM_SERVICE`: it must be the PHP version most of your projects
use. Leave `HEALTH_HOST` empty here; it is set per project in Part B.

## Part B: Add a project

Once for each project. The example adds `/var/www/portal`. For a second project,
such as `/var/www/inventory`, do all of Part B again with `inventory` instead of `portal`.

### B1. Check that the project is ready

The project must already be on the server and working, cloned with Git, with its own
`.env` and its own database. These must both exist:

```bash
sudo ls -d /var/www/portal/.git /var/www/portal/.env
```

The health check page must answer `200`:

```bash
curl -s -o /dev/null -w '%{http_code}\n' -H 'Host: portal.example.com' http://127.0.0.1/up
```

| Result | What to do |
|---|---|
| `200` | Continue |
| `301` or `302` | Nginx redirects to HTTPS. In B4, also set `HEALTH_URL="https://portal.example.com/up"` |
| `404` | The app has no `/up` page (Laravel 10 and older). Add a route that returns 200, or set `HEALTH_URL` in B4 to a page that does |

Do not skip this. If the health check does not return 200, every deploy is rolled back.

### B2. Make a backup

Copy the project folder, including `.env` and `storage`, to `/root`:

```bash
sudo cp -a /var/www/portal /root/portal-backup
```

Back up the database as well. For MySQL, with the user and database name from `.env`:

```bash
mysqldump -u your-db-user -p your-database > ~/portal-backup.sql
```

### B3. Give the `deploy` user access to the repository

`deploy` needs an SSH key to download the code. GitHub accepts a deploy key on one
repository only, so each project gets its own key.

**1. Create the key.** Press Enter twice when asked for a passphrase, to leave it empty.

```bash
sudo -u deploy mkdir -p -m 700 /home/deploy/.ssh
sudo -u deploy ssh-keygen -t ed25519 -f /home/deploy/.ssh/portal
```

**2. Show the public key** and copy the whole line:

```bash
sudo cat /home/deploy/.ssh/portal.pub
```

**3. Add it on GitHub**, in your browser: open the `portal` repository, then
**Settings > Deploy keys > Add deploy key**. Paste the line and leave
**Allow write access** off.

**4. Tell SSH when to use this key.** Open the SSH settings of `deploy`:

```bash
sudo -u deploy nano /home/deploy/.ssh/config
```

Add this block at the end and save. `github-portal` is a nickname you choose here
and use again in B4. Each project gets its own block.

```
Host github-portal
    HostName github.com
    User git
    IdentityFile /home/deploy/.ssh/portal
    IdentitiesOnly yes
```

**5. Test it.** Type `yes` if it asks about the host key. It must print a list of branches.

```bash
sudo -u deploy -H git ls-remote --heads git@github-portal:your-org/portal.git
```

### B4. Create the settings file of the project

The file name must be the folder name plus `.sh`: `/var/www/portal` needs `portal.sh`.

```bash
sudo cp /usr/local/bin/atomic-deploy/project.example.sh /usr/local/bin/atomic-deploy/projects/portal.sh
sudo nano /usr/local/bin/atomic-deploy/projects/portal.sh
```

Fill in these two:

```bash
HEALTH_HOST="portal.example.com"
REPO_URL="git@github-portal:your-org/portal.git"
```

Add these only if they apply:

| Situation | Add |
|---|---|
| Users upload files outside `storage/` | `SHARED_PATHS=(".env" "storage" "public/uploads")` |
| Different PHP version from `config.sh` | `PHP_BIN="php8.2"` and `PHP_FPM_SERVICE="php8.2-fpm"` |
| No front end to build, such as an API | `NPM_BUILD_SCRIPT=""` |

### B5. Convert the project folder

This turns `/var/www/portal` into the structure shown at the top. The site is
unavailable for a moment, so pick a quiet time.

```bash
sudo deploy:init --project=portal
```

It first shows what it will do and lists files that are not in Git. **Read that list**:
those files will not be in new releases. If one is an upload folder, answer `no`, add
it to `SHARED_PATHS` (B4) and run the command again. Otherwise type `yes`.

Then open the site in your browser. It should work as before.

### B6. Point Nginx, Supervisor and cron to the new path

The app now lives in `/var/www/portal/current`. The old paths still work for now,
through temporary links.

**Nginx.** Find the file of this project:

```bash
sudo grep -Rl /var/www/portal /etc/nginx
```

Open that file with `sudo nano` and change `root`:

```nginx
root /var/www/portal/current/public;
```

In the same file, inside `location ~ \.php$ { ... }`, put these two lines after every
`include` line. Without them, PHP can keep serving the old release.

```nginx
fastcgi_param SCRIPT_FILENAME $realpath_root$fastcgi_script_name;
fastcgi_param DOCUMENT_ROOT   $realpath_root;
```

Check the file, then apply it:

```bash
sudo nginx -t && sudo systemctl reload nginx
```

**Supervisor and cron.** Skip this if the project has no queue workers or scheduled
tasks. Find where the old path is used:

```bash
sudo grep -Rs /var/www/portal /etc/supervisor /etc/crontab /etc/cron.d /var/spool/cron
```

In each result, change `/var/www/portal` to `/var/www/portal/current`. Edit files in
`/etc` with `sudo nano`. For a result in `/var/spool/cron/crontabs/<user>`, use
`sudo crontab -e -u <user>` instead. If you changed Supervisor, apply it:

```bash
sudo supervisorctl reread && sudo supervisorctl update
```

### B7. Deploy for the first time

```bash
sudo deploy:main --project=portal
```

It ends with `DONE. Live release of portal: ...`. Open the site and check it.

### B8. Remove the temporary links

Do this once the site, the queue workers and the scheduled tasks all work with the
new path. It removes links only, not your files.

```bash
sudo unlink /var/www/portal/public
sudo unlink /var/www/portal/artisan
sudo unlink /var/www/portal/storage
```

The project is ready.

## Daily use

Push your code to GitHub, log in to the server, and run this from any folder:

```bash
sudo deploy:main --project=portal
```

If the new version has a problem, go back:

```bash
sudo deploy:rollback --project=portal
```

To edit the environment file, open the one in `shared`, then deploy again:

```bash
sudo nano /var/www/portal/shared/.env
```

To see past deploys and rollbacks:

```bash
sudo cat /var/www/portal/.deploy/history.log
```

## Update atomic-deploy

On the server, download the latest version and run the installer again with the same
branches as in A5. Your `config.sh` and the files in `projects/` are kept.

```bash
git -C ~/laravel-atomic-deployment pull
sudo bash ~/laravel-atomic-deployment/install.sh main
```

## Common errors

| Message | What to do |
|---|---|
| `No project given` | Add `--project=<name>`. The message lists the names you can use |
| `/var/www/... does not exist` | The name after `--project=` is not a folder in `/var/www` |
| `Missing or unreadable .../projects/portal.sh` | Do B4 |
| `Set HEALTH_HOST in ...` | Fill in `HEALTH_HOST` (B4) |
| `deploy cannot read the repository` | Repeat the test at the end of B3 |
| `portal is not converted yet` | Do B5 |
| `failed its health check` | The site is back on the old version. Do the check in B1, then read `/var/www/portal/shared/storage/logs/` |
| `Could not reload php8.5-fpm` | Check the line in A3 and `PHP_FPM_SERVICE` |

## Good to know

- **Each project needs its own database.** The database is not in `shared/`;
  `DB_DATABASE` in `.env` decides which one a deploy migrates.
- **Migrations are not rolled back.** They run just before the switch, while the
  old code is live. Add columns in one release, remove old ones in a later release.
- **SQLite:** keep the database file in `storage/`, or it stays behind in an old release.
- **After editing `shared/.env`**, deploy again. The config is cached per release.
- **Any other file edited or uploaded on the server** outside `SHARED_PATHS` is
  not in the next release, and is deleted when its folder is cleaned up.
- **After an automatic rollback there can be 4 releases**: the failed one is kept
  so you can inspect it. The next successful deploy removes it first.
- **Two projects can be deployed at the same time**, as the lock is per project.
  On a server with little memory, deploy them one after the other.

## Stop using atomic-deploy

There is no command for this; follow the steps on the server. The project goes back
to a normal folder, with one copy of the code:

```
Before                                  After
/var/www/portal/                        /var/www/portal/
├── current -> releases/v30122026_2     ├── .env          real file again
├── releases/                           ├── storage/      real folder again
│   ├── v30122026/                      ├── app/, public/, vendor/ ...
│   └── v30122026_2/                    └── .git/         created in step 3
├── shared/
│   ├── .env
│   └── storage/
└── .deploy/
```

The site is unavailable between steps 1 and 2, so pick a quiet time and back up
first (B2). The database is not touched.

**1. Turn the project back into a normal folder.** Replace `v<date>` with the release
to keep, normally the live one. `deploy:list --project=portal` shows the names.

```bash
cd /var/www
sudo mv portal portal_atomic
sudo mv portal_atomic/releases/v<date> portal
sudo unlink portal/.env
sudo unlink portal/storage
sudo mv portal_atomic/shared/.env portal_atomic/shared/storage portal/
```

Do the same for anything else in `SHARED_PATHS`: unlink it, then move the real one back.

**2. Restore the old paths.** Remove `/current` from the paths you changed in B6
(Nginx, Supervisor, cron). Then remove the cached config first, as it still holds the
release path, and rebuild the storage link:

```bash
cd /var/www/portal
sudo unlink bootstrap/cache/config.php
sudo unlink public/storage
sudo -u deploy php artisan storage:link
sudo -u deploy php artisan route:clear
sudo nginx -t && sudo systemctl reload php8.5-fpm nginx
```

Open the site and check it, including uploaded files. Restart the queue workers if
the project has any.

**3. Make it a Git checkout again.** Releases have no `.git` folder. Skip this if
`/var/www/portal/.git` exists. Use the address from `REPO_URL` (B4), and `main` or
the branch you deploy.

```bash
cd /var/www/portal
sudo -u deploy -H git init -b main
sudo -u deploy -H git remote add origin git@github-portal:your-org/portal.git
sudo -u deploy -H git fetch origin
sudo -u deploy -H git reset "$(cut -d' ' -f2 REVISION)"
sudo -u deploy -H git branch -u origin/main
sudo unlink REVISION
```

From now on, update the project with `sudo -u deploy -H git pull` in that folder.

**4. Clean up.** Only when the site has been confirmed working. This permanently
deletes the other releases of `portal`:

```bash
sudo rm -r /var/www/portal_atomic
sudo unlink /usr/local/bin/atomic-deploy/projects/portal.sh
```

**5. Remove the tool itself.** Only when **no project** on the server uses it anymore.
Also unlink `deploy:<branch>` for every other branch you installed.

```bash
sudo unlink /usr/local/bin/deploy:main
sudo unlink /usr/local/bin/deploy:init
sudo unlink /usr/local/bin/deploy:list
sudo unlink /usr/local/bin/deploy:rollback
sudo rm -r /usr/local/bin/atomic-deploy
sudo unlink /etc/sudoers.d/atomic-deploy
```

Keep the `deploy` user: it still owns the project files and has the GitHub key.
