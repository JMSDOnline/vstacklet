#!/usr/bin/env bash
# vStacklet installer module: database. Sourced by setup/vstacklet-server-stack.sh through its loader; defines functions only, nothing runs at load time.
# shellcheck shell=bash disable=1091,2034,2068,2119,2154,2249,2312,2317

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
	# @script-note: server settings only; no account or password is ever written to /etc/mysql
	{
		printf '%s\n' "[mysqld]" "port = ${mariadb_port:-3306}" "socket = /run/mysqld/mysqld.sock" "bind-address = 127.0.0.1" "datadir = /var/lib/mysql" "log-error = /var/log/mysql/error.log" "pid-file = /run/mysqld/mysqld.pid" "max_allowed_packet = 16M" "max_heap_table_size = 16M" "max_sp_recursion_depth = 255" "max_sort_length = 1024" "max_join_size = 1000000" "max_length_for_sort_data = 1024" "max_seeks_for_key = 4294967295" "max_write_lock_count = 4294967295" "max_prepared_stmt_count = 16382" "max_delayed_threads = 20"
	} >/etc/mysql/conf.d/vstacklet.cnf || vstacklet::error::display 38
	chmod 0644 /etc/mysql/conf.d/vstacklet.cnf
	vstacklet::log systemctl restart mariadb
	vstacklet::log mariadb-admin --protocol=socket ping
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
	vstacklet::shell::text::green "MariaDB configured: root signs in through the socket (run mariadb as root), port ${mariadb_port:-3306} on 127.0.0.1, settings in /etc/mysql/conf.d/vstacklet.cnf."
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
# - MySQL and MariaDB cannot be installed together (one data folder, socket and port; MySQL's packages conflict with MariaDB's)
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
# @name: vstacklet::postgre::install (31)
# @description: Install and configure PostgreSQL. [see function](https://github.com/JMSDOnline/vstacklet/blob/main/setup/vstacklet-server-stack.sh#L2235-L2322)
#
# note: postgresql is not installed by default and is currently untested.
# this function is a work in progress. it is intended as a future feature.
#
# @option: $1 - `-postgre | --postgresql` (optional)
# @arg: $2 - `[postgresql_port]` (optional) (default: 5432)
# @arg: $3 - `[postgresql_user]` (optional) (default: admin)
# @arg: $4 - `[postgresql_password]` (optional) (default: password auto-generated)
# @example: vstacklet -postgre -postgreP 5432 -postgreU admin -postgrePw password
# @example: vstacklet --postgresql --postgresql_port 5432 --postgresql_user admin --postgresql_password password
# @return_code: 51 - failed to install PostgreSQL dependencies.
# @return_code: 52 - failed to switch to /etc/postgresql/${postgre_version}/main directory.
# @return_code: 53 - failed to set PostgreSQL password.
# @return_code: 54 - failed to create PostgreSQL user.
# @return_code: 55 - failed to grant PostgreSQL user privileges.
# @return_code: 56 - failed to edit /etc/postgresql/${postgre_version}/main/postgresql.conf file.
# @return_code: 57 - failed to edit /etc/postgresql/${postgre_version}/main/pg_hba.conf file.
# @break
##################################################################################
vstacklet::postgre::install() {
	if [[ -n ${postgresql} ]]; then
		declare postgresql_autoPw
		postgresql_autoPw="$(perl -e 'print map +(A..Z,a..z,0..9)[rand 62], 0..15')"
		vstacklet::shell::misc::nl
		vstacklet::shell::text::white "installing and configuring PostgreSQL ... "
		# @script-note: install postgre dependencies
		declare -a depend_list install_list
		for depend in "${postgresql_dependencies[@]}"; do
			if [[ $(dpkg-query -W -f='${Status}' "${depend}" 2>/dev/null | grep -c "ok installed") -eq 0 ]]; then
				depend_list+=("${depend}")
			fi
		done
		[[ -n ${depend_list[*]} ]] && vstacklet::shell::text::white::sl "installing PostgreSQL dependencies: "
		for install in "${depend_list[@]}"; do
			if [[ ${install} == "${depend_list[0]}" ]]; then
				vstacklet::shell::text::white::sl "${install} "
			else
				vstacklet::shell::text::white::sl "| ${install} "
			fi
			# shellcheck disable=SC2015
			DEBIAN_FRONTEND=noninteractive apt-get -y -o Dpkg::Options::="--force-confdef" -o Dpkg::Options::="--force-confold" install "${install}" "${install}" >>"${vslog}" 2>&1 && sleep 2 || vstacklet::error::display 51
			install_list+=("${install}")
		done
		[[ -n ${depend_list[*]} ]] && vstacklet::shell::misc::nl
		for depend in "${postgresql_dependencies[@]}"; do
			echo "${depend}" >>"${vstacklet_base_path}/config/system/dependencies"
		done
		unset depend_list install_list
		# @script-note: configure postgre
		vstacklet::shell::text::yellow::sl "configuring PostgreSQL ... " &
		vs::stat::progress::start # start progress status
		# @script-note: scrape the version from the output of `apt-cache policy postgresql`
		# since the `psql --version` could return blank if ran too soon after the installation.
		# this also allows a faster installation as no sleep is required.
		#postgre_version="$(psql --version | awk '{print $3}' | awk -F. '{print $1"."$2}')"
		declare postgre_version
		postgre_version="$(apt-cache policy postgresql | grep -A1 "Installed:" | grep -v "Installed:" | awk '{print $2}' | awk -F. '{print $1"."$2}' | cut -d'+' -f1)"
		# @script-note: to make alterations to postgresql, we must first switch to a directory that postgresql has access to
		cd "/etc/postgresql/${postgre_version}/main" || vstacklet::error::display 52
		# @script-note: set postgresql root password
		(
			sudo -u postgres psql -c "ALTER USER postgres WITH PASSWORD '${postgresql_password:-${postgresql_autoPw}}';"
			sleep 2
		) >>"${vslog}" 2>&1 || vstacklet::error::display 53
		# @script-note: create postgresql user
		(
			sudo -u postgres psql -c "CREATE USER ${postgresql_user:-admin} WITH PASSWORD '${postgresql_password:-${postgresql_autoPw}}';"
			sleep 2
		) >>"${vslog}" 2>&1 || vstacklet::error::display 54
		# @script-note: grant postgresql user privileges
		(
			sudo -u postgres psql -c "ALTER USER ${postgresql_user:-admin} WITH SUPERUSER;"
			sleep 2
		) >>"${vslog}" 2>&1 || vstacklet::error::display 55
		# @script-note: set postgre client and server configuration
		cp -f "/etc/postgresql/${postgre_version}/main/postgresql.conf" "/etc/postgresql/${postgre_version}/main/postgresql.conf.default-bak"
		{
			echo -e "port = ${postgresql_port:-5432}"
			echo -e "listen_addresses = 'localhost'"
		} >"/etc/postgresql/${postgre_version}/main/postgresql.conf" || vstacklet::error::display 56
		cp -f "/etc/postgresql/${postgre_version}/main/pg_hba.conf" "/etc/postgresql/${postgre_version}/main/pg_hba.conf.default-bak"
		{
			echo -e "# Database administrative login by Unix domain socket"
			echo -e "local   all             postgres                                peer"
			echo
			echo -e "# TYPE  DATABASE        USER            ADDRESS                 METHOD"
			echo
			echo -e "# \"local\" is for Unix domain socket connections only"
			echo -e "local   all             all                                     md5"
		} >"/etc/postgresql/${postgre_version}/main/pg_hba.conf" || vstacklet::error::display 57
		vs::stat::progress::stop # stop progress status
		# @script-note: postgresql installation complete
		vstacklet::shell::text::green "PostgreSQL installed and configured. see details below:"
		vstacklet::shell::text::white::sl "PostgreSQL password: "
		vstacklet::shell::text::green "${postgresql_password:-${postgresql_autoPw}}"
		vstacklet::shell::text::white::sl "PostgreSQL user: "
		vstacklet::shell::text::green "${postgresql_user:-admin}"
		vstacklet::shell::text::white::sl "PostgreSQL port: "
		vstacklet::shell::text::green "${postgresql_port:-5432}"
		vstacklet::shell::text::white::sl "PostgreSQL socket: "
		vstacklet::shell::text::green "/var/run/postgresql"
		vstacklet::shell::text::white::sl "PostgreSQL configuration file: "
		vstacklet::shell::text::green "/etc/postgresql/${postgre_version}/main/postgresql.conf"
		vstacklet::shell::text::white::sl "PostgreSQL hba file: "
		vstacklet::shell::text::green "/etc/postgresql/${postgre_version}/main/pg_hba.conf"
	fi
}
