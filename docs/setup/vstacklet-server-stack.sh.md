# vstacklet-server-stack.sh - v4.1.0


---

vStacklet 4.1 installs and configures a LEMP stack and WordPress on a fresh Debian 12 (bookworm), Debian 13 (trixie), Ubuntu 24.04 (noble) or Ubuntu 26.04 (resolute) server, run as root. The installer refuses any other release, and every option it does not offer, before making any change. The bootstrap (setup/vstacklet.sh) installs this script as the `vstacklet` command; its functions live in setup/lib/, one file per area, and the loader accepts only the files whose SHA-256 it pins.

---

vStacklet 4.1 installs and configures the following:
- Nginx from nginx.org, with HTTP/2 and IPv6, and a self-signed certificate on 443 to start with; with -d, a Let's Encrypt certificate from acme.sh (pinned release), by HTTP validation or by DNS validation through Cloudflare
- PHP 8.3, 8.4 (default) or 8.5 (FPM); with OPcache, and the Memcached, igbinary and Imagick PHP extensions where the release offers them
- MariaDB from the release's own archive (10.11 on Debian 12 and Ubuntu 24.04, 11.8 on Debian 13 and Ubuntu 26.04), or MySQL 8.4 LTS from MySQL's own signed repository, with a database and user staged for WordPress
- WordPress, staged in your web root
- A firewall for IPv4 and IPv6 that drops inbound traffic except SSH, HTTP and HTTPS (and with -ftp the FTPS port and ports 40000 to 40099), saved for netfilter-persistent
- fail2ban for SSH, on the SSH ports vStacklet sets, and with -ftp for FTPS
- with -pma, phpMyAdmin 5.2.3 from its upstream release (checked against its pinned SHA-256 and signing key), answering on this server only (127.0.0.1:8306) and reached through an SSH tunnel, with cookie login and no stored password
- with -ftp, an FTPS server (vsftpd from the release's archive) that requires TLS for every login and transfer, with one login kept to the web root; off by default
- with -sendmail, sendmail from the release's archive, listening on this server only (127.0.0.1), so the server can send its own mail; mail for root goes to the -e address
- with -varnish, Varnish 9.1 LTS from the vendor's repository (its key pinned by fingerprint, the 9.1 line pinned) between nginx and the site, on this server only: nginx keeps the public ports and passes every request to Varnish on the loopback address; off by default
- with -redis, Redis from the release's archive, listening on this server only (127.0.0.1, and ::1 where the server has IPv6) with a password kept in a root-only file, and PHP's redis extension; off by default
- with -ioncube (back in 4.2; off by default), the ionCube Loader for the chosen PHP (PHP-FPM and the CLI), from ionCube's download checked against the SHA-256 vStacklet pins for each architecture, kept in /usr/local/ioncube
- with -postgre (back in 4.2), PostgreSQL 18 from PostgreSQL's own repository (its key pinned by fingerprint, the 18 line pinned), listening on this server only (127.0.0.1 and ::1) from its first start, postgres signing in through the socket only, and PHP's pgsql extension; off by default

---

Options offered in vStacklet 4.1:

---

| Short | Long | Description |
| ----- | ---- | ----------- |
| -h | --help | show the help |
| -V | --version | show the version |
| -hn | --hostname | hostname to use for the server |
| -ssh | --ssh_port | port to use for the SSH server |
| -http | --http_port | port to use for the HTTP server |
| -https | --https_port | port to use for the HTTPS server |
| -nginx | --nginx | install Nginx |
| -php | --php | PHP version to install (8.3, 8.4 or 8.5; default 8.4) |
| -mariadb | --mariadb | install MariaDB |
| -mariadbP | --mariadb_port | port to use for the MariaDB server |
| -mariadbU | --mariadb_user | the MariaDB admin account to create (do not use root) |
| -mariadbPw | --mariadb_password | a file holding that account's password (owned by root, mode 600 or 400, in a folder only root can change, such as /root), so the password stays off the command line |
| -mysql | --mysql | install MySQL 8.4 LTS from MySQL's own signed repository, instead of MariaDB |
| -mysqlP | --mysql_port | port to use for the MySQL server |
| -mysqlU | --mysql_user | the MySQL admin account to create (do not use root) |
| -mysqlPw | --mysql_password | a file holding that account's password (owned by root, mode 600 or 400, in a folder only root can change, such as /root), so the password stays off the command line |
| -wr | --web_root | web root, a folder under /var/www/ |
| -d | --domain | the site's name, and a Let's Encrypt certificate for it (needs -nginx; the hostname changes only with -hn) |
| -e | --email | with -d or -tls: the Let's Encrypt account's contact address (optional); with -sendmail: the address mail for root goes to (needed) |
| --dns | --dns_provider | cloudflare: validate through Cloudflare's DNS; the API token is read without echo and the A and AAAA records are made through its API |
| | --dns-proxied | with --dns cloudflare: the records vStacklet creates are proxied through Cloudflare |
| | --tls-staging | a test certificate from Let's Encrypt's staging CA |
| -tls | --tls | on a finished install: a Let's Encrypt certificate for the installed site, with -e, --dns cloudflare, --dns-proxied and --tls-staging |
| | --tls-token | on a finished install: replace the Cloudflare API token acme.sh renews with |
| | --tls-update | on a finished install: install the acme.sh release this vStacklet pins over the one on the server |
| -wp | --wordpress | install WordPress (needs -nginx, and -mariadb or -mysql) |
| -ioncube | --ioncube | the ionCube Loader for the chosen PHP (PHP-FPM and the CLI), from ionCube's download checked against the SHA-256 vStacklet pins; off by default; back in 4.2; tested on amd64, not yet run on arm64 by the tests |
| -pma | --phpmyadmin | install phpMyAdmin on this server only (127.0.0.1:8306), reached through an SSH tunnel (needs -nginx, and -mariadb or -mysql) |
| -ftp | --ftp | an FTPS server (vsftpd): FTP with TLS required for every login and transfer, one login kept to the web root, writing as the site's owner; off by default, with a warning (needs -nginx and -ftpU) |
| -ftpU | --ftp_user | the FTPS login's name (not a server account: no SSH or shell) |
| -ftpPw | --ftp_password | a file holding the login's password (owned by root, mode 600 or 400, in a folder only root can change); left out, one is generated into /root/vstacklet-ftp.pw |
| -ftpP | --ftp_port | the FTPS port (default 21); transfers use ports 40000 to 40099 |
| -varnish | --varnish | Varnish 9.1 LTS between nginx and the site, on this server only: nginx keeps ports 80 and 443 and passes every request to Varnish (127.0.0.1, port 6081), whose admin port (6082) asks for its secret and whose purge listener (6091) alone accepts PURGE; off by default; needs -nginx |
| -varnishP | --varnish_port | Varnish's port on the loopback address (1024 to 65535; default 6081) |
| -redis | --redis | Redis on this server only (127.0.0.1, and ::1 where the server has IPv6; port 6379) with a password every client gives, and PHP's redis extension; off by default; sets vm.overcommit_memory to 1, as Redis advises |
| -redisP | --redis_port | Redis's port on the loopback address (1024 to 65535; default 6379) |
| -postgre | --postgresql | back in 4.2: PostgreSQL 18 from PostgreSQL's own repository, on this server only (127.0.0.1 and ::1, port 5432), postgres through the socket only, and PHP's pgsql extension; off by default (WordPress does not use it) |
| -postgreP | --postgresql_port | back in 4.2: PostgreSQL's port on the loopback address (1024 to 65535; default 5432) |
| -postgreU | --postgresql_user | back in 4.2: a PostgreSQL admin role (superuser) to create, signing in with a password, over the loopback address or the socket; its password goes to /root/.pgpass (root only) |
| -postgrePw | --postgresql_password | back in 4.2: a file holding the admin role's password (owned by root, mode 600 or 400, in a folder only root can change); left out, one is generated |
| -redisPw | --redis_password | a file holding Redis's password (owned by root, mode 600 or 400); left out, one is generated into /etc/vstacklet/redis/redis.conf (root only) |
| -sendmail | --sendmail | sendmail on this server only (127.0.0.1, ports 25 and 587), so the server can send its own mail; mail for root goes to the -e address; off by default (needs -e, and a fully qualified hostname, from -hn or the server's own) |
| -sendmailP | --sendmail_port | sendmail's submission port on 127.0.0.1 (default 587); the firewall opens nothing for it |
| -r | --reboot | reboot the server after the install |
| | --rollback | undo an install: restore the state recorded before its first change; run it on its own |
| | --refresh-keys | re-fetch the vendor repository keys, accepted only if their pinned fingerprints still match |
| | --check_update | check the installed branch for a newer 4.x release |
| | --backup | on a finished install: back up the databases, /var/www and vStacklet's configuration now, encrypted, to /backup/vstacklet |
| | --backup-check | check that a backup restores (the newest, or the one named): each database loaded into a scratch database |
| | --restore | put a backup back, after a plan and a typed yes; a backup of the current state is taken first |
| | --backup-schedule | back up every day at a time (HH:MM), or off |
| | --backup-db, --backup-dir | choose the databases and folders to back up (none for neither) |
| | --backup-keep | keep the newest backups (1 to 365) and remove older ones |
| | --backup-remote | also copy each backup to an rclone remote (S3, Backblaze B2, Dropbox, Google Drive and others) |

---

Example:

---

```bash
vstacklet -hn 'server.example.com' -nginx -php '8.4' -mariadb -mariadbU 'db_username' -mariadbPw '/root/mariadb-admin.pw' -wr '/var/www/html/vsapp' -wp
```

---

Not offered in vStacklet 4.1 (refused before any change): -csf, -csfCf and -hhvm, removed. -postgre and its options and -ioncube are offered in this build and are back in 4.2.

---

Let's Encrypt: with -d, the install checks that the name points at this server before its first change (with --dns cloudflare it reads the token and plans the DNS records instead, asking yes before it creates or changes one) and asks for the certificate at the end; when the name does not point here yet it skips the certificate and says so. On a finished install, `vstacklet -tls` gets it later, for the installed site only. acme.sh renews from its own line in root's crontab, through vStacklet's own Cloudflare hook, which keeps the token off every command line; `vstacklet --tls-update` moves acme.sh to the release a later vStacklet pins. The README's Let's Encrypt item has the details, including where the Cloudflare token is kept and how to replace it.

---

Backups: on a finished install, `vstacklet --backup` writes one encrypted backup to /backup/vstacklet (databases dumped through the socket with no password on any command line, /var/www, vStacklet's configuration); `vstacklet --backup-check` proves it restores; `vstacklet --restore <time>` puts it back; `vstacklet --backup-schedule 02:30` runs it every day. The README's backups item has the details.

---

Rollback: `vstacklet --rollback` lists what it will do and asks before changing anything; the README's rollback item says what it removes and what stays. It also works after a release leaves regular support, while its packages are still on the Debian mirrors; once a release has moved to archive.debian.org, it cannot restore the release's package sources, and the server must be rebuilt from a fresh image. A server upgraded to a new release since its install cannot be rolled back.

---

vStacklet is tested on Debian 12, Debian 13, Ubuntu 24.04 and Ubuntu 26.04 amd64 lab servers; arm64 installs but has not had the same test run yet.

---

Important Links:
- :pencil: GITHUB REPO:   https://github.com/JMSDOnline/vstacklet
- :bug: ISSUE TRACKER: https://github.com/JMSDOnline/vstacklet/issues

---



### vstacklet::gate::refuse()

Runs before anything on the server is changed: root, the release and its support dates, the architecture.

Support dates come from the vendors' own pages, read 2026-11-23:
- Debian: https://www.debian.org/releases/bookworm/ , https://www.debian.org/releases/trixie/ , https://wiki.debian.org/LTS
- Ubuntu: https://ubuntu.com/about/release-cycle (states a month only; the gate uses the last day of that month)
- PHP:    https://www.php.net/supported-versions.php

A release counts as supported until its free security support ends: for Debian the end of Debian LTS (a Debian project), for Ubuntu the end of standard support. Paid extended support (Freexian ELTS for Debian, Ubuntu ESM) is not counted. A Debian release past its regular security support but inside Debian LTS installs with a notice.

Row: id|version|codename|regular security end|free security end|end as the vendor states it|who supports it until then

---


