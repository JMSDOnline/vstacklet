#!/usr/bin/env bash
##################################################################################
# <START METADATA>
# @file_name: database.sh
# @version: 4.2.0
# @description: MariaDB from the release's archive (-mariadb), MySQL 8.4 LTS from its signed repository (-mysql) and PostgreSQL 18 from its own repository (-postgre).
#
# @project_name: vstacklet
#
# @path: setup/lib/database.sh
#
# @brief: MariaDB from the release's archive (-mariadb), MySQL 8.4 LTS from its signed repository (-mysql) and PostgreSQL 18 from its own repository (-postgre). Sourced by setup/vstacklet-server-stack.sh through its loader; defines functions only, nothing runs at load time.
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
# @name: vstacklet::db::prepare (5.f)
# @description: With -mariadb or -mysql, after the record and before the package install: writes vStacklet's state file saying whether the mysql account and group were on the server before, since the MariaDB and MySQL packages add them and their removal keeps them, so the rollback removes them only when the install added them.
##################################################################################
vstacklet::db::prepare() {
	[[ -n ${mariadb-}${mysql-} ]] || return 0
	{ install -d -m 0700 /etc/vstacklet/database && printf '%s\n' "mysql_user=$(getent passwd mysql >/dev/null 2>&1 && echo present || echo absent)" "mysql_group=$(getent group mysql >/dev/null 2>&1 && echo present || echo absent)" >/etc/vstacklet/database/state; } || vstacklet::apt::fail "could not write /etc/vstacklet/database/state"
}

##################################################################################
# @name: vstacklet::mariadb::install (29)
# @description: Configure MariaDB from the release's own archive (10.11 on Debian 12 and Ubuntu 24.04, 11.8 on Debian 13 and Ubuntu 26.04).
#
# notes:
# - root signs in through the unix socket (run `mariadb` as root); no root password is set or stored
# - the full-access admin account with a stored password is created only when `-mariadbU` names it, with a generated password or the one in the file `-mariadbPw` names, kept in /root/.my.cnf (0600)
# - each WordPress site gets its own database user (see `-wp`)
# @option: $1 - `-mariadb | --mariadb` (optional) (takes no arguments)
# @option: $2 - `-mariadbP | --mariadb_port` (optional) (takes one argument)
# @option: $3 - `-mariadbU | --mariadb_user` (optional) (takes one argument): create the admin account
# @option: $4 - `-mariadbPw | --mariadb_password` (optional) (takes one argument): a file holding its password (needs `-mariadbU`); the file must be owned by root and readable by root only (mode 600 or 400)
# @arg: $2 - `[port]` (optional) (default: 3306)
# @example: vstacklet -mariadb
# @example: vstacklet -mariadb -mariadbU admin
# @example: vstacklet --mariadb --mariadb_port 3306 --mariadb_user admin --mariadb_password /root/mariadb-admin.pw
# @null
# @return_code: 38 - failed to set the MariaDB server configuration.
# @return_code: 39 - failed to write /root/.my.cnf.
# @return_code: 40 - failed to create the MariaDB admin account.
# @return_code: 41 - failed to grant the MariaDB admin account its privileges.
# @break
##################################################################################
vstacklet::mariadb::install() {
	[[ -n ${mariadb} ]] || return 0
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white "configuring MariaDB ... "
	# @script-note: MariaDB comes from the release's own archive (installed by vstacklet::packages::install); root signs in through the unix socket as the packages set it, so there is nothing for mysql_secure_installation to do
	command -v mariadb >/dev/null 2>&1 || vstacklet::apt::fail "the mariadb client is missing after the install"
	# @script-note: server settings only; no account or password is ever written to /etc/mysql. No datadir: MariaDB keeps its release's own data folder (/var/lib/mysql; on Ubuntu 26.04 /var/lib/mariadb, built into its server and named in no config file, read on the bench 2026-12-04)
	{
		printf '%s\n' "[mysqld]" "port = ${mariadb_port:-3306}" "socket = /run/mysqld/mysqld.sock" "bind-address = 127.0.0.1" "log-error = /var/log/mysql/error.log" "pid-file = /run/mysqld/mysqld.pid" "max_allowed_packet = 16M" "max_heap_table_size = 16M" "max_sp_recursion_depth = 255" "max_sort_length = 1024" "max_join_size = 1000000" "max_length_for_sort_data = 1024" "max_seeks_for_key = 4294967295" "max_write_lock_count = 4294967295" "max_prepared_stmt_count = 16382" "max_delayed_threads = 20"
	} >/etc/mysql/conf.d/vstacklet.cnf || vstacklet::error::display 38
	chmod 0644 /etc/mysql/conf.d/vstacklet.cnf
	vstacklet::log systemctl restart mariadb
	vstacklet::log mariadb-admin --protocol=socket ping
	# @script-note: the rollback deletes MariaDB's data folder only when it is one it lists, so a release that moves the folder again stops the install here, before any database is made
	local dd
	dd="$(vstacklet::db::sql "SELECT @@datadir;" --batch --skip-column-names 2>/dev/null)"
	[[ -n ${dd} ]] || vstacklet::apt::fail "MariaDB did not say where it keeps its data (SELECT @@datadir failed)"
	[[ ${dd%/} == /var/lib/mysql || ${dd%/} == /var/lib/mariadb ]] || vstacklet::apt::fail "MariaDB keeps its data in ${dd}, a folder vstacklet --rollback does not delete; the install stopped before making any database, so after the rollback that folder holds only MariaDB's own system tables: delete it yourself if it was not there before the install"
	if [[ -n ${mariadb_user} ]]; then
		# @script-note: the full-access admin account with a stored password is off by default; -mariadbU turns it on
		declare mariadb_autoPw
		mariadb_autoPw="$(tr -dc 'A-Za-z0-9' </dev/urandom | head -c 24)"
		[[ ${#mariadb_autoPw} -eq 24 ]] || vstacklet::apt::fail "could not generate a password"
		vstacklet::db::sql "CREATE USER '${mariadb_user}'@'localhost' IDENTIFIED BY '${mariadb_password:-${mariadb_autoPw}}';" >>"${vslog}" 2>&1 || vstacklet::error::display 40
		vstacklet::db::sql "GRANT ALL PRIVILEGES ON *.* TO '${mariadb_user}'@'localhost' WITH GRANT OPTION;" >>"${vslog}" 2>&1 || vstacklet::error::display 41
		(umask 077 && printf '%s\n' "[client]" "user=${mariadb_user}" "password=\"${mariadb_password:-${mariadb_autoPw}}\"" >/root/.my.cnf) || vstacklet::error::display 39
		chmod 0600 /root/.my.cnf
		vstacklet::shell::text::green "MariaDB admin account ${mariadb_user} created; its password is in /root/.my.cnf (readable by root only)."
	fi
	vstacklet::shell::text::green "MariaDB configured: root signs in through the socket (run mariadb as root), port ${mariadb_port:-3306} on 127.0.0.1, settings in /etc/mysql/conf.d/vstacklet.cnf, data in ${dd%/}."
}

##################################################################################
# @name: vstacklet::db::sql
# @description: Runs SQL on the local MariaDB or MySQL server through its socket, as root (or the admin account in /root/.my.cnf). The SQL goes in on stdin, never in a command's arguments, since every user on the server can read those (/proc/*/cmdline).
# @arg: $1 - the SQL; any further arguments go to the client (for example --batch --skip-column-names)
##################################################################################
vstacklet::db::sql() {
	local client="mariadb"
	[[ -n ${mysql} ]] && client="mysql"
	printf '%s\n' "$1" | "${client}" --protocol=socket "${@:2}"
}

##################################################################################
# @name: vstacklet::mysql::settings
# @description: Writes MySQL's server settings before its packages are installed, because the server starts during its own install and, by default, listens on every address (3306 and the X Protocol port 33060). Called by vstacklet::packages::install.
# @return_code: 46 - failed to write the MySQL server settings.
##################################################################################
vstacklet::mysql::settings() {
	install -d -m 0755 /etc/mysql /etc/mysql/mysql.conf.d || vstacklet::error::display 46
	# @script-note: server settings only; no account or password is ever written to /etc/mysql. MySQL reads mysql.conf.d after its own mysqld.cnf, so these win.
	printf '%s\n' "# vStacklet: MySQL listens on this server only." "[mysqld]" "port = ${mysql_port:-3306}" "bind-address = 127.0.0.1" "mysqlx-bind-address = 127.0.0.1" >/etc/mysql/mysql.conf.d/vstacklet.cnf || vstacklet::error::display 46
	chmod 0644 /etc/mysql/mysql.conf.d/vstacklet.cnf
}

##################################################################################
# @name: vstacklet::mysql::install (30)
# @description: Configure MySQL 8.4 LTS from MySQL's own signed repository (repo.mysql.com, its key pinned by fingerprint), installed by vstacklet::packages::install with its server settings written first.
#
# notes:
# - MySQL listens on 127.0.0.1 only, the X Protocol (port 33060) too
# - root signs in through the unix socket (run `mysql` as root); MySQL's packages set this when no root password is given, and no root password is set or stored
# - the full-access admin account with a stored password is created only when `-mysqlU` names it, with a generated password or the one in the file `-mysqlPw` names, kept in /root/.my.cnf (0600)
# - each WordPress site gets its own database user (see `-wp`)
# - MySQL and MariaDB cannot be installed together (one socket and port; MySQL's packages conflict with MariaDB's)
# @option: $1 - `-mysql | --mysql` (optional) (takes no arguments)
# @option: $2 - `-mysqlP | --mysql_port` (optional) (takes one argument)
# @option: $3 - `-mysqlU | --mysql_user` (optional) (takes one argument): create the admin account
# @option: $4 - `-mysqlPw | --mysql_password` (optional) (takes one argument): a file holding its password (needs `-mysqlU`); the file must be owned by root and readable by root only (mode 600 or 400)
# @arg: $2 - `[port]` (optional) (default: 3306)
# @example: vstacklet -mysql
# @example: vstacklet -mysql -mysqlU admin
# @example: vstacklet --mysql --mysql_port 3306 --mysql_user admin --mysql_password /root/mysql-admin.pw
# @null
# @return_code: 46 - failed to write the MySQL server settings.
# @return_code: 47 - failed to write /root/.my.cnf.
# @return_code: 48 - failed to create the MySQL admin account.
# @return_code: 49 - failed to grant the MySQL admin account its privileges.
# @break
##################################################################################
vstacklet::mysql::install() {
	[[ -n ${mysql} ]] || return 0
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white "configuring MySQL ... "
	command -v mysql >/dev/null 2>&1 || vstacklet::apt::fail "the mysql client is missing after the install"
	# @script-note: its settings were in place before its first start, so no restart is needed
	vstacklet::log mysqladmin --protocol=socket ping
	if [[ -n ${mysql_user} ]]; then
		# @script-note: the full-access admin account with a stored password is off by default; -mysqlU turns it on
		declare mysql_autoPw
		mysql_autoPw="$(tr -dc 'A-Za-z0-9' </dev/urandom | head -c 24)"
		[[ ${#mysql_autoPw} -eq 24 ]] || vstacklet::apt::fail "could not generate a password"
		vstacklet::db::sql "CREATE USER '${mysql_user}'@'localhost' IDENTIFIED BY '${mysql_password:-${mysql_autoPw}}';" >>"${vslog}" 2>&1 || vstacklet::error::display 48
		vstacklet::db::sql "GRANT ALL PRIVILEGES ON *.* TO '${mysql_user}'@'localhost' WITH GRANT OPTION;" >>"${vslog}" 2>&1 || vstacklet::error::display 49
		(umask 077 && printf '%s\n' "[client]" "user=${mysql_user}" "password=\"${mysql_password:-${mysql_autoPw}}\"" >/root/.my.cnf) || vstacklet::error::display 47
		chmod 0600 /root/.my.cnf
		vstacklet::shell::text::green "MySQL admin account ${mysql_user} created; its password is in /root/.my.cnf (readable by root only)."
	fi
	vstacklet::shell::text::green "MySQL $(mysql --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -n 1) configured: root signs in through the socket (run mysql as root), port ${mysql_port:-3306} on 127.0.0.1, settings in /etc/mysql/mysql.conf.d/vstacklet.cnf."
}

##################################################################################
# @name: vstacklet::postgre::pins
# @description: What -postgre sets up. PostgreSQL 18 comes from PostgreSQL's own repository (its key pinned in the apt module, the 18 line pinned) and its one cluster (18/main) listens on the loopback address only. Its address and port are in a createcluster.d file written before the package creates and starts the cluster, so the first start already listens on this server only.
##################################################################################
vstacklet::postgre::pins() {
	declare -g VSTACKLET_PG_DIR="/etc/vstacklet/postgresql"
	declare -g VSTACKLET_PG_STATE="/etc/vstacklet/postgresql/state"
	declare -g VSTACKLET_PG_CCD="/etc/postgresql-common/createcluster.d"
	declare -g VSTACKLET_PG_CCF="/etc/postgresql-common/createcluster.d/vstacklet.conf"
	declare -g VSTACKLET_PG_CONF="/etc/postgresql/${VSTACKLET_PG_MAJOR-}/main"
	declare -g VSTACKLET_PG_PORT="${postgresql_port:-5432}"
	declare -g VSTACKLET_PG_PASS="/root/.pgpass"
}

##################################################################################
# @name: vstacklet::postgre::gate
# @description: Called by the gate, before any change, with -postgre: refuses a server that has or had a PostgreSQL server or postgresql-common, the postgres account, PostgreSQL's folders, vStacklet's PostgreSQL files, /root/.pgpass (with -postgreU) or a listener on the PostgreSQL port. Then shows the notice the owner reads before the install begins.
##################################################################################
vstacklet::postgre::gate() {
	vstacklet::postgre::pins
	local line p
	# @script-note: any state but not-installed counts, so a PostgreSQL removed with its settings or data left (config-files) is refused too: the rollback's purge would remove them
	line="$(dpkg-query -W -f='${db:Status-Status} ${binary:Package}\n' 2>/dev/null | awk '$1 != "not-installed" && ($2 ~ /^postgresql-[0-9]+(:|$)/ || $2 ~ /^postgresql(-common)?(:|$)/ || $2 ~ /^postgresql-client(-common|-[0-9]+)?(:|$)/) {print $2 " (" $1 ")"}' | tr '\n' ' ')"
	[[ -n ${line} ]] && vstacklet::gate::refuse "PostgreSQL is or was installed on this server: ${line% }; apt-get purge removes a package's settings, and with them any PostgreSQL data in /var/lib/postgresql. -postgre installs PostgreSQL on servers without it."
	# @script-note: the PostgreSQL packages create the system user and group postgres, and their purge keeps them; ones already on the server would be taken for the install's at a rollback
	getent passwd postgres >/dev/null 2>&1 && vstacklet::gate::refuse "a user named postgres already exists; the PostgreSQL packages create it, and -postgre installs on fresh servers only."
	getent group postgres >/dev/null 2>&1 && vstacklet::gate::refuse "a group named postgres already exists; the PostgreSQL packages create it, and -postgre installs on fresh servers only."
	for p in /etc/postgresql /etc/postgresql-common /var/lib/postgresql /var/log/postgresql "${VSTACKLET_PG_DIR}"; do
		[[ -e ${p} || -L ${p} ]] && vstacklet::gate::refuse "${p} already exists; -postgre installs PostgreSQL on servers without it."
	done
	if [[ -n ${postgresql_user-} && (-e ${VSTACKLET_PG_PASS} || -L ${VSTACKLET_PG_PASS}) ]]; then
		vstacklet::gate::refuse "${VSTACKLET_PG_PASS} already exists; -postgreU writes the admin role's password there. Move it aside, or leave -postgreU out."
	fi
	command -v ss >/dev/null 2>&1 || vstacklet::gate::refuse "the ss command (iproute2) is missing, so the PostgreSQL port cannot be checked."
	[[ -n $(ss -Hltn "sport = :${VSTACKLET_PG_PORT}" 2>/dev/null) ]] && vstacklet::gate::refuse "port ${VSTACKLET_PG_PORT}, where -postgre's PostgreSQL listens (on this server only), is already in use."
	vstacklet::gate::notice "-postgre installs PostgreSQL ${VSTACKLET_PG_MAJOR} from PostgreSQL's own repository (apt.postgresql.org; upstream support until 2030-11-14) and PHP's pgsql extension. It listens on this server only (127.0.0.1 and ::1, port ${VSTACKLET_PG_PORT}); postgres, its superuser, signs in through the socket only${postgresql_user:+, and the admin role ${postgresql_user} with its password, over the loopback address or the socket}. WordPress does not use PostgreSQL."
}

##################################################################################
# @name: vstacklet::postgre::fail
# @description: Stops the install with the reason, after stopping PostgreSQL and keeping it from starting at boot.
# @arg: $1 - the reason
##################################################################################
vstacklet::postgre::fail() {
	systemctl stop "postgresql@${VSTACKLET_PG_MAJOR-}-main" >/dev/null 2>&1
	systemctl disable --now postgresql >/dev/null 2>&1
	vstacklet::apt::fail "PostgreSQL: $1"
}

##################################################################################
# @name: vstacklet::postgre::prepare (5.e)
# @description: With -postgre, after the record and before the package install: writes vStacklet's state file and a createcluster.d file holding the loopback addresses and the port, which the package's pg_createcluster copies into the first cluster's postgresql.conf before it starts it, and initdb's options, so the cluster is UTF-8 whatever locale the install runs in (the one apt call runs with LC_ALL=C, which would make it SQL_ASCII).
##################################################################################
vstacklet::postgre::prepare() {
	[[ -n ${postgresql-} ]] || return 0
	vstacklet::postgre::pins
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white "preparing PostgreSQL's settings before its package is installed ... "
	# @script-note: the state file comes first, so the rollback knows what -postgre added even when a later step stops the install
	{ install -d -m 0700 "${VSTACKLET_PG_DIR}" && printf '%s\n' "major=${VSTACKLET_PG_MAJOR}" "port=${VSTACKLET_PG_PORT}" "postgres_user=absent" "postgres_group=absent" "admin=${postgresql_user:-none}" "password=$([[ -n ${postgresql_user-} ]] && { [[ -n ${postgresql_password-} ]] && echo file || echo generated; } || echo none)" >"${VSTACKLET_PG_STATE}"; } || vstacklet::postgre::fail "could not write ${VSTACKLET_PG_STATE}"
	# @script-note: pg_createcluster reads every file in createcluster.d (included by the package's createcluster.conf) and puts its settings into the new cluster's postgresql.conf; seen on Debian 12, Debian 13, Ubuntu 24.04 and Ubuntu 26.04 with PostgreSQL 18
	{ install -d -m 0755 /etc/postgresql-common "${VSTACKLET_PG_CCD}" && printf '%s\n' "# vStacklet: a new cluster is UTF-8, listens on this server only and stores passwords as scram-sha-256; pg_createcluster copies these lines into its postgresql.conf (the port line is taken out once the first cluster exists)" "initdb_options = '--encoding=UTF8 --locale=C.UTF-8'" "listen_addresses = '127.0.0.1,::1'" "port = ${VSTACKLET_PG_PORT}" "password_encryption = scram-sha-256" >"${VSTACKLET_PG_CCF}" && chmod 0644 "${VSTACKLET_PG_CCF}"; } || vstacklet::postgre::fail "could not write ${VSTACKLET_PG_CCF}"
}

##################################################################################
# @name: vstacklet::pg::sql
# @description: Runs SQL on the local PostgreSQL as postgres through its socket (peer). The SQL goes in on stdin, never in a command's arguments, since every user on the server can read those (/proc/*/cmdline). Prints rows unaligned, without headers.
# @arg: $1 - the SQL; $2 - the database (default postgres); $3 - the port (default the -postgre port)
##################################################################################
vstacklet::pg::sql() {
	printf '%s\n' "$1" | (cd / && runuser -u postgres -- psql -X -q -A -t -v ON_ERROR_STOP=1 -p "${3:-${VSTACKLET_PG_PORT:-5432}}" -d "${2:-postgres}")
}

##################################################################################
# @name: vstacklet::postgre::install (31)
# @description: With -postgre: checks that the cluster PostgreSQL's package created (18/main) runs with vStacklet's settings, listens on the loopback address only and takes passwords only from the loopback address, that postgres signs in through the socket, and that PHP has the pgsql extension; with -postgreU, creates the admin role and checks its sign-in over 127.0.0.1. Without -postgre nothing is installed and nothing listens.
#
# notes:
# - postgres, PostgreSQL's superuser, signs in through the unix socket only (peer: run `runuser -u postgres -- psql`); no password is set for it
# - the admin role is created only when `-postgreU` names it, a superuser that signs in with a password over 127.0.0.1 or ::1; its password (generated, or from the file `-postgrePw` names) is kept in /root/.pgpass (root, 600), with its colons escaped as that file needs
# - the password reaches PostgreSQL only through psql's standard input, in a session that keeps the statement out of the server's log
# @option: $1 - `-postgre | --postgresql` (optional) (takes no arguments): PostgreSQL 18 on this server only, off by default
# @option: $2 - `-postgreP | --postgresql_port` (optional) (takes one argument): its port on the loopback address (default 5432)
# @option: $3 - `-postgreU | --postgresql_user` (optional) (takes one argument): create the admin role
# @option: $4 - `-postgrePw | --postgresql_password` (optional) (takes one argument): a file holding its password (needs `-postgreU`); the file must be owned by root and readable by root only (mode 600 or 400)
# @example: vstacklet -nginx -postgre
# @example: vstacklet -nginx -postgre -postgreU pgadmin -postgrePw /root/postgresql-admin.pw -postgreP 5433
# @null
# @break
##################################################################################
vstacklet::postgre::install() {
	[[ -n ${postgresql-} ]] || return 0
	vstacklet::postgre::pins
	local port="${VSTACKLET_PG_PORT}" maj="${VSTACKLET_PG_MAJOR}" i got out pw
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white "checking PostgreSQL ${maj} on this server only (port ${port}) ... "
	got="$(pg_lsclusters -h 2>/dev/null | awk '{print $1, $2, $3}' | tr '\n' ' ')"
	[[ ${got} == "${maj} main ${port} " ]] || vstacklet::postgre::fail "the package did not create the one cluster ${maj}/main on port ${port} (clusters: '${got% }')"
	for i in {1..20}; do
		[[ -n $(ss -Hltn "sport = :${port}" 2>/dev/null) ]] && break
		sleep 0.5
	done
	# @script-note: 127.0.0.1 always; ::1 too where the loopback interface has IPv6 (PostgreSQL starts when it can open at least one of the addresses); any other address stops the install
	got="$(ss -Hltn "sport = :${port}" 2>/dev/null | awk '{print $4}' | sort -u | tr '\n' ' ')"
	[[ " ${got}" == *" 127.0.0.1:${port} "* ]] || vstacklet::postgre::fail "PostgreSQL does not listen on 127.0.0.1 port ${port} (listeners: '${got% }')"
	tr ' ' '\n' <<<"${got}" | grep -v '^$' | grep -qvxF -e "127.0.0.1:${port}" -e "[::1]:${port}" && vstacklet::postgre::fail "PostgreSQL listens on '${got% }', not on the loopback address only"
	out="$(vstacklet::pg::sql "SELECT current_user, current_setting('listen_addresses'), current_setting('password_encryption'), current_setting('server_encoding');" 2>&1)"
	[[ ${out} == "postgres|127.0.0.1,::1|scram-sha-256|UTF8" ]] || vstacklet::postgre::fail "postgres does not sign in through the socket with vStacklet's settings (got '${out}')"
	# @script-note: the package's pg_hba.conf takes passwords over 127.0.0.1 and ::1 only, and peer through the socket; any other host line stops the install
	out="$(awk '$1 ~ /^host/ && $4 != "127.0.0.1/32" && $4 != "::1/128" {print $4}' "${VSTACKLET_PG_CONF}/pg_hba.conf" 2>/dev/null | sort -u | tr '\n' ' ')"
	[[ -z ${out} && -s ${VSTACKLET_PG_CONF}/pg_hba.conf ]] || vstacklet::postgre::fail "pg_hba.conf accepts sign-ins from '${out% }', not from the loopback address only"
	if [[ -n ${php-} ]]; then php -m 2>/dev/null | grep -qx pgsql || vstacklet::postgre::fail "PHP ${php} has no pgsql extension"; fi
	if [[ -n ${postgresql_user-} ]]; then
		if [[ -n ${postgresql_password-} ]]; then
			pw="${postgresql_password}"
		else
			pw="$(LC_ALL=C tr -dc 'A-Za-z0-9' </dev/urandom 2>/dev/null | head -c 32)"
			[[ ${pw} =~ ^[A-Za-z0-9]{32}$ ]] || vstacklet::postgre::fail "could not generate the password"
		fi
		# @script-note: the package's pg_hba.conf lets a server account sign in through the socket as the role of the same name (local all all peer), so the admin role gets its own lines above it: it signs in with its password on the socket too, never by an account's name alone
		# @script-note: the new file is written in vStacklet's own root-only folder and renamed into the cluster's folder (one file system, /etc), so nothing an account acting as postgres plants in its own folder is written or followed
		local hba
		[[ $(stat -c %d -- "${VSTACKLET_PG_DIR}") == "$(stat -c %d -- "${VSTACKLET_PG_CONF}")" ]] || vstacklet::postgre::fail "${VSTACKLET_PG_DIR} and ${VSTACKLET_PG_CONF} are on different file systems, so pg_hba.conf cannot be renamed into place"
		hba="$(mktemp "${VSTACKLET_PG_DIR}/.pg_hba.XXXXXX")" || vstacklet::postgre::fail "could not write pg_hba.conf"
		awk -v u="${postgresql_user}" '!d && $1 == "local" && $2 == "all" && $3 == "all" {printf "local   all             \"%s\"                              scram-sha-256\nlocal   replication     \"%s\"                              scram-sha-256\n", u, u; d = 1} {print}' "${VSTACKLET_PG_CONF}/pg_hba.conf" >"${hba}" || { rm -f "${hba}"; vstacklet::postgre::fail "could not write pg_hba.conf"; }
		{ chown --reference="${VSTACKLET_PG_CONF}/pg_hba.conf" "${hba}" && chmod --reference="${VSTACKLET_PG_CONF}/pg_hba.conf" "${hba}" && mv -f "${hba}" "${VSTACKLET_PG_CONF}/pg_hba.conf"; } || { rm -f "${hba}"; vstacklet::postgre::fail "could not write pg_hba.conf"; }
		[[ $(vstacklet::pg::sql "SELECT pg_reload_conf();" 2>&1) == t ]] || vstacklet::postgre::fail "could not reload PostgreSQL's settings"
		# @script-note: the password's characters (letters, digits and ! # % * + , . : ; = ? @ ^ _ ~ -) hold no quote or backslash, so it is one plain SQL string; the session keeps a failed statement, password and all, out of the server's log
		vstacklet::pg::sql "SET log_min_error_statement = panic; SET log_statement = 'none'; CREATE ROLE \"${postgresql_user}\" LOGIN SUPERUSER PASSWORD '${pw}';" >>"${vslog}" 2>&1 || vstacklet::postgre::fail "could not create the admin role ${postgresql_user}"
		# @script-note: .pgpass reads : as a field separator, so each : in the host and the password is written \: (a password holds no backslash)
		(umask 077 && printf '%s\n' "# vStacklet: the PostgreSQL admin role ${postgresql_user} (psql -h 127.0.0.1 -p ${port} -U ${postgresql_user} -d postgres)" "127.0.0.1:${port}:*:${postgresql_user}:${pw//:/\\:}" "\\:\\:1:${port}:*:${postgresql_user}:${pw//:/\\:}" "localhost:${port}:*:${postgresql_user}:${pw//:/\\:}" >"${VSTACKLET_PG_PASS}") || vstacklet::postgre::fail "could not write ${VSTACKLET_PG_PASS}"
		chmod 0600 "${VSTACKLET_PG_PASS}"
		unset pw postgresql_password
		out="$(printf '%s\n' "SELECT current_user;" | (cd / && HOME=/root PGPASSFILE="${VSTACKLET_PG_PASS}" psql -X -q -A -t -w -h 127.0.0.1 -p "${port}" -U "${postgresql_user}" -d postgres) 2>&1)"
		[[ ${out} == "${postgresql_user}" ]] || vstacklet::postgre::fail "the admin role ${postgresql_user} cannot sign in over 127.0.0.1 with the password in ${VSTACKLET_PG_PASS}"
		# @script-note: and through the socket, where its own pg_hba.conf line asks for the password (the .pgpass localhost line gives it)
		out="$(printf '%s\n' "SELECT current_user;" | (cd / && HOME=/root PGPASSFILE="${VSTACKLET_PG_PASS}" psql -X -q -A -t -w -p "${port}" -U "${postgresql_user}" -d postgres) 2>&1)"
		[[ ${out} == "${postgresql_user}" ]] || vstacklet::postgre::fail "the admin role ${postgresql_user} cannot sign in through the socket with the password in ${VSTACKLET_PG_PASS}"
		vstacklet::shell::text::green "PostgreSQL admin role ${postgresql_user} created; its password is in ${VSTACKLET_PG_PASS} (readable by root only)."
	fi
	# @script-note: the local lines in order: postgres by peer, the admin role by its password (with -postgreU), every other role by peer; read after the reload, from the file PostgreSQL reads
	out="$(awk '$1 == "local" {print $2, $3, $4}' "${VSTACKLET_PG_CONF}/pg_hba.conf" 2>/dev/null | tr '\n' '|')"
	got="all postgres peer|${postgresql_user:+all \"${postgresql_user}\" scram-sha-256|replication \"${postgresql_user}\" scram-sha-256|}all all peer|replication all peer|"
	[[ ${out} == "${got}" ]] || vstacklet::postgre::fail "pg_hba.conf's socket lines are '${out}', not '${got}'"
	[[ $(vstacklet::pg::sql "SELECT count(*) FROM pg_hba_file_rules WHERE error IS NOT NULL;" 2>&1) == 0 ]] || vstacklet::postgre::fail "PostgreSQL reads an error in pg_hba.conf"
	# @script-note: the port stays out of createcluster.d once the cluster exists, so a later pg_createcluster (another cluster, or a major upgrade) picks a free port; the loopback addresses, UTF-8 and scram-sha-256 stay for every later cluster
	sed -i '/^port = /d' "${VSTACKLET_PG_CCF}" || vstacklet::postgre::fail "could not update ${VSTACKLET_PG_CCF}"
	vstacklet::log systemctl enable postgresql
	vstacklet::shell::text::green "PostgreSQL ${maj} runs on this server only (127.0.0.1 and ::1, port ${port}); postgres signs in through the socket (runuser -u postgres -- psql), settings in ${VSTACKLET_PG_CONF}."
}
