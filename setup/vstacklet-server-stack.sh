#!/bin/bash
##################################################################################
# <START METADATA>
# @file_name: vstacklet-server-stack.sh
# @version: 4.1.0
# @description: Installs and configures a LEMP stack and WordPress on a fresh Debian 12, Debian 13, Ubuntu 24.04 or Ubuntu 26.04 server, in one run.
#
# @project_name: vstacklet
#
# @path: setup/vstacklet-server-stack.sh
#
# @brief: vStacklet 4.1 installs and configures a LEMP stack and WordPress on a fresh Debian 12 (bookworm), Debian 13 (trixie), Ubuntu 24.04 (noble) or Ubuntu 26.04 (resolute) server, run as root. The installer refuses any other release, and every option it does not offer, before making any change. The bootstrap (setup/vstacklet.sh) installs this script as the `vstacklet` command; its functions live in setup/lib/, one file per area, and the loader accepts only the files whose SHA-256 it pins.
#
# vStacklet 4.1 installs and configures the following:
# - Nginx from nginx.org, with HTTP/2 and IPv6, and a self-signed certificate on 443 to start with; with -d, a Let's Encrypt certificate from acme.sh (pinned release), by HTTP validation or by DNS validation through Cloudflare
# - PHP 8.3, 8.4 (default) or 8.5 (FPM); with OPcache, and the Memcached, igbinary and Imagick PHP extensions where the release offers them
# - MariaDB from the release's own archive (10.11 on Debian 12 and Ubuntu 24.04, 11.8 on Debian 13 and Ubuntu 26.04), or MySQL 8.4 LTS from MySQL's own signed repository, with a database and user staged for WordPress
# - WordPress, staged in your web root
# - A firewall for IPv4 and IPv6 that drops inbound traffic except SSH, HTTP and HTTPS (and with -ftp the FTPS port and ports 40000 to 40099), saved for netfilter-persistent
# - fail2ban for SSH, on the SSH ports vStacklet sets, and with -ftp for FTPS
# - with -pma, phpMyAdmin 5.2.3 from its upstream release (checked against its pinned SHA-256 and signing key), answering on this server only (127.0.0.1:8306) and reached through an SSH tunnel, with cookie login and no stored password
# - with -ftp, an FTPS server (vsftpd from the release's archive) that requires TLS for every login and transfer, with one login kept to the web root; off by default
# - with -sendmail, sendmail from the release's archive, listening on this server only (127.0.0.1), so the server can send its own mail; mail for root goes to the -e address
# - with -varnish, Varnish 9.1 LTS from the vendor's repository (its key pinned by fingerprint, the 9.1 line pinned) between nginx and the site, on this server only: nginx keeps the public ports and passes every request to Varnish on the loopback address; off by default
# - with -redis, Redis from the release's archive, listening on this server only (127.0.0.1, and ::1 where the server has IPv6) with a password kept in a root-only file, and PHP's redis extension; off by default
# - with -ioncube (back in 4.2; off by default), the ionCube Loader for the chosen PHP (PHP-FPM and the CLI), from ionCube's download checked against the SHA-256 vStacklet pins for each architecture, kept in /usr/local/ioncube
# - with -postgre (back in 4.2), PostgreSQL 18 from PostgreSQL's own repository (its key pinned by fingerprint, the 18 line pinned), listening on this server only (127.0.0.1 and ::1) from its first start, postgres signing in through the socket only, and PHP's pgsql extension; off by default
#
# Options offered in vStacklet 4.1:
#
# | Short | Long | Description |
# | ----- | ---- | ----------- |
# | -h | --help | show the help |
# | -V | --version | show the version |
# | -hn | --hostname | hostname to use for the server |
# | -ssh | --ssh_port | port to use for the SSH server |
# | -http | --http_port | port to use for the HTTP server |
# | -https | --https_port | port to use for the HTTPS server |
# | -nginx | --nginx | install Nginx |
# | -php | --php | PHP version to install (8.3, 8.4 or 8.5; default 8.4) |
# | -mariadb | --mariadb | install MariaDB |
# | -mariadbP | --mariadb_port | port to use for the MariaDB server |
# | -mariadbU | --mariadb_user | the MariaDB admin account to create (do not use root) |
# | -mariadbPw | --mariadb_password | a file holding that account's password (owned by root, mode 600 or 400, in a folder only root can change, such as /root), so the password stays off the command line |
# | -mysql | --mysql | install MySQL 8.4 LTS from MySQL's own signed repository, instead of MariaDB |
# | -mysqlP | --mysql_port | port to use for the MySQL server |
# | -mysqlU | --mysql_user | the MySQL admin account to create (do not use root) |
# | -mysqlPw | --mysql_password | a file holding that account's password (owned by root, mode 600 or 400, in a folder only root can change, such as /root), so the password stays off the command line |
# | -wr | --web_root | web root, a folder under /var/www/ |
# | -d | --domain | the site's name, and a Let's Encrypt certificate for it (needs -nginx; the hostname changes only with -hn) |
# | -e | --email | with -d or -tls: the Let's Encrypt account's contact address (optional); with -sendmail: the address mail for root goes to (needed) |
# | --dns | --dns_provider | cloudflare: validate through Cloudflare's DNS; the API token is read without echo and the A and AAAA records are made through its API |
# | | --dns-proxied | with --dns cloudflare: the records vStacklet creates are proxied through Cloudflare |
# | | --tls-staging | a test certificate from Let's Encrypt's staging CA |
# | -tls | --tls | on a finished install: a Let's Encrypt certificate for the installed site, with -e, --dns cloudflare, --dns-proxied and --tls-staging |
# | | --tls-token | on a finished install: replace the Cloudflare API token acme.sh renews with |
# | | --tls-update | on a finished install: install the acme.sh release this vStacklet pins over the one on the server |
# | -wp | --wordpress | install WordPress (needs -nginx, and -mariadb or -mysql) |
# | -ioncube | --ioncube | the ionCube Loader for the chosen PHP (PHP-FPM and the CLI), from ionCube's download checked against the SHA-256 vStacklet pins; off by default; back in 4.2; tested on amd64, not yet run on arm64 by the tests |
# | -pma | --phpmyadmin | install phpMyAdmin on this server only (127.0.0.1:8306), reached through an SSH tunnel (needs -nginx, and -mariadb or -mysql) |
# | -ftp | --ftp | an FTPS server (vsftpd): FTP with TLS required for every login and transfer, one login kept to the web root, writing as the site's owner; off by default, with a warning (needs -nginx and -ftpU) |
# | -ftpU | --ftp_user | the FTPS login's name (not a server account: no SSH or shell) |
# | -ftpPw | --ftp_password | a file holding the login's password (owned by root, mode 600 or 400, in a folder only root can change); left out, one is generated into /root/vstacklet-ftp.pw |
# | -ftpP | --ftp_port | the FTPS port (default 21); transfers use ports 40000 to 40099 |
# | -varnish | --varnish | Varnish 9.1 LTS between nginx and the site, on this server only: nginx keeps ports 80 and 443 and passes every request to Varnish (127.0.0.1, port 6081), whose admin port (6082) asks for its secret and whose purge listener (6091) alone accepts PURGE; off by default; needs -nginx |
# | -varnishP | --varnish_port | Varnish's port on the loopback address (1024 to 65535; default 6081) |
# | -redis | --redis | Redis on this server only (127.0.0.1, and ::1 where the server has IPv6; port 6379) with a password every client gives, and PHP's redis extension; off by default; sets vm.overcommit_memory to 1, as Redis advises |
# | -redisP | --redis_port | Redis's port on the loopback address (1024 to 65535; default 6379) |
# | -postgre | --postgresql | back in 4.2: PostgreSQL 18 from PostgreSQL's own repository, on this server only (127.0.0.1 and ::1, port 5432), postgres through the socket only, and PHP's pgsql extension; off by default (WordPress does not use it) |
# | -postgreP | --postgresql_port | back in 4.2: PostgreSQL's port on the loopback address (1024 to 65535; default 5432) |
# | -postgreU | --postgresql_user | back in 4.2: a PostgreSQL admin role (superuser) to create, signing in with a password, over the loopback address or the socket; its password goes to /root/.pgpass (root only) |
# | -postgrePw | --postgresql_password | back in 4.2: a file holding the admin role's password (owned by root, mode 600 or 400, in a folder only root can change); left out, one is generated |
# | -redisPw | --redis_password | a file holding Redis's password (owned by root, mode 600 or 400); left out, one is generated into /etc/vstacklet/redis/redis.conf (root only) |
# | -sendmail | --sendmail | sendmail on this server only (127.0.0.1, ports 25 and 587), so the server can send its own mail; mail for root goes to the -e address; off by default (needs -e, and a fully qualified hostname, from -hn or the server's own) |
# | -sendmailP | --sendmail_port | sendmail's submission port on 127.0.0.1 (default 587); the firewall opens nothing for it |
# | -r | --reboot | reboot the server after the install |
# | | --rollback | undo an install: restore the state recorded before its first change; run it on its own |
# | | --refresh-keys | re-fetch the vendor repository keys, accepted only if their pinned fingerprints still match |
# | | --check_update | check the installed branch for a newer 4.x release |
# | | --backup | on a finished install: back up the databases, /var/www and vStacklet's configuration now, encrypted, to /backup/vstacklet |
# | | --backup-check | check that a backup restores (the newest, or the one named): each database loaded into a scratch database |
# | | --restore | put a backup back, after a plan and a typed yes; a backup of the current state is taken first |
# | | --backup-schedule | back up every day at a time (HH:MM), or off |
# | | --backup-db, --backup-dir | choose the databases and folders to back up (none for neither) |
# | | --backup-keep | keep the newest backups (1 to 365) and remove older ones |
# | | --backup-remote | also copy each backup to an rclone remote (S3, Backblaze B2, Dropbox, Google Drive and others) |
#
# Example:
#
# ```bash
# vstacklet -hn 'server.example.com' -nginx -php '8.4' -mariadb -mariadbU 'db_username' -mariadbPw '/root/mariadb-admin.pw' -wr '/var/www/html/vsapp' -wp
# ```
#
# Not offered in vStacklet 4.1 (refused before any change): -csf, -csfCf and -hhvm, removed. -postgre and its options and -ioncube are offered in this build and are back in 4.2.
#
# Let's Encrypt: with -d, the install checks that the name points at this server before its first change (with --dns cloudflare it reads the token and plans the DNS records instead, asking yes before it creates or changes one) and asks for the certificate at the end; when the name does not point here yet it skips the certificate and says so. On a finished install, `vstacklet -tls` gets it later, for the installed site only. acme.sh renews from its own line in root's crontab, through vStacklet's own Cloudflare hook, which keeps the token off every command line; `vstacklet --tls-update` moves acme.sh to the release a later vStacklet pins. The README's Let's Encrypt item has the details, including where the Cloudflare token is kept and how to replace it.
#
# Backups: on a finished install, `vstacklet --backup` writes one encrypted backup to /backup/vstacklet (databases dumped through the socket with no password on any command line, /var/www, vStacklet's configuration); `vstacklet --backup-check` proves it restores; `vstacklet --restore <time>` puts it back; `vstacklet --backup-schedule 02:30` runs it every day. The README's backups item has the details.
#
# Rollback: `vstacklet --rollback` lists what it will do and asks before changing anything; the README's rollback item says what it removes and what stays. It also works after a release leaves regular support, while its packages are still on the Debian mirrors; once a release has moved to archive.debian.org, it cannot restore the release's package sources, and the server must be rebuilt from a fresh image. A server upgraded to a new release since its install cannot be rolled back.
#
# vStacklet is tested on Debian 12, Debian 13, Ubuntu 24.04 and Ubuntu 26.04 amd64 lab servers; arm64 installs but has not had the same test run yet.
#
# Important Links:
# - :pencil: GITHUB REPO:   https://github.com/JMSDOnline/vstacklet
# - :bug: ISSUE TRACKER: https://github.com/JMSDOnline/vstacklet/issues
#
# @save_tasks:
#  automated_versioning: false
#  automated_documentation: true
#
# @build_tasks:
#  automated_comment_strip: false
#  automated_encryption: false
#
# @author: Jason Matthews (JMSolo)
# @author_contact: https://github.com/JMSDOnline/vstacklet
#
# @license: MIT License (Included in LICENSE)
# Copyright (C) 2016-2024, Jason Matthews
# All rights reserved.
# <END METADATA>
##################################################################################
# shellcheck disable=1091,2034,2068,2119,2154,2249,2312
# @script-note: the one default PHP version and the tested range; the version checks and every template use these
# @script-note: where the bootstrap clones vStacklet; fixed, so -V, the rollback and the update check never depend on install order
declare -gr vstacklet_base_path="/opt/vstacklet"
declare -gr DEFAULT_PHP="8.4"
declare -gar SUPPORTED_PHP=("8.3" "8.4" "8.5")
# @script-note: -postgre installs this PostgreSQL major from apt.postgresql.org (upstream support to 2030-11-14, read 2026-12-03); the apt pin, the plan check and the install use it
declare -gr VSTACKLET_PG_MAJOR="18"
# @script-note: written at the end of a completed 4.x install; its presence means the server is not fresh
declare -gr VSTACKLET_MARKER="/etc/vstacklet/installed"
# @script-note: written at the first change of an install; only a complete rollback removes it
declare -gr VSTACKLET_STARTED="/etc/vstacklet/started"
# >>> vstacklet gate: this block is kept identical in setup/vstacklet.sh and setup/vstacklet-server-stack.sh
##################################################################################
# @name: vstacklet::gate (0)
# @description: Runs before anything on the server is changed: root, the release and its support dates, the architecture.
#
# Support dates come from the vendors' own pages, read 2026-11-23:
# - Debian: https://www.debian.org/releases/bookworm/ , https://www.debian.org/releases/trixie/ , https://wiki.debian.org/LTS
# - Ubuntu: https://ubuntu.com/about/release-cycle (states a month only; the gate uses the last day of that month)
# - PHP:    https://www.php.net/supported-versions.php
#
# A release counts as supported until its free security support ends: for Debian the end of Debian LTS (a Debian project), for Ubuntu the end of standard support. Paid extended support (Freexian ELTS for Debian, Ubuntu ESM) is not counted. A Debian release past its regular security support but inside Debian LTS installs with a notice.
#
# Row: id|version|codename|regular security end|free security end|end as the vendor states it|who supports it until then
# @break
##################################################################################
declare -ga VSTACKLET_GATE_RELEASES=(
	"debian|12|bookworm|2026-07-11|2028-06-30|30 June 2028|Debian LTS"
	"debian|13|trixie|2028-08-09|2030-06-30|30 June 2030|Debian LTS"
	"ubuntu|24.04|noble|2029-05-31|2029-05-31|May 2029 (month only)|Ubuntu standard support"
	"ubuntu|26.04|resolute|2031-05-31|2031-05-31|May 2031 (month only)|Ubuntu standard support"
)
# Row: PHP version|end of active support|end of security support
declare -ga VSTACKLET_GATE_PHP=(
	"8.3|2025-12-31|2027-12-31"
	"8.4|2026-12-31|2028-12-31"
	"8.5|2027-12-31|2029-12-31"
)
vstacklet::gate::refuse() {
	printf 'vStacklet: %s\n' "$@" >&2
	printf 'vStacklet: the install has stopped before any change was made to this server.\n' >&2
	exit 1
}
vstacklet::gate::notice() {
	printf 'vStacklet notice: %s\n' "$@" >&2
}
vstacklet::gate::system() {
	local key value os_id="" os_version="" os_codename="" row r_id r_ver r_code r_regular r_free r_shown r_who today arch r2 a v f ok=""
	[[ ${EUID} -eq 0 ]] || vstacklet::gate::refuse "run the installer as root."
	[[ -r /etc/os-release ]] || vstacklet::gate::refuse "cannot read /etc/os-release, so the release cannot be checked."
	# @script-note: read three keys only; the file is never sourced
	while IFS='=' read -r key value; do
		value="${value%\"}" && value="${value#\"}"
		case "${key}" in
		ID) os_id="${value}" ;;
		VERSION_ID) os_version="${value}" ;;
		VERSION_CODENAME) os_codename="${value}" ;;
		esac
	done </etc/os-release
	today="$(date +%F)"
	for row in "${VSTACKLET_GATE_RELEASES[@]}"; do
		IFS='|' read -r r_id r_ver r_code r_regular r_free r_shown r_who <<<"${row}"
		[[ ${os_id} == "${r_id}" && ${os_version} == "${r_ver}" ]] || continue
		[[ -z ${os_codename} || ${os_codename} == "${r_code}" ]] || vstacklet::gate::refuse "${os_id} ${os_version} reports the codename '${os_codename}', expected '${r_code}'; the release cannot be confirmed."
		if [[ ${today} > "${r_free}" ]]; then
			# @script-note: the releases named are read from the table, so the refusal never names one whose support has ended
			for r2 in "${VSTACKLET_GATE_RELEASES[@]}"; do
				IFS='|' read -r a v _ _ f _ <<<"${r2}"
				[[ ${today} > "${f}" ]] || ok+="${ok:+, }${a^} ${v}"
			done
			vstacklet::gate::refuse "${os_id} ${os_version} reached the end of its free security support (${r_who}, ${r_shown}). Rebuild the server on a release still in its free security support: ${ok:-see the README}."
		fi
		[[ ${today} > "${r_regular}" ]] && vstacklet::gate::notice "${os_id} ${os_version} has left regular security support and is covered by ${r_who} until ${r_shown}, for fewer packages and architectures. Plan a move to a newer release."
		arch="$(dpkg --print-architecture 2>/dev/null)"
		[[ ${arch} == "amd64" || ${arch} == "arm64" ]] || vstacklet::gate::refuse "the architecture '${arch:-unknown}' is not supported (amd64 or arm64)."
		declare -g distro codename vstacklet_arch="${arch}"
		codename="${r_code}"
		[[ ${r_id} == "debian" ]] && distro="Debian"
		[[ ${r_id} == "ubuntu" ]] && distro="Ubuntu"
		return 0
	done
	vstacklet::gate::refuse "${os_id:-unknown} ${os_version:-unknown} is not supported. Supported: Debian 12 and 13 and Ubuntu 24.04 and 26.04. For Debian 11 or Ubuntu 20.04 and 22.04, the last 3.x release is the tag v3.1.2239, which is no longer maintained."
}
# <<< vstacklet gate
# >>> vstacklet modules: the installer's functions live in setup/lib/ (one file per area); the loader trusts only root-owned, non-writable regular files whose SHA-256 matches this list, so a copy and a checkout from different versions never mix. Regenerate the list with developer_resources/pin-modules.sh in the same commit as any module change.
declare -gar VSTACKLET_MODULES=("core" "ui" "gate" "args" "environment" "apt" "system" "php" "nginx" "varnish" "database" "redis" "phpmyadmin" "wordpress" "tls" "ssh" "ftp" "mail" "rollback" "update" "backup")
declare -gA VSTACKLET_MODULE_SHA256=([core]="d29265ac550bc2a4ce639ff8161cb3efe9b50f45a8d9fcce21057dcc5c3ff5ad" [ui]="85c49c10d7578e1d23341fb42ceb9940af0f0d97f6c192f6278ec0471e4a2c0d" [gate]="7acb1e723afc5a9ca2f83fa287ee050b83f6dc833d4aed5a1b0195ddb5267a51" [args]="14b449f2c5d0f104cea518fa623e6a46733e840d049f60c59b123dc5e3502794" [environment]="ad91aad9ccecc5d32a9974cdd8651f16c4a6ee9a0b237eca49d95e7e23772793" [apt]="efb36fb29c23167935d94e7a2a1a909a62f5d518f2120dd6a0d2d510ae49686c" [system]="2799d6a4610ab602956e9ec29e2e98ef995f8ad70ba3c1612d1346e543ef633f" [php]="7f015d26151f5ab0ef8eb00868eb35708b327c995d61f6ff2ac46e470615c94b" [nginx]="73030014e459d56c2c554f3e755bb4a06b14b02eb6cee2cd2ec5af6abafa1fc2" [varnish]="7d56353eedc69a0a5bb703a6ace290c0563d6b2f626649e3a602bca23524952a" [database]="f4dfd5e9bb2b1b6f25da6b9f66fdab457a57256f4e288e5cd7c0bbb7ee6737b7" [redis]="d0cae1bb40bd0826bbe988cb3cd71fd414f672c68252d9c9e85881391c266ffe" [phpmyadmin]="5163f4e41e86a240c312a8e4f41f34a1bb107ebc0d16913242a9378f004ec263" [wordpress]="32c948db2a6c4ef08f073c01d5f79c11628b2ab28e5cc7510e556c4a54245d5c" [tls]="20268c99cbd9c1132ec4115199981d349768a39bf21427d017df0dda110de217" [ssh]="4fe66bc5e22925c08dc31200c991f291a4e705d888bb8e5a1aa8fd150cdaa6fc" [ftp]="859e985bc3024321b88d3fb242873f0455289783a6da3bde2112626383d9dd61" [mail]="a5cc01101e13a65e93f033fc5f26a297a157c6e13c96cc7283b8b98842cdf65c" [rollback]="2702852b8935bf9174db6f4c4dc5039b9ae0e6727c22f3963f25517304a15599" [update]="b2f41fcb57e3fe07c1eeee40c232afac614f2250650e09afef38635190b5f66a" [backup]="190b744fa534e901b3c2d5bee381728262f56d824fc12e5d9901b6af7596a9e9")
vstacklet::lib::load() {
	local lib="${vstacklet_base_path}/setup/lib" m f p sum
	[[ -d ${vstacklet_base_path} ]] || { printf 'vStacklet: %s is missing; restore it with: git clone --branch <branch> https://github.com/JMSDOnline/vstacklet.git %s (the branch you installed from, main if unsure), then run vstacklet again. Nothing was changed.\n' "${vstacklet_base_path}" "${vstacklet_base_path}" >&2; exit 1; }
	for p in "${vstacklet_base_path}" "${vstacklet_base_path}/setup" "${lib}"; do
		[[ -L ${p} ]] && { printf 'vStacklet: %s is a symbolic link; vStacklet runs only from a real folder at %s. Nothing was changed.\n' "${p}" "${vstacklet_base_path}" >&2; exit 1; }
		[[ -d ${p} ]] || { printf 'vStacklet: %s is missing; restore it with: git -C %s checkout -- setup. Nothing was changed.\n' "${p}" "${vstacklet_base_path}" >&2; exit 1; }
		[[ $(stat -c %u "${p}") == 0 && $(( 0$(stat -c %a "${p}") & 022 )) -eq 0 ]] || { printf 'vStacklet: %s must be owned by root and writable only by root; fix it with: chown root:root %s && chmod go-w %s. Nothing was changed.\n' "${p}" "${p}" "${p}" >&2; exit 1; }
	done
	for m in "${VSTACKLET_MODULES[@]}"; do
		f="${lib}/${m}.sh"
		[[ -L ${f} ]] && { printf 'vStacklet: module %s is a symbolic link; restore it with: rm %s && git -C %s checkout -- setup/lib. Nothing was changed.\n' "${f}" "${f}" "${vstacklet_base_path}" >&2; exit 1; }
		[[ -f ${f} ]] || { printf 'vStacklet: module %s is missing; restore it with: git -C %s checkout -- setup/lib. Nothing was changed.\n' "${f}" "${vstacklet_base_path}" >&2; exit 1; }
		[[ $(stat -c %u "${f}") == 0 && $(( 0$(stat -c %a "${f}") & 022 )) -eq 0 ]] || { printf 'vStacklet: module %s must be owned by root and writable only by root; fix it with: chown root:root %s && chmod go-w %s. Nothing was changed.\n' "${f}" "${f}" "${f}" >&2; exit 1; }
		sum="$(sha256sum "${f}" | cut -d" " -f1)"
		[[ ${sum} == "${VSTACKLET_MODULE_SHA256[${m}]}" ]] || { printf 'vStacklet: module %s does not match this installer (a different version); restore it with: git -C %s checkout -- setup/lib, or install the matching copy with: install -m 0755 %s/setup/vstacklet-server-stack.sh /usr/local/bin/vstacklet. Nothing was changed.\n' "${f}" "${vstacklet_base_path}" "${vstacklet_base_path}" >&2; exit 1; }
		# shellcheck source=/dev/null
		source "${f}"
	done
}
vstacklet::lib::load
# <<< vstacklet modules

# @script-note: every install gets the same modes whatever the caller's umask (under 077 the web root's parent folders were left at 700 and the site answered 404); files that must stay private (the log, /root/.my.cnf, the rollback record) set their own modes
umask 022

# @script-note: the installer's own state flags start empty, whatever the caller's environment holds (they decide what a failure message says, what the log shows and, for pg_pid, which process the interrupt trap stops)
unset -v rollback rollback_started vstacklet_changes_started vstacklet_failed_step verbosity pg_pid

trap '[[ -n ${pg_pid} ]] && kill -9 "${pg_pid}" 2>/dev/null; vstacklet::error::display' SIGINT SIGTERM SIGHUP

################################################################################
# @description: Calls functions in required order.
################################################################################
# the following functions are called in the order they are listed and
# are used for post-installation setup.
################################################################################
vstacklet::environment::functions             #(2)
vstacklet::args::info "$@"                    # -h and -V only print: before the gate, no root or supported release needed
vstacklet::gate::rollback_first "$@"          # --rollback: root, then the rollback, before the release gates, so a server whose release left support can still roll back
vstacklet::backup::first "$@"                 # --backup, --backup-check, --restore, --backup-schedule: on a finished 4.x install only, before the release gates, and only with their own --backup- options
vstacklet::gate::system                       #(0) root, release, support dates, architecture: before any change
vstacklet::gate::interim "${codename}"        # the releases proven on the bench: Debian 12 and 13 and Ubuntu 24.04 and 26.04
vstacklet::tls::first "$@"                    # -tls, --tls-token and --tls-update: on a finished 4.x install only, for its installed site, and only with their own options
vstacklet::args::process "$@"                 #(3)
vstacklet::gate::install                      #(3.i) PHP support dates, fresh server only: before any change
vstacklet::intro                              #(9) before any change, so taking the offered exit leaves nothing to roll back
vstacklet::ask::continue                      #(10)
[[ -n ${domain} ]] && vstacklet::tls::preflight install # -d: the DNS check (or the Cloudflare token and record plan) before any change
vstacklet::environment::init                  #(1) the first change to the server
vstacklet::environment::store_flags_args "$@" # @script-note: store the flags and arguments to a file for rollback
vstacklet::log::check                         #(4)
vstacklet::ftp::prepare                       #(5.a) -ftp: vsftpd's settings, certificate and drop-in before its package starts it
vstacklet::sendmail::prepare                  #(5.b) -sendmail: the state file the rollback reads, before the package adds sendmail's accounts
vstacklet::redis::prepare                     #(5.c) -redis: Redis's root-only settings and its drop-in, before the package starts it
vstacklet::varnish::prepare                   #(5.d) -varnish: Varnish's VCL, admin secret and drop-in, before the package's first start, which would otherwise take port 80 on every address
vstacklet::postgre::prepare                   #(5.e) -postgre: the first cluster's loopback address and port, before the package creates and starts it
vstacklet::db::prepare                        #(5.f) -mariadb, -mysql: the state file the rollback reads, before the package adds the mysql account
vstacklet::packages::install                  #(5) one apt call for the whole list the gate checked
if [[ ${vstacklet_installed} -eq 0 ]]; then
	vstacklet::bashrc::set   #(14)
	vstacklet::hostname::set #(15)
	vstacklet::webroot::set  #(16)
	vstacklet::ssh::set      #(17)
	vstacklet::ftp::set      #(18)
	vstacklet::block::ssdp   #(19)
	vstacklet::firewall::set #(19.1)
	vstacklet::fail2ban::set #(19.2)
fi
vstacklet::locale::set                                                                                #(22)
vstacklet::php::install                                                                               #(23)
vstacklet::nginx::install                                                                             #(25)
vstacklet::varnish::install                                                                           #(26)
vstacklet::permissions::adjust                                                                        #(27)
vstacklet::ioncube::install                                                                           #(28)
vstacklet::mariadb::install                                                                           #(29)
vstacklet::mysql::install                                                                             #(30)
vstacklet::postgre::install                                                                           #(31)
vstacklet::redis::install                                                                             #(32)
vstacklet::phpmyadmin::install                                                                        #(33)
vstacklet::sendmail::set                                                                              #(35)
vstacklet::wordpress::install                                                                         #(36)
vstacklet::ftp::login                                                                                 #(36.1)
vstacklet::domain::ssl                                                                                #(37)
vstacklet::clean::complete                                                                            #(38)
vstacklet::marker::write                                                                              #(38.1)
[[ ${vstacklet_installed} -eq 0 ]] && vstacklet::message::complete && rm -rf ~/vstacklet.sh && exit 0 #(39)
################################################################################
# @description: End of script.
################################################################################
