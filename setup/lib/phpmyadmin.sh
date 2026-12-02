#!/usr/bin/env bash
# vStacklet installer module: phpmyadmin. Sourced by setup/vstacklet-server-stack.sh through its loader; defines functions only, nothing runs at load time.
# shellcheck shell=bash disable=1091,2034,2068,2119,2154,2249,2312,2317

##################################################################################
# @name: vstacklet::phpmyadmin::pins
# @description: The phpMyAdmin release vStacklet installs and where it goes. The release is pinned: its version, the SHA-256 phpMyAdmin publishes for its all-languages tar.gz, and the fingerprint of the key that signs it. A later vStacklet release raises the pin.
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
# @name: vstacklet::phpmyadmin::fail
# @description: Stops the install with the reason, after removing the download folder.
# @arg: $1 - the reason
##################################################################################
vstacklet::phpmyadmin::fail() {
	[[ -n ${vs_pma_work-} && -d ${vs_pma_work} ]] && rm -rf -- "${vs_pma_work}"
	vstacklet::apt::fail "phpMyAdmin: $1"
}

##################################################################################
# @name: vstacklet::phpmyadmin::install (33)
# @description: Installs phpMyAdmin from its upstream release, reachable from this server only, for a database administrator to reach through an SSH tunnel.
#
# notes:
# - needs -nginx and a database server (-mariadb or -mysql); refused before any change without them, or when port 8306, /opt/phpmyadmin, /var/lib/phpmyadmin or a phpmyadmin user is already on the server
# - the release: phpMyAdmin 5.2.3 (all languages) from files.phpmyadmin.net, never the distro package (it depends on unversioned php packages that would pull in another PHP); the download must match the SHA-256 vStacklet pins, and its signature must be good and made by the key vStacklet pins (release manager Isaac Bennetch, 3D06 A59E CE73 0EB7 1B51 1C17 CE75 2F17 8259 BD92) with phpMyAdmin's own keyring; otherwise nothing from it is used
# - the code goes to /opt/phpmyadmin, outside every web root, owned by root and read-only to PHP; the setup and examples folders are left out
# - PHP runs it in its own PHP-FPM pool as its own system user (phpmyadmin), with its sessions, temp files and PHP error log in /var/lib/phpmyadmin (mode 700), errors never shown in the page, and PHP kept to those two folders
# - Nginx serves it on 127.0.0.1:8306 only, so it answers on the server itself and never on a public address; the firewall stays as it is. From your computer: `ssh -L 8306:127.0.0.1:8306 you@your-server` (add `-p` with your SSH port), then open http://localhost:8306/
# - cookie login, with no database user or password stored in its configuration (/opt/phpmyadmin/config.inc.php, root and the pool only); a random 32-byte cookie secret; root signs in to the database by socket only, so it cannot sign in through phpMyAdmin: sign in with the admin account from -mariadbU or -mysqlU (its password is in /root/.my.cnf), the WordPress site's database user, or an account you create
# - vstacklet --rollback removes /opt/phpmyadmin, /var/lib/phpmyadmin, the pool, the Nginx server block and the phpmyadmin user
# @option: $1 - `-pma | --phpmyadmin` (optional) (takes no arguments)
# @example: vstacklet -nginx -mariadb -pma
# @example: vstacklet -nginx -mysql -mysqlU dbadmin -pma -wp
# @null
# @break
##################################################################################
vstacklet::phpmyadmin::install() {
	[[ -n ${phpmyadmin} ]] || return 0
	vstacklet::phpmyadmin::pins
	local f u got fpr sock secret pool site who="" tmp
	local v="${VSTACKLET_PMA_VERSION}" dir="${VSTACKLET_PMA_DIR}" data="${VSTACKLET_PMA_DATA}" port="${VSTACKLET_PMA_PORT}" pu="${VSTACKLET_PMA_USER}"
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white "installing phpMyAdmin ${v} ... "
	declare -g vs_pma_work=""
	vs_pma_work="$(mktemp -d /root/.vstacklet-pma.XXXXXX)" || vstacklet::phpmyadmin::fail "no private folder for the download"
	chmod 700 "${vs_pma_work}"
	f="phpMyAdmin-${v}-all-languages.tar.gz" u="https://files.phpmyadmin.net/phpMyAdmin/${v}"
	# @script-note: the archive, its signature and phpMyAdmin's keyring, each over HTTPS from phpMyAdmin's own download host
	for got in "${f}" "${f}.asc"; do
		curl -fsS --proto '=https' --tlsv1.2 --max-time 300 -o "${vs_pma_work}/${got}" "${u}/${got}" 2>>"${vslog}" || vstacklet::phpmyadmin::fail "could not download ${u}/${got}"
	done
	curl -fsS --proto '=https' --tlsv1.2 --max-time 120 -o "${vs_pma_work}/phpmyadmin.keyring" "https://files.phpmyadmin.net/phpmyadmin.keyring" 2>>"${vslog}" || vstacklet::phpmyadmin::fail "could not download phpMyAdmin's keyring"
	got="$(sha256sum "${vs_pma_work}/${f}" | cut -d' ' -f1)"
	[[ ${got} == "${VSTACKLET_PMA_SHA256}" ]] || vstacklet::phpmyadmin::fail "the download does not match the SHA-256 vStacklet pins for phpMyAdmin ${v}; nothing from it was used"
	install -d -m 0700 "${vs_pma_work}/gnupg" || vstacklet::phpmyadmin::fail "no private folder for the signature check"
	gpg --homedir "${vs_pma_work}/gnupg" --batch --quiet --no-autostart --import "${vs_pma_work}/phpmyadmin.keyring" >/dev/null 2>&1 || vstacklet::phpmyadmin::fail "phpMyAdmin's keyring could not be read"
	gpg --homedir "${vs_pma_work}/gnupg" --batch --no-autostart --status-fd 1 --verify "${vs_pma_work}/${f}.asc" "${vs_pma_work}/${f}" >"${vs_pma_work}/verify" 2>>"${vslog}"
	gpgconf --homedir "${vs_pma_work}/gnupg" --kill all >/dev/null 2>&1
	# @script-note: VALIDSIG's last field is the fingerprint of the signing key's primary key; a good signature by any other key is refused
	fpr="$(awk '$2 == "VALIDSIG" {print $NF; exit}' "${vs_pma_work}/verify")"
	[[ ${fpr} == "${VSTACKLET_PMA_KEY}" ]] || vstacklet::phpmyadmin::fail "the signature of phpMyAdmin ${v} was not made by the key vStacklet pins (${VSTACKLET_PMA_KEY}); nothing from it was used"
	{ mkdir -m 0700 "${vs_pma_work}/src" && tar -xzf "${vs_pma_work}/${f}" -C "${vs_pma_work}/src" --strip-components=1 --no-same-owner --no-same-permissions 2>>"${vslog}"; } || vstacklet::phpmyadmin::fail "the download could not be unpacked"
	[[ -z $(find "${vs_pma_work}/src" ! -type f ! -type d -print -quit) ]] || vstacklet::phpmyadmin::fail "the download holds an entry that is not a file or folder"
	[[ -f ${vs_pma_work}/src/index.php && -f ${vs_pma_work}/src/vendor/autoload.php ]] || vstacklet::phpmyadmin::fail "the download is not a complete phpMyAdmin release"
	# @script-note: phpMyAdmin's documentation says to remove the setup folder after the first setup; vStacklet writes the configuration itself, so setup and the example scripts never reach the server
	rm -rf -- "${vs_pma_work}/src/setup" "${vs_pma_work}/src/examples" "${vs_pma_work}/src/test"
	# @script-note: the state file comes first, so the rollback knows the user is vStacklet's even when a later step stops the install
	{ mkdir -p "${VSTACKLET_PMA_STATE%/*}" && printf '%s\n' "version=${v}" "port=${port}" "user=created" >"${VSTACKLET_PMA_STATE}"; } || vstacklet::phpmyadmin::fail "could not write ${VSTACKLET_PMA_STATE}"
	useradd --system --user-group --home-dir /nonexistent --no-create-home --shell /usr/sbin/nologin "${pu}" >>"${vslog}" 2>&1 || vstacklet::phpmyadmin::fail "could not create the system user ${pu}"
	mv "${vs_pma_work}/src" "${dir}" || vstacklet::phpmyadmin::fail "could not move the release to ${dir}"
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
		"\$cfg['VersionCheck'] = false;" \
		"\$cfg['SendErrorReports'] = 'never';" \
		"\$cfg['PmaNoRelation_DisableWarning'] = true;" \
		"\$cfg['ShowPhpInfo'] = false;" >"${tmp}" || vstacklet::phpmyadmin::fail "could not write the configuration"
	{ chown "root:${pu}" "${tmp}" && chmod 0640 "${tmp}" && mv -f "${tmp}" "${dir}/config.inc.php"; } || vstacklet::phpmyadmin::fail "could not install the configuration"
	unset secret
	pool="/etc/php/${php}/fpm/pool.d/phpmyadmin.conf"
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
		"php_admin_value[upload_tmp_dir] = ${data}/tmp" \
		"php_admin_value[sys_temp_dir] = ${data}/tmp" \
		"php_admin_flag[display_errors] = off" \
		"php_admin_flag[display_startup_errors] = off" \
		"php_admin_flag[log_errors] = on" \
		"php_admin_value[error_log] = ${data}/php-error.log" \
		"php_admin_value[error_reporting] = E_ALL & ~E_DEPRECATED" >"${pool}" || vstacklet::phpmyadmin::fail "could not write ${pool}"
	chmod 0644 "${pool}"
	site="/etc/nginx/sites-available/phpmyadmin.conf"
	printf '%s\n' "# vStacklet: phpMyAdmin on this server only (127.0.0.1:${port}). From your computer: ssh -L ${port}:127.0.0.1:${port} you@your-server, then open http://localhost:${port}/" \
		"server {" \
		"	listen 127.0.0.1:${port};" \
		"	server_name _;" \
		"	root ${dir};" \
		"	index index.php;" \
		"	access_log /var/log/vstacklet/phpmyadmin.access.log;" \
		"	error_log /var/log/vstacklet/phpmyadmin.error.log;" \
		"	client_max_body_size 92m;" \
		"	location ~ /\\. { deny all; }" \
		"	location ~ ^/(libraries|templates|vendor|sql|locale|po|scripts|bin|setup|examples|test|doc/sphinx)(/|\$) { deny all; }" \
		"	location ~ ^/(config\\.inc\\.php|config\\.sample\\.inc\\.php|composer\\.json|composer\\.lock|package\\.json|yarn\\.lock|babel\\.config\\.json|ChangeLog|LICENSE|README|CONTRIBUTING\\.md|RELEASE-DATE-.*)\$ { deny all; }" \
		"	location ~ ^/[A-Za-z0-9_-]+\\.php\$ {" \
		"		try_files \$uri =404;" \
		"		include fcgi.conf;" \
		"		fastcgi_pass unix:/run/php/php${php}-fpm-phpmyadmin.sock;" \
		"		fastcgi_param SCRIPT_FILENAME \$document_root\$fastcgi_script_name;" \
		"		fastcgi_read_timeout 300;" \
		"	}" \
		"	location ~ \\.php\$ { return 404; }" \
		"	location / { try_files \$uri \$uri/ =404; }" \
		"}" >"${site}" || vstacklet::phpmyadmin::fail "could not write ${site}"
	chmod 0644 "${site}"
	ln -sf "${site}" /etc/nginx/sites-enabled/phpmyadmin.conf || vstacklet::phpmyadmin::fail "could not enable ${site}"
	rm -rf -- "${vs_pma_work}"
	vstacklet::log nginx -t
	vstacklet::log systemctl restart "php${php}-fpm"
	vstacklet::log systemctl reload nginx
	# @script-note: the sign-in page answers on the loopback address
	tmp="$(curl -sS --max-time 30 "http://127.0.0.1:${port}/" 2>>"${vslog}")"
	[[ ${tmp} == *'name="pma_username"'* ]] || vstacklet::phpmyadmin::fail "the sign-in page did not answer on 127.0.0.1:${port} (see /var/log/vstacklet/phpmyadmin.error.log and ${data}/php-error.log)"
	[[ -n ${mariadb_user} ]] && who="the admin account ${mariadb_user} (its password is in /root/.my.cnf)"
	[[ -n ${mysql_user} ]] && who="the admin account ${mysql_user} (its password is in /root/.my.cnf)"
	[[ -n ${wordpress} ]] && who="${who:+${who}, or }the WordPress site's database user (in its wp-config.php)"
	vstacklet::shell::text::green "phpMyAdmin ${v} installed, answering on this server only (127.0.0.1:${port}). To use it from your computer:"
	vstacklet::shell::text::white "  ssh -L ${port}:127.0.0.1:${port}${ssh_port:+ -p ${ssh_port}} you@your-server"
	vstacklet::shell::text::white "  then open http://localhost:${port}/ while that session is open."
	vstacklet::shell::text::white "Sign in with ${who:-a database account that has a password}; root signs in through the socket only, so it cannot sign in here. To create an account, run mariadb or mysql as root."
}
