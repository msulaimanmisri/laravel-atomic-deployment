# laravel-atomic-deployment

Deploy one Laravel project to your own Linux server without taking the site down
while the new version is being built.

Each version is built in its own folder. The live site is untouched until the new
version is ready, then one symlink is switched to it. If the new version fails its
health check, the site goes back to the previous one by itself.

> **One project per server.** This is a pilot version, made for a server with a
> single Laravel project in `/var/www`. Do not use it on a server that hosts
> several projects; that is not supported yet.

## Commands

| Command | What it does |
|---|---|
| `sudo deploy:main` | Deploy the `main` branch |
| `sudo deploy:rollback` | Go back one release |
| `sudo deploy:list` | Show the releases and which one is live |
| `sudo deploy:init` | Prepare the project. Once only, during setup |

## Setup

Do this once, on a staging server first.

You need a server with Nginx, PHP-FPM, Composer, Node.js and npm, where your Laravel
project already works. The project must be a Git clone. The examples use these names;
replace them with yours:

| Example | Meaning |
|---|---|
| `/var/www/website` | Your project folder |
| `example.com` | Your domain |
| `php8.5` | Your PHP version. Check with `ls /etc/php` |

### 1. Log in to the server and download

```bash
ssh your-user@your-server
```

All the next steps are typed there, on the server, with an account that can use
`sudo`. You can be in any folder.

```bash
sudo apt install git acl
git clone https://github.com/msulaimanmisri/laravel-atomic-deployment.git ~/laravel-atomic-deployment
```

### 2. Back up

Back up your database, then copy the project folder:

```bash
sudo cp -a /var/www/website /root/website-backup
```

### 3. Create the `deploy` user

This user builds the releases. It needs its own key to download your code.

```bash
sudo adduser --disabled-password --gecos "" deploy
sudo -u deploy -H ssh-keygen -t ed25519
sudo cat /home/deploy/.ssh/id_ed25519.pub
```

Press Enter at every question of `ssh-keygen`. Copy the line shown by the last command.
On GitHub, open **your Laravel project's** repository, then **Settings > Deploy keys >
Add deploy key**, and paste it. Leave **Allow write access** off.

Then test it. Type `yes` if asked; it must say `successfully authenticated`.

```bash
sudo -u deploy -H ssh -T git@github.com
```

### 4. Let `deploy` reload PHP

```bash
sudo visudo -f /etc/sudoers.d/atomic-deploy
```

Add this line and save:

```
deploy ALL=(root) NOPASSWD: /usr/bin/systemctl reload php8.5-fpm
```

### 5. Add two lines to Nginx

Find the file of your site, then open it with `sudo nano`:

```bash
sudo grep -Rl /var/www/website /etc/nginx
```

Inside `location ~ \.php$ { ... }`, add these after every `include` line. Without
them, visitors can keep getting the old version. Leave `root` as it is.

```nginx
fastcgi_param SCRIPT_FILENAME $realpath_root$fastcgi_script_name;
fastcgi_param DOCUMENT_ROOT   $realpath_root;
```

```bash
sudo nginx -t && sudo systemctl reload nginx
```

### 6. Install and configure

```bash
sudo bash ~/laravel-atomic-deployment/install.sh main
sudo nano /usr/local/bin/atomic-deploy/config.sh
```

Check these four settings. The others can usually stay as they are.

| Setting | Value |
|---|---|
| `APP_PATH` | Your project folder |
| `REPO_URL` | SSH address of your Laravel project, such as `git@github.com:your-org/website.git` |
| `PHP_FPM_SERVICE` | Your PHP version, such as `php8.5-fpm` |
| `HEALTH_HOST` | Your domain |

Test the health check. It must print `200`, or every deploy will be rolled back:

```bash
curl -s -o /dev/null -w '%{http_code}\n' -H 'Host: example.com' -H 'X-Forwarded-Proto: https' http://127.0.0.1/up
```

- `301`: Nginx redirects to HTTPS. Set `HEALTH_URL="https://example.com/up"`.
- `404`: the project has no `/up` page. Set `HEALTH_URL` to a page that returns 200.

### 7. Prepare the project, then deploy

```bash
sudo deploy:init
```

It shows a plan first, with a list of files that are not in Git. Those files will not
be in new releases. If one is an upload folder, answer `no`, add it to `SHARED_PATHS`
in `config.sh`, and run it again. Otherwise type `yes`.

Open your site and check it. Then deploy:

```bash
sudo deploy:main
```

Setup is done. From now on, push your code to GitHub and run `sudo deploy:main`.

## What is on the server afterwards

```
/var/www/website               -> symlink to the live release
/var/www/website_v29122026     release
/var/www/website_v30122026     release
/var/www/website_shared        .env, storage, Git cache, history.log
```

The path `/var/www/website` stays the same, so Nginx, Supervisor and cron need no
other changes. Three releases are kept: the live one and two to go back to.

## Good to know

- **Migrations are not undone by a rollback.** Only the code goes back.
- **To change `.env`**, edit `/var/www/website_shared/.env`, then deploy again.
- **Files added by hand on the server** disappear with the next releases, unless they
  are in `storage` or in `SHARED_PATHS`.
- **To update this tool**, run `git -C ~/laravel-atomic-deployment pull`, then the
  installer from step 6 again. Your `config.sh` is kept.

## Stop using it

This makes `/var/www/website` a normal folder again. Replace `v<date>` with the live
release shown by `sudo deploy:list`. The site is down for a moment.

```bash
cd /var/www
sudo unlink website
sudo mv website_v<date> website
cd website
sudo unlink bootstrap/cache/config.php
sudo -u deploy php artisan storage:link --force
sudo systemctl reload php8.5-fpm
```

Keep `/var/www/website_shared`: `.env` and `storage` still live there. A release has no
`.git` folder, so `git pull` does not work in it.
