# vStacklet 4 options and steps

What each installer option and each always-run step does in this build. Every row is one of: **rewritten for 4.0**, **offered** or **back** (rebuilt after 4.0, with the release it came back in), **new in 4.1**, **refused** (the installer stops before any change), or **runs as 3.x code, accepted because ...**. The tables give each option's and step's state in a line; where there is more to say, the row links to its section under Options in detail or Steps in detail, one point per line. Check a release's opening against these tables, and update them in the same commit as any change to an option or step.

## Options

| Option | State | In short |
|---|---|---|
| `-h`, `-V` | Rewritten for 4.0 | print only, before the release gate, no root needed |
| `-nginx` | Rewritten for 4.0 | nginx from nginx.org (pinned keys, priority 900 pin) |
| `-php 8.3, 8.4, 8.5` | Rewritten for 4.0 | [details](#-php-83-84-85) |
| `-mariadb` | Rewritten for 4.0 | from the release's archive; root signs in through the socket |
| `-mariadbU`, `-mariadbPw`, `-mariadbP` | Rewritten for 4.0 | [details](#-mariadbu--mariadbpw--mariadbp) |
| `-wp` | Rewritten for 4.0 | [details](#-wp) |
| `-wr` | Rewritten for 4.0 | folders under /var/www only (the rollback covers /var/www) |
| `-hn` | Rewritten for 4.0 | sets the hostname and the 127.0.1.1 line only when given |
| `-http`, `-https` | Accepted | the ports the nginx site listens on, checked free by the gate |
| `-ssh` | Rewritten for 4.0 | [details](#-ssh) |
| `-r` | Accepted | reboots at the end only when given (or on an explicit yes at a terminal) |
| `-d`, `-e`, `--dns`, `--dns-proxied`, `--tls-staging`, `-tls`, `--tls-token`, `--tls-update` | Back (setup/lib/tls.sh) | [details](#-d--e---dns---dns-proxied---tls-staging--tls---tls-token---tls-update) |
| `-ftp`, `-ftpU`, `-ftpPw`, `-ftpP` | Back, FTPS only (setup/lib/ftp.sh) | [details](#-ftp--ftpu--ftppw--ftpp) |
| `-varnish`, `-varnishP` | Offered | [details](#-varnish--varnishp) |
| `-redis`, `-redisPw`, `-redisP` | Offered | [details](#-redis--redispw--redisp) |
| `-mysql`, `-mysqlU`, `-mysqlPw`, `-mysqlP` | Offered | [details](#-mysql--mysqlu--mysqlpw--mysqlp) |
| `-postgre`, `-postgreU`, `-postgrePw`, `-postgreP` | Offered (back in 4.2) | [details](#-postgre--postgreu--postgrepw--postgrep) |
| `-pma` | Offered | [details](#-pma) |
| `-sendmail`, `-sendmailP` | Offered | [details](#-sendmail--sendmailp) |
| `-ioncube` | Offered (back in 4.2) | [details](#-ioncube) |
| `-hhvm`, `-csf`, `-csfCf` | Refused | removed in 4.0 |
| `--rollback` | Rewritten for 4.0 | [details](#--rollback) |
| `--refresh-keys` | Rewritten for 4.0 | [details](#--refresh-keys) |
| `--check_update` | Rewritten for 4.0 | compares 4.x tags |
| `--backup`, `--backup-db`, `--backup-dir`, `--backup-keep`, `--backup-remote` | New in 4.1 (setup/lib/backup.sh) | [details](#--backup---backup-db---backup-dir---backup-keep---backup-remote) |
| `--backup-check` | New in 4.1 | [details](#--backup-check) |
| `--restore` | New in 4.1 | [details](#--restore) |
| `--backup-schedule` | New in 4.1 | [details](#--backup-schedule) |
| `--backup-recipient`, `--backup-bundle`, `--backup-tz`, `--backup-delay`, `--backup-status`, vsbackup | New after 4.2 (setup/lib/backup.sh, setup/vsbackup.sh) | [details](#age-mode-and-vsbackup) |

## Steps that run on every install

| Step | State | In short |
|---|---|---|
| Release gate, install gate, package check | Rewritten for 4.0 | before any change |
| Intro and "press any key" | Rewritten for 4.0 | before any change |
| Install record | Rewritten for 4.0 |  |
| Package install | Rewritten for 4.0 | one apt call for the list the gate checked |
| `bashrc::set` | Runs as 3.x code | accepted because the originals are kept and the rollback restores both files |
| `hostname::set` | Rewritten for 4.0 | only with `-hn` |
| `webroot::set` | Runs as 3.x code | accepted because it only creates folders under /var/www, which the rollback removes |
| `ssh::set` | As `-ssh` | see `-ssh` |
| `ftp::prepare`, `ftp::set`, `ftp::login` | As `-ftp` | see `-ftp`; without `-ftp` they do nothing and no FTP server is installed |
| `block::ssdp` | Runs as 3.x code on Debian | [details](#blockssdp) |
| `locale::set` | Rewritten for 4.0 |  |
| `permissions::adjust` | Runs as 3.x code | accepted because it only changes ownership and modes under the web root |
| Completion message and reboot | Rewritten for 4.0 | no reboot without `-r` or an explicit yes |

## Options in detail

### `-php 8.3, 8.4, 8.5`

**Rewritten for 4.0**

- from the release's archive where it ships that version, otherwise packages.sury.org with a pin that keeps every other vendor package below the release
- exactly one PHP at the end

### `-mariadbU`, `-mariadbPw`, `-mariadbP`

**Rewritten for 4.0**

- the admin account with a stored password only with `-mariadbU` (password in /root/.my.cnf, 0600)
- `-mariadbPw` names a root-owned mode-600 (or 400) file holding its password, in folders only root can change, never the password itself, read after the option checks, and needs `-mariadbU`
- all three refused without `-mariadb`, and with `-mysql`
- /root/.my.cnf quotes the password

### `-wp`

**Rewritten for 4.0**

- WordPress checked against wordpress.org's checksum, wp-cli 2.12.0 pinned by SHA-512, its own database user, strict confirmation
- on MariaDB or MySQL, its SQL goes on stdin, wp-config.php is filled in by the shell and the admin password reaches wp-cli on stdin, so no secret is in a command's arguments, and wp core install's output stays out of the log

### `-ssh`

**Rewritten for 4.0**

- sets the `Port` line (adds one when there is none), checked by sshd -t and sshd -T
- restarts SSH through ssh.socket after a daemon-reload where sshd starts from the socket (Ubuntu 24.04 and 26.04), through ssh.service otherwise, keeping open sessions
- puts the previous sshd_config back and restarts SSH on it when sshd does not listen on the port
- the rollback restores sshd_config and the port

### `-d`, `-e`, `--dns`, `--dns-proxied`, `--tls-staging`, `-tls`, `--tls-token`, `--tls-update`

**Back (setup/lib/tls.sh)**

- `-d` names the site and gets it a Let's Encrypt certificate (the hostname changes only with `-hn`)
- before any change the install checks that the name's public A and AAAA records hold this server's public address (Cloudflare's trace service, else ipify; the records over DNS-over-HTTPS, a SERVFAIL told apart from no record), and skips the certificate with directions when they do not
- acme.sh 3.1.7 from GitHub's archive of its commit 5567d7fe, checked before it runs (files and folders only, a pinned tree digest, its version line), installed in /root/.acme.sh (700) with no profile alias and its own cron line, confirmed with cron's state before anything is asked of the CA (cron installed with `-d`; jq comes with the bootstrap)
- Let's Encrypt (or its staging CA with `--tls-staging`) set as the default CA before the account is registered, `-e` optional and sent to Let's Encrypt only
- by HTTP a test file fetched through the site's challenge location first
- ECDSA P-256, no `--days`
- the full chain in `ssl_certificate` (/etc/nginx/ssl/<site>/fullchain.pem, key 600), nginx -t before the reload and the site file put back on a failure
- a failed order removed so cron never retries it
- `--dns cloudflare` reads an API token from stdin without echo (never an option or the environment), passes it to curl on stdin only, plans the A and AAAA records with a typed yes for any create or change (CNAMEs, several records of a type and a record of a family the server has no address in refused), creates new records before the certificate when the plan changes no record, and otherwise makes every create and change only after the certificate is installed (no split by address family), saves the token as SAVED_CF_Token in /root/.acme.sh/account.conf (600) with no zone ID, and issues and renews through vStacklet's hook dns_vstacklet_cf (acme.sh's dns_cf passes the token as a curl argument)
- a run that installs no certificate removes the saved token
- the state file's site, method and CA lines change only after the site is switched
- the issued chain is checked on acme.sh's copy before it is installed
- `--tls-update` does not move a newer acme.sh back to the pin
- `-tls` on a finished install only, for the site named in the marker (site=) or the one site file, refused when a production certificate from vStacklet or another certificate is in place
- `--tls-token` replaces the saved token after checking it can read the zone and edit a TXT record
- `--tls-update` installs the pinned acme.sh over the server's one with the same checks
- The rollback deletes /root/.acme.sh and restores root's crontab, and lists the DNS records it leaves at Cloudflare, created and changed, in its plan and its log
- HSTS without includeSubDomains and preload
- The 3.x acme template is removed

### `-ftp`, `-ftpU`, `-ftpPw`, `-ftpP`

**Back, FTPS only (setup/lib/ftp.sh)**

- off by default
- `-ftp` needs `-nginx` and `-ftpU`, and the other three are refused without `-ftp`
- 3.x's `-ftp PORT` is refused with the `-ftpP` form
- The gate refuses an FTP server package in any dpkg state but not-installed (config-files included), an ftp user or group, a listener on the FTPS port or on 40000 to 40099, and the paths -ftp writes, then shows the warning before the owner's go
- the database ports count at 3306 when -mariadb or -mysql names none, so -ftpP cannot take them
- vsftpd and libpam-pwdfile from the release's archive in the one apt call
- before it, vStacklet writes /etc/vstacklet/ftp (700: vsftpd.conf, a self-signed RSA 3072 certificate for the hostname and the -d name, an empty login list and password file, the state file), the PAM service /etc/pam.d/vstacklet-ftp (pam_pwdfile only) and the drop-in /etc/systemd/system/vsftpd.service.d/vstacklet.conf (TZ=UTC, so the log and fail2ban's logtimezone agree), so the package's first start already uses vStacklet's settings and accepts no login
- /etc/vsftpd.conf is never used
- Settings: one IPv6 socket that takes IPv4 too, or IPv4 only where IPv6 is off or bindv6only is set
- TLS required for logins and transfers, anonymous off, SSL 2 and 3 and TLS 1.0 off, TLS 1.2 ECDHE-RSA AEAD ciphers only, require_ssl_reuse on, no client certificate asked, passive only on 40000 to 40099 (pasv_address the public IPv4 when it is on no interface), active mode off, one login (pam_pwdfile, SHA-512 crypt) mapped to www-data and kept to the web root, max 10 connections per address, failed logins in /var/log/vsftpd.log
- After the site is in place the login is written (password from `-ftpPw`, or generated into /root/vstacklet-ftp.pw, 600; it reaches openssl on stdin only) and the certificate's SHA-256 fingerprint shown
- The firewall opens the FTPS port and 40000 to 40099 only with `-ftp`
- fail2ban's vsftpd jail reads the log
- The rollback removes the package, /etc/vstacklet, the drop-in, the PAM service, the log and its rotated copies, the generated password, /srv/ftp and /run/vsftpd, and the ftp system user and group the package added where its removal leaves them (Debian 13)

### `-varnish`, `-varnishP`

**Offered**

- Varnish 9.1 LTS from packages.varnish-software.com (key 694566269779DFAC975ED9BDD0525EAE838B3344 pinned by fingerprint, Signed-By; the 9.1 line pinned at priority 990, the rest of the repository at 100), off by default, needs -nginx
- the release's own varnish, varnish-dev and varnish-modules pinned at -1, so they are never taken
- with -wp the Proxy Cache Purge plugin is checked against wordpress.org's checksums before it is activated
- before the package is installed (it would start Varnish on port 80 on every address), vStacklet writes /etc/varnish with a generated admin secret (root, 600) and vstacklet.vcl, and a drop-in that starts varnishd with -a 127.0.0.1 on the -varnishP port (1024 to 65535, default 6081), a purge listener on 127.0.0.1:6091, -T 127.0.0.1:6082 with -S the secret, and -s malloc,256m
- nginx keeps the HTTP and HTTPS ports with the ACME location and passes every other request to Varnish, setting X-Forwarded-For, X-Real-IP, X-Forwarded-Proto and X-Forwarded-Port itself and dropping a visitor's Forwarded and similar headers
- the hardened site block moves to 127.0.0.1:8080 (errors logged, access logged by the front blocks), takes the visitor's address from X-Forwarded-For trusting the loopback address only, gives PHP HTTPS when X-Forwarded-Proto is https and the visitor's port as SERVER_PORT, and makes its redirects relative (absolute_redirect off), so none names port 8080 or the wrong scheme
- WordPress's /wp-admin redirect is relative too
- the VCL accepts PURGE only on the purge listener from the loopback address, each as a std.ban on the address stored with every cached object, whatever the host (X-Purge-Method: regex, a regular expression matched from the address's start, any other on the path and its query-string copies; an address that does not start with / or holds whitespace, a double quote or a backslash refused with 400), so the Proxy Cache Purge plugin's purges on a save and its Purge Cache (All Pages) clear what they say, waits 300 s for the site like nginx and PHP, adds X-Forwarded-Proto to Vary (a page whose Vary holds *, also with Accept-Encoding added by nginx, is never kept) and otherwise keeps Varnish's built-in rules (no caching with a cookie or Authorization header, or for a response that sets a cookie)
- the package enables Varnish at install
- the step checks the listeners (and that the site block listens on 127.0.0.1:8080 only), varnishadm with and without the secret, a request through to the site and one through nginx's front
- a failed check at step 26 stops and disables it
- Varnish's Via header is removed from responses, as nginx's own version is hidden
- the firewall opens nothing for it
- refused without -nginx, with -varnishP below 1024 (3.x's -varnishP 80) or on another option's port, where any Varnish package (any libvarnishapi library too) is or was installed, the varnish, vcache or varnishlog user or the varnish group, /etc/varnish, /var/lib/varnish, /var/log/varnish, the drop-in folder, /etc/systemd/system/varnish.service or /etc/default/varnish exists, or 6081 (or the -varnishP port), 6082, 6091 or 8080 is in use
- the rollback removes the packages, those folders and files and the drop-in, and the users and group the purge keeps

### `-redis`, `-redisPw`, `-redisP`

**Offered**

- Redis from the release's archive (redis-server; on Ubuntu from universe) and the chosen PHP's redis extension (php8.x-redis, required), off by default
- before the package is installed, vStacklet writes its settings file /etc/vstacklet/redis/redis.conf (root, 600: bind 127.0.0.1 -::1, the port, protected-mode yes, requirepass) and a drop-in for redis-server.service that hands the file to Redis with LoadCredential and adds --include of it to the unit's own ExecStart, so the package's first start already listens on the loopback address only and asks for the password
- the password from a root-owned mode-600 (or 400) file named with -redisPw, in folders only root can change, or 32 generated letters and digits, never on a command line
- -redisP sets the port (1024 to 65535, default 6379; refused without -redis, below 1024, where Redis's own account cannot listen, or on another option's port)
- the password is generated from /dev/urandom, so no package is needed before the install
- the gate's notice names any other sysctl file that sets vm.overcommit_memory, and the gate refuses when /proc/sys/vm/overcommit_memory cannot be read
- the step checks that the package's unit still starts Redis with the ExecStart the drop-in copies, sets vm.overcommit_memory = 1 in /etc/sysctl.d/60-vstacklet-redis.conf (with a warning naming any other sysctl file that sets it), restarts Redis and checks its listeners (127.0.0.1, and ::1 where the loopback has IPv6), that a client without the password is refused and one with it answered, and that PHP has the redis extension
- the firewall opens nothing for it
- refused where redis-server, redis-tools or Valkey is or was installed (any dpkg state, named as installed or as settings left), the redis user or group, /etc/redis, /var/lib/redis, /var/log/redis, the drop-in folder, the sysctl file or vStacklet's Redis folder already exists, or the port is in use
- the rollback removes the packages, /etc/redis, /var/lib/redis, /var/log/redis, the drop-in, the sysctl file (setting vm.overcommit_memory back to its recorded value) and the redis user and group if the purge leaves them (the group only while no account is listed in it)
- a step that fails a check stops and disables Redis before the install stops

### `-mysql`, `-mysqlU`, `-mysqlPw`, `-mysqlP`

**Offered**

- MySQL 8.4 LTS from repo.mysql.com (key pinned by fingerprint, Signed-By), settings written before its first start (127.0.0.1 only, the X Protocol too), root by socket, the admin account only with `-mysqlU`, `-mysqlPw` names a root-owned mode-600 (or 400) file holding its password, in folders only root can change
- refused with `-mariadb`

### `-postgre`, `-postgreU`, `-postgrePw`, `-postgreP`

**Offered (back in 4.2)**

- PostgreSQL 18 from apt.postgresql.org (key B97B0AFCAA1A47F044F244A07FCC7D46ACCC4CF8 pinned by fingerprint, Signed-By; postgresql-18, postgresql-client-18, postgresql-common, postgresql-client-common and libpq5 pinned to that origin at priority 990, everything else there at 100, so its unnumbered postgresql package, which points at 19, is never taken) and the chosen PHP's pgsql extension (required), off by default
- before the package is installed, vStacklet writes its state file /etc/vstacklet/postgresql/state and /etc/postgresql-common/createcluster.d/vstacklet.conf (initdb_options --encoding=UTF8 --locale=C.UTF-8, listen_addresses 127.0.0.1,::1, the port, password_encryption scram-sha-256), which pg_createcluster copies into the first cluster, so 18/main is UTF-8 and listens on the loopback address only from its first start
- the port line is taken out after the install
- postgres by peer through the socket only, no password
- `-postgreU` adds `local all "role" scram-sha-256` and the same for replication above `local all all peer` in pg_hba.conf (reloaded, the socket lines checked in order), then makes a LOGIN SUPERUSER role through psql's standard input in a session with log_min_error_statement panic and log_statement none, its password (generated, or from the root-only file `-postgrePw` names) in /root/.pgpass (600, `:` escaped), its sign-in over 127.0.0.1 checked
- `-postgreP` 1024 to 65535
- the install checks the one cluster, the listeners, the settings, pg_hba.conf's host lines (127.0.0.1/32 and ::1/128 only) and PHP's pgsql
- the gate refuses a PostgreSQL server or postgresql-common in any dpkg state but not-installed, the postgres user or group, /etc/postgresql, /etc/postgresql-common, /var/lib/postgresql, /var/log/postgresql, /etc/vstacklet/postgresql, /root/.pgpass with `-postgreU`, and a listener on the port
- `-wp` with `-postgre` alone is refused
- the rollback purges the packages, removes the folders, /run/postgresql, /root/.pgpass and the postgres user and group
- `--backup` takes each PostgreSQL database but postgres, template0 and template1 (pg_dump custom format, as postgres through the socket), its settings, comment and grants, the roles it needs (pg_shdepend), and the non-superuser roles with their settings and memberships
- `--backup-check` checks the needed roles and loads each into a scratch database
- `--restore` checks the needed roles before any change, creates missing roles and replaces each database with its settings and grants

### `-pma`

**Offered**

- phpMyAdmin 5.2.3 from files.phpmyadmin.net, downloaded and checked in the gate before any change: the archive against its pinned SHA-256 and its signature (good, not revoked) against the pinned release key (3D06A59ECE730EB71B511C17CE752F178259BD92, from phpMyAdmin's keyring), never the distro package
- unpacked into /opt/phpmyadmin (root, read-only to PHP; setup and examples left out)
- its own PHP-FPM pool as the system user phpmyadmin (open_basedir, errors logged in /var/lib/phpmyadmin, never shown)
- an Nginx server block on 127.0.0.1:8306 only, for the names localhost and 127.0.0.1, reached through an SSH tunnel
- not updated after the install
- cookie login with no user or password stored, a random 32-byte cookie secret, root refused (it signs in by socket only)
- needs -nginx and -mariadb or -mysql, refused where port 8306, /opt/phpmyadmin, /var/lib/phpmyadmin, its pool file or a phpmyadmin user or group already exists
- the rollback removes the folders, the pool (restarting a PHP-FPM that was there before), the server block and the user (only while its uid is the recorded one)

### `-sendmail`, `-sendmailP`

**Offered**

- sendmail from the release's archive (the sendmail package and libsasl2-modules; on Ubuntu from universe), off by default
- needs -e (mail for root goes there, through /etc/aliases, where the usual system names go to root) and a fully qualified hostname (from -hn or the server's own; without one sendmail waits on every start and local mail is not delivered)
- listening on 127.0.0.1 only, port 25 and the submission port (587, or -sendmailP), checked by the package's sendmail.mc lines and by what sendmail listens on after its restart
- settings rebuilt from sendmail.mc with make in /etc/mail
- the firewall opens nothing for it and no jail is added
- refused where another mail server is or was installed (any dpkg state), the smmta or smmsp account, /etc/mail, /usr/sbin/sendmail or sendmail's spool folders already exist, or port 25 or the submission port is in use, or the -e address is at the server's own name or a localhost name (sendmail would keep that mail on the server)
- the step checks with sendmail -bv that mail for root leaves the server for the -e address
- an existing root entry in /etc/aliases (any case, with its continuation lines) is commented out and the new one added
- -sendmailP refused without -sendmail, port 25 refused for any other option, and with -mysql port 33060 (its X Protocol) too
- -e accepted without -d when -sendmail is given, with single dots only in its local part
- the rollback removes the packages, /etc/mail, the queues, /var/lib/sendmail, /etc/aliases (put back as it was when it was there before), the mail log files rsyslog writes (Ubuntu) and their rotated copies (sendmail's lines in the journal stay), and smmta and smmsp if the purge leaves them

### `-ioncube`

**Offered (back in 4.2)**

- the ionCube Loader 15.5.1 for the chosen PHP (8.3, 8.4 or 8.5), PHP-FPM and the CLI, off by default
- ionCube publishes no checksum or signature on its download pages and its download links serve its newest loader, so the gate downloads the archive for the architecture (x86-64 or aarch64) from downloads.ioncube.com into a private folder from mktemp -d and refuses the install before any change unless it matches the SHA-256 vStacklet pins and holds the loader for the chosen PHP (a newer ionCube release no longer matches: the message gives the download's SHA-256 and size and points to running the bootstrap again for the newest vStacklet or running without -ioncube)
- refused where /usr/local/ioncube exists, any ini file under /etc/php (conf.d links followed) names ioncube, or the ini file or a 00-ioncube.ini the install writes already exists
- the install copies only ioncube_loader_lin_<php>.so and ionCube's LICENSE.txt to /usr/local/ioncube (root, 644; no script from the download is run; PHP loads the loader), writes /etc/php/<php>/mods-available/ioncube.ini (zend_extension) linked as 00-ioncube.ini into PHP-FPM's and the CLI's conf.d, so it loads before the other extensions there, and checks that the CLI runs PHP code with the loader (ioncube_loader_version()) and php -v names its version, and that PHP-FPM lists it under its Zend modules, stopping with the loader file, architecture, kernel page size and PHP's error otherwise
- tested on amd64, not run on arm64 by the tests
- /usr/local/ioncube is in the backup's configuration
- the rollback removes /usr/local/ioncube, the ini file and its two links (restarting a PHP-FPM that was there before; a link or ini file the owner replaced is named and left)

### `--rollback`

**Rewritten for 4.0**

- returns the server to its record, keeping the system's own updates
- when the installer stopped before its first change, undoes the bootstrap from the bootstrap's own record

### `--refresh-keys`

**Rewritten for 4.0**

- replaces a vendor key only when it still matches its pinned fingerprint
- a vendor's new key needs an updated vStacklet, and a key expiring within 90 days is repeated in the end summary

### `--backup`, `--backup-db`, `--backup-dir`, `--backup-keep`, `--backup-remote`

**New in 4.1 (setup/lib/backup.sh)**

- on a finished install only (the 4.x install marker), before the release gates, with only the `--backup-` options: each database dumped by root through the socket (no password in any argument) with the accounts holding grants on it, the chosen folders (/var/www by default) and vStacklet's configuration, each file gzip-compressed and gpg-encrypted (AES256) on the way to disk from the key /root/vstacklet/backup.key (root, 600, random, never the database password)
- one folder per run in /backup/vstacklet (700, files 600), built in a mktemp -d folder and renamed into place, with SHA256SUMS
- a folder holding another mounted file system is refused
- `--backup-keep` removes older backups here and at the remote, never the one just taken
- `--backup-keep-remote` (added later) gives the remotes a count of their own, so a small disk keeps fewer sets here than away from it
- `--backup-remote` copies with rclone (no password prompt) to this server's own folder (remote:path/<hostname>) at a remote from `rclone config` (its config root-only) and compares the copy
- one command at a time through a lock in /run/vstacklet (700)
- The 3.x bin/backup/vs-backup stays frozen for 3.x servers and is never installed

### `--backup-check`

**New in 4.1**

- SHA256SUMS, every file decrypted (gpg's integrity check), each database loaded into a scratch database and its table count compared, then dropped
- archives listed and counted
- the remote copy compared

### `--restore`

**New in 4.1**

- destructive, so only on this flag, after the backup (every file decrypted whole) and the installed database server are checked (another server, or an older version than the backup's, refused; a folder that is or holds a mount point refused), a plan and a typed yes
- a backup of the same databases and folders first, then every dump loaded into a scratch database before the first drop
- databases dropped and loaded with their own character set and collation, missing accounts created (existing ones keep their passwords), folders unpacked beside and swapped in
- a stop part way names the backup of the state before
- the Nginx files that differ from the backup's listed
- configuration unpacked to /root/vstacklet/restore-<time>, never applied

### Age mode and vsbackup

**New after 4.2 (setup/lib/backup.sh, setup/vsbackup.sh)**

- `--backup-recipient` (up to 4 age public keys): each file compressed with zstd and encrypted with age, sets named <kind>-<UTC time>, files named by part, SHA256SUMS signed with /etc/vstacklet/backup-sign.key (Ed25519, made on the first age-mode run), a root-only counts file beside each set for the check without the identity; gpg stays the default with its names and rules
- `--backup-bundle`: set.tar of the set's files uploaded before SHA256SUMS.sig, which is uploaded last
- remotes: --backup-remote and vsbackup's own dropbox and gdrive in /etc/vstacklet/rclone.conf (600), each copied, compared and rotated on its own; age-mode folders named by a random server id in /etc/vstacklet/backup.conf
- `--backup-tz`, `--backup-delay` with the schedule; the scheduled run waits up to 3 hours for the lock (`--backup-wait`)
- `--backup-status [--backup-json]`, /var/lib/vsbackup/status.json (640, group the PHP-FPM user)
- the run-now door: /var/lib/vsbackup/requests (1730), vsbackup-request.path and .service, one door run per 24 hours, none in the hour before the nightly
- /usr/local/sbin/vsbackup installed by every backup command; the rollback removes it, /var/lib/vsbackup and the request units

### `--backup-schedule`

**New in 4.1**

- a systemd timer (Persistent) running `vstacklet --backup` with the given options and `--backup-keep 7` by default
- `off` removes it
- the rollback removes it and keeps the backups and their key

## Steps in detail

### `block::ssdp`

- Runs as 3.x code on Debian, accepted because it adds one iptables rule the rollback removes
- on Ubuntu the firewall package removes an inactive ufw (an active one is refused before any change), so the rule stands as on Debian
