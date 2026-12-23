#!/usr/bin/env bash
##################################################################################
# <START METADATA>
# @file_name: ui.sh
# @version: 4.2.0
# @description: The intro, the help, the version, the cleanup and service start at the end, the end summary and the install marker.
#
# @project_name: vstacklet
#
# @path: setup/lib/ui.sh
#
# @brief: The intro, the help, the version, the cleanup and service start at the end, the end summary and the install marker. Sourced by setup/vstacklet-server-stack.sh through its loader; defines functions only, nothing runs at load time.
#
# @save_tasks:
#  automated_versioning: false
#  automated_documentation: true
#
# @author: Jason Matthews (JMSolo)
# @author_contact: https://github.com/JMSDOnline/vstacklet
#
# @license: MIT License (Included in LICENSE)
# Copyright (C) 2016-2026, Jason Matthews
# All rights reserved.
# <END METADATA>
##################################################################################
# shellcheck shell=bash disable=1091,2034,2068,2119,2154,2249,2312,2317

##################################################################################
# @name: vstacklet::intro (9)
# @description: Prints the intro message. [see function](https://github.com/JMSDOnline/vstacklet/blob/main/setup/lib/ui.sh)
#
# ![@dev-note: This function is required](https://img.shields.io/badge/%40dev--note-This%20function%20is%20required-blue)
# @break
##################################################################################
vstacklet::intro() {
	vstacklet::shell::misc::nl
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white "Welcome to the vStacklet Server Stack Installation Utility."
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white "This script will install the vStacklet Server Stack on your server."
	vstacklet::shell::text::white "The vStacklet Server Stack is a collection of software that will"
	vstacklet::shell::text::white "allow you to run a LEMP stack server."
	vstacklet::shell::text::white "Please ensure you have read the documentation before continuing."
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white "Documentation can be found at:"
	vstacklet::shell::text::white "https://github.com/JMSDOnline/vstacklet/blob/main/docs/setup/vstacklet-server-stack.sh.md"
	vstacklet::shell::misc::nl
	if [[ -n ${vslog-} ]]; then
		vstacklet::shell::text::white "vStacklet installation log can be found at:"
		vstacklet::shell::text::yellow "${vslog}"
	fi
	vstacklet::shell::misc::nl
}

# shall we continue? function (10)
vstacklet::ask::continue() {
	vstacklet::shell::text::green "Press any key to continue $(tput setaf 7)(${shell_reset}$(tput setaf 3)ctrl+C${shell_reset} $(tput setaf 7)on PC or $(tput setaf 7)${shell_reset}$(tput setaf 3)⌘+C${shell_reset} $(tput setaf 7)on Mac to ${shell_reset}$(tput setaf 1)exit${shell_reset}$(tput setaf 7)) ..."
	read -r -n 1
	vstacklet::shell::misc::nl
}

################################################################################
# @name: vstacklet::clean::complete (38)
# @description: Cleans up the system after a successful installation. This
#   function is called after the installation is complete. It removes the
#   temporary files and directories created during the installation process.
#   This function will also enable and start services that were installed. [see function](https://github.com/JMSDOnline/vstacklet/blob/main/setup/lib/ui.sh)
#
# ![@dev-note: This function is required](https://img.shields.io/badge/%40dev--note-This%20function%20is%20required-blue)
# @nooptions
# @noargs
# @break
################################################################################
vstacklet::clean::complete() {
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white "cleaning up setup files..."
	declare service
	declare -a services=()
	[[ -n ${nginx} ]] && services+=("nginx")
	[[ -n ${varnish} ]] && services+=("varnish")
	[[ -n ${php} ]] && services+=("php${php}-fpm")
	# @script-note: memcached only when its server package is installed (PHP is always set now, the memcached server is not)
	[[ -n ${php} && $(dpkg-query -W -f='${Status}' memcached 2>/dev/null) == *"ok installed"* ]] && services+=("memcached")
	[[ -n ${mysql} ]] && services+=("mysql")
	[[ -n ${mariadb} ]] && services+=("mariadb")
	[[ -n ${postgresql-} ]] && services+=("postgresql")
	[[ -n ${sendmail-} ]] && services+=("sendmail")
	#services+=("sshd")
	rm -rf "${vstacklet_base_path}/setup_temp"
	for service in "${services[@]}"; do
		vstacklet::log systemctl enable "${service}.service"
		vstacklet::log systemctl restart "${service}.service"
	done
	[[ -n ${nginx} ]] && rm -rf /etc/apache2 && rm -rf /usr/sbin/apache2
	unset service services
}

################################################################################
# @name: vstacklet::message::complete (39)
# @description: Outputs success message on completion of setup. This function
#   is called after the installation is complete. It outputs a success message
#   to the user and provides them with the necessary information to access their
#   new server. [see function](https://github.com/JMSDOnline/vstacklet/blob/main/setup/lib/ui.sh)
#
# ![@dev-note: This function is required](https://img.shields.io/badge/%40dev--note-This%20function%20is%20required-blue)
# @nooptions
# @noargs
# @break
################################################################################
vstacklet::message::complete() {
	# @script-note: vstacklet end time
	vstacklet_end_time="$(date +%s)"
	# @script-note: vstacklet total time
	vstacklet_total_time="$((vstacklet_end_time - vstacklet_start_time))"
	# @script-note: vstacklet total time in minutes
	vstacklet_total_time_minutes="$((vstacklet_total_time / 60))"
	# @script-note: display success message
	vstacklet::shell::misc::nl
	vstacklet::shell::text::green "vStacklet Server Installation Complete! (ﾉ◕ヮ◕)ﾉ*:･ﾟ✧"
	vstacklet::shell::text::green " - Installation Completed in: ${vstacklet_total_time_minutes}/min"
	vstacklet::shell::text::white " - SSH port: ${ssh_port:-22}"
	[[ -n ${phpmyadmin-} ]] && vstacklet::shell::text::white " - phpMyAdmin: on this server only; from your computer: ssh -L 8306:127.0.0.1:8306${ssh_port:+ -p ${ssh_port}} you@your-server, then open http://localhost:8306/"
	[[ -n ${ftp-} ]] && vstacklet::shell::text::white " - FTPS: login ${ftp_user} on port ${ftp_port:-21}, explicit FTP over TLS; certificate SHA-256 fingerprint ${vs_ftp_fingerprint:-unknown}"
	[[ -n ${varnish-} ]] && vstacklet::shell::text::white " - Varnish: between nginx and the site, on this server only (127.0.0.1, port ${varnish_port:-6081}); admin port 6082 with the secret in /etc/varnish/secret; PURGE on port 6091 only"
	[[ -n ${redis-} ]] && vstacklet::shell::text::white " - Redis: on this server only (127.0.0.1, and ::1 where the server has IPv6; port ${redis_port:-6379}); its password is in /etc/vstacklet/redis/redis.conf (root only)"
	[[ -n ${postgresql-} ]] && vstacklet::shell::text::white " - PostgreSQL ${VSTACKLET_PG_MAJOR}: on this server only (127.0.0.1 and ::1, port ${postgresql_port:-5432}); postgres signs in through the socket (runuser -u postgres -- psql)${postgresql_user:+; the admin role ${postgresql_user} signs in over 127.0.0.1 with its password from /root/.pgpass (root only)}"
	[[ -n ${ioncube-} ]] && vstacklet::shell::text::white " - ionCube Loader ${VSTACKLET_IONCUBE_VERSION-}: loaded by PHP ${php} (PHP-FPM and the CLI) from /usr/local/ioncube"
	[[ -n ${sendmail-} ]] && vstacklet::shell::text::white " - sendmail: on this server only (127.0.0.1, ports 25 and ${sendmail_port:-587}); mail for root goes to ${email}"
	# @script-note: a vendor key that expires within 90 days, repeated from the package check so it is seen
	if [[ ${vs_key_expiry[0]+x} ]]; then
		local k
		vstacklet::shell::misc::nl
		for k in "${vs_key_expiry[@]}"; do vstacklet::shell::text::yellow " - Note: ${k}; run vstacklet --refresh-keys after the vendor renews it."; done
	fi
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white "Be sure to review the above output from the vStacklet installation process"
	vstacklet::shell::text::white "for relevant information regarding your new server and connection details."
	vstacklet::shell::misc::nl
	[[ ${setup_reboot} -eq "1" ]] && vstacklet::shell::text::white "rebooting ... " && reboot
	# @script-note: reboot only on -r or an explicit yes at a terminal; no answer (or no terminal) never reboots
	if [[ -z ${setup_reboot} && -t 0 ]]; then
		declare input=""
		vstacklet::shell::text::white::sl "do you want to reboot (recommended)? "
		vstacklet::shell::text::green::sl "[y]"
		vstacklet::shell::text::white::sl "es"
		vstacklet::shell::text::white::sl " or "
		vstacklet::shell::text::red::sl "[n]"
		vstacklet::shell::text::white::sl "o: "
		vstacklet::shell::icon::arrow::white
		read -r input || input=""
		case "${input,,}" in
		y | yes) vstacklet::shell::text::white "rebooting ... " && reboot ;;
		*) vstacklet::shell::text::white "not rebooting; reboot when it suits you." ;;
		esac
	elif [[ -z ${setup_reboot} ]]; then
		vstacklet::shell::text::white "not rebooting (no terminal to ask); reboot when it suits you, or pass -r next time."
	fi
	vstacklet::shell::misc::nl
	unset vstacklet_log_location vstacklet_start_time vstacklet_end_time vstacklet_total_time vstacklet_total_time_minutes
	# @script-note: reload bashrc
	source /root/.bashrc
}

##################################################################################
# @name: vstacklet::marker::write (38.1)
# @description: Writes the 4.x install marker after every step has finished, with the site's name when Nginx was installed (site=, read by -tls). The gate refuses a second install where it exists, and --check_update needs it.
# @return_code: 120 - failed to write the install marker.
##################################################################################
vstacklet::marker::write() {
	local version branch
	version="$(awk '/^# @version:/ {print $3; exit}' "${vstacklet_base_path}/setup/vstacklet-server-stack.sh")"
	branch="$(cat "${vstacklet_base_path}/config/system/branch" 2>/dev/null || true)"
	local site=""
	[[ -n ${nginx} ]] && site="site=${domain:-${hostname:-vs-site1}}"
	{ mkdir -p "${VSTACKLET_MARKER%/*}" && { printf 'version=%s\nbranch=%s\ninstalled=%s\n' "${version:-unknown}" "${branch:-unknown}" "$(date +%F)" && if [[ -n ${site} ]]; then printf '%s\n' "${site}"; fi; } >"${VSTACKLET_MARKER}"; } || vstacklet::error::display 120
}

################################################################################
# @name: vstacklet::help::display (40)
# @description: Displays the help menu for vStacklet. [see function](https://github.com/JMSDOnline/vstacklet/blob/main/setup/lib/ui.sh)
#
# ![@dev-note: This function is required](https://img.shields.io/badge/%40dev--note-This%20function%20is%20required-blue)
# @nooptions
# @noargs
# @break
################################################################################
vstacklet::help::display() {
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white "vStacklet Help Menu"
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white " -h, --help"
	vstacklet::shell::text::white "    Displays this help menu."
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white " -V, --version"
	vstacklet::shell::text::white "    Displays the current version of vStacklet."
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white " --refresh-keys"
	vstacklet::shell::text::white "    Re-fetches the vendor repository keys vStacklet added and replaces each one that still matches its trusted fingerprint."
	vstacklet::shell::text::white "    A key the vendor replaces with a new one is refused; that needs an updated vStacklet."
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white " --rollback"
	vstacklet::shell::text::white "    Undoes an install: restores the state recorded before its first change. Run it on its own, with no other options."
	vstacklet::shell::text::white "    It also works after a release leaves regular support, while its packages are still on the Debian mirrors; once a release has moved to archive.debian.org, rebuild the server from a fresh image instead. A server upgraded to a new release since its install cannot be rolled back; rebuild it from a fresh image."
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white " --backup"
	vstacklet::shell::text::white "    On a finished install: backs up every database (MariaDB or MySQL, and PostgreSQL), /var/www and vStacklet's configuration now, encrypted, to /backup/vstacklet."
	vstacklet::shell::text::white "    Choose instead with --backup-db NAME and --backup-dir FOLDER (repeat them; none for neither); --backup-keep N keeps the newest N and removes older ones (--backup-keep-remote M keeps M at the remotes instead); --backup-remote REMOTE:PATH also copies it to this server's folder (named by its hostname) at an rclone remote."
	vstacklet::shell::text::white "    The key is /root/vstacklet/backup.key (made the first time): keep a copy away from the server."
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white " --backup-check [TIME]"
	vstacklet::shell::text::white "    Checks that a backup restores (the newest, or the one named): every file decrypted, each database loaded into a scratch database and dropped."
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white " --restore TIME"
	vstacklet::shell::text::white "    Puts a backup back after a plan and a typed yes; a backup of the current state is taken first. The configuration is unpacked to /root/vstacklet/restore-TIME, never applied."
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white " --backup-schedule HH:MM|off"
	vstacklet::shell::text::white "    Runs --backup every day at that time, with the --backup- options given beside it (keeping 7 unless --backup-keep says otherwise); off removes the schedule."
	vstacklet::shell::text::white "    --backup-tz ZONE runs it in that time zone; --backup-delay N starts it up to N minutes late at random. The schedule also opens the site's run-now door (/var/lib/vsbackup/requests)."
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white " --backup-recipient AGE-KEY (age mode)"
	vstacklet::shell::text::white "    With --backup or --backup-schedule: encrypts each file with age to this public key (repeat, up to 4) instead of gpg; sets are signed with /etc/vstacklet/backup-sign.key. --backup-bundle also uploads each set as one set.tar."
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white " --backup-status [--backup-json]"
	vstacklet::shell::text::white "    The last run, each stage and remote, the next run and the signing key (vsbackup status); with --backup-json, /var/lib/vsbackup/status.json."
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white " -r, --reboot"
	vstacklet::shell::text::white "    Reboots the server after installation is complete."
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white " -d, --domain NAME"
	vstacklet::shell::text::white "    Names the site and gets it a Let's Encrypt certificate (needs -nginx); the server's hostname changes only with -hn. The name must point at this server first; if it does not yet, the install goes on without the certificate and vstacklet -tls gets it later."
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white " --dns cloudflare"
	vstacklet::shell::text::white "    With -d or -tls: validates through Cloudflare's DNS instead of HTTP. Asks for a Cloudflare API token (Zone Read and DNS Edit on the zone; not shown as you type) and makes the name's A and AAAA records through Cloudflare's API, after a typed yes when it creates or changes one."
	vstacklet::shell::text::white "    The token is kept for renewals in /root/.acme.sh/account.conf (SAVED_CF_Token, root only); replace it with --tls-token."
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white " --dns-proxied"
	vstacklet::shell::text::white "    With --dns cloudflare: the records vStacklet creates are proxied through Cloudflare (orange cloud) instead of DNS only."
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white " -e, --email ADDRESS"
	vstacklet::shell::text::white "    With -d or -tls (optional): the contact address of the Let's Encrypt account. With -sendmail (needed): the address mail for root goes to."
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white " --tls-staging"
	vstacklet::shell::text::white "    With -d or -tls: a test certificate from Let's Encrypt's staging CA (not trusted by browsers), to try the setup without production limits."
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white " -tls"
	vstacklet::shell::text::white "    On a finished install: gets the installed site its Let's Encrypt certificate, with -e, --dns cloudflare, --dns-proxied and --tls-staging. The only way to re-run an install step."
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white " --tls-token"
	vstacklet::shell::text::white "    On a finished install whose certificate came through Cloudflare: reads a new API token, checks it can edit the zone, and saves it for renewals. Delete the old token at Cloudflare afterwards."
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white " --tls-update"
	vstacklet::shell::text::white "    On a finished install with a certificate from vStacklet: installs the acme.sh release this vStacklet pins over the one on the server, checked the same way; the account, certificates and renewals stay."
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white " -ftp, --ftp"
	vstacklet::shell::text::white "    Installs an FTPS server (vsftpd): FTP with TLS required for every login and transfer, off by default. Needs -nginx and -ftpU. One login, kept to the web root, writing as the site's owner; transfers use ports 40000 to 40099, opened in the firewall. SFTP over your SSH server is simpler: use it unless a tool needs FTP."
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white " -ftpU, --ftp_user"
	vstacklet::shell::text::white "    The FTPS login's name. It is not a server account: it cannot open SSH or a shell."
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white " -ftpPw, --ftp_password"
	vstacklet::shell::text::white "    A file holding the login's password (owned by root, mode 600 or 400, in a folder only root can change, such as /root); left out, one is generated into /root/vstacklet-ftp.pw."
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white " -ftpP, --ftp_port"
	vstacklet::shell::text::white "    Sets the FTPS port (default 21)."
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white " -hn, --hostname"
	vstacklet::shell::text::white "    Sets the hostname for the server."
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white " -https, --https_port"
	vstacklet::shell::text::white "    Sets the HTTPS port for the server."
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white " -http, --http_port"
	vstacklet::shell::text::white "    Sets the HTTP port for the server."
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white " -ioncube, --ioncube"
	vstacklet::shell::text::white "    Installs the ionCube Loader for the chosen PHP (PHP-FPM and the CLI), from ionCube's download checked against the SHA-256 vStacklet pins; needed only for PHP files encoded with ionCube's Encoder."
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white " -mariadb, --mariadb"
	vstacklet::shell::text::white "    Installs and configures MariaDB."
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white " -mariadbU, --mariadb_user"
	vstacklet::shell::text::white "    Creates a full-access MariaDB account by that name (not root)."
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white " -mariadbPw, --mariadb_password"
	vstacklet::shell::text::white "    A file holding that account's password (owned by root, mode 600 or 400, in a folder only root can change, such as /root); left out, one is generated."
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white " -mariadbP, --mariadb_port"
	vstacklet::shell::text::white "    Sets the MariaDB port."
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white " -mysql, --mysql"
	vstacklet::shell::text::white "    Installs MySQL 8.4 LTS from MySQL's own signed repository (instead of MariaDB)."
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white " -mysqlU, --mysql_user"
	vstacklet::shell::text::white "    Creates a full-access MySQL account by that name (not root)."
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white " -mysqlPw, --mysql_password"
	vstacklet::shell::text::white "    A file holding that account's password (owned by root, mode 600 or 400, in a folder only root can change, such as /root); left out, one is generated."
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white " -mysqlP, --mysql_port"
	vstacklet::shell::text::white "    Sets the MySQL port."
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white " -nginx, --nginx"
	vstacklet::shell::text::white "    Installs and configures Nginx."
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white " -pma, --phpmyadmin"
	vstacklet::shell::text::white "    Installs phpMyAdmin, answering on this server only (127.0.0.1:8306); reach it through an SSH tunnel. Needs -nginx and -mariadb or -mysql."
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white " -php, --php"
	vstacklet::shell::text::white "    Installs and configures PHP."
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white " -postgre, --postgresql"
	vstacklet::shell::text::white "    Installs PostgreSQL 18 from PostgreSQL's own repository (its key pinned by fingerprint), listening on this server only (127.0.0.1 and ::1, port 5432) from its first start, and PHP's pgsql extension; postgres signs in through the socket only. WordPress does not use PostgreSQL."
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white " -postgreP, --postgresql_port"
	vstacklet::shell::text::white "    Sets PostgreSQL's port on the loopback address (1024 to 65535; default 5432); the firewall opens nothing for it."
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white " -postgreU, --postgresql_user"
	vstacklet::shell::text::white "    Creates a PostgreSQL admin role (superuser) that signs in with a password, over 127.0.0.1 or the socket; its password is kept in /root/.pgpass (root only)."
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white " -postgrePw, --postgresql_password"
	vstacklet::shell::text::white "    A file holding the admin role's password (owned by root, mode 600 or 400, in a folder only root can change, such as /root); needs -postgreU; left out, one is generated."
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white " -redis, --redis"
	vstacklet::shell::text::white "    Installs Redis from the release's archive, listening on this server only (127.0.0.1, and ::1 where the server has IPv6; port 6379) with a password every client gives, and PHP's redis extension. Sets vm.overcommit_memory to 1 for the whole server, as Redis advises."
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white " -redisP, --redis_port"
	vstacklet::shell::text::white "    Sets Redis's port on the loopback address (1024 to 65535; default 6379); the firewall opens nothing for it."
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white " -redisPw, --redis_password"
	vstacklet::shell::text::white "    A file holding Redis's password (owned by root, mode 600 or 400, in a folder only root can change, such as /root); left out, one is generated into /etc/vstacklet/redis/redis.conf (root only)."
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white " -sendmail, --sendmail"
	vstacklet::shell::text::white "    Installs sendmail, listening on this server only (127.0.0.1, ports 25 and 587), so the server can send its own mail; mail for root goes to the -e address. Needs -e, and a fully qualified name for the server (its own, or one given with -hn)."
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white " -sendmailP, --sendmail_port"
	vstacklet::shell::text::white "    Sets sendmail's submission port on 127.0.0.1 (default 587); the firewall opens nothing for it."
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white " -ssh, --ssh_port"
	vstacklet::shell::text::white "    Sets the SSH port."
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white " -varnish, --varnish"
	vstacklet::shell::text::white "    Installs Varnish 9.1 LTS from the vendor's repository between nginx and the site, on this server only: nginx keeps ports 80 and 443 and passes every request to Varnish (127.0.0.1, port 6081), which fetches pages from the site on 127.0.0.1 port 8080. Needs -nginx."
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white " -varnishP, --varnish_port"
	vstacklet::shell::text::white "    Sets Varnish's port on the loopback address (1024 to 65535; default 6081); the firewall opens nothing for it."
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white " -wp, --wordpress"
	vstacklet::shell::text::white "    Installs and configures WordPress."
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white " -wr, --web_root"
	vstacklet::shell::text::white "    Sets the web root for the server."
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white "example: "
	vstacklet::shell::text::white "vstacklet -hn 'server.example.com' -nginx -php '8.4' -mariadb -mariadbU 'username' -mariadbPw '/root/mariadb-admin.pw' -wr '/var/www/html/vsapp' -wp"
	vstacklet::shell::misc::nl
	exit 0
}

################################################################################
# @name: vstacklet::version::display (41)
# @description: Displays the current version of vStacklet. [see function](https://github.com/JMSDOnline/vstacklet/blob/main/setup/lib/ui.sh)
#
# ![@dev-note: This function is required](https://img.shields.io/badge/%40dev--note-This%20function%20is%20required-blue)
# @nooptions
# @noargs
# @break
################################################################################
vstacklet::version::display() {
	vstacklet_version="$(grep -oP '(?<=Version: v)[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+' <"${vstacklet_base_path}"/README.md)"
	vstacklet_sa_version="$(grep -E '^# @version:' "${vstacklet_base_path}/setup/vstacklet-server-stack.sh" | awk '{print $3}')"
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white "vStacklet Full Kit Version: ${vstacklet_version}"
	vstacklet::shell::text::white "vStacklet Server Stack Version: ${vstacklet_sa_version}"
	vstacklet::shell::text::white "vStacklet Branch: $(cat "${vstacklet_base_path}"/config/system/branch)"
	vstacklet::shell::misc::nl
	exit 0
}
