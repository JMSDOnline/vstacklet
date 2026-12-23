<p align="center"><img src="developer_resources/images/vstacklet-lemp-kit.png" alt="vStacklet logo" width="120" height="120"></p>

# vStacklet

**A hardened LEMP web server on a fresh Debian or Ubuntu server, in two commands.**

[![MIT License](https://img.shields.io/badge/license-MIT%20License-blue.svg?style=flat-square)](https://github.com/JMSDOnline/vstacklet/blob/main/LICENSE) [![Debian 12 Supported](https://img.shields.io/badge/Debian%2012-supported-green.svg?style=flat-square)](#getting-started-back-to-top) [![Debian 13 Supported](https://img.shields.io/badge/Debian%2013-supported-green.svg?style=flat-square)](#getting-started-back-to-top) [![Ubuntu 24.04 Supported](https://img.shields.io/badge/Ubuntu%2024.04-supported-green.svg?style=flat-square)](#getting-started-back-to-top) [![Ubuntu 26.04 Supported](https://img.shields.io/badge/Ubuntu%2026.04-supported-green.svg?style=flat-square)](#getting-started-back-to-top)

  Version: v4.2.0.1053
  Build: 1053

Nginx, PHP 8.3, 8.4 or 8.5 and MariaDB or MySQL, set up to work together for your sites, with a firewall and fail2ban for SSH on by the end of the install. If an install goes wrong, `vstacklet --rollback` removes what the installer added. Free and open source under the MIT license.

WordPress is optional: add `-wp` to the install command and it goes on with the stack, checked and hardened.

Runs on fresh installs of Debian 12, Debian 13, Ubuntu 24.04 and Ubuntu 26.04; the installer refuses any other release before it changes anything. Tested on amd64; the installer also accepts arm64, which has not had the same test run.

**[Get started in two commands](#getting-started-back-to-top)** · [What it sets up](#script-features-back-to-top) · Coming from 3.x? [What changed in 4.0](#what-changed-in-40-back-to-top)

<details>
  <summary>Table of Contents</summary>
  <ol>
    <li><a href="#script-features-back-to-top">Script Features</a></li>
    <li><a href="#getting-started-back-to-top">Getting Started</a>
          <ul>
            <li><a href="#prerequisites-back-to-top">Prerequisites</a></li>
            <li><a href="#installation-back-to-top">Installation</a></li>
            <li><a href="#example-back-to-top">Example</a></li>
            <li><a href="#rolling-back-back-to-top">Rolling back</a></li>
            <li><a href="#additional-options--usage-back-to-top">Additional Options & Usage</a></li>
          </ul>
        </li>
    <li><a href="#what-changed-in-40-back-to-top">What changed in 4.0</a></li>
    <li><a href="#working-with-your-server-back-to-top">Working with your server</a></li>
    <li><a href="#faq-back-to-top">F.A.Q.</a></li>
    <li><a href="#credits-back-to-top">Credits</a></li>
    <li><a href="#contributing-back-to-top">Contributing</a></li>
  </ol>
</details>

---

## Script Features <sup><sub>([Back to top](#vstacklet))</sub></sup>

### The stack

Nginx and PHP-FPM serve everything, set up to work together with MariaDB or MySQL. No Apache.

| Part | What you get |
|---|---|
| **Nginx** | From nginx.org, with HTTP/2 and IPv6. HTTPS with a Let's Encrypt certificate when you name the site with `-d`, renewed automatically; otherwise a temporary certificate until you add one, with `vstacklet -tls` or your own tool. |
| **PHP 8.3, 8.4 or 8.5** | Your choice, 8.4 by default, on PHP-FPM with OPcache and the extensions PHP sites commonly need, where the release offers them. |
| **MariaDB** | From your release's own archive: 10.11 on Debian 12 and Ubuntu 24.04, 11.8 on Debian 13 and Ubuntu 26.04. |
| **or MySQL** | With `-mysql` instead of `-mariadb`: MySQL 8.4 LTS from MySQL's own repository, listening on the server itself only. |
| **PostgreSQL, when you ask** | With `-postgre`: PostgreSQL 18 from PostgreSQL's own repository, listening on the server itself only, on its own or beside MariaDB or MySQL. |

### Secure by default

- **Firewall for IPv4 and IPv6**, on by the end of the install: inbound traffic is dropped except SSH, HTTP and HTTPS (and, with `-ftp`, the FTPS port and ports 40000 to 40099).
- **fail2ban for SSH**, and for FTPS with `-ftp`: an address with repeated failed logins is refused for 10 minutes.
- **SSH passwords and root login left as your server had them**: vStacklet does not turn off password or root logins; fail2ban slows guessing, and logging in with an SSH key and turning password logins off is still the stronger setup.
- **No FTP unless you ask**: SFTP comes with SSH; `-ftp` adds an FTPS server that requires TLS for every login and transfer, with one login kept to your web root ([how](#working-with-your-server-back-to-top)).
- **No mail server unless you ask**: `-sendmail` adds sendmail on the server itself only, so the server can send its own mail and nothing outside can send through it ([how](#working-with-your-server-back-to-top)).
- **Redis when you ask for it**: `-redis` adds Redis on the server itself only, with a password every client gives, and PHP's redis extension, for a site's object cache ([how](#working-with-your-server-back-to-top)).
- **PostgreSQL when you ask for it**: `-postgre` adds PostgreSQL 18 from PostgreSQL's own repository, on the server itself only from its first start (that repository then also supplies the server's PostgreSQL client library, libpq5); `postgres` signs in through the socket only, and `-postgreU` adds an admin role with a password, kept in `/root/.pgpass` ([how](#working-with-your-server-back-to-top)).
- **Varnish when you ask for it**: `-varnish` puts Varnish 9.1 LTS between Nginx and your site, on the server itself only; Nginx keeps the public ports and your certificate ([how](#working-with-your-server-back-to-top)).
- **phpMyAdmin off the public site**: `-pma` adds phpMyAdmin from its own checked release, answering on the server itself only, reached through an SSH tunnel ([how](#working-with-your-server-back-to-top)).
- **ionCube Loader, checked, when you ask for it**: `-ioncube` adds ionCube's free loader for the PHP you choose, for PHP-FPM and the command line, only from a download that matches the checksum vStacklet pins; for sites that run PHP files encoded with ionCube's Encoder ([how](#working-with-your-server-back-to-top)).
- **Pinned vendor keys**: Nginx, PHP, MySQL, Varnish and PostgreSQL packages install only when signed by the vendor keys vStacklet pins by fingerprint; phpMyAdmin only when its download matches its pinned checksum and signing key; the ionCube Loader only when its download matches its pinned checksum.
- **SSH on another port** with `-ssh`: checked before and after, with your previous settings put back if a check fails.
- **Let's Encrypt certificates** with `-d`: from a pinned, checked acme.sh release, with the full chain, after a check that your domain points at the server; by HTTP, or through Cloudflare's DNS with `--dns cloudflare` ([how](#working-with-your-server-back-to-top)).

### Safe to try

- **Checks before it changes anything**: an unsupported release, a refused option or an active firewall manager stops the installer with nothing changed.
- **One-command rollback**: `vstacklet --rollback` lists what it will do and asks before it removes what the installer added.
- **Backups you can restore**: `vstacklet --backup` writes an encrypted backup of your databases (MariaDB or MySQL, and PostgreSQL), sites and server configuration, `vstacklet --backup-check` checks that it restores, and `--backup-schedule` runs it every day, with a copy to cloud storage if you want one ([how](#working-with-your-server-back-to-top)).
- **A log for every run** in `/var/log/vstacklet/`, earlier logs kept; the scripts are documented one by one and commented throughout.

### WordPress, when you want it

WordPress runs on 38.2% of all websites, 57.2% of those whose CMS is known ([W3Techs](https://w3techs.com/technologies/details/cm-wordpress), December 2026), so vStacklet treats it as a first-class option.

- **One flag**: `-wp` installs WordPress in your web root with its own database and user (a new account: the prompt refuses a name that already exists), and asks for the site name, admin user and database details.
- **Checked and hardened**: WordPress is checked against wordpress.org's published checksum and wp-cli against its published SHA-512; `wp-config.php` is readable only by `www-data`, the account Nginx and PHP-FPM run as (and, with `-ftp`, the FTPS login), and by root; no PHP runs from uploads folders, and `xmlrpc.php` is blocked ([how to allow it](#working-with-your-server-back-to-top)).
- **Tested**: the test installs ran WordPress on MariaDB and on MySQL on every supported release.

Ready? [Getting Started](#getting-started-back-to-top) takes two commands. How each part works, and how to change it, is in [Working with your server](#working-with-your-server-back-to-top).

---

## Getting Started <sup><sub>([Back to top](#vstacklet))</sub></sup>

### Prerequisites <sup><sub>([Back to top](#vstacklet))</sub></sup>

*You should read these scripts before running them so you know what they're doing.* `vstacklet -h` shows the options, and the [setup script documentation](https://github.com/JMSDOnline/vstacklet/blob/main/docs/setup/vstacklet-server-stack.sh.md) explains each one.

Run vStacklet as **root** on a fresh **Debian 12**, **Debian 13**, **Ubuntu 24.04** or **Ubuntu 26.04** server with no existing LEMP or LAMP components.

---

### Installation <sup><sub>([Back to top](#vstacklet))</sub></sup>

The first command, the bootstrap, downloads vStacklet and installs the `vstacklet` command. Run these as **root**; on a server where you log in as a user with sudo, become root first with `sudo -i`.

```bash
apt update && apt -y install curl &&
bash <(curl -s https://raw.githubusercontent.com/JMSDOnline/vstacklet/main/setup/vstacklet.sh)
```

> [!IMPORTANT]
>
> - Install from the main branch. The `-b` option names another branch (default: main); other branches are for development and may hold older or unfinished code, so do not use them on a server you depend on. The bootstrap reads the branch's version first and refuses one that doesn't hold vStacklet 4, before anything is installed.
> - If the download fails, the bootstrap takes back what it installed before it stops (see the rollback item under [Working with your server](#working-with-your-server-back-to-top)).
> - `-h` shows the help menu and `-V` the version.

---

#### Example <sup><sub>([Back to top](#vstacklet))</sub></sup>

The second command installs the stack. This example sets the server's hostname (`-hn`), installs Nginx (`-nginx`), PHP 8.4 (`-php '8.4'`) and MariaDB (`-mariadb`), and sets the web root (`-wr`):

```bash
vstacklet -hn 'server.example.com' -nginx -php '8.4' -mariadb -wr '/var/www/html/vsapp'
```

> [!TIP]
>
> - You can choose `-php '8.3'`, `-php '8.4'` or `-php '8.5'`; 8.4 is the default.
> - MariaDB's `root` user signs in through the server's socket, with no password. `-mariadbU 'name'` also creates a full-access account by that name (not `root`); vStacklet generates its password into `/root/.my.cnf`, readable by root only, or takes it from a file you name with `-mariadbPw` (see [What changed in 4.0](#what-changed-in-40-back-to-top) for how to make it), never from the command line.
> - Prefer MySQL? Use `-mysql` in place of `-mariadb` for MySQL 8.4 LTS from MySQL's own repository; its `root` user signs in through the socket the same way. `-mysqlU 'name'` creates the full-access account; vStacklet generates its password into `/root/.my.cnf`, or takes it from a file you name with `-mysqlPw`, made the same way, never from the command line. MariaDB and MySQL can't be installed together.
> - Add `-d 'example.com'` to name the site and get it a Let's Encrypt certificate (point the domain at the server first, or get the certificate later with `vstacklet -tls`); see Let's Encrypt certificates under [Working with your server](#working-with-your-server-back-to-top).
> - Add `-wp` to the install command to install WordPress with the stack; it asks for the site name, admin user and database details. The installer runs once, on a fresh server, so WordPress can't be added by a second run.

---

#### Rolling back <sup><sub>([Back to top](#vstacklet))</sub></sup>

If the install fails, run `vstacklet --rollback` on its own. It lists what it will do and asks before changing anything. See the rollback item under [Working with your server](#working-with-your-server-back-to-top) for what it removes and what stays.

---

#### Additional Options & Usage <sup><sub>([Back to top](#vstacklet))</sub></sup>

`vstacklet -h` shows the options; the [setup script documentation](https://github.com/JMSDOnline/vstacklet/blob/main/docs/setup/vstacklet-server-stack.sh.md) lists and explains every one.

---

## What changed in 4.0 <sup><sub>([Back to top](#vstacklet))</sub></sup>

vStacklet 4.0 is a rewrite for current Debian and Ubuntu. Some 3.x options were not carried over as they were, because they left servers open or depended on software that is no longer maintained. Passing one marked *removed* stops the installer before it changes anything. A 3.x server can't be upgraded to 4.0 in place; see [the 3.x question in the FAQ](#faq-back-to-top). Below is what to use instead, and why each one changed. Options marked *back* were rebuilt for 4.1, and those marked *back in 4.2* for 4.2; an option marked *changed* is still offered and takes a different value.

**MariaDB admin password** (`-mariadbPw`) · *changed*
- Now: `-mariadbPw` takes the path of a file holding the admin account's password, not the password itself, as 3.x and 4.0 did; leave it out and vStacklet generates one into `/root/.my.cnf`. The file must be owned by root, mode 600 or 400, in a folder only root can change (such as `/root`), with the password on its first line. To make it without the password reaching the command line or the shell's history, run `(umask 077 && read -rsp 'Password: ' pw && echo && printf '%s\n' "$pw" >/root/mariadb-admin.pw)` in bash, type the password, then use `-mariadbU 'name' -mariadbPw '/root/mariadb-admin.pw'`.
- Why: a password on the command line can be read by every account on the server while the installer runs, and stays in the shell's history.

**MySQL** (`-mysql`, `-mysqlU`, `-mysqlPw`, `-mysqlP`) · *back*
- Now: MySQL 8.4 LTS from MySQL's own repository, its key pinned by fingerprint, listening on the server itself only; `root` signs in through the socket. `-mysqlPw` now takes the path of a file holding the password, made as for `-mariadbPw` above, not the password itself; leave it out and vStacklet generates one into `/root/.my.cnf`.
- Why: 3.x found MySQL's repository package by scraping a web page and installed it without checking it.

**phpMyAdmin** (`-pma`) · *back*
- Now: `-pma` (with `-nginx` and `-mariadb` or `-mysql`) installs phpMyAdmin 5.2.3 from phpMyAdmin's own release, checked against its pinned SHA-256 and signing key, never the distro package. It answers on the server itself only, on 127.0.0.1 port 8306, so you reach it through an SSH tunnel: `ssh -L 8306:127.0.0.1:8306 you@your-server`, then open http://localhost:8306/. It signs you in with a database account and stores no password; `root` signs in through the socket only, so use the account from `-mariadbU` or `-mysqlU`, or your site's database user. See phpMyAdmin under [Working with your server](#working-with-your-server-back-to-top).
- Why: 3.x linked phpMyAdmin into every site's public folder with no extra login layer in front of it, and wrote the admin account's password into its configuration.

**FTP server** (`-ftp`, `-ftpU`, `-ftpPw`, `-ftpP`) · *back, FTPS only*
- Now: off by default. SFTP, which runs on the SSH server you already have, is the simpler choice: FileZilla, WinSCP and Cyberduck all speak it; sign in with your SSH user on your SSH port. When a tool needs FTP, `-ftp -ftpU 'name'` (with `-nginx`) installs vsftpd from your release's archive as an FTPS server: TLS is required for every login and every transfer, and plain FTP is refused. It makes one login that is not a server account (no SSH or shell), kept to your web root and writing as the site's owner; its password is generated into `/root/vstacklet-ftp.pw` (root only), or read from a root-only file you name with `-ftpPw`, made as for `-mariadbPw` above. `-ftpP` moves it off port 21 (3.x's `-ftp 2121` is now `-ftp -ftpP 2121`, and `--ftp_port 2121` is now `-ftp --ftp_port 2121`). The installer shows a warning before it starts. See FTPS under [Working with your server](#working-with-your-server-back-to-top).
- Why: 3.x installed an FTP server on every server, listening on port 21 with passwords sent in plain text, and let every account on the server sign in.

**Sendmail** (`-sendmail`, `-sendmailP`) · *back, on the server itself only*
- Now: off by default. `-sendmail -e you@example.com` installs sendmail from your release's archive, listening on 127.0.0.1 only (ports 25 and 587), so the server's own programs can send mail and mail for root goes to your address; nothing outside can send mail through it, and the firewall opens nothing for it. It needs a fully qualified name for the server (such as server.example.com): its own, or one given with `-hn`; without one, or with an `-e` address at the server's own name, the installer stops before any change. `-sendmailP` moves the submission port on 127.0.0.1 (3.x's `-sendmailP` opened that port in the firewall, though sendmail listened there on 127.0.0.1 only). For a site's mail, your mail provider's SMTP service (for WordPress, an SMTP plugin) is still the usual route: many hosting providers block outgoing mail on port 25. See Sendmail under [Working with your server](#working-with-your-server-back-to-top).
- Why: 3.x's sendmail step showed a port in its summary that it never set, opened that port in the firewall, and wrote its settings straight into sendmail's generated file, where a rebuild undid them.

**Varnish** (`-varnish`, `-varnishP`) · *back, on the server itself only*
- Now: off by default. `-varnish` (with `-nginx`) installs Varnish 9.1 LTS from the vendor's repository (supported until 2028-04-30), its key pinned by fingerprint. nginx keeps ports 80 and 443 and your certificate, and passes every request to Varnish on the server itself only (127.0.0.1, port 6081, or a `-varnishP` port from 1024 up); Varnish fetches pages from your site on 127.0.0.1 port 8080. Its admin port (127.0.0.1:6082) asks for the secret in `/etc/varnish/secret`, and PURGE is accepted only on 127.0.0.1:6091. 3.x's `-varnishP 80 -http 8080` is now just `-varnish`. The package brings a C compiler (gcc), which Varnish uses to build its rules. See Varnish under [Working with your server](#working-with-your-server-back-to-top).
- Why: the Varnish versions in Debian and Ubuntu are end-of-life upstream; 3.x left Varnish's admin port open on every address, put Varnish on a public port, and served plain HTTP straight from the site without it.

**Redis** (`-redis`, `-redisPw`, `-redisP`) · *back, on the server itself only*
- Now: off by default. `-redis` installs Redis from your release's archive (7.0 on Debian 12 and 8.0 on Debian 13; on Ubuntu from its universe component, 7.0 on 24.04 and 8.0 on 26.04) and PHP's redis extension for the PHP you choose. Redis listens on the server itself only (127.0.0.1, and ::1 where the server has IPv6; port 6379, or a `-redisP` port from 1024 up), and every client must give its password, from its first start on. `-redisPw` now takes the path of a root-only file holding the password, made as for `-mariadbPw` above, not the password itself; vStacklet copies the password from it into `/etc/vstacklet/redis/redis.conf`, readable by root only, and leaves your file as it is. Leave `-redisPw` out and vStacklet generates the password into that file. It is never on a command line. `-redis` also sets the kernel's `vm.overcommit_memory` to 1 for the whole server, as Redis advises. See Redis under [Working with your server](#working-with-your-server-back-to-top).
- Why: 3.x set Redis's password only while Redis was running, so a restart left it with none; it put the password on the command line and showed it on screen, and it added Redis's own repository without pinning its key.

**ionCube Loader** (`-ioncube`) · *back in 4.2*
- Now: off by default. `-ioncube` installs ionCube Loader 15.5.1 for the PHP you choose (8.3, 8.4 or 8.5), for PHP-FPM and the command line. I found no checksum or signature published for ionCube's downloads, so vStacklet pins the SHA-256 of the archive it downloaded and checked for each architecture, and checks the download against it before the install changes anything. No script from the download is run: only the loader for your PHP and ionCube's licence are kept, in `/usr/local/ioncube`, and PHP loads the loader. ionCube's download links serve its newest loader, so after ionCube's next release the download no longer matches and `-ioncube` stops with nothing changed until a newer vStacklet pins the new one; get it by running the bootstrap again (see [Installation](#installation-back-to-top)), or run without `-ioncube`. Tested on amd64. On arm64 the loader has not been run by the tests; after installing, vStacklet checks that the command line and PHP-FPM load it, and if they do not, it stops with the reason and `vstacklet --rollback` removes what was installed. See ionCube Loader under [Working with your server](#working-with-your-server-back-to-top).
- Why: 3.x installed the loader only for PHP 7.4 and 8.1, from a download it did not check, unpacked in a shared folder under `/tmp`.

**Let's Encrypt certificates** (`-d`, `-e`, `--dns`) · *back*
- Now: `-d example.com` names the site and gets it a Let's Encrypt certificate through acme.sh 3.1.7, pinned by its commit and checked before it runs. The install first checks that the domain points at the server; Let's Encrypt is set as the certificate authority before any account is made; the certificate is installed with its full chain and renews on its own. `-e` is optional and goes to Let's Encrypt only (and, with `-sendmail`, receives mail for root). `--dns cloudflare` validates through Cloudflare's DNS and makes the domain's records itself. On a finished install, `vstacklet -tls` gets the certificate later. See Let's Encrypt certificates under [Working with your server](#working-with-your-server-back-to-top).
- Why: 3.x installed acme.sh from an old, unpinned source (releases before 3.1.7 let values from the certificate authority run shell commands), registered your account and email with acme.sh's default authority, ZeroSSL, before it switched to Let's Encrypt, served the certificate without its intermediate, which many clients reject, and showed the Cloudflare token on screen as you typed it.

**PostgreSQL** (`-postgre`, `-postgreU`, `-postgrePw`, `-postgreP`) · *back in 4.2, on the server itself only*
- Now: off by default. `-postgre` installs PostgreSQL 18 (supported upstream until 2030-11-14) from PostgreSQL's own repository, its key pinned by fingerprint and limited to that repository (libpq5 and PostgreSQL's common tools for the whole server come from it too), and PHP's pgsql extension for the PHP you choose. It listens on the server itself only (127.0.0.1 and ::1, port 5432, or a `-postgreP` port from 1024 up) from its first start. `postgres` signs in through the socket only and has no password. `-postgreU 'name'` adds an admin role (a superuser) that always signs in with its password, over 127.0.0.1 or through the socket; `-postgrePw` takes the path of a root-only file holding that password, made as for `-mariadbPw` above, not the password itself; leave it out and vStacklet generates one. The password is kept in `/root/.pgpass` (root only), and never goes on a command line or into PostgreSQL's log. PostgreSQL databases are in vStacklet's backups. WordPress does not use PostgreSQL: `-wp` needs `-mariadb` or `-mysql`, and PostgreSQL can sit beside either. See PostgreSQL under [Working with your server](#working-with-your-server-back-to-top).
- Why: 3.x trusted PostgreSQL's repository key for every repository on the server, installed whichever major the repository offered, put the passwords on the command line and showed them on screen, gave `postgres` a password, and replaced PostgreSQL's whole configuration file with two lines.

**CSF** (`-csf`, `-csfCf`) · *removed*
- Use instead: vStacklet's own firewall and fail2ban, both on by default.
- Why: ConfigServer closed on 31 August 2025, and CSF gets no more updates.

**HHVM** (`-hhvm`) · *removed*
- Use instead: PHP 8.3, 8.4 or 8.5 with PHP-FPM.
- Why: HHVM ended PHP support after its 3.30 release series (announced by the HHVM project, September 2018).

**vs-backup and vs-perms** (3.x helper tools) · *vs-perms replaced; backups back*
- Now: vStacklet 4 sets the web root's permissions at install; to set them again later, see [Resetting file permissions](#working-with-your-server-back-to-top). Backups are part of the `vstacklet` command: `vstacklet --backup`, `--backup-check`, `--restore` and `--backup-schedule`, with a copy to cloud storage through rclone; see Backups under [Working with your server](#working-with-your-server-back-to-top).
- Why: both tools updated themselves from the main branch on every run without any check; vs-backup also left its files readable by other users, put the database password on the command line when `/root/.my.cnf` was missing, and used the database password as its encryption key. vStacklet 4's backups change only when vStacklet does, keep every file readable by root only and encrypted with a key of their own, and put no password on any command line. vs-backup stays as it was for 3.x servers.

---

## Working with your server <sup><sub>([Back to top](#vstacklet))</sub></sup>

<details>
<summary><b>Firewall: opening another port</b></summary>

The firewall covers IPv4 and IPv6 and drops inbound traffic except SSH (the ports sshd is set to and listens on, including a port moved with `-ssh`), HTTP and HTTPS (80 and 443, or the `-http` and `-https` ports), and with `-ftp` the FTPS port and ports 40000 to 40099; with `-sendmail`, `-redis`, `-varnish` and `-postgre`, sendmail, Redis, Varnish and PostgreSQL listen on the server itself only, so nothing is opened for them. Ping and other ICMP, DHCP replies and replies to the server's own connections pass, and outbound traffic is not limited. The rules are in their own chain, `vstacklet-input`, saved to `/etc/iptables/rules.v4` and `rules.v6`, which netfilter-persistent loads at boot.

To open another port, for example 8080: `iptables -I vstacklet-input 1 -p tcp --dport 8080 -j ACCEPT`, the same with `ip6tables`, then save the rules with fail2ban stopped, so its bans are not saved with them: `systemctl stop fail2ban && netfilter-persistent save; systemctl start fail2ban`. A ban saved with the rules comes back at every boot beside the one fail2ban restores, and lifting the ban then leaves the saved copy in place.

The package that saves the rules (iptables-persistent) removes ufw: on a server where ufw is installed but inactive, as on a fresh Ubuntu, the installer says so and `vstacklet --rollback` reinstalls ufw; an active ufw stops the installer before it changes anything. `vstacklet --rollback` removes the rules.

</details>

<details>
<summary><b>phpMyAdmin: reaching it through an SSH tunnel</b></summary>

With `-pma`, phpMyAdmin answers on the server itself only (127.0.0.1, port 8306); the firewall stays closed to it and no public address serves it. To use it from your computer, open a tunnel with the SSH login you already use, and keep that session open while you work:

```bash
ssh -L 8306:127.0.0.1:8306 you@your-server
```

Add `-p` and your SSH port if you moved SSH with `-ssh`. Then open http://localhost:8306/ in your browser. On Windows, PuTTY's Connection > SSH > Tunnels page does the same (source port 8306, destination 127.0.0.1:8306).

Sign in with a database account that has a password: the admin account from `-mariadbU` or `-mysqlU` (its password is in `/root/.my.cnf`, between the quotes), or a WordPress site's database user (in its `wp-config.php`). `root` signs in through the server's socket only, so it cannot sign in through phpMyAdmin. To make an account, run `mariadb` (or `mysql`) as root and type these at its prompt, with your own name and password, so the password stays off the command line:

```sql
CREATE USER 'name'@'localhost' IDENTIFIED BY 'password';
GRANT ALL PRIVILEGES ON *.* TO 'name'@'localhost';
```

phpMyAdmin stores no database user or password; its cookie secret is random to each server.

phpMyAdmin runs in its own PHP pool as its own user (`phpmyadmin`), from `/opt/phpmyadmin` (owned by root), with its sessions, temporary files and PHP error log in `/var/lib/phpmyadmin`. vStacklet installs the release it pins (5.2.3) and does not update it afterwards. phpMyAdmin lists 5.2.3 for PHP below 8.4; vStacklet's tests sign in and work with it on PHP 8.3, 8.4 and 8.5 with no errors logged. phpMyAdmin's own version check offers only releases it lists for your PHP, so on 8.4 and 8.5 it stays quiet: watch phpMyAdmin's [news](https://www.phpmyadmin.net/news/) and [security announcements](https://www.phpmyadmin.net/security/) for new releases. `vstacklet --rollback` removes phpMyAdmin, its pool, its Nginx server block and its user.

To update phpMyAdmin yourself, run these as root, with the new version in `v` and your PHP version in the last line. The signature check must print `Good signature` and, as the primary key fingerprint, `3D06 A59E CE73 0EB7 1B51 1C17 CE75 2F17 8259 BD92` (phpMyAdmin's release manager; phpMyAdmin's documentation lists it); stop if it does not. The configuration must stay owned by root, group phpmyadmin, mode 640, or phpMyAdmin cannot read it.

```bash
v=5.2.4
cd "$(mktemp -d)" && mkdir -m 700 gnupg new
curl -fsSO "https://files.phpmyadmin.net/phpMyAdmin/$v/phpMyAdmin-$v-all-languages.tar.gz"
curl -fsSO "https://files.phpmyadmin.net/phpMyAdmin/$v/phpMyAdmin-$v-all-languages.tar.gz.asc"
curl -fsSO https://files.phpmyadmin.net/phpmyadmin.keyring
gpg --homedir gnupg --import phpmyadmin.keyring
gpg --homedir gnupg --verify "phpMyAdmin-$v-all-languages.tar.gz.asc"
tar -xzf "phpMyAdmin-$v-all-languages.tar.gz" -C new --strip-components=1 --no-same-owner
rm -rf new/setup new/examples
cp -p /opt/phpmyadmin/config.inc.php new/
chown -R root:root new && find new -type d -exec chmod 755 {} + && find new -type f -exec chmod 644 {} +
chown root:phpmyadmin new/config.inc.php && chmod 640 new/config.inc.php
mv /opt/phpmyadmin /opt/phpmyadmin.old && mv new /opt/phpmyadmin
systemctl restart php8.4-fpm
```

When the new release works, remove `/opt/phpmyadmin.old`. A later phpMyAdmin may need a newer PHP; its release notes say so.

</details>

<details>
<summary><b>FTPS: connecting, the certificate and the login</b></summary>

With `-ftp`, vsftpd serves FTPS only: FTP with TLS required for every login and every transfer (explicit FTP over TLS on port 21, or the `-ftpP` port), with TLS 1.2 or newer. Transfers use passive mode on ports 40000 to 40099, which the firewall opens only with `-ftp`; a firewall at your provider (a security group or similar) must allow the FTPS port and 40000 to 40099 too. Behind NAT, vStacklet gives vsftpd the server's public address as it was at the install, in the `pasv_address` line of `/etc/vstacklet/ftp/vsftpd.conf`; if that address changes, edit the line and run `systemctl restart vsftpd`. SFTP over SSH needs none of this and is the simpler choice when your tool speaks it.

To connect, add a site in your FTP client with protocol FTP and encryption set to explicit TLS (explicit FTPS; not implicit FTPS on port 990, and not plain FTP); host your server's name or address; port 21 (or yours); user the `-ftpU` name; password from `/root/vstacklet-ftp.pw` (`cat /root/vstacklet-ftp.pw` as root), or the one in your `-ftpPw` file. Each transfer must reuse the login's encrypted session, as vsftpd requires by default; this stops most attempts by another connection to take over a transfer, but not the open flaw below. curl reuses it (signing in, listing, uploading and downloading were checked with curl on Debian 12, Debian 13, Ubuntu 24.04 and Ubuntu 26.04); Cyberduck's documentation says it cannot, so use SFTP there. If your client's transfers fail with a session-reuse error, use SFTP.

The certificate is vStacklet's own (self-signed, RSA 3072, for the server's hostname and the `-d` name, valid ten years), in `/etc/vstacklet/ftp`. The first time you connect, your client shows it and asks whether to trust it: accept it only if its SHA-256 fingerprint matches the one at the end of the install, or the one this prints on the server: `openssl x509 -in /etc/vstacklet/ftp/cert.pem -noout -fingerprint -sha256`.

The login sees your web root only (it is its top folder) and writes as `www-data`, the site's owner, so files it uploads and files WordPress makes behave the same. It is checked against vStacklet's own password file, `/etc/vstacklet/ftp/passwd`, through the PAM service `vstacklet-ftp`, so the server's accounts cannot sign in over FTP and the login cannot sign in to SSH. To change its password, run as root (in bash) and type the new password; no restart is needed, as the file is read at each login: `(umask 077 && read -rsp 'Password: ' pw && echo && printf '%s:%s\n' "$(cut -d: -f1 /etc/vstacklet/ftp/passwd)" "$(printf '%s\n' "$pw" | openssl passwd -6 -stdin)" >/etc/vstacklet/ftp/passwd.new && mv /etc/vstacklet/ftp/passwd.new /etc/vstacklet/ftp/passwd)`. Logins, failed ones included, are logged in `/var/log/vsftpd.log`, and fail2ban refuses an address with repeated failed logins on the FTPS ports. The settings are in `/etc/vstacklet/ftp/vsftpd.conf`, which vsftpd reads through `/etc/systemd/system/vsftpd.service.d/vstacklet.conf`; the package's `/etc/vsftpd.conf` is not used.

vsftpd has a flaw (CVE-2026-119568, open in Debian's and Ubuntu's security trackers when this vStacklet was released; `apt changelog vsftpd` shows a fix once your release ships one): someone who shares your internet address, for example on the same office or public network, can take over a transfer. Turn FTPS off when you no longer need it: `systemctl disable --now vsftpd`. `vstacklet --rollback` undoes the whole install, sites and databases included; FTPS goes with it.

</details>

<details>
<summary><b>Sendmail: mail from the server</b></summary>

With `-sendmail`, sendmail (from your release's archive; on Ubuntu from its universe component) listens on the server itself only: 127.0.0.1 port 25, where the server's own programs hand it mail, and the submission port, 587 or the `-sendmailP` port. Nothing outside can reach either, and the firewall opens nothing for them. Programs on the server send through `/usr/sbin/sendmail` (PHP's `mail()` does); the submission port asks for a login, which vStacklet does not set up.

Mail for root goes to the `-e` address, through `/etc/aliases`, where the usual system names (postmaster, webmaster, abuse and others) go to root. To change the address, edit root's line there and run `newaliases`. `sendmail -bv root` shows where mail for root goes, without sending anything; sendmail's log is in the journal (`journalctl -t sm-mta`). The settings are built from `/etc/mail/sendmail.mc`: after editing it, run `make -C /etc/mail` and `systemctl restart sendmail`.

Mail sent straight from a server may be refused or marked as spam: many hosting providers block outgoing port 25, and mail providers such as Gmail and Yahoo ask senders for SPF or DKIM records and a reverse DNS name for the sending address. For a site's own mail (WordPress's password resets, contact forms), your mail provider's SMTP service is the usual route (for WordPress, an SMTP plugin). To send the server's mail through it too, set it as sendmail's smart host in `sendmail.mc` (SMART_HOST in sendmail's cf/README, with its authinfo feature for a relay that asks for a login); vStacklet installs libsasl2-modules with sendmail for that login. The server's mail is sent from root at the server's name, so give that name a DNS record pointing at the server.

Mail for other accounts on the server (www-data, or your own SSH user) is kept on the server in `/var/mail`; to have it sent on, add a line for each to `/etc/aliases` (for example `www-data: root`) and run `newaliases`. To turn sendmail off and keep the site: `systemctl disable --now sendmail`. `vstacklet --rollback` undoes the whole install, sites and databases included; sendmail, its settings, queues and aliases and the accounts its package added (smmta and smmsp) go with it.

</details>

<details>
<summary><b>Varnish: the layout, purging and logged-in visitors</b></summary>

With `-varnish`, nginx answers on ports 80 and 443 (and answers Let's Encrypt's challenges itself) and passes every other request to Varnish on 127.0.0.1 port 6081 (or the `-varnishP` port). Varnish keeps pages in memory (256 MB) and fetches what it lacks from your site, which nginx serves on 127.0.0.1 port 8080 only; the site file in `/etc/nginx/sites-available` holds all three blocks. Nothing outside reaches Varnish or that site block, and the firewall opens nothing for them. nginx tells Varnish and the site the visitor's address and whether they came over HTTPS, so PHP and WordPress see both.

Varnish's rules are in `/etc/varnish/vstacklet.vcl`; after editing them, run `systemctl reload varnish`. They keep Varnish's built-in behaviour: a request with any cookie (a login, a cart, an analytics or consent cookie alike) or an Authorization header goes straight to the site, and a page that sets a cookie is not kept, so logged-in WordPress users and shopping carts are never cached, and visitors who carry other cookies bypass the cache too. To clear a page yourself, send PURGE to 127.0.0.1 port 6091: `curl -X PURGE http://127.0.0.1:6091/the/page/` clears that page and its copies with a query string, under every name the server answers to (vStacklet serves one site), and `curl -X PURGE -H 'X-Purge-Method: regex' 'http://127.0.0.1:6091/.*'` clears everything Varnish holds; an address with a space, a double quote or a backslash is refused. With `-wp`, vStacklet installs the Proxy Cache Purge plugin and points it at that address (`VHP_VARNISH_IP` in `wp-config.php`): saving a post or a page clears its pages (on WordPress's default plain links, every page, since they all share the address /), and the plugin's Purge Cache (All Pages) clears everything, images, CSS and JavaScript included. Varnish keeps a page that sets no cache time of its own for two minutes; images, CSS and JavaScript keep the long cache times the site gives them, so purge one by its address after changing it in place. Responses carry X-Varnish and Age, which tell a cache hit, but not Varnish's Via header, which would name the server and Varnish's version. PURGE on any other port is refused. The admin tool takes the secret: `varnishadm -T 127.0.0.1:6082 -S /etc/varnish/secret`.

To turn Varnish off and keep the site, point the two front blocks' `proxy_pass` at `http://127.0.0.1:8080`, run `nginx -t && systemctl reload nginx`, then `systemctl disable --now varnish`. `vstacklet --rollback` undoes the whole install, sites and databases included; Varnish, its settings, the vendor's repository and the accounts its package added (varnish, vcache and varnishlog) go with it.

</details>

<details>
<summary><b>Redis: the password and a site's object cache</b></summary>

With `-redis`, Redis (from your release's archive) listens on the server itself only: 127.0.0.1, and ::1 where the server has IPv6, on port 6379 or the `-redisP` port. Nothing outside can reach it, and the firewall opens nothing for it. Every client must give the password first; it is the `requirepass` line in `/etc/vstacklet/redis/redis.conf`, readable by root only. systemd hands that file to Redis at each start (a drop-in in `/etc/systemd/system/redis-server.service.d`), and Redis reads it after its own `/etc/redis/redis.conf`, so its lines win; the package's own file is left as it is. To change the password or the port, edit vStacklet's file and run `systemctl restart redis-server`; keep the password to letters, digits and `! # % * + , . : ; = ? @ ^ _ ~ -` (the characters `-redisPw` accepts), since a space or a quote makes Redis read the line differently or not start at all; then update `WP_REDIS_PASSWORD` in `wp-config.php` if a site uses it. To try it from the server: `redis-cli -p 6379 --askpass` (it asks for the password without showing it), then `PING`. Redis's `CONFIG REWRITE` command writes the running settings, the password included, into `/etc/redis/redis.conf`, which the redis account can read; vStacklet never runs it.

For WordPress, an object cache plugin such as Redis Object Cache reads its settings from `wp-config.php`: `define('WP_REDIS_HOST', '127.0.0.1');`, `define('WP_REDIS_PORT', 6379);` and `define('WP_REDIS_PASSWORD', 'the password');`. vStacklet installs PHP's redis extension for the PHP you chose; it does not install a plugin or change `wp-config.php`. Redis keeps the package's other settings, so it saves its data to `/var/lib/redis` from time to time and has no memory limit of its own; for a cache only, you can add `maxmemory` and `maxmemory-policy allkeys-lru` lines to vStacklet's file.

Redis's background saves need the kernel's memory overcommit, so `-redis` sets `vm.overcommit_memory = 1` in `/etc/sysctl.d/60-vstacklet-redis.conf`; that applies to every program on the server. To turn Redis off and keep the site: `systemctl disable --now redis-server`. `vstacklet --rollback` undoes the whole install, sites and databases included; Redis, its data, settings and log, the redis account and group (the group stays if you added accounts to it), and vStacklet's drop-in and sysctl file go with it, and `vm.overcommit_memory` goes back to its value from before.

</details>

<details>
<summary><b>PostgreSQL: signing in, the admin role and its password</b></summary>

With `-postgre`, PostgreSQL 18 (from PostgreSQL's own repository, apt.postgresql.org: its source is `/etc/apt/sources.list.d/vstacklet-pgdg.sources`, its key `/etc/apt/keyrings/vstacklet-pgdg.gpg` and its pin `/etc/apt/preferences.d/vstacklet-pgdg`, which also takes libpq5, the client library other software on the server may use, and PostgreSQL's common tools from that repository) runs one cluster, `18/main`, in UTF-8, listening on the server itself only: 127.0.0.1, and ::1 where the server has IPv6, on port 5432 or the `-postgreP` port. Nothing outside can reach it, and the firewall opens nothing for it. vStacklet sets its addresses, port, encoding and password method in `/etc/postgresql-common/createcluster.d/vstacklet.conf` before the package creates the cluster, so the first start already listens there; once the cluster exists the port line is taken out of that file, so a cluster you add later gets a free port and still listens on the server itself only. The cluster's own settings are in `/etc/postgresql/18/main/`, where `pg_hba.conf` takes passwords from 127.0.0.1 and ::1 only. Its data is in `/var/lib/postgresql/18/main` and its log in `/var/log/postgresql/`.

`postgres`, PostgreSQL's superuser, signs in through the socket only: `runuser -u postgres -- psql`. It has no password. To make a database and a role for an application, for example: `runuser -u postgres -- createuser --pwprompt appuser` (it asks for the password, so it stays off the command line), then `runuser -u postgres -- createdb --owner appuser appdb`; the application connects to 127.0.0.1 on the port above with that role and password. For PHP, vStacklet installs the pgsql extension for the PHP you chose.

With `-postgreU 'name'`, vStacklet also makes an admin role of that name, a superuser that signs in with a password over 127.0.0.1 or ::1 (`psql -h 127.0.0.1 -U name -d postgres`), and through the socket with its password too: `pg_hba.conf` gets its own lines above the package's `local all all peer`, so a server account that happens to have the same name cannot sign in as it. Its password is generated, or read from the root-only file `-postgrePw` names, keep it to letters, digits and `! # % * + , . : ; = ? @ ^ _ ~ -`; it is written to `/root/.pgpass` (readable by root only), where psql finds it, with each `:` written as `\:` as that file needs. vStacklet sends the password to PostgreSQL only through psql's standard input, in a session that keeps the statement out of PostgreSQL's log.

PostgreSQL databases are in vStacklet's backups (see Backups below); `/root/.pgpass` and the admin role are not, so a rebuilt server gets an admin role and password of its own. To turn PostgreSQL off: `systemctl disable --now postgresql`. `vstacklet --rollback` undoes the whole install, databases included; PostgreSQL, its data, settings and log, the postgres account and group (the group stays if you added accounts to it), vStacklet's createcluster.d file, the repository's source, key and pin, and `/root/.pgpass` go with it.

</details>

<details>
<summary><b>ionCube Loader: what it loads and keeping it current</b></summary>

With `-ioncube`, PHP loads ionCube's loader for the PHP version you chose, from `/usr/local/ioncube/ioncube_loader_lin_<version>.so`, through `/etc/php/<version>/mods-available/ioncube.ini`, linked as `00-ioncube.ini` into PHP-FPM's and the command line's `conf.d` so it loads before the other extensions there, as ionCube asks. `php -v` names the loader and its version. ionCube's licence for it is beside it in `/usr/local/ioncube/LICENSE.txt`; the loader is free, and its source is closed.

The loader is needed only for PHP files encoded with ionCube's Encoder; plain PHP runs as before. Whether a particular encoded app runs on your PHP version depends on the Encoder version its vendor used: ask the app's vendor which loader and PHP versions it needs.

vStacklet does not update the loader after the install. ionCube lists each new loader on its [loaders page](https://www.ioncube.com/loaders.php); to move to a newer one, copy the file of the same name from ionCube's archive for your architecture into `/usr/local/ioncube` under another name, move it over the old one with `mv` (copying over a loaded file can crash running PHP workers), and run `systemctl restart php<version>-fpm`. To turn the loader off and keep it on the server, remove the two `00-ioncube.ini` links and restart PHP-FPM. `vstacklet --rollback` removes `/usr/local/ioncube`, the ini file and its links.

</details>

<details>
<summary><b>fail2ban: ban time, retries and lifting a ban</b></summary>

After repeated failed logins (fail2ban's defaults: 5 within 10 minutes) an address is refused on the SSH ports for 10 minutes, on IPv4 and IPv6; with `-ftp`, a second jail, `vsftpd`, does the same on the FTPS port and its transfer ports, reading `/var/log/vsftpd.log`. fail2ban follows the same SSH ports as the firewall, including a port moved with `-ssh`, and reads sshd's log from the systemd journal, so it works on servers without `/var/log/auth.log` (Debian 12 and 13 write none unless rsyslog is installed).

The jail is `/etc/fail2ban/jail.d/vstacklet.local`; to change the ban time or retries, or after moving SSH to another port, edit it and run `systemctl restart fail2ban`. `fail2ban-client status sshd` lists banned addresses, and `fail2ban-client set sshd unbanip <address>` lifts a ban. Save firewall rules only with fail2ban stopped (see the firewall above). `vstacklet --rollback` removes fail2ban.

</details>

<details>
<summary><b>Moving SSH to another port</b></summary>

With `-ssh`, the installer sets the `Port` line in `/etc/ssh/sshd_config` and restarts SSH; where sshd starts from ssh.socket, as on Ubuntu 24.04 and 26.04, it reloads systemd so the socket listens on the new port. Open sessions stay, the firewall and fail2ban follow the new port and close the old one, and the installer stops, with the previous `sshd_config` put back and SSH restarted on it, when sshd does not listen on the new port. Open a new session on the new port before you close the one you installed from. `vstacklet --rollback` puts the previous `sshd_config` and port back.

</details>

<details>
<summary><b>WordPress hardening and XML-RPC</b></summary>

With `-wp`, `wp-config.php` (it holds the database password) is set to mode 600, owned by `www-data`, the account both Nginx and PHP-FPM run as, and stays so whenever vStacklet adjusts the web root's permissions. With `-ftp`, the FTPS login works as `www-data` too, so it can read and replace `wp-config.php`: give its password only to someone you would trust with the database password. Nginx refuses PHP files in uploads folders and blocks `xmlrpc.php`. Jetpack and other apps or tools that publish over XML-RPC need it: to allow it, remove the `xmlrpc.php` block from `/etc/nginx/restrictions.conf` and reload Nginx. vStacklet puts no rate limit or fail2ban jail in front of `wp-login.php`, and none in front of `xmlrpc.php` if you reopen it: add your own (a rate limit in Nginx, or a fail2ban jail on Nginx's access log) if you need one.

</details>

<details>
<summary><b>Let's Encrypt certificates</b></summary>

Name the site with `-d` at install and vStacklet gets it a certificate from Let's Encrypt at the end of the install:

```bash
vstacklet -nginx -php '8.4' -mariadb -d 'example.com'
```

Before it changes anything, the installer checks that `example.com` points at this server: its public A and AAAA records must hold the address the server reaches the internet from, since Let's Encrypt checks the site at that address on port 80. Just before it asks Let's Encrypt, it also fetches a test file through the site's challenge folder, so a broken setup does not use up Let's Encrypt's allowance of failed checks. If the domain does not point here yet, the install goes on with a temporary certificate and says so; once the domain points here, run `vstacklet -tls` and it gets the certificate then. That is the usual order when moving a site: install, test through a hosts entry, point the domain at the server, then `vstacklet -tls`. `-tls` works only on a finished install and only for the site it installed (the name from `-d`, or from `-hn` when `-d` was left out); it is the only way to re-run an install step. `-d` names the site; the server's own hostname changes only with `-hn`.

vStacklet installs acme.sh 3.1.7 in `/root/.acme.sh`, downloaded from GitHub by its commit and checked against the digest vStacklet pins before any of it runs, and sets Let's Encrypt as its certificate authority before any account exists, so nothing is sent to acme.sh's default authority, ZeroSSL. `-e you@example.com` is optional: it gives Let's Encrypt a contact address for your account and goes nowhere else, except to sendmail's aliases with `-sendmail` (Let's Encrypt no longer sends expiry emails). The certificate (ECDSA) and its full chain are in `/etc/nginx/ssl/example.com/fullchain.pem`, the key in `privkey.pem` beside it, readable by root only, and the site's file points at them. acme.sh's own line in root's crontab (`crontab -l`), which the installer checks before it asks for the certificate, runs several times a day and renews the certificate when Let's Encrypt says it is time (ARI) or when acme.sh's schedule comes round, then reloads Nginx; certificates are getting shorter lives (Let's Encrypt plans 64 days from February 2027 and 45 days from February 2028), and renewal follows on its own. To renew now, before it is due: `/root/.acme.sh/acme.sh --home /root/.acme.sh --renew -d example.com --ecc --force` (each one counts against Let's Encrypt's limits). vStacklet never runs acme.sh's `--upgrade`, which fetches acme.sh's newest unreleased code without the pin. When a later vStacklet release moves the pin (for a security fix in acme.sh, say), update vStacklet and run `vstacklet --tls-update`: it installs the pinned release over the one on the server with the same checks, and keeps the account, the certificate and its renewals.

The site's HTTPS block sends `Strict-Transport-Security` with a one-year `max-age`, so once the site has a trusted certificate browsers keep to HTTPS for it. `includeSubDomains` and `preload` are left out, since they would bind every subdomain of your domain to HTTPS too; add them in `/etc/nginx/server.configs/directives/ssl.conf` when every subdomain serves HTTPS.

`--tls-staging` asks Let's Encrypt's staging service instead, for a test certificate browsers do not trust, without the production limits (five certificates for the same name a week, five failed checks an hour); run `vstacklet -tls` without it afterwards for a trusted one.

**Through Cloudflare's DNS** (`--dns cloudflare`): if your domain is on Cloudflare, Let's Encrypt can check it through DNS instead of the site, which works with Cloudflare's proxy on and on any HTTP port. vStacklet asks for a Cloudflare API token as it starts (not shown as you type, and never on the command line). Create it in Cloudflare's dashboard under My Profile, API Tokens, Create Token: start from the Edit zone DNS template, add the Zone Read permission, and limit the token to your domain's zone (you can also limit it to the server's addresses, IPv4 and IPv6 if it has both, and give it an expiry date). vStacklet then reads the domain's records, shows what it will do and, when it creates or changes any record, asks you to type yes: a missing A record (and AAAA where the server has public IPv6) is created pointing here, DNS only, or proxied through Cloudflare with `--dns-proxied`; a record that already points here is kept; a record that points elsewhere is changed. When nothing about the name points elsewhere (no record of its own pointing elsewhere, and no public answer, such as a wildcard record, for another address), the records are created before the certificate is asked for; otherwise every create and change waits until the certificate is installed, so a failed step never sends a live site's visitors to a server without its certificate, or splits them between servers. A CNAME, more than one record of a type, or a record of a kind (IPv4 or IPv6) the server has no public address for is refused. The records it creates or changes, with where a changed one pointed before, are listed in `/etc/vstacklet/tls`.

```bash
vstacklet -nginx -php '8.4' -mariadb -d 'example.com' --dns cloudflare
```

**Where the Cloudflare token is kept, and replacing it**: acme.sh needs the token at every renewal, so it is kept in `/root/.acme.sh/account.conf` as `SAVED_CF_Token`, in a folder readable by root only (the file is mode 600); it is in no log and no backup. vStacklet renews through its own small Cloudflare hook for acme.sh (`/root/.acme.sh/dnsapi/dns_vstacklet_cf.sh`), which hands the token to curl on its input: acme.sh's built-in Cloudflare plugin passes it as a command argument, which any account on the server can read while it runs. If the certificate is not issued and installed, vStacklet removes the token from the server again. The hook needs curl and jq at every renewal, so keep both installed. Anyone who reads that file can change every DNS record in the zone, so replace the token when it is about to expire, when someone who knew it or had root on the server leaves, if the server or a copy of that file may have been exposed, and otherwise on a schedule you choose. To replace it, create the new token at Cloudflare as above, run `vstacklet --tls-token` and paste it: vStacklet checks that it can read the zone and edit its records (it adds and removes a TXT record named `_vstacklet-check`) and only then saves it in place of the old one. Then delete the old token in Cloudflare's dashboard (My Profile, API Tokens). Cloudflare's own Roll action (the three dot icon, Roll) also works: it ends the old token at once, so run `vstacklet --tls-token` with the new one straight away, before the next renewal.

`vstacklet --rollback` removes acme.sh, its renewal line, its account and the saved token with the rest of the install; the certificate stays valid at Let's Encrypt until it expires. DNS records vStacklet created or changed at Cloudflare are not on the server, so they stay: the rollback lists them, with where a changed record pointed before, in its plan and in its log, for you to delete or point back in Cloudflare's dashboard.

</details>

<details>
<summary><b>Using your own certificate</b></summary>

To issue your own certificate with web-root verification (certbot `--webroot`, acme.sh `--webroot`), give the tool either your web root (`-wr`, `/var/www/html/vsapp` by default) or its `public` folder, the document root. Nginx answers the challenge files from both, as plain text, ahead of the rules that refuse hidden files. To use your certificate, point `ssl_certificate` and `ssl_certificate_key` in the site's file in `/etc/nginx/sites-available/` at the full-chain certificate and the key the tool wrote, then run `nginx -t` and reload Nginx.

</details>

<details>
<summary><b>Resetting file permissions</b></summary>

The installer sets the web root's permissions during the install: owned by `www-data` (the PHP-FPM user), folders 2775, files 664 and `wp-config.php` 600 when WordPress is installed. To set them again, for example after uploading files as root, run these as root (use your own web root if you set one with `-wr`):

```bash
chown -R www-data:www-data /var/www/html/vsapp
find /var/www/html/vsapp -type d -exec chmod 2775 {} +
find /var/www/html/vsapp -type f -exec chmod 664 {} +
[ -f /var/www/html/vsapp/public/wp-config.php ] && chmod 600 /var/www/html/vsapp/public/wp-config.php
```

</details>

<details>
<summary><b>Backups: taking, checking, scheduling and restoring</b></summary>

`vstacklet --backup` backs up every database (MariaDB or MySQL, and PostgreSQL), the sites in `/var/www` and the configuration vStacklet writes (Nginx, PHP, the database server, the firewall, fail2ban, `sshd_config`, and with the options that add them Varnish's rules, sendmail's settings and `/etc/aliases`, Redis's sysctl file, the FTPS login's PAM service, their systemd drop-ins, phpMyAdmin's `config.inc.php`, the ionCube Loader's folder `/usr/local/ioncube` (a copy of the exact loader, which ionCube stops serving after its next release), PostgreSQL's `/etc/postgresql` and vStacklet's createcluster.d file) into a folder of its own named by the UTC time, such as `/backup/vstacklet/20261201T023000Z`. Databases are dumped by root through the database server's socket, so no password goes on any command line, together with the database accounts that hold grants on them; PostgreSQL databases are dumped by `postgres` through its socket with pg_dump, each with its own settings, comment and grants and a list of the roles it needs, together with PostgreSQL's roles, their settings and memberships (a superuser, replication or BYPASSRLS role, such as the `-postgreU` admin, is not in a backup, nor is a membership in `pg_read_all_data`, `pg_write_all_data`, `pg_read_server_files`, `pg_write_server_files` or `pg_execute_server_program`, and the backup names each one it leaves out, with any database that needs such a role; `/root/.pgpass` is not in a backup either, and subscriptions are not restored). PostgreSQL's own databases (`postgres`, `template0`, `template1`) are never backed up, as MariaDB's and MySQL's are not; a backup says so when `postgres` holds tables. A name given with `--backup-db` is taken from every database server that has it. Every file is compressed and encrypted with gpg (AES-256) as it is written, so no unencrypted copy of a database or a file reaches the disk; `/backup` and everything in it is readable by root only, and each backup has a `SHA256SUMS` file. A folder with another disk mounted inside it is refused, since the backup would leave that disk out: back up the mounted folder in a backup of its own.

The key is `/root/vstacklet/backup.key`, made the first time you take a backup; it is not your database password. Keep a copy of it away from the server: without it no backup can be restored.

To choose what is backed up, give `--backup-db NAME` and `--backup-dir FOLDER` as often as needed, or `none` for neither; a folder can be any folder outside the system's own, such as `/srv/app`. `--backup-keep 14` keeps the newest 14 backups and removes older ones, counting every backup in `/backup/vstacklet` (the ones a restore takes first included); without it, nothing is removed here (and nothing at a remote, unless `--backup-keep-remote` gives the remotes a count of their own).

`vstacklet --backup-check` checks the newest backup, or the one you name, the way a restore uses it: the files against `SHA256SUMS`, every file decrypted, each database loaded into a scratch database, its table count compared and the scratch database dropped (a PostgreSQL database with the backup's roles, its owners and grants and its own settings, in a transaction that is rolled back, after checking that every role it needs is on the server or in the backup), and every archive listed. Run it after your first backup and now and then after that.

`vstacklet --backup-schedule 02:30` takes a backup every day at 02:30 server time with the options you give beside it, keeping the newest 7 unless you add `--backup-keep`. It is a systemd timer, so a run missed while the server was off runs at the next boot, and each run's output is in `journalctl -u vstacklet-backup`; a failed run shows in `systemctl status vstacklet-backup` and nowhere else, so look now and then. `vstacklet --backup-schedule off` removes it.

To keep a copy away from the server too, install rclone (`apt-get install rclone`), set up your storage as root with `rclone config` (Amazon S3 and S3-compatible storage, Backblaze B2, Dropbox, Google Drive, SFTP and more; the credentials stay in rclone's own config, readable by root only, and must not be encrypted with an rclone password), and add `--backup-remote NAME:PATH`, for example `vstacklet --backup-schedule 02:30 --backup-remote offsite:my-bucket/backups`. On bucket storage such as S3 and B2 the path starts with your bucket's name. Dropbox and Google Drive connect through a browser: on the server, `rclone config` tells you to run `rclone authorize` on a computer that has one and paste back what it prints. Each backup is copied to a folder named after the server's hostname (`offsite:my-bucket/backups/<hostname>/20261201T023000Z`), so several servers can share one remote, and compared with the local one; `--backup-keep` applies there too, to this server's folder only. When the server's disk holds fewer backups than you want kept, add `--backup-keep-remote`: `--backup-keep 3 --backup-keep-remote 14` keeps the newest 3 on the server and the newest 14 at each remote. Two things follow from a small count on the server: a night whose copy failed is sent again only while its backup is still on the server, so with 3 kept here a remote that stays down for five nights never gets the two oldest of them; and the counts belong to the run they are given to, so a `--backup` typed by hand with `--backup-keep 3` alone and the remote prunes that remote to 3 (`vsbackup run` uses the counts the schedule saved).

`vstacklet --restore 20261201T023000Z` puts a backup back. It checks the backup, refuses one taken on the other database server (MariaDB or MySQL), lists what it will replace and goes ahead only when you type yes. It refuses a backup taken on a newer version of the database server (for PostgreSQL, a newer major), a PostgreSQL database that needs a role neither on the server nor in the backup, and a folder that is, or holds, a mount point. It first takes a backup of the same databases and folders as they are now and loads every dump into a scratch database, then replaces each database, creates the database accounts that are missing (existing accounts keep their passwords; the backup's grants on these databases are added to them), creates the PostgreSQL roles that are missing (existing roles keep their passwords, settings and memberships, and get the backup's memberships they lack), replaces each PostgreSQL database (dropped, with every connection to it, then created with its owner, encoding and locales, loaded in one transaction, and given back its own settings, comment and grants) and replaces each folder. If it stops part way, it names the backup of the state before it, which `vstacklet --restore` puts back. The backup's configuration is unpacked to `/root/vstacklet/restore-20261201T023000Z` for you to compare; nothing in `/etc` is changed, and the restore lists the Nginx files that differ from the backup's.

To restore on a new server, install vStacklet with the same database servers (`-postgre` too when the backup holds PostgreSQL databases), at the same or a newer version, and without `-wp` (the backup brings back WordPress, its database and its database user; an account with privileges on every database, such as the `-mariadbU` admin, is not in a backup, and the backup says so), put your key back at `/root/vstacklet/backup.key` (owned by root, mode 600), copy the backup into `/backup/vstacklet/` (from the remote: `rclone copy offsite:my-bucket/backups/<hostname>/20261201T023000Z /backup/vstacklet/20261201T023000Z`), then run the restore. For a WordPress site, then copy the site's file in `/etc/nginx/sites-available/` and `wordpress.conf` and `restrictions.conf` from `/root/vstacklet/restore-20261201T023000Z/etc/nginx/` to `/etc/nginx/`, run `nginx -t` and `systemctl reload nginx`: without them Nginx serves PHP from uploads folders and `xmlrpc.php`. Without vStacklet, a file decrypts with `gpg --batch --pinentry-mode loopback --passphrase-file /root/vstacklet/backup.key -d FILE | gunzip` (install gpg first if a rollback removed it); a PostgreSQL dump (`pg-N.dump.gpg`) is pg_dump's own format, so leave out `| gunzip` and load it with pg_restore; a database's own settings and grants (`pgdb-N.sql.gz.gpg`) load with `... | gunzip | runuser -u postgres -- psql -v vsdb=NAME -d postgres`, NAME being the database.

**Age mode, signed sets and several remotes.** Add `--backup-recipient age1...` (an age public key, as `age-keygen` prints it; up to 4, each repeated) and every file is compressed with zstd and encrypted with age to those keys instead of gpg, so no key that opens a backup is on the server: keep the identities (the secret halves) somewhere else, such as a password manager. Install age first (`apt-get install age zstd`). In age mode a backup is a set named by its kind and time (`nightly-20261201T023000Z`; kinds nightly, manual, door, prerestore, final), each file named by its part only (`db-1.sql.zst.age`, `dir-1.tar.zst.age`, `config.tar.zst.age`, `manifest.age`; the database and folder names are inside the encrypted manifest). `SHA256SUMS` is signed with the server's own Ed25519 key, `/etc/vstacklet/backup-sign.key`, made on the first age-mode run, into `SHA256SUMS.sig`; a set is complete only when its signature is there and verifies, and an incomplete set at a remote (a copy that stopped part way) is removed by the next run. `vsbackup status` prints the signing key's public half: keep a copy off the server, since a restore on a new server trusts the sets that key signed. Each set also has a counts file beside it, `/backup/vstacklet/<set>.counts` (root only, never uploaded), so `vstacklet --backup-check <set>` checks an age-mode set without its identity: the signature, every file against `SHA256SUMS`, the sizes, and every file's age header and number of keys. Sets from before age mode keep their names and count toward `--backup-keep` with the nightly sets. `--backup-keep` counts nightly sets (and sets from before age mode); manual and prerestore sets are kept 7 days, one door set is kept, and final sets are kept until you remove them. `--backup-bundle` also uploads `set.tar`, one plain tar of the set's encrypted files with `SHA256SUMS` and its signature, so one download holds a whole set; it doubles the space a set takes at each remote. In age mode each server's folder at a remote is named by a random 12-letter id kept in `/etc/vstacklet/backup.conf`, never by its host or domain name. The signing key and vsbackup's remote credentials (`/etc/vstacklet/rclone.conf`) are never in a set's configuration archive: whoever opens a set cannot sign one or reach the remotes; a new server prints its own key, and a remote is connected again. Once a server is in age mode, a schedule without `--backup-recipient` is refused (run `--backup-schedule off` first to go back to gpg on purpose). gpg-mode backups restore as above; age-mode sets restore as below.

**Restoring an age-mode set, here or on a new server.** An age-mode set opens only with one of its identities, and vsbackup decrypts it only after proving the set is one your server made, with one of two trust anchors: `--expect-sha256 HASH`, the SHA-256 of the set's `SHA256SUMS` (`sha256sum SHA256SUMS`, written down when the set was made, or from a record you keep of your sets), or `--trust-key KEY`, the signing key's public half that `vsbackup status` printed on the server that made the set. So keep two things off the server, apart from each other: the identity (in a password manager, or in a file protected with `age -p`) and the signing key's public half (anywhere; it is public). Without either anchor vsbackup refuses, unless you add `--untrusted` and type yes at its prompt: then nothing proves where the set came from, and every other check still runs. `vsbackup check <set> --identity FILE --trust-key KEY` decrypts a set and checks it under the restore's rules without changing anything (a pass also clears the status's identity warning), and `vsbackup restore <set> --identity FILE --trust-key KEY` puts it back. The identity is a file holding `AGE-SECRET-KEY-1...` lines, or `/dev/fd/N` to hand it over without a file; a file protected with a passphrase is opened once at the terminal; vsbackup reads it once into a folder on `/run` that only root can read, never shows it, and removes it when it ends. Before anything is decrypted, every file of the set must match the anchored `SHA256SUMS`, and the set's folder may hold nothing else. Then the manifest is decrypted (an identity that does not open the set stops here), every folder archive's whole listing is checked before anything is unpacked (only plain files, folders and links, every name inside the folder it restores, no link pointing outside it, nothing under a link, hard links only to earlier files), the accounts file is read statement by statement and never run whole (`CREATE USER` for accounts other than the server's own, and grants of database privileges on the set's own databases only: no `ON *.*`, no `WITH GRANT OPTION`, no proxy), and a view, trigger, routine or event may name only the database's own account as its definer. Every dump is loaded with the MariaDB client in sandbox mode (MariaDB 10.5.25, 10.6.18, 10.11.8, 11.0.6 or later; an older client, or MySQL's, is refused with its version named), running as `nobody` under an account with rights on that one database only: the database's own account when the dump names it as a definer (it is given all privileges on its database, and its password is put back after the load), otherwise an account made for the load and dropped after it. For a WordPress site, the database its `wp-config.php` names must belong to a plain account with rights on that database only here (no role, no other database, no global privilege), on this server (`localhost` or `127.0.0.1`); restoring in place, the site here must name the same database and account, and onto a new site neither may exist yet. A `wp-config.php` that names its database by code (an environment variable, another file), names it more than once, is a link to anything but a file beside it, or is a hard link is left aside with a note, and those checks do not run for it; one that is a link to a file beside it is read through that file, in the set and on this server alike. Sets with PostgreSQL databases are refused in age mode for now. Then the restore goes as above: a plan, a typed yes, a prerestore set of what it will replace (to the keys the schedule saved), every dump tried in a scratch database first, the accounts created, the databases replaced, and each folder unpacked beside the old one (owners as in the set; no setuid, setgid or world-writable bits) and swapped in. The configuration is unpacked to `/root/vstacklet/restore-<set>` for comparing and never applied; the Nginx and PHP files that differ are listed.

On a new server: install vStacklet with the same database server at the same or a newer version, without `-wp` (the set brings WordPress, its database and its account back), or put vsbackup on any server as below; install `age zstd openssl`; copy the set's folder into `/backup/vstacklet/` (`rclone copy <remote>:vsbackup/<server id>/nightly-20261201T081500Z /backup/vstacklet/nightly-20261201T081500Z`, or unpack the set's `set.tar` into that folder with `tar -xf set.tar --no-same-owner -C /backup/vstacklet/nightly-20261201T081500Z`); then `vsbackup restore nightly-20261201T081500Z --identity FILE --trust-key KEY`. Copy the site's Nginx files from `/root/vstacklet/restore-<set>/etc/nginx/` as for a gpg restore above. The new server makes its own signing key at its first age-mode run; keep its public half off the server as well.

Besides `--backup-remote`, an age-mode run copies each set to vsbackup's own remotes in `/etc/vstacklet/rclone.conf` (root only, mode 600, set and checked by vStacklet): one named `dropbox` and one named `gdrive`, into `vsbackup/<server id>` at each; they take age-mode sets only, and a gpg-mode run leaves them out and says so. A `--backup-remote` may not take either name. In age mode the gpg sets the server left at a `--backup-remote` before (its hostname folder) are rotated out there as older nightlies. A set at a remote without its `SHA256SUMS.sig` (a copy that stopped part way) is removed and copied again; one whose signature does not verify with the server's key is kept, the run ends with an error naming every such set, and nothing is removed at that remote until you put the old signing key back or remove those sets there yourself (`rclone purge <remote folder>/<set>`). Every remote gets every set and is compared by name, size and hash; before a run, `/backup/vstacklet` must have room for the newest set and a quarter more (the databases and folders uncompressed when there is no earlier set; twice that with the bundle), and the free space a remote reports is read before each copy; a set that won't fit is refused with the numbers; a failure at one remote never skips another, and old sets are removed only at the remotes whose copy worked.

**vsbackup.** vsbackup is a standalone command: it runs these backups on any server, whatever installed it (a vStacklet 4 or 3.x server, or none), from its own copy of the backup module, `/usr/local/lib/vsbackup/backup.sh`, which it checks against the SHA-256 it carries, so a library from another version is refused. vStacklet installs both (and the `vsb` alias) at install and whenever `vstacklet` runs a backup command, each checked against the installer's pins first. On any other Debian or Ubuntu server, as root, from a copy of vStacklet at one commit: `install -d -m 755 /usr/local/lib/vsbackup && install -m 644 setup/lib/backup.sh /usr/local/lib/vsbackup/backup.sh && install -m 755 setup/vsbackup.sh /usr/local/sbin/vsbackup`, then `apt-get install gpg rclone` (and `age zstd openssl` for age mode, `curl openssl` for the heartbeat); vsbackup needs systemd 251 or newer (Debian 12, Ubuntu 24.04 and later). To take it off such a server: `vsbackup schedule off`, then remove `/usr/local/sbin/vsbackup`, `/usr/local/lib/vsbackup` and `/var/lib/vsbackup` (the sets in `/backup/vstacklet` and `/etc/vstacklet` stay until you remove them). vsbackup keeps its files in the same places on either kind of server. The schedule and the run-now door run vsbackup itself. Its commands: `vsbackup run [--final]` takes a backup now with the options the schedule saved in `/etc/vstacklet/backup.conf`, `vsbackup check [set] [--identity FILE --trust-key KEY]`, `vsbackup restore <set> [--identity FILE --trust-key KEY]`, `vsbackup schedule 03:15 --tz America/Chicago [--backup- options]` (the same one timer as `--backup-schedule`; the later replaces the earlier), `vsbackup status [--json]`. `--backup-tz ZONE` runs the schedule in that time zone and `--backup-delay N` starts it up to N minutes late at random; the scheduled run waits up to 3 hours for a backup still running instead of skipping the night. After every run the status is written to `/var/lib/vsbackup/status.json` (no secret in it; readable by the site's PHP user's group): the last run and each stage (local, encrypted, signed, and per remote uploaded and verified), the sets kept here and at each remote, free space, the next run and, in age mode, a warning until the identity has been proven on a set.

**Heartbeat.** `vsbackup heartbeat --url https://...` (or `vstacklet --backup-heartbeat URL`) posts the status after every backup run, a failed one too, to that URL, so whoever watches the server hears from it each night and notices when it goes quiet. Each post is `{"format": 1, "server_id", "time", "counter", "status"}` (the status is `status.json`; the time is UTC; the counter only goes up), signed with the server's Ed25519 signing key (`/etc/vstacklet/backup-sign.key`, the one age mode signs sets with, made here in either mode when it is missing): the header `X-Vsbackup-Key` carries the key's fingerprint (`SHA256:<hex>`) and `X-Vsbackup-Signature` the base64 Ed25519 signature over the body's exact bytes, which `openssl pkeyutl -verify -rawin` checks with the public key. `vsbackup heartbeat --show-key` prints that public key to register with the receiver; `vsbackup heartbeat --send` posts once now to check it; `vsbackup heartbeat --off` stops it. The receiver answers 204 when it keeps a post; any other answer is shown by `vsbackup status` (its status and error tag) and never fails the backup. The URL is https to any host, or http only to the server itself (localhost, 127.0.0.1, [::1]); its path is letters, digits and `. _ ~ / -`, with no query and no user, 300 characters at most. It is kept in `/etc/vstacklet/heartbeat.conf` (root only, since a URL may hold a secret), never in a set, the status or curl's command line; `vsbackup heartbeat --url -` reads it from standard input instead: at a terminal it asks for it and does not show it (paste it there), or give it from a file with `< file`; either way it is not on a command line, where other users' `ps`, the shell's history and sudo's log would see it (`echo URL |` puts it back in the history). Redirects are not followed, and root's `~/.curlrc` is not read. A receiver should keep the newest time and counter per key and refuse a post whose time or counter is not newer, so an old post replayed is caught; a server that is broken into can still post "ok", so the receiver also looks at the remote copies themselves.

**Run now from the site.** While a schedule is set, the site's PHP user can ask for a backup by creating any file in `/var/lib/vsbackup/requests/` (root, group the PHP user, mode 1730: it can create entries but never list or read them); `vsbackup-request.path` starts `vsbackup-request.service`, which removes every entry without reading or following any and runs at most one such backup a day, none from 60 minutes before the nightly run until it ends, as a door set (`door-<UTC time>`, in either mode): one door set is kept, so asking every day never pushes a nightly set out. Its decision is in `status.json`. `vstacklet --backup-schedule off` removes the schedule and this door.

`vstacklet --rollback` shows the signing key's public half, its fingerprint and the server id to keep first, then removes the backup schedule, vsbackup and its library, `/var/lib/vsbackup` and the request units, and keeps the backups and the gpg key; the signing key (age mode and the heartbeat) and the heartbeat's URL go with `/etc/vstacklet`.

</details>

<details>
<summary><b>Rollback: what it removes and what stays</b></summary>

Should the install fail, run `vstacklet --rollback` on its own. It removes the packages and directories the installer added, and the system accounts those packages added (mysql, postgres, redis and the like) when they were not on the server before; if removing a package fails, it keeps those folders and accounts for its next run, so run it again once apt can remove the packages. On the first install on a fresh server, run within six hours of the first bootstrap, it also removes the tools the bootstrap installed for itself (git, gpg and the like), while tools that were already on the server, and anything you installed between the bootstrap and the installer, stay.

When the installer stops before its first change (an option or check it refuses, or leaving at its prompt), there is no install record yet: `vstacklet --rollback` then undoes the bootstrap from the bootstrap's own record, at any time after it, removing the tools the bootstrap installed and putting back their manual marks and `/root/.bashrc`; tools that were already on the server stay, as does anything installed since and any of the bootstrap's tools it needs. Running the bootstrap again before an install, as after a refused one, keeps the record the first bootstrap took, so this still holds.

These always stay: sudo, the vStacklet command and its folders (/opt/vstacklet, /usr/local/bin/vstacklet, /root/vstacklet), and the /backup folders with any backups in them and their key, `/root/vstacklet/backup.key`, since they may be the only copy of the sites and databases the rollback deletes; the rollback lists them, and removes the backup schedule. The rollback also works after a release leaves regular support, while its packages are still on the Debian mirrors; once a release has moved to archive.debian.org, the rollback cannot restore its package sources and the server must be rebuilt from a fresh image. A server upgraded to a new release since its install cannot be rolled back and must be rebuilt from a fresh image.

If the bootstrap's download from GitHub fails, or the branch changes after its version check so the download no longer holds vStacklet 4, the bootstrap undoes its own changes before it stops, since no `vstacklet` command is in place yet to run `--rollback`: on a fresh server it removes the tools it installed (git, gpg and the like; tools that were already on the server stay, as do sudo and any boot, kernel, SSH or package-manager package), puts back their manual marks and `/root/.bashrc`, and removes the `/backup` and `/root/vstacklet` folders it created and its record of the server. The package upgrades it ran first stay. If it cannot undo all of it, it names the packages left and the `apt-get purge` line that removes them.

</details>

---

## F.A.Q. <sup><sub>([Back to top](#vstacklet))</sub></sup>

**Q:** Which releases does vStacklet 4 support?<br>
**A:** Debian 12 (bookworm), Debian 13 (trixie), Ubuntu 24.04 (noble) and Ubuntu 26.04 (resolute); the installer refuses any other release before making any change. Older releases (Ubuntu 16.04 to 22.04, Debian 8 to 11) are not supported.

Debian 12 left Debian's regular security support on 2026-07-11 and is covered by Debian LTS until 2028-06-30. For a new server, Ubuntu 26.04 or Debian 13 gives you longer support.

**Q:** MariaDB or MySQL?<br>
**A:** Either; WordPress runs on both. `-mariadb` installs MariaDB from your release's own archive; `-mysql` installs MySQL 8.4 LTS from MySQL's own repository. Pick the one your sites or tools ask for; one server takes one of them. phpMyAdmin, the FTP server and the other 3.x options are covered in [What changed in 4.0](#what-changed-in-40-back-to-top), with what to use instead and why each changed.

**Q:** Which PHP versions can I choose?<br>
**A:** PHP 8.3, 8.4 or 8.5 on Debian 12, Debian 13, Ubuntu 24.04 and Ubuntu 26.04. The installer refuses any other version before making any change.

**Q:** What happens when a vendor's repository key (nginx.org, Sury PHP, MySQL, Varnish, PostgreSQL) expires or changes?<br>
**A:** vStacklet 4 installs vendor packages only with keys whose fingerprints it pins. When a pinned key, or the subkey it signs the vendor's packages with, is within 90 days of expiring (Varnish's signing subkey expires on 2027-12-18), the installer says so during the package check and again in the end summary; after the vendor renews it, run `vstacklet --refresh-keys` to fetch the renewed key, which is accepted only if its fingerprint still matches. When a vendor replaces its key with a new one, vStacklet refuses it on purpose: update vStacklet to a version that pins the new key, then run `vstacklet --refresh-keys`.

**Q:** Can I upgrade a server that runs vStacklet 3.x?<br>
**A:** No. A 3.x server can't be upgraded to vStacklet 4 in place; vStacklet 4 installs on fresh servers only. Where the bootstrap finds a 3.x install's files (its install record, vs-backup, vs-perms or its log folder), it stops before it changes anything and leaves the 3.x install as it is. Don't run `vstacklet --check_update` on a 3.x server, and don't run the bootstrap there expecting an upgrade: since 4.0, the 3.x update command resets its copy at /opt/vstacklet to vStacklet 4 and copies vStacklet 4's command over `vstacklet`, and vStacklet 4 refuses to run on a 3.x server. Your sites, `vs-backup` and `vs-perms` keep working either way. If you already ran it, run these as root to get the 3.x command back and keep `--check_update` on 3.x:

```bash
git -C /opt/vstacklet rebase --abort 2>/dev/null; git -C /opt/vstacklet fetch --tags origin
git -C /opt/vstacklet checkout -f v3.1.2239
install -m 0755 /opt/vstacklet/setup/vstacklet-server-stack.sh /usr/local/bin/vstacklet
echo v3.1.2239 > /opt/vstacklet/config/system/branch
```

The last 3.x release is the tag v3.1.2239, which is no longer maintained.

**Q:** What happened to vs-backup and vs-perms?<br>
**A:** They are 3.x tools and vStacklet 4 does not install them. vStacklet 4 sets the web root's permissions at install (see Resetting file permissions under [Working with your server](#working-with-your-server-back-to-top) to set them again), and backups are part of the `vstacklet` command (`vstacklet --backup`; see Backups under [Working with your server](#working-with-your-server-back-to-top)). [What changed in 4.0](#what-changed-in-40-back-to-top) says why.

**Q:** Why Nginx and not Apache?<br>
**A:** vStacklet is built on Nginx with PHP-FPM, set up to work together. New to Nginx? Try it on a test server first; vStacklet sets up the configuration for you, and `vstacklet --rollback` removes what the installer added.

**Q:** Is vStacklet actively maintained?<br>
**A:** Yes. vStacklet is tested on Debian 12, Debian 13, Ubuntu 24.04 and Ubuntu 26.04 amd64 lab servers; the installer also accepts arm64, which has not had the same test run. I maintain it on my own; report issues and suggestions as described under [Contributing](#contributing-back-to-top).

**Q:** Do you take donations?<br>
**A:** No. vStacklet is free. If you want to give back, donate to a charity or an open-source project you use, or contribute to the code.

---

## Credits <sup><sub>([Back to top](#vstacklet))</sub></sup>

vStacklet began as a pull request to [quick-lemp](https://github.com/jbradach/quick-lemp/), which is no longer maintained; the two projects have since parted entirely.

---

## Contributing <sup><sub>([Back to top](#vstacklet))</sub></sup>

Suggestions, critiques and changes are welcome. Report a problem or suggest an improvement in the repo's [Issues](https://github.com/JMSDOnline/vstacklet/issues); see [CONTRIBUTING.md](CONTRIBUTING.md) for code contributions. The installer's functions are documented module by module in [docs/setup/lib](https://github.com/JMSDOnline/vstacklet/tree/main/docs/setup/lib), one page for each file in `setup/lib`, generated from the comments above each function.

<div align="center">

[![DigitalOcean Referral Badge](https://web-platforms.sfo2.cdn.digitaloceanspaces.com/WWW/Badge%201.svg)](https://www.digitalocean.com/?refcode=917d3ff0e1c8&utm_campaign=Referral_Invite&utm_medium=Referral_Program&utm_source=badge)

Referral link: if you sign up to DigitalOcean through this badge, the maintainer may receive a referral reward.

</div>
