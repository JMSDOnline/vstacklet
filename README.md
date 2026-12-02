# vStacklet - A Buff LEMP Stack Kit

---

<div align="center">

| ![vStacklet - A Buff LEMP Stack Kit](https://github.com/JMSDOnline/vstacklet/blob/main/developer_resources/images/vstacklet-lemp-kit.png "vStacklet") |
| ----------------------------------------------------------------------------------------------------------------------------------- |
| **vStacklet - A Buff LEMP Stack Kit**                                                                                               |

## Script status

  Version: v4.0.0.948
  Build: 948

[![MIT License](https://img.shields.io/badge/license-MIT%20License-blue.svg?style=flat-square)](https://github.com/JMSDOnline/vstacklet/blob/main/LICENSE)

### Supported OS/Distro

| Debian | [![Debian 12 Supported](https://img.shields.io/badge/Debian%2012-supported-green.svg?style=flat-square)](https://github.com/JMSDOnline/vstacklet) | [![Debian 13 Supported](https://img.shields.io/badge/Debian%2013-supported-green.svg?style=flat-square)](https://github.com/JMSDOnline/vstacklet) |
|--------------|--|--|
| Ubuntu | [![Ubuntu 24.04 Supported](https://img.shields.io/badge/Ubuntu%2024.04-supported-green.svg?style=flat-square)](https://github.com/JMSDOnline/vstacklet) | [![Ubuntu 26.04 Not yet](https://img.shields.io/badge/Ubuntu%2026.04-not%20yet-lightgrey.svg?style=flat-square)](https://github.com/JMSDOnline/vstacklet) |

</div>

---

<!-- TABLE OF CONTENTS -->
<details open="open">
  <summary>Table of Contents</summary>
  <ol>
    <li><a href="#what-is-vstacklet-back-to-top">What is vStacklet?</a></li>
    <li><a href="#script-features-back-to-top">Script Features</a></li>
    <li><a href="#what-changed-in-40-back-to-top">What changed in 4.0</a></li>
    <li><a href="#working-with-your-server-back-to-top">Working with your server</a></li>
    <li><a href="#getting-started-back-to-top">Getting Started</a>
          <ul>
            <li><a href="#prerequisites-back-to-top">Prerequisites</a></li>
            <li><a href="#installation-back-to-top">Installation</a></li>
            <li><a href="#example-back-to-top">Example</a></li>
            <li><a href="#rolling-back-back-to-top">Rolling back</a></li>
            <li><a href="#additional-options--usage-back-to-top">Additional Options & Usage</a></li>
          </ul>
        </li>
    <li><a href="#faq-back-to-top">F.A.Q.</a></li>
    <li><a href="#the-to-do-list-back-to-top">The TO-DO List</a></li>
    <li><a href="#additional-notes-and-honorable-mentions-back-to-top">Additional Notes and honorable mentions</a></li>
    <li><a href="#contributing-back-to-top">Contributing</a></li>
  </ol>
</details>

---

> [!WARNING]
>
> vStacklet 4.0 installs on Debian 12 (bookworm), Debian 13 (trixie) and Ubuntu 24.04 (noble) only. Ubuntu 26.04 is not supported yet; the installer refuses it before making any change. Older releases (Ubuntu 16.04 to 22.04, Debian 8 to 11) are not supported.
>
> vStacklet is a utility for quickly getting a server with WordPress deployed. It is a full kit that installs what a WordPress server needs in one run, not a tool for installing components one at a time. If you are looking for a modular script, [Quick LEMP](https://github.com/jbradach/quick-lemp/) is the script that inspired vStacklet. Do note that Quick LEMP is not actively maintained and I wouldn't recommend using it for production use.

## What is vStacklet? <sup><sub>([Back to top](#vstacklet---a-buff-lemp-stack-kit))</sub></sup>

**One command turns a fresh Debian or Ubuntu server into a fast, locked-down WordPress server.**

vStacklet installs a [LEMP stack](https://lemp.io) (Linux, Nginx, MariaDB, PHP) and WordPress, configured to work together, with a firewall and SSH protection on by the end of the install, and a rollback if anything goes wrong. It runs on Debian 12, Debian 13 and Ubuntu 24.04.

---

## Script Features <sup><sub>([Back to top](#vstacklet---a-buff-lemp-stack-kit))</sub></sup>

### The stack

| | |
|---|---|
| **Nginx** | From nginx.org, with HTTP/2, IPv6 and a self-signed certificate on 443 to start with |
| **PHP 8.3, 8.4 or 8.5** | Your choice, 8.4 by default, with OPcache and the Memcached, igbinary and Imagick extensions where the release offers them |
| **MariaDB** | From your release's own archive (10.11 on Debian 12 and Ubuntu 24.04, 11.8 on Debian 13), with a database and user staged for WordPress |
| **WordPress** | Installed and staged in your web root with `-wp` |

### Secure from the start

- **Firewall** for IPv4 and IPv6: inbound traffic is dropped except SSH, HTTP and HTTPS.
- **fail2ban for SSH**: an address with repeated failed logins is refused for 10 minutes.
- **Hardened WordPress** with `-wp`: `wp-config.php` readable by PHP only, no PHP run from uploads folders, `xmlrpc.php` blocked.
- **SSH on another port** with `-ssh`: checked before and after, with your previous settings put back if a check fails.
- **Pinned vendor keys**: packages from nginx.org and PHP's vendor repository are accepted only with keys whose fingerprints vStacklet pins.

### Safe to try

- **One-command rollback**: `vstacklet --rollback` removes what the installer added, and the bootstrap undoes itself if it stops at the download.
- **A log for every run** in `/var/log/vstacklet/`, earlier logs kept.
- **A quiet installer**: colour-coded steps and only what matters on screen.

### Lightweight

- No Apache, no bloat: just the essentials, documented script by script and commented throughout.
- Certificates you issue yourself work out of the box: certbot and acme.sh with `--webroot` can issue and renew.

How each of these works, and how to change it, is in [Working with your server](#working-with-your-server-back-to-top).

---

## What changed in 4.0 <sup><sub>([Back to top](#vstacklet---a-buff-lemp-stack-kit))</sub></sup>

vStacklet 4.0 is a rewrite for current Debian and Ubuntu. Some 3.x options were not carried over as they were, because they left servers open or depended on software that is no longer maintained. Passing one of them stops the installer before it changes anything. Below is what to use instead, and why each one changed. Options marked *returning* are being rebuilt, hardened, for a 4.0.x release.

**MySQL** (`-mysql`, `-mysqlU`, `-mysqlPw`, `-mysqlP`) · *returning*
- Use instead: MariaDB (`-mariadb`, `-mariadbU`, `-mariadbPw`), from your release's own archive. It is a drop-in replacement for MySQL, and 4.0's test installs ran WordPress on it on every supported release.
- Why: 3.x found MySQL's repository package by scraping a web page and installed it without checking it. It returns from MySQL's own signed repository.

**phpMyAdmin** (`-pma`) · *returning*
- Use instead: the `mariadb` command on the server (root signs in through the socket, no password needed), or a desktop database client over an SSH tunnel.
- Why: 3.x linked phpMyAdmin into every site's public folder with no extra login layer in front of it. It returns reachable only from the server itself, through an SSH tunnel.

**FTP server** (`-ftp`) · *returning, off by default*
- Use instead: SFTP. It runs on the SSH server you already have; FileZilla, WinSCP and Cyberduck all speak it. Sign in with your SSH user on your SSH port.
- Why: 3.x installed an FTP server on every server, listening on port 21 with passwords sent in plain text. It returns only when you ask for it, with a warning.

**Sendmail** (`-sendmail`, `-sendmailP`) · *returning*
- Use instead: an SMTP plugin for WordPress that sends through your mail provider.
- Why: many hosting providers block outgoing port 25, so mail sent straight from a server often never arrives, and an SMTP relay is the usual route. It returns listening on the server itself only.

**Varnish** (`-varnish`, `-varnishP`) · *returning*
- Use instead: Nginx serves your pages directly; a WordPress caching plugin covers page caching.
- Why: the Varnish versions in Debian and Ubuntu are end-of-life upstream, and 3.x left Varnish's admin port open on every address. It returns from the vendor's 9.1 LTS, with its admin port on the server itself only.

**Redis** (`-redis`, `-redisPw`, `-redisP`) · *returning*
- Use instead: nothing yet in 4.0; WordPress runs without an object cache.
- Why: 3.x set Redis's password only while Redis was running, so a restart left it with none. It returns with the password in its configuration and listening on the server itself only.

**ionCube Loader** (`-ioncube`) · *returning*
- Use instead: nothing yet in 4.0.
- Why: 3.x installed the loader for PHP 8.1 only, from a download it did not check. Loaders now exist for PHP 8.3, 8.4 and 8.5, so it returns checked, for the PHP you choose.

**Let's Encrypt certificates** (`-d`, `--dns`, `-e`) · *returning*
- Use instead: certbot or acme.sh with `--webroot`; issuance and renewal work out of the box (see [Using your own certificate](#working-with-your-server-back-to-top)).
- Why: 3.x installed acme.sh from an old, unpinned source. It returns pinned to a current acme.sh release (releases before 3.1.7 let values from the certificate authority run shell commands).

**PostgreSQL** (`-postgre` and its options) · *returning*
- Use instead: MariaDB for WordPress, which does not use PostgreSQL.
- Why: 3.x trusted PostgreSQL's repository key for every repository on the server and passed database passwords on the command line. It returns from its own signed repository with its key limited to it.

**CSF** (`-csf`, `-csfCf`) · *removed*
- Use instead: vStacklet's own firewall and fail2ban, both on by default.
- Why: ConfigServer closed on 31 August 2025, and CSF gets no more updates.

**HHVM** (`-hhvm`) · *removed*
- Use instead: PHP 8.3, 8.4 or 8.5 with PHP-FPM.
- Why: HHVM no longer runs PHP.

**vs-backup and vs-perms** (3.x helper tools) · *backups returning*
- Use instead: vStacklet 4.0 keeps the web root's permissions itself; for backups, your hosting provider's snapshots or a WordPress backup plugin.
- Why: both tools updated themselves from the main branch on every run without any check. Backups return as a 4.0 tool with private files and no password on any command line.

---

## Working with your server <sup><sub>([Back to top](#vstacklet---a-buff-lemp-stack-kit))</sub></sup>

<details>
<summary><b>Firewall: opening another port</b></summary>

The firewall covers IPv4 and IPv6 and drops inbound traffic except SSH (the ports sshd is set to and listens on, including a port moved with `-ssh`), HTTP and HTTPS (80 and 443, or the `-http` and `-https` ports). Ping and other ICMP, DHCP replies and replies to the server's own connections pass, and outbound traffic is not limited. The rules are in their own chain, `vstacklet-input`, saved to `/etc/iptables/rules.v4` and `rules.v6`, which netfilter-persistent loads at boot.

To open another port, for example 8080: `iptables -I vstacklet-input 1 -p tcp --dport 8080 -j ACCEPT`, the same with `ip6tables`, then save the rules with fail2ban stopped, so its bans are not saved with them: `systemctl stop fail2ban && netfilter-persistent save; systemctl start fail2ban`. A ban saved with the rules comes back at every boot beside the one fail2ban restores, and lifting the ban then leaves the saved copy in place.

The package that saves the rules (iptables-persistent) removes ufw: on a server where ufw is installed but inactive, as on a fresh Ubuntu, the installer says so and `vstacklet --rollback` reinstalls ufw; an active ufw stops the installer before it changes anything. `vstacklet --rollback` removes the rules.

</details>

<details>
<summary><b>fail2ban: ban time, retries and lifting a ban</b></summary>

After repeated failed logins (fail2ban's defaults: 5 within 10 minutes) an address is refused on the SSH ports for 10 minutes, on IPv4 and IPv6. fail2ban follows the same SSH ports as the firewall, including a port moved with `-ssh`, and reads sshd's log from the systemd journal, so it works on servers without `/var/log/auth.log` (Debian 12 and 13 write none unless rsyslog is installed).

The jail is `/etc/fail2ban/jail.d/vstacklet.local`; to change the ban time or retries, or after moving SSH to another port, edit it and run `systemctl restart fail2ban`. `fail2ban-client status sshd` lists banned addresses, and `fail2ban-client set sshd unbanip <address>` lifts a ban. Save firewall rules only with fail2ban stopped (see the firewall above). `vstacklet --rollback` removes fail2ban.

</details>

<details>
<summary><b>Moving SSH to another port</b></summary>

With `-ssh`, the installer sets the `Port` line in `/etc/ssh/sshd_config` and restarts SSH; where sshd starts from ssh.socket, as on Ubuntu 24.04, it reloads systemd so the socket listens on the new port. Open sessions stay, the firewall and fail2ban follow the new port and close the old one, and the installer stops, with the previous `sshd_config` put back and SSH restarted on it, when sshd does not listen on the new port. Open a new session on the new port before you close the one you installed from. `vstacklet --rollback` puts the previous `sshd_config` and port back.

</details>

<details>
<summary><b>WordPress hardening and XML-RPC</b></summary>

With `-wp`, `wp-config.php` (it holds the database password) is set to mode 600, readable by the PHP-FPM user (`www-data`) only, and stays so whenever vStacklet adjusts the web root's permissions. Nginx refuses PHP files in uploads folders and blocks `xmlrpc.php`. Jetpack and other apps or tools that publish over XML-RPC need it: to allow it, remove the `xmlrpc.php` block from `/etc/nginx/restrictions.conf` and reload Nginx.

</details>

<details>
<summary><b>Using your own certificate</b></summary>

Certificates you issue yourself with web-root verification (certbot `--webroot`, acme.sh `--webroot`) work: give the tool either your web root (`-wr`, `/var/www/html/vsapp` by default) or its `public` folder, the document root. Nginx answers the challenge files from both, as plain text, ahead of the rules that refuse hidden files, so issuance and renewal work. To use your certificate, point `ssl_certificate` and `ssl_certificate_key` in the site's file in `/etc/nginx/sites-available/` at the full-chain certificate and the key the tool wrote, then run `nginx -t` and reload Nginx.

</details>

<details>
<summary><b>Rollback: what it removes and what stays</b></summary>

Should the install fail, run `vstacklet --rollback` on its own. It removes the packages and directories the installer added. On the first install on a fresh server, run within six hours of the bootstrap, it also removes the tools the bootstrap installed for itself (git, gpg and the like), while tools that were already on the server, and anything you installed between the bootstrap and the installer, stay.

When the installer stops before its first change (an option or check it refuses, or leaving at its prompt), there is no install record yet: `vstacklet --rollback` then undoes the bootstrap from the bootstrap's own record, at any time after it, removing the tools the bootstrap installed and putting back their manual marks and `/root/.bashrc`; tools that were already on the server stay, as does anything installed since and any of the bootstrap's tools it needs.

These always stay: sudo, the vStacklet command and its folders (/opt/vstacklet, /usr/local/bin/vstacklet, /root/vstacklet) and the empty /backup folders. The rollback also works after a release leaves regular support, while its packages are still on the Debian mirrors; once a release has moved to archive.debian.org, the rollback cannot restore its package sources and the server must be rebuilt from a fresh image. A server upgraded to a new release since its install cannot be rolled back and must be rebuilt from a fresh image.

</details>

---

## Getting Started <sup><sub>([Back to top](#vstacklet---a-buff-lemp-stack-kit))</sub></sup>

### Prerequisites <sup><sub>([Back to top](#vstacklet---a-buff-lemp-stack-kit))</sub></sup>

*You should read these scripts before running them so you know what they're doing.* Changes may be necessary to meet your needs.

**You can review the setup script documentation [here](https://github.com/JMSDOnline/vstacklet/blob/main/docs/setup/vstacklet-server-stack.sh.md)**

**Setup** must be run as **root** on a fresh **Debian 12**, **Debian 13** or **Ubuntu 24.04** installation. **Stack** should be run on a server without any existing LEMP or LAMP components.

---

### Installation <sup><sub>([Back to top](#vstacklet---a-buff-lemp-stack-kit))</sub></sup>

**vStacklet FULL Kit - Installs and configures the vStacklet LEMP kit stack**

**This script is to be ran first**. First you will need to download the vStacklet installation script and make it executable. You can do this by running the following command:

> [!IMPORTANT]
>
> - This script will only download the vStacklet kit and install the `vstacklet` command.
> - Install from the main branch. The `-b` option names another branch (default: main); other branches are for development and may hold older or unfinished code, so do not use them on a server you depend on. The bootstrap reads the branch's version first and refuses one that doesn't hold vStacklet 4, before anything is installed.
> - If the download from GitHub fails, or the branch changes after that check so the download no longer holds vStacklet 4, the bootstrap undoes its own changes before it stops, since no `vstacklet` command is in place yet to run `--rollback`: on a fresh server it removes the tools it installed (git, gpg and the like; tools that were already on the server stay, as do sudo and any boot, kernel, SSH or package-manager package), puts back their manual marks and `/root/.bashrc`, and removes the `/backup` and `/root/vstacklet` folders it created and its record of the server. The package upgrades it ran first stay. If it cannot undo all of it, it names the packages left and the `apt-get purge` line that removes them.
> - The `-b` option is only available for the vStacklet installer script.
> - The `-h` option will display the help menu for the vStacklet installer script.
> - The `-V` option will display the version of the vStacklet installer script.

Run these as **root**. On a server where you log in as a user with sudo, become root first with `sudo -i`.

**Grab the latest *`stable`* release**
```bash
apt update && apt -y install curl &&
bash <(curl -s https://raw.githubusercontent.com/JMSDOnline/vstacklet/main/setup/vstacklet.sh)
```

Once the script has been downloaded and made executable, you can then run the script to install the vStacklet kit, as seen in the example below.

---

#### Example <sup><sub>([Back to top](#vstacklet---a-buff-lemp-stack-kit))</sub></sup>

> [!TIP]
>
> The following example will:
> - set the server's hostname (`-hn`),
> - install Nginx (`-nginx`),
> - install PHP 8.4 (`-php '8.4'`),
> - install MariaDB and create the WordPress database user (`-mariadb` | `-mariadbU` | `-mariadbPw`),
> - set the web root (`-wr`),
> - install WordPress (`-wp`).
>
> The `-mariadbU` flag sets the MariaDB database username. (**When setting the username for the database, do not use `root` as the username.** The database is installed with a `root` user by default bound to the localhost.) The `-mariadbPw` flag sets the MariaDB database password. You can choose `-php '8.3'`, `-php '8.4'` or `-php '8.5'`; 8.4 is the default.

```bash
vstacklet -hn 'server.example.com' -nginx -php '8.4' -mariadb -mariadbU 'db_username' -mariadbPw 'db_password' -wr '/var/www/html/vsapp' -wp
```

---

#### Rolling back <sup><sub>([Back to top](#vstacklet---a-buff-lemp-stack-kit))</sub></sup>

If the install fails, run `vstacklet --rollback` on its own. It lists what it will do and asks before changing anything. See the rollback item under [Working with your server](#working-with-your-server-back-to-top) for what it removes and what stays.

---

#### Additional Options & Usage <sup><sub>([Back to top](#vstacklet---a-buff-lemp-stack-kit))</sub></sup>

To view the available options, run the script with the `-h` option (`vstacklet -h`) or better yet, view the documentation [here](https://github.com/JMSDOnline/vstacklet/blob/main/docs/setup/vstacklet-server-stack.sh.md)!


---

## F.A.Q. <sup><sub>([Back to top](#vstacklet---a-buff-lemp-stack-kit))</sub></sup>

**Q:** What is the purpose of vStacklet?<br>
**A:** vStacklet is a utility for quickly getting a server with WordPress deployed. It is a full kit that installs what a WordPress server needs in one run, not a tool for installing components one at a time.

**Q:** Which releases does vStacklet 4.0 support?<br>
**A:** Debian 12 (bookworm), Debian 13 (trixie) and Ubuntu 24.04 (noble). Ubuntu 26.04 is not supported yet; the installer refuses it before making any change. Older releases (Ubuntu 16.04 to 22.04, Debian 8 to 11) are not supported.
> [!CAUTION]
> Installing vStacklet on a release that has reached end of life is not recommended and may cause issues.

**Q:** Where is MySQL? Can I still run WordPress?<br>
**A:** Yes. vStacklet 4.0 installs MariaDB (`-mariadb`), a drop-in replacement for MySQL, from your release's own archive, and WordPress runs on it. MySQL itself, phpMyAdmin, an FTP server and the other 3.x options are covered in [What changed in 4.0](#what-changed-in-40-back-to-top), with what to use instead and why each changed.

**Q:** Which PHP versions can I choose?<br>
**A:** PHP 8.3, 8.4 or 8.5 on Debian 12, Debian 13 and Ubuntu 24.04. The installer refuses any other version before making any change.

**Q:** Why is there no option to install Apache?<br>
**A:** vStacklet is designed to be a lightweight and fast install. Apache is not included in the script as it is not needed. Nginx is a high-performance web server that is designed to be lightweight and fast. It is a better choice for most web applications. If you are having reservations about using Nginx due to the lack of familiarity, I would recommend using the script on a test server to get a feel for it. vStacklet will handle the setting up of the necessary configurations for you.

**Q:** Did you say the script is actively maintained?<br>
**A:** Yes, the script is actively maintained. Updates are added when stable and when I have time to sit down and test. vStacklet 4.0 is tested on Debian 12, Debian 13 and Ubuntu 24.04 amd64 lab servers; arm64 installs but has not had the same test run yet. If you have any issues with the script, please let me know and I will do my best to fix them. If you have any suggestions for improvements, please let me know and I will do my best to implement them.

**Q:** What happens when a vendor's repository key (nginx.org, Sury PHP) expires or changes?<br>
**A:** vStacklet 4.0 installs vendor packages only with keys whose fingerprints it pins. When a pinned key is within 90 days of expiring, the installer says so during the package check and again in the end summary; after the vendor renews it, run `vstacklet --refresh-keys` to fetch the renewed key, which is accepted only if its fingerprint still matches. When a vendor replaces its key with a new one, vStacklet refuses it on purpose: update vStacklet to a version that pins the new key, then run `vstacklet --refresh-keys`.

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
**A:** They are 3.x tools and vStacklet 4.0 does not install them. vStacklet 4.0 keeps the web root's permissions itself, and backups return as a 4.0 tool; see [What changed in 4.0](#what-changed-in-40-back-to-top) for why and what to use meanwhile.

**Q:** Are you maintaining vStacklet on your own?<br>
**A:** Yes, I am maintaining vStacklet on my own. I am a web developer and I proudly eat my own dog food (have been using vStacklet for a while now for use with client projects). I have found it to be a very useful tool for quickly getting a server up and running. I have made some modifications to the script to better suit my needs, and I am continuing to work on it to make it even better. I am always looking for ways to improve the script, so if you have any suggestions, please let me know.

**Q:** Do you take donations?<br>
**A:** I do not take donations. I am happy to provide this script for free and I am happy to help you with any issues you may have (as I find the time). If you have any suggestions for improvements, please let me know and I will do my best to implement them. If you have any issues with the script, please let me know and I will do my best to fix them. I am always looking for ways to improve the script, so if you have any suggestions, please let me know. If you really want to donate, I would recommend donating to a charity of your choice, or to an open source project that you use and love. You can also donate contributions to improve the code! :smile:

---

## The TO-DO List <sup><sub>([Back to top](#vstacklet---a-buff-lemp-stack-kit))</sub></sup>

- [x] OPcache, and the PHP Memcached extension (the Memcached server itself is not installed)
- [x] Your choice of PHP 8.3, 8.4 or 8.5
- [x] Debian 12, Debian 13 and Ubuntu 24.04
- [x] Vendor repository keys pinned by fingerprint
- [x] Rollback of a failed install
- [x] Automagically build and setup a WordPress site
- [x] A firewall for IPv4 and IPv6, inbound open on SSH, HTTP and HTTPS only
- [x] fail2ban for SSH, on the SSH ports vStacklet sets
- [ ] Ubuntu 26.04
- [ ] MySQL, from its signed repository
- [ ] phpMyAdmin, reachable only from the server itself
- [ ] FTP server, off by default
- [ ] Sendmail, listening on the server itself only
- [ ] Varnish, from the vendor's 9.1 LTS
- [ ] Redis, with its password in its configuration
- [ ] ionCube Loader for PHP 8.3, 8.4 and 8.5
- [ ] Let's Encrypt certificates, with DNS-based verification
- [ ] PostgreSQL, from its signed repository
- [ ] Backups

---

## Additional Notes and honorable mentions <sup><sub>([Back to top](#vstacklet---a-buff-lemp-stack-kit))</sub></sup>

This is a modification of it's original branch provided by <a href="https://github.com/jbradach/quick-lemp/" target="_blank">quick-lemp</a>. The scripts within vStacklet LEMP Kit come with heavy modifications to the origianl quick-lemp script... in this regards, these two scripts are entirely separate and not similar to one another. Quick-LEMP is mentioned as it started the vStacklet Kit Project... what was to be a simple pull request to it's original repository, took on a new scope and thus became a new project. The 3.x series ushered in **CSF**, **Varnish** as well as installing and configuring **Sendmail** and **phpMyAdmin** for ease of use... and many other changes. The original quick-lemp script is still available and can be found at the link above. Although, it is no longer being maintained.

Quick-Lemp is geared towards python based application installs and using default Boilerplate templates on Nginx/stable versions of no higher than 1.8. This limits the use of new functions and features in Nginx, nothing wrong with that, but some of us are sticklers for a recent version.

My focus was and is to provide a modified version for CMS and typical website server i.e;(WordPress, Joomla!, Drupal, Ghost, Magento ... etc ... ) installations, Updated/Modified/Customized Boilerplate templates to be more 'Nginx mainline' friendly; i.e http/2, as well as the ongoing use of static websites (which the original still handles splendidly!)

vStacklet 4.0 installs on Debian 12 (bookworm), Debian 13 (trixie) and Ubuntu 24.04 (noble). Ubuntu 26.04 (resolute) is not supported yet; the installer refuses it before making any change.

---

## Contributing <sup><sub>([Back to top](#vstacklet---a-buff-lemp-stack-kit))</sub></sup>

As per any contributions, be it suggestions, critiques, alterations and on and on are all welcome! You can view more on that in the [CONTRIBUTING.md](CONTRIBUTING.md) file.

<div align="center">

[![DigitalOcean Referral Badge](https://web-platforms.sfo2.cdn.digitaloceanspaces.com/WWW/Badge%201.svg)](https://www.digitalocean.com/?refcode=917d3ff0e1c8&utm_campaign=Referral_Invite&utm_medium=Referral_Program&utm_source=badge)

</div>
