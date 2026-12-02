# vStacklet 4.0 development build: options and steps

What each installer option and each always-run step does in this build. Every row is one of: **rewritten for 4.0**, **refused until its own step** (the installer stops before any change), or **runs as 3.x code, accepted because ...**. Check a release's opening against this table, and update it in the same commit as any change to an option or step.

## Options

| Option | State in this build |
|---|---|
| `-h`, `-V` | Rewritten for 4.0: print only, before the release gate, no root needed |
| `-nginx` | Rewritten for 4.0: nginx from nginx.org (pinned keys, priority 900 pin) |
| `-php 8.3, 8.4, 8.5` | Rewritten for 4.0: from the release's archive where it ships that version, otherwise packages.sury.org with a pin that keeps every other vendor package below the release; exactly one PHP at the end |
| `-mariadb` | Rewritten for 4.0: from the release's archive; root signs in through the socket |
| `-mariadbU`, `-mariadbPw`, `-mariadbP` | Rewritten for 4.0: the admin account with a stored password only with `-mariadbU` (password in /root/.my.cnf, 0600); `-mariadbPw` needs `-mariadbU` |
| `-wp` | Rewritten for 4.0: WordPress checked against wordpress.org's checksum, wp-cli 2.12.0 pinned by SHA-512, its own database user, strict confirmation; on MariaDB or MySQL, its SQL goes on stdin, wp-config.php is filled in by the shell and the admin password reaches wp-cli on stdin, so no secret is in a command's arguments, and wp core install's output stays out of the log |
| `-wr` | Rewritten for 4.0: folders under /var/www only (the rollback covers /var/www) |
| `-hn` | Rewritten for 4.0: sets the hostname and the 127.0.1.1 line only when given |
| `-http`, `-https` | Accepted: the ports the nginx site listens on, checked free by the gate |
| `-ssh` | Rewritten for 4.0: sets the `Port` line (adds one when there is none), checked by sshd -t and sshd -T; restarts SSH through ssh.socket after a daemon-reload where sshd starts from the socket (Ubuntu 24.04), through ssh.service otherwise, keeping open sessions; puts the previous sshd_config back and restarts SSH on it when sshd does not listen on the port; the rollback restores sshd_config and the port |
| `-r` | Accepted: reboots at the end only when given (or on an explicit yes at a terminal) |
| `-d`, `-e`, `--dns`, `--dns-proxied`, `--tls-staging`, `-tls`, `--tls-token`, `--tls-update` | Back (setup/lib/tls.sh): `-d` names the site and gets it a Let's Encrypt certificate (the hostname changes only with `-hn`); before any change the install checks that the name's public A and AAAA records hold this server's public address (Cloudflare's trace service, else ipify; the records over DNS-over-HTTPS, a SERVFAIL told apart from no record), and skips the certificate with directions when they do not. acme.sh 3.1.7 from GitHub's archive of its commit 5567d7fe, checked before it runs (files and folders only, a pinned tree digest, its version line), installed in /root/.acme.sh (700) with no profile alias and its own cron line, confirmed with cron's state before anything is asked of the CA (cron installed with `-d`; jq comes with the bootstrap); Let's Encrypt (or its staging CA with `--tls-staging`) set as the default CA before the account is registered, `-e` optional and sent to Let's Encrypt only; by HTTP a test file fetched through the site's challenge location first; ECDSA P-256, no `--days`; the full chain in `ssl_certificate` (/etc/nginx/ssl/<site>/fullchain.pem, key 600), nginx -t before the reload and the site file put back on a failure; a failed order removed so cron never retries it. `--dns cloudflare` reads an API token from stdin without echo (never an option or the environment), passes it to curl on stdin only, plans the A and AAAA records with a typed yes for any create or change (CNAMEs, several records of a type and a record of a family the server has no address in refused), creates new records before the certificate when the plan changes no record, and otherwise makes every create and change only after the certificate is installed (no split by address family), saves the token as SAVED_CF_Token in /root/.acme.sh/account.conf (600) with no zone ID, and issues and renews through vStacklet's hook dns_vstacklet_cf (acme.sh's dns_cf passes the token as a curl argument); a run that installs no certificate removes the saved token; the state file's site, method and CA lines change only after the site is switched; the issued chain is checked on acme.sh's copy before it is installed; `--tls-update` does not move a newer acme.sh back to the pin. `-tls` on a finished install only, for the site named in the marker (site=) or the one site file, refused when a production certificate from vStacklet or another certificate is in place; `--tls-token` replaces the saved token after checking it can read the zone and edit a TXT record; `--tls-update` installs the pinned acme.sh over the server's one with the same checks. The rollback deletes /root/.acme.sh and restores root's crontab, and lists the DNS records it leaves at Cloudflare, created and changed, in its plan and its log. HSTS without includeSubDomains and preload. The 3.x acme template is removed |
| `-ftp` | Refused until its own step |
| `-varnish`, `-varnishP` | Refused until its own step (Varnish 9.1 LTS, version-pinned) |
| `-redis`, `-redisPw`, `-redisP` | Refused until its own step |
| `-mysql`, `-mysqlU`, `-mysqlPw`, `-mysqlP` | Offered: MySQL 8.4 LTS from repo.mysql.com (key pinned by fingerprint, Signed-By), settings written before its first start (127.0.0.1 only, the X Protocol too), root by socket, the admin account only with `-mysqlU`, `-mysqlPw` names a root-owned mode-600 file holding its password; refused with `-mariadb` |
| `-postgre`, `-postgreU`, `-postgrePw`, `-postgreP` | Refused until its own step |
| `-pma` | Refused until its own step |
| `-sendmail`, `-sendmailP` | Refused until its own step |
| `-ioncube` | Refused until its own step |
| `-hhvm`, `-csf` | Refused: removed in 4.0 |
| `--rollback` | Rewritten for 4.0: returns the server to its record, keeping the system's own updates; when the installer stopped before its first change, undoes the bootstrap from the bootstrap's own record |
| `--refresh-keys` | Rewritten for 4.0: replaces a vendor key only when it still matches its pinned fingerprint; a vendor's new key needs an updated vStacklet, and a key expiring within 90 days is repeated in the end summary |
| `--check_update` | Rewritten for 4.0: compares 4.x tags |
| `--backup`, `--backup-db`, `--backup-dir`, `--backup-keep`, `--backup-remote` | New in 4.0 (setup/lib/backup.sh), on a finished install only (the 4.0 marker), before the release gates, with only the `--backup-` options: each database dumped by root through the socket (no password in any argument) with the accounts holding grants on it, the chosen folders (/var/www by default) and vStacklet's configuration, each file gzip-compressed and gpg-encrypted (AES256) on the way to disk from the key /root/vstacklet/backup.key (root, 600, random, never the database password); one folder per run in /backup/vstacklet (700, files 600), built in a mktemp -d folder and renamed into place, with SHA256SUMS; a folder holding another mounted file system is refused; `--backup-keep` removes older backups here and at the remote, never the one just taken; `--backup-remote` copies with rclone (no password prompt) to this server's own folder (remote:path/<hostname>) at a remote from `rclone config` (its config root-only) and compares the copy; one command at a time through a lock in /run/vstacklet (700). The 3.x bin/backup/vs-backup stays frozen for 3.x servers and is never installed |
| `--backup-check` | New in 4.0: SHA256SUMS, every file decrypted (gpg's integrity check), each database loaded into a scratch database and its table count compared, then dropped; archives listed and counted; the remote copy compared |
| `--restore` | New in 4.0: destructive, so only on this flag, after the backup (every file decrypted whole) and the installed database server are checked (another server, or an older version than the backup's, refused; a folder that is or holds a mount point refused), a plan and a typed yes; a backup of the same databases and folders first, then every dump loaded into a scratch database before the first drop; databases dropped and loaded with their own character set and collation, missing accounts created (existing ones keep their passwords), folders unpacked beside and swapped in; a stop part way names the backup of the state before; the Nginx files that differ from the backup's listed; configuration unpacked to /root/vstacklet/restore-<time>, never applied |
| `--backup-schedule` | New in 4.0: a systemd timer (Persistent) running `vstacklet --backup` with the given options and `--backup-keep 7` by default; `off` removes it; the rollback removes it and keeps the backups and their key |

## Steps that run on every install

| Step | State in this build |
|---|---|
| Release gate, install gate, package check | Rewritten for 4.0: before any change |
| Intro and "press any key" | Rewritten for 4.0: before any change |
| Install record | Rewritten for 4.0 |
| Package install | Rewritten for 4.0: one apt call for the list the gate checked |
| `bashrc::set` | Runs as 3.x code, accepted because the originals are kept and the rollback restores both files |
| `hostname::set` | Rewritten for 4.0: only with `-hn` or `-d` |
| `webroot::set` | Runs as 3.x code, accepted because it only creates folders under /var/www, which the rollback removes |
| `ssh::set` | See `-ssh` |
| `ftp::set` | Does nothing in this build (`-ftp` is refused) |
| `block::ssdp` | Runs as 3.x code on Debian, accepted because it adds one iptables rule the rollback removes; on Ubuntu 24.04 the firewall package removes an inactive ufw (an active one is refused before any change), so the rule stands as on Debian |
| `locale::set` | Rewritten for 4.0 |
| `permissions::adjust` | Runs as 3.x code, accepted because it only changes ownership and modes under the web root |
| Completion message and reboot | Rewritten for 4.0: no reboot without `-r` or an explicit yes |
