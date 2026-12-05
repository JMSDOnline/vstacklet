#!/usr/bin/env bash
##################################################################################
# <START METADATA>
# @file_name: phpmyadmin.sh
# @version: 4.2.0
# @description: phpMyAdmin from its checked release, on the server itself only (-pma).
#
# @project_name: vstacklet
#
# @path: setup/lib/phpmyadmin.sh
#
# @brief: phpMyAdmin from its checked release, on the server itself only (-pma). Sourced by setup/vstacklet-server-stack.sh through its loader; defines functions only, nothing runs at load time.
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
# @name: vstacklet::phpmyadmin::pins
# @description: The phpMyAdmin release vStacklet installs and where it goes. The release is pinned: its version, the SHA-256 phpMyAdmin publishes for its all-languages tar.gz, and the fingerprint of the key that signs it. vStacklet does not update phpMyAdmin after the install; a later vStacklet release pins a newer one for new installs.
##################################################################################
vstacklet::phpmyadmin::pins() {
	# @script-note: phpMyAdmin 5.2.3, released 2025-10-08, the newest on 2026-12-02; the SHA-256 is the one files.phpmyadmin.net publishes beside the archive (read, and computed on a lab download, on 2026-12-02); the key is Isaac Bennetch's, phpMyAdmin's release manager since January 2016, with the fingerprint phpMyAdmin's documentation lists
	declare -g VSTACKLET_PMA_VERSION="5.2.3"
	declare -g VSTACKLET_PMA_SHA256="12ba1c425fa4071abbd4e7668c9ebdeac0b0755a467a6d6d5026122bb47c102b"
	declare -g VSTACKLET_PMA_KEY="3D06A59ECE730EB71B511C17CE752F178259BD92"
	# @script-note: the code (root's, read-only to the pool), its sessions, temp files and PHP error log (the pool user's), the loopback port, the pool user, and what the install did (read by the rollback)
	declare -g VSTACKLET_PMA_DIR="/opt/phpmyadmin"
	declare -g VSTACKLET_PMA_DATA="/var/lib/phpmyadmin"
	declare -g VSTACKLET_PMA_PORT="8306"
	declare -g VSTACKLET_PMA_USER="phpmyadmin"
	declare -g VSTACKLET_PMA_STATE="/etc/vstacklet/phpmyadmin"
}

##################################################################################
# @name: vstacklet::phpmyadmin::fetch
# @description: Called by the gate, before any change: downloads the pinned phpMyAdmin release, its signature and phpMyAdmin's keyring into a folder inside the gate's private folder (removed on exit), and refuses the install unless the archive matches the pinned SHA-256 and carries a good signature by the pinned key (an expired key still counts, as old releases stay signed; a revoked one does not). The install unpacks it later from there.
##################################################################################
vstacklet::phpmyadmin::fetch() {
	vstacklet::phpmyadmin::pins
	local v="${VSTACKLET_PMA_VERSION}" d f u got fpr kid
	[[ -n ${vs_apt_tmp-} && -d ${vs_apt_tmp} ]] || vstacklet::gate::refuse "phpMyAdmin: the gate's private folder is missing."
	d="${vs_apt_tmp}/phpmyadmin"
	install -d -m 0700 "${d}" "${d}/gnupg" || vstacklet::gate::refuse "phpMyAdmin: could not prepare a private folder for the download."
	f="phpMyAdmin-${v}-all-languages.tar.gz" u="https://files.phpmyadmin.net/phpMyAdmin/${v}"
	curl -fsS --proto '=https' --tlsv1.2 --max-time 300 -o "${d}/${f}" "${u}/${f}" 2>"${d}/curl.err" || vstacklet::gate::refuse "phpMyAdmin ${v} could not be downloaded from ${u}/${f} ($(head -n 1 "${d}/curl.err"))."
	curl -fsS --proto '=https' --tlsv1.2 --max-time 120 -o "${d}/${f}.asc" "${u}/${f}.asc" 2>"${d}/curl.err" || vstacklet::gate::refuse "the signature of phpMyAdmin ${v} could not be downloaded from ${u}/${f}.asc ($(head -n 1 "${d}/curl.err"))."
	curl -fsS --proto '=https' --tlsv1.2 --max-time 120 -o "${d}/phpmyadmin.keyring" "https://files.phpmyadmin.net/phpmyadmin.keyring" 2>"${d}/curl.err" || vstacklet::gate::refuse "phpMyAdmin's keyring could not be downloaded from files.phpmyadmin.net ($(head -n 1 "${d}/curl.err"))."
	got="$(sha256sum "${d}/${f}" | cut -d' ' -f1)"
	[[ ${got} == "${VSTACKLET_PMA_SHA256}" ]] || vstacklet::gate::refuse "the phpMyAdmin ${v} download does not match the SHA-256 vStacklet pins; nothing from it was used."
	gpg --homedir "${d}/gnupg" --batch --quiet --no-autostart --import "${d}/phpmyadmin.keyring" >/dev/null 2>&1 || vstacklet::gate::refuse "phpMyAdmin's keyring could not be read."
	gpg --homedir "${d}/gnupg" --batch --no-autostart --status-fd 1 --verify "${d}/${f}.asc" "${d}/${f}" >"${d}/verify" 2>/dev/null
	gpgconf --homedir "${d}/gnupg" --kill all >/dev/null 2>&1
	# @script-note: a good signature (GOODSIG, or EXPKEYSIG for a key that has since expired) by the pinned key, and no bad, revoked or failed one; VALIDSIG's third field is the fingerprint of the key that signed (the primary or a subkey), whose last 16 characters GOODSIG names, and its last field the primary fingerprint, which must be the pin
	kid="$(awk '$2 == "VALIDSIG" {print substr($3, length($3) - 15); exit}' "${d}/verify")"
	fpr="$(awk '$2 == "VALIDSIG" {print $NF; exit}' "${d}/verify")"
	if [[ ${fpr} != "${VSTACKLET_PMA_KEY}" || -z ${kid} ]] || ! awk -v k="${kid}" '($2 == "GOODSIG" || $2 == "EXPKEYSIG") && $3 == k {f = 1} END {exit !f}' "${d}/verify" || awk '$2 ~ /^(BADSIG|ERRSIG|REVKEYSIG|KEYREVOKED)$/ {f = 1} END {exit !f}' "${d}/verify"; then
		vstacklet::gate::refuse "the signature of phpMyAdmin ${v} is not a good signature by the key vStacklet pins (${VSTACKLET_PMA_KEY}; gpg said: $(awk '{print $2}' "${d}/verify" | grep -E '^(GOODSIG|EXPKEYSIG|BADSIG|ERRSIG|REVKEYSIG|KEYREVOKED|NO_PUBKEY|VALIDSIG)$' | sort -u | tr '\n' ' ')); nothing from it was used."
	fi
	declare -g vs_pma_archive="${d}/${f}"
}

##################################################################################
# @name: vstacklet::phpmyadmin::fail
# @description: Stops the install with the reason.
# @arg: $1 - the reason
##################################################################################
vstacklet::phpmyadmin::fail() {
	vstacklet::apt::fail "phpMyAdmin: $1"
}

##################################################################################
# @name: vstacklet::phpmyadmin::install (33)
# @description: Installs phpMyAdmin from its upstream release, reachable from this server only, for a database administrator to reach through an SSH tunnel.
#
# notes:
# - needs -nginx and a database server (-mariadb or -mysql); refused before any change without them, or when port 8306, /opt/phpmyadmin, /var/lib/phpmyadmin, phpMyAdmin's PHP pool file or a phpmyadmin user or group is already on the server
# - the release: phpMyAdmin 5.2.3 (all languages) from files.phpmyadmin.net, never the distro package (it depends on unversioned php packages that would pull in another PHP); before any change, the download must match the SHA-256 vStacklet pins and carry a good signature by the key vStacklet pins (release manager Isaac Bennetch, 3D06 A59E CE73 0EB7 1B51 1C17 CE75 2F17 8259 BD92), checked with phpMyAdmin's own keyring; otherwise the install is refused
# - vStacklet does not update phpMyAdmin after the install; phpMyAdmin's own version check offers only releases phpMyAdmin lists for the server's PHP (5.2.3 is listed for PHP below 8.4, so on 8.4 and 8.5 the check stays quiet; vStacklet's lab tests run it on 8.3, 8.4 and 8.5); the README points to phpMyAdmin's news and security pages
# - the code goes to /opt/phpmyadmin, outside every web root, owned by root and read-only to PHP; the setup and examples folders are left out
# - PHP runs it in its own PHP-FPM pool as its own system user (phpmyadmin), with its sessions, temp files and PHP error log in /var/lib/phpmyadmin (mode 700), errors never shown in the page, old sessions cleared, and PHP kept to those two folders
# - Nginx serves it on 127.0.0.1:8306 only, for the names localhost and 127.0.0.1 only, so it answers on the server itself and never on a public address; the firewall stays as it is. From your computer: `ssh -L 8306:127.0.0.1:8306 you@your-server` (add `-p` with your SSH port), then open http://localhost:8306/
# - cookie login, with no database user or password stored in its configuration (/opt/phpmyadmin/config.inc.php, root and the pool only); a random 32-byte cookie secret; root signs in to the database by socket only, so it cannot sign in through phpMyAdmin: sign in with the admin account from -mariadbU or -mysqlU (its password is in /root/.my.cnf), the WordPress site's database user, or an account you create at the mariadb or mysql prompt
# - vstacklet --rollback removes /opt/phpmyadmin, /var/lib/phpmyadmin, the pool, the Nginx server block and the phpmyadmin user and group
# @option: $1 - `-pma | --phpmyadmin` (optional) (takes no arguments)
# @example: vstacklet -nginx -mariadb -mariadbU dbadmin -pma
# @example: vstacklet -nginx -mysql -mysqlU dbadmin -pma -wp
# @null
# @break
##################################################################################
vstacklet::phpmyadmin::install() {
	[[ -n ${phpmyadmin} ]] || return 0
	vstacklet::phpmyadmin::pins
	local src sock secret pool site who="" tmp uid n
	local v="${VSTACKLET_PMA_VERSION}" dir="${VSTACKLET_PMA_DIR}" data="${VSTACKLET_PMA_DATA}" port="${VSTACKLET_PMA_PORT}" pu="${VSTACKLET_PMA_USER}"
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white "installing phpMyAdmin ${v} (checked before the install began) ... "
	[[ -n ${vs_pma_archive-} && -f ${vs_pma_archive} ]] || vstacklet::phpmyadmin::fail "the checked download is missing"
	[[ $(sha256sum "${vs_pma_archive}" | cut -d' ' -f1) == "${VSTACKLET_PMA_SHA256}" ]] || vstacklet::phpmyadmin::fail "the checked download changed since the gate"
	src="${vs_pma_archive%/*}/src"
	{ mkdir -m 0700 "${src}" && tar -xzf "${vs_pma_archive}" -C "${src}" --strip-components=1 --no-same-owner --no-same-permissions 2>>"${vslog}"; } || vstacklet::phpmyadmin::fail "the download could not be unpacked"
	[[ -z $(find "${src}" ! -type f ! -type d -print -quit) ]] || vstacklet::phpmyadmin::fail "the download holds an entry that is not a file or folder"
	[[ -f ${src}/index.php && -f ${src}/vendor/autoload.php ]] || vstacklet::phpmyadmin::fail "the download is not a complete phpMyAdmin release"
	# @script-note: phpMyAdmin's documentation says to remove the setup folder after the first setup; vStacklet writes the configuration itself, so setup and the example scripts never reach the server
	rm -rf -- "${src}/setup" "${src}/examples" "${src}/test"
	pool="/etc/php/${php}/fpm/pool.d/phpmyadmin.conf"
	site="/etc/nginx/sites-available/phpmyadmin.conf"
	# @script-note: the state file comes first, so the rollback knows the user, the pool and the server block are vStacklet's even when a later step stops the install
	{ mkdir -p "${VSTACKLET_PMA_STATE%/*}" && printf '%s\n' "version=${v}" "port=${port}" "pool=${pool}" "site=${site}" "user=created" >"${VSTACKLET_PMA_STATE}"; } || vstacklet::phpmyadmin::fail "could not write ${VSTACKLET_PMA_STATE}"
	useradd --system --user-group --home-dir /nonexistent --no-create-home --shell /usr/sbin/nologin "${pu}" >>"${vslog}" 2>&1 || vstacklet::phpmyadmin::fail "could not create the system user ${pu}"
	{ uid="$(id -u "${pu}")" && printf 'uid=%s\n' "${uid}" >>"${VSTACKLET_PMA_STATE}"; } || vstacklet::phpmyadmin::fail "could not record the user ${pu}"
	mv "${src}" "${dir}" || vstacklet::phpmyadmin::fail "could not move the release to ${dir}"
	{ chown -R root:root "${dir}" && find "${dir}" -type d -exec chmod 0755 {} + && find "${dir}" -type f -exec chmod 0644 {} +; } || vstacklet::phpmyadmin::fail "could not set the owner and modes of ${dir}"
	install -d -m 0700 -o "${pu}" -g "${pu}" "${data}" "${data}/tmp" "${data}/sessions" || vstacklet::phpmyadmin::fail "could not create ${data}"
	# @script-note: the socket the database server reports, so phpMyAdmin reaches it the same way on MariaDB and MySQL
	sock="$(vstacklet::db::sql "SELECT @@socket;" --batch --skip-column-names 2>>"${vslog}")"
	[[ ${sock} =~ ^/[A-Za-z0-9/._-]+$ && -S ${sock} ]] || vstacklet::phpmyadmin::fail "could not read the database server's socket"
	secret="$(od -An -tx1 -N32 /dev/urandom | tr -d ' \n')"
	[[ ${secret} =~ ^[0-9a-f]{64}$ ]] || vstacklet::phpmyadmin::fail "could not generate the cookie secret"
	tmp="$(umask 077 && mktemp "${dir}/.config.XXXXXX")" || vstacklet::phpmyadmin::fail "could not write the configuration"
	printf '%s\n' "<?php" \
		"// vStacklet: phpMyAdmin ${v}, served on 127.0.0.1:${port} only; reach it through an SSH tunnel. Cookie login: no database user or password is stored here." \
		"declare(strict_types=1);" \
		"\$cfg['blowfish_secret'] = hex2bin('${secret}');" \
		"\$i = 1;" \
		"\$cfg['Servers'][\$i]['auth_type'] = 'cookie';" \
		"\$cfg['Servers'][\$i]['host'] = 'localhost';" \
		"\$cfg['Servers'][\$i]['socket'] = '${sock}';" \
		"\$cfg['Servers'][\$i]['AllowNoPassword'] = false;" \
		"\$cfg['Servers'][\$i]['AllowRoot'] = false;" \
		"\$cfg['TempDir'] = '${data}/tmp';" \
		"\$cfg['UploadDir'] = '';" \
		"\$cfg['SaveDir'] = '';" \
		"\$cfg['SendErrorReports'] = 'never';" \
		"\$cfg['PmaNoRelation_DisableWarning'] = true;" \
		"\$cfg['ShowPhpInfo'] = false;" >"${tmp}" || vstacklet::phpmyadmin::fail "could not write the configuration"
	{ chown "root:${pu}" "${tmp}" && chmod 0640 "${tmp}" && mv -f "${tmp}" "${dir}/config.inc.php"; } || vstacklet::phpmyadmin::fail "could not install the configuration"
	unset secret
	# @script-note: phpMyAdmin sets its own session cookie (Secure only over HTTPS, HttpOnly, SameSite Strict), so the pool leaves those settings to it; sessions are cleared after phpMyAdmin's login lifetime, since Debian's php.ini leaves session cleanup to a timer that reads php.ini's folder only
	printf '%s\n' "; vStacklet: phpMyAdmin's own pool, as its own user; errors go to its log, never to the page" \
		"[phpmyadmin]" \
		"user = ${pu}" \
		"group = ${pu}" \
		"listen = /run/php/php${php}-fpm-phpmyadmin.sock" \
		"listen.owner = www-data" \
		"listen.group = www-data" \
		"listen.mode = 0660" \
		"pm = ondemand" \
		"pm.max_children = 4" \
		"pm.process_idle_timeout = 60s" \
		"pm.max_requests = 500" \
		"security.limit_extensions = .php" \
		"php_admin_value[open_basedir] = ${dir}/:${data}/" \
		"php_admin_value[session.save_path] = ${data}/sessions" \
		"php_admin_value[session.gc_probability] = 1" \
		"php_admin_value[session.gc_divisor] = 100" \
		"php_admin_value[session.gc_maxlifetime] = 1440" \
		"php_admin_value[upload_tmp_dir] = ${data}/tmp" \
		"php_admin_value[sys_temp_dir] = ${data}/tmp" \
		"php_admin_flag[display_errors] = off" \
		"php_admin_flag[display_startup_errors] = off" \
		"php_admin_flag[log_errors] = on" \
		"php_admin_value[error_log] = ${data}/php-error.log" \
		"php_admin_value[error_reporting] = E_ALL & ~E_DEPRECATED" >"${pool}" || vstacklet::phpmyadmin::fail "could not write ${pool}"
	chmod 0644 "${pool}"
	# @script-note: only the loopback names are answered (a page that points its own name at 127.0.0.1 while the tunnel is open gets 421); no access log, since phpMyAdmin's links carry database and table names and SQL text; fcgi.conf sets SCRIPT_FILENAME
	printf '%s\n' "# vStacklet: phpMyAdmin on this server only (127.0.0.1:${port}). From your computer: ssh -L ${port}:127.0.0.1:${port} you@your-server, then open http://localhost:${port}/" \
		"server {" \
		"	listen 127.0.0.1:${port};" \
		"	server_name localhost 127.0.0.1;" \
		"	if (\$host !~* ^(localhost|127\\.0\\.0\\.1)\$) { return 421; }" \
		"	root ${dir};" \
		"	index index.php;" \
		"	access_log off;" \
		"	error_log /var/log/vstacklet/phpmyadmin.error.log;" \
		"	client_max_body_size 92m;" \
		"	location ~ /\\. { deny all; }" \
		"	location ~ ^/(libraries|templates|vendor|sql|locale|po|scripts|bin|setup|examples|test|doc/sphinx)(/|\$) { deny all; }" \
		"	location ~ ^/(config\\.inc\\.php|config\\.sample\\.inc\\.php|show_config_errors\\.php|composer\\.json|composer\\.lock|package\\.json|yarn\\.lock|babel\\.config\\.json|ChangeLog|LICENSE|README|CONTRIBUTING\\.md|RELEASE-DATE-.*)\$ { deny all; }" \
		"	location ~ ^/[A-Za-z0-9_-]+\\.php\$ {" \
		"		try_files \$uri =404;" \
		"		include fcgi.conf;" \
		"		fastcgi_pass unix:/run/php/php${php}-fpm-phpmyadmin.sock;" \
		"		fastcgi_read_timeout 300;" \
		"	}" \
		"	location ~ \\.php\$ { return 404; }" \
		"	location / { try_files \$uri \$uri/ =404; }" \
		"}" >"${site}" || vstacklet::phpmyadmin::fail "could not write ${site}"
	chmod 0644 "${site}"
	ln -sf "${site}" /etc/nginx/sites-enabled/phpmyadmin.conf || vstacklet::phpmyadmin::fail "could not enable ${site}"
	vstacklet::log nginx -t
	vstacklet::log systemctl restart "php${php}-fpm"
	vstacklet::log systemctl reload nginx
	# @script-note: the sign-in page answers on the loopback address (a few tries while Nginx takes the reload; never through a proxy the environment names)
	for n in 1 2 3 4 5 6 7 8 9 10; do
		tmp="$(curl -sS --noproxy '*' --max-time 30 "http://127.0.0.1:${port}/" 2>/dev/null)"
		[[ ${tmp} == *'name="pma_username"'* ]] && break
		sleep 1
	done
	[[ ${tmp} == *'name="pma_username"'* ]] || vstacklet::phpmyadmin::fail "the sign-in page did not answer on 127.0.0.1:${port} (see /var/log/vstacklet/phpmyadmin.error.log and ${data}/php-error.log)"
	[[ -n ${mariadb_user} ]] && who="the admin account ${mariadb_user} (its password is in /root/.my.cnf, between the quotes)"
	[[ -n ${mysql_user} ]] && who="the admin account ${mysql_user} (its password is in /root/.my.cnf, between the quotes)"
	[[ -n ${wordpress} ]] && who="${who:+${who}, or }the WordPress site's database user (in its wp-config.php)"
	vstacklet::shell::text::green "phpMyAdmin ${v} installed, answering on this server only (127.0.0.1:${port}). To use it from your computer:"
	vstacklet::shell::text::white "  ssh -L ${port}:127.0.0.1:${port}${ssh_port:+ -p ${ssh_port}} you@your-server"
	vstacklet::shell::text::white "  then open http://localhost:${port}/ while that session is open."
	if [[ -n ${who} ]]; then
		vstacklet::shell::text::white "Sign in with ${who}; root signs in through the socket only, so it cannot sign in here."
	else
		vstacklet::shell::text::yellow "No database account can sign in yet: root signs in through the socket only. To make one, run mariadb (or mysql) as root and type, with your own name and password:"
		vstacklet::shell::text::white "  CREATE USER 'name'@'localhost' IDENTIFIED BY 'password'; GRANT ALL PRIVILEGES ON *.* TO 'name'@'localhost';"
	fi
}
