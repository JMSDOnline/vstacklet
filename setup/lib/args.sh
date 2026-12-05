#!/usr/bin/env bash
##################################################################################
# <START METADATA>
# @file_name: args.sh
# @version: 4.2.0
# @description: Reads and checks the command-line options before anything on the server changes.
#
# @project_name: vstacklet
#
# @path: setup/lib/args.sh
#
# @brief: Reads and checks the command-line options before anything on the server changes. Sourced by setup/vstacklet-server-stack.sh through its loader; defines functions only, nothing runs at load time.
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
# @name: vstacklet::args::info
# @description: Prints the help or the version and exits when -h or -V is given. Runs before the gate, since printing changes nothing on the server.
##################################################################################
vstacklet::args::info() {
	local a
	for a in "$@"; do
		case "${a}" in
		-h | --help) vstacklet::help::display ;;
		-V | --version) vstacklet::version::display ;;
		esac
	done
	return 0
}

##################################################################################
# @name: vstacklet::args::process (3)
# @description: Process the options and values passed to the script. [see function](https://github.com/JMSDOnline/vstacklet/blob/main/setup/lib/args.sh)
#
# ![@dev-note: This function is required](https://img.shields.io/badge/%40dev--note-This%20function%20is%20required-blue)
#
# #### options:
# | Short | Long                       | Description
# | ----- | -------------------------- | ------------------------------------------
# | -h    | --help                     | show help
# | -V    | --version                  | show version
# | -e    | --email                    | with -d or -tls: the Let's Encrypt account's contact address (optional); with -sendmail: where mail for root goes (needed)
# | -ftp  | --ftp                      | an FTPS server (FTP with TLS required), one login kept to the web root; needs -nginx and -ftpU
# | -ftpP | --ftp_port                 | the FTPS port (default 21)
# | -ftpU | --ftp_user                 | the FTPS login's name (not a server account)
# | -ftpPw | --ftp_password            | a file holding the login's password (owned by root, mode 600 or 400)
# | -ssh  | --ssh_port                 | port to use for the SSH server
# | -http | --http_port                | port to use for the HTTP server
# | -https| --https_port               | port to use for the HTTPS server
# | -ioncube | --ioncube               | the ionCube Loader for the chosen PHP (FPM and CLI), from ionCube's download checked against a pinned SHA-256
# | -hn   | --hostname                 | hostname to use for the server
# | -d    | --domain                   | the site's name, and a Let's Encrypt certificate for it
# | -php  | --php                      | PHP version to install (8.3, 8.4, 8.5; default 8.4)
# | -hhvm | --hhvm                     | refused: HHVM is no longer supported
# | -nginx| --nginx                    | install Nginx
# | -varnish | --varnish               | Varnish 9.1 LTS between nginx and the site, on this server only (127.0.0.1); needs -nginx
# | -varnishP | --varnish_port         | Varnish's port on the loopback address (1024 to 65535; default 6081)
# | -mariadb | --mariadb               | install MariaDB
# | -mariadbP | --mariadb_port         | port to use for the MariaDB server
# | -mariadbU | --mariadb_user         | user to use for the MariaDB server<br>Avoid using 'root' as the username
# | -mariadbPw | --mariadb_password    | a file holding that account's password (owned by root, mode 600 or 400)
# | -mysql | --mysql                   | install MySQL 8.4 LTS from MySQL's own signed repository
# | -mysqlP | --mysql_port             | port to use for the MySQL server
# | -mysqlU | --mysql_user             | the MySQL admin account to create<br>Avoid using 'root' as the username
# | -mysqlPw | --mysql_password        | a file holding that account's password (owned by root, mode 600 or 400)
# | -postgre | --postgresql             | PostgreSQL 18 from PostgreSQL's own repository, on this server only (127.0.0.1 and ::1; port 5432); postgres through the socket only
# | -postgreP | --postgresql_port       | PostgreSQL's port on the loopback address (1024 to 65535; default 5432)
# | -postgreU | --postgresql_user       | a PostgreSQL admin role (superuser) to create, signing in with a password, over 127.0.0.1 or the socket
# | -postgrePw | --postgresql_password  | a file holding that role's password (owned by root, mode 600 or 400)
# | -pma | --phpmyadmin                | phpMyAdmin on this server only (127.0.0.1:8306, through an SSH tunnel); needs -nginx and -mariadb or -mysql
# | -csf | --csf                       | refused: CSF is no longer supported
# | -csfCf | --csf_cloudflare          | refused: CSF is no longer supported
# | -redis | --redis                   | Redis on this server only (127.0.0.1, and ::1 where the server has IPv6; port 6379), with a password, and PHP's redis extension
# | -redisP | --redis_port             | Redis's port on the loopback address (1024 to 65535; default 6379)
# | -redisPw | --redis_password        | a file holding Redis's password (owned by root, mode 600 or 400); left out, one is generated
# | -sendmail | --sendmail              | sendmail on this server only (127.0.0.1, ports 25 and 587); needs -e and a fully qualified hostname
# | -sendmailP | --sendmail_port        | sendmail's submission port on 127.0.0.1 (default 587)
# | --dns | --dns_provider             | cloudflare: validate through Cloudflare's DNS (API token read without echo)
# | --dns-proxied |                    | with --dns cloudflare: records vStacklet creates are proxied
# | --tls-staging |                    | a test certificate from Let's Encrypt's staging CA
# | -tls  | --tls                      | on a finished install: a certificate for the installed site
# | --tls-token |                      | on a finished install: replace the Cloudflare token acme.sh renews with
# | --tls-update |                     | on a finished install: install the acme.sh release this vStacklet pins
# | -wr | --web_root				   | web root to use for the server
# | -wp | --wordpress				   | install WordPress
# | -r | --reboot					   | reboot the server after installation
# | --rollback						   | undo an install: restore the state recorded before its first change
# | --check_update					   | check the installed branch for a newer 4.x release
#
# @example: vstacklet --help
# @example: vstacklet -hn "server.example.com" -nginx -php "8.4" -mariadb -mariadbU "db_user" -wr "/var/www/html/vsapp" -wp
# @null
# @break
##################################################################################
vstacklet::args::process() {
	# @script-note: strict option values (4.0): every option is matched exactly, every value-taking option needs a
	# value that is present and is not another option, and every value is checked against a strict pattern before
	# it is stored. Numbers are checked as text before any integer assignment, so a value is never evaluated as
	# arithmetic (bash evaluates the value of an integer variable, which can run commands).
	# @script-note: every option's value comes from the command line only, never from the caller's environment (an exported nginx, wordpress, php, port or web_root would otherwise act as its option)
	unset -v nginx mariadb mysql wordpress php http_port https_port ssh_port web_root setup_reboot mariadb_user mariadb_password mariadb_password_file mariadb_port mysql_user mysql_password mysql_password_file mysql_port ftp ftp_user ftp_password ftp_password_file ftp_port postgresql postgresql_user postgresql_password postgresql_password_file postgresql_port ioncube redis redis_password redis_password_file redis_port varnish varnish_port sendmail sendmail_port email domain hostname phpmyadmin tls_dns tls_proxied tls_staging
	while [[ $# -gt 0 ]]; do
		case "${1}" in
		-V | --version)
			vstacklet::version::display
			;;
		-r | --reboot)
			declare -gi setup_reboot="1"
			shift
			;;
		-h | --help)
			vstacklet::help::display
			;;
		-csf | --csf | -csfCf | --csf_cloudflare)
			vstacklet::shell::text::error "CSF is no longer supported by vStacklet 4; vStacklet's own firewall and fail2ban replace it (the README's What changed in 4.0 says why)." && exit 1
			;;
		-d | --domain)
			vstacklet::args::need_value "$1" $# "${2-}"
			vstacklet::args::fqdn "$1" "$2"
			declare -g domain="${2,,}"
			shift 2
			;;
		-e | --email)
			vstacklet::args::need_value "$1" $# "${2-}"
			vstacklet::args::email "$1" "$2"
			declare -g email="${2}"
			shift 2
			;;
		--dns-proxied)
			declare -g tls_proxied="1"
			shift
			;;
		--tls-staging)
			declare -g tls_staging="1"
			shift
			;;
		-tls | --tls | --tls-token | --tls-update)
			# @script-note: -tls, --tls-token and --tls-update are handled by vstacklet::tls::first after the release gates and never return; reaching this line is an internal error
			printf 'vStacklet: internal error: %s reached the option reader. Nothing was changed.\n' "$1" >&2
			exit 1
			;;
		-ftp | --ftp)
			# @script-note: 3.x's -ftp took a port; in 4.x -ftp turns on FTPS and -ftpP sets the port
			if [[ ${2-} =~ ^[0-9]+$ ]]; then
				vstacklet::shell::text::error "-ftp takes no value in vStacklet 4: it turns on the FTPS server. Set its port with -ftpP ${2}. Nothing was changed." && exit 1
			fi
			declare -gi ftp="1"
			shift
			;;
		-ftpP | --ftp_port)
			vstacklet::args::need_value "$1" $# "${2-}"
			vstacklet::args::port "$1" "$2"
			declare -gi ftp_port=$((10#$2))
			shift 2
			;;
		-ftpU | --ftp_user)
			vstacklet::args::need_value "$1" $# "${2-}"
			vstacklet::args::ftpuser "$1" "$2"
			declare -g ftp_user="${2}"
			shift 2
			;;
		-ftpPw | --ftp_password)
			vstacklet::args::need_value "$1" $# "${2-}"
			declare -g ftp_password_file="${2}"
			shift 2
			;;
		-hhvm | --hhvm)
			vstacklet::shell::text::error "HHVM is no longer supported. Use -php (${SUPPORTED_PHP[*]}; default ${DEFAULT_PHP})." && exit 1
			;;
		-hn | --hostname)
			vstacklet::args::need_value "$1" $# "${2-}"
			vstacklet::args::fqdn "$1" "$2"
			declare -g hostname="${2}"
			shift 2
			;;
		-https | --https_port)
			vstacklet::args::need_value "$1" $# "${2-}"
			vstacklet::args::port "$1" "$2"
			declare -gi https_port=$((10#$2))
			shift 2
			;;
		-http | --http_port)
			vstacklet::args::need_value "$1" $# "${2-}"
			vstacklet::args::port "$1" "$2"
			declare -gi http_port=$((10#$2))
			shift 2
			;;
		-ioncube | --ioncube)
			declare -gi ioncube="1"
			shift
			;;
		-mariadb | --mariadb)
			declare -gi mariadb="1"
			shift
			;;
		-mariadbU | --mariadb_user)
			vstacklet::args::need_value "$1" $# "${2-}"
			vstacklet::args::dbuser "$1" "$2"
			declare -g mariadb_user="${2}"
			shift 2
			;;
		-mariadbPw | --mariadb_password | --mariadb-password)
			vstacklet::args::need_value "$1" $# "${2-}"
			# @script-note: the file is read after the option checks below, so a refused combination is named before the file is
			declare -g mariadb_password_file="${2}"
			shift 2
			;;
		-mariadbP | --mariadb_port)
			vstacklet::args::need_value "$1" $# "${2-}"
			vstacklet::args::port "$1" "$2"
			declare -gi mariadb_port=$((10#$2))
			shift 2
			;;
		-mysql | --mysql)
			declare -gi mysql="1"
			shift
			;;
		-mysqlU | --mysql_user)
			vstacklet::args::need_value "$1" $# "${2-}"
			vstacklet::args::dbuser "$1" "$2"
			declare -g mysql_user="${2}"
			shift 2
			;;
		-mysqlPw | --mysql_password)
			vstacklet::args::need_value "$1" $# "${2-}"
			declare -g mysql_password_file="${2}"
			shift 2
			;;
		-mysqlP | --mysql_port)
			vstacklet::args::need_value "$1" $# "${2-}"
			vstacklet::args::port "$1" "$2"
			declare -gi mysql_port=$((10#$2))
			shift 2
			;;
		-nginx | --nginx)
			declare -gi nginx="1"
			shift
			;;
		-postgre | --postgresql)
			declare -gi postgresql="1"
			shift
			;;
		-postgreU | --postgresql_user)
			vstacklet::args::need_value "$1" $# "${2-}"
			vstacklet::args::pguser "$1" "$2"
			declare -g postgresql_user="${2}"
			shift 2
			;;
		-postgrePw | --postgresql_password)
			vstacklet::args::need_value "$1" $# "${2-}"
			declare -g postgresql_password_file="${2}"
			shift 2
			;;
		-postgreP | --postgresql_port)
			vstacklet::args::need_value "$1" $# "${2-}"
			vstacklet::args::port "$1" "$2"
			# @script-note: PostgreSQL runs as its own account (postgres), without the right to open a port below 1024
			if ((10#$2 < 1024)); then vstacklet::shell::text::error "option '$1': PostgreSQL runs as its own account and cannot listen on a port below 1024; choose a port from 1024 to 65535 (default 5432). Nothing was changed." && exit 1; fi
			declare -gi postgresql_port=$((10#$2))
			shift 2
			;;
		-pma | --phpmyadmin)
			declare -gi phpmyadmin="1"
			shift
			;;
		-php | --php)
			vstacklet::args::need_value "$1" $# "${2-}"
			declare -g php="${2}"
			shift 2
			;;
		-redis | --redis)
			declare -gi redis="1"
			shift
			;;
		-redisPw | --redis_password)
			vstacklet::args::need_value "$1" $# "${2-}"
			declare -g redis_password_file="${2}"
			shift 2
			;;
		-redisP | --redis_port)
			vstacklet::args::need_value "$1" $# "${2-}"
			vstacklet::args::port "$1" "$2"
			# @script-note: Redis runs as its own account, without the right to open a port below 1024
			if ((10#$2 < 1024)); then vstacklet::shell::text::error "option '$1': Redis runs as its own account and cannot listen on a port below 1024; choose a port from 1024 to 65535 (default 6379). Nothing was changed." && exit 1; fi
			declare -gi redis_port=$((10#$2))
			shift 2
			;;
		-sendmail | --sendmail)
			declare -gi sendmail="1"
			shift
			;;
		-sendmailP | --sendmail_port)
			vstacklet::args::need_value "$1" $# "${2-}"
			vstacklet::args::port "$1" "$2"
			declare -gi sendmail_port=$((10#$2))
			shift 2
			;;
		--dns | --dns_provider)
			vstacklet::args::need_value "$1" $# "${2-}"
			vstacklet::tls::dns_value "$1" "$2"
			shift 2
			;;
		-ssh | --ssh_port)
			vstacklet::args::need_value "$1" $# "${2-}"
			vstacklet::args::port "$1" "$2"
			declare -gi ssh_port=$((10#$2))
			shift 2
			;;
		-varnish | --varnish)
			declare -gi varnish="1"
			shift
			;;
		-varnishP | --varnish_port)
			vstacklet::args::need_value "$1" $# "${2-}"
			vstacklet::args::port "$1" "$2"
			# @script-note: 3.x's -varnishP 80 made Varnish the public port; in 4.x nginx keeps the public ports and Varnish listens on the loopback address only
			if ((10#$2 < 1024)); then vstacklet::shell::text::error "option '$1': Varnish now listens on this server only, behind nginx, which keeps ports 80 and 443; choose a port from 1024 to 65535 for it (default 6081), or leave -varnishP out (3.x's -varnishP 80 -http 8080 is now just -varnish). Nothing was changed." && exit 1; fi
			declare -gi varnish_port=$((10#$2))
			shift 2
			;;
		-wp | --wordpress)
			declare -gi wordpress="1"
			shift
			;;
		-wr | --web_root)
			vstacklet::args::need_value "$1" $# "${2-}"
			vstacklet::args::webroot "$1" "$2"
			declare -g web_root="${2}"
			shift 2
			;;
		--refresh-keys)
			vstacklet::apt::refresh_keys
			exit $?
			;;
		--rollback)
			# @script-note: --rollback is handled by vstacklet::gate::rollback_first before the release gates and never returns; reaching this line is an internal error
			printf 'vStacklet: internal error: --rollback reached the option reader. Nothing was changed.\n' >&2
			exit 1
			;;
		--check_update)
			vstacklet::update::check
			;;
		*)
			invalid_option+=("$1")
			shift
			;;
		esac
	done
	[[ ${#invalid_option[@]} -gt 0 ]] && vstacklet::shell::text::error "invalid option(s): ${invalid_option[*]}" && exit 1
	# @script-note: run sanity checks on the options provided
	[[ -n ${mariadb} && -n ${mysql} ]] && vstacklet::shell::text::error "-mariadb and -mysql cannot be installed together: they share one socket and port, and MySQL's packages conflict with MariaDB's. Choose one. Nothing was changed." && exit 1
	[[ -z ${mariadb} && -z ${mysql} && -n ${mariadb_user-}${mariadb_password_file-}${mariadb_port-} ]] && vstacklet::shell::text::error "-mariadbU, -mariadbPw and -mariadbP set up MariaDB; add -mariadb, or leave them out. Nothing was changed." && exit 1
	[[ -n ${mysql} && -n ${mariadb_user-}${mariadb_password_file-}${mariadb_port-} ]] && vstacklet::shell::text::error "with -mysql, use -mysqlU, -mysqlPw and -mysqlP; the -mariadb options set up MariaDB. Nothing was changed." && exit 1
	[[ -n ${mariadb} && -n ${mysql_user-}${mysql_password_file-}${mysql_port-} ]] && vstacklet::shell::text::error "with -mariadb, use -mariadbU, -mariadbPw and -mariadbP; the -mysql options set up MySQL. Nothing was changed." && exit 1
	[[ -n ${mariadb_password_file-} && -z ${mariadb_user-} ]] && vstacklet::shell::text::error "-mariadbPw names the file holding the admin account's password; name the account with -mariadbU. Nothing was changed." && exit 1
	[[ -z ${mysql} && -n ${mysql_user-}${mysql_password_file-}${mysql_port-} ]] && vstacklet::shell::text::error "-mysqlU, -mysqlPw and -mysqlP set up MySQL; add -mysql, or leave them out. Nothing was changed." && exit 1
	[[ -n ${mysql_password_file-} && -z ${mysql_user-} ]] && vstacklet::shell::text::error "-mysqlPw names the file holding the admin account's password; name the account with -mysqlU. Nothing was changed." && exit 1
	# @script-note: sendmail (4.x): -sendmail sends mail for root to the -e address; -sendmailP only with it
	[[ -z ${sendmail-} && -n ${sendmail_port-} ]] && vstacklet::shell::text::error "-sendmailP sets sendmail's submission port; add -sendmail, or leave it out. Nothing was changed." && exit 1
	[[ -n ${sendmail-} && -z ${email} ]] && vstacklet::shell::text::error "-sendmail sends mail for root to the address -e names; add -e with your address (for example -e you@example.com). Nothing was changed." && exit 1
	# @script-note: PostgreSQL (4.x): its options only with -postgre; -postgrePw names the admin role's password file, so it needs -postgreU
	[[ -z ${postgresql-} && -n ${postgresql_user-}${postgresql_password_file-}${postgresql_port-} ]] && vstacklet::shell::text::error "-postgreU, -postgrePw and -postgreP set up PostgreSQL; add -postgre, or leave them out. Nothing was changed." && exit 1
	[[ -n ${postgresql_password_file-} && -z ${postgresql_user-} ]] && vstacklet::shell::text::error "-postgrePw names the file holding the admin role's password; name the role with -postgreU. Nothing was changed." && exit 1
	if [[ -n ${wordpress} ]]; then
		# @script-note: WordPress runs on MariaDB or MySQL only; PostgreSQL alongside them is fine, on its own it is refused
		[[ -z ${mariadb} && -z ${mysql} && -n ${postgresql-} ]] && vstacklet::shell::text::error "WordPress needs MariaDB or MySQL, and does not use PostgreSQL; add -mariadb or -mysql (PostgreSQL can stay beside it). Nothing was changed." && exit 1
		[[ (-z ${mariadb}) && (-z ${mysql}) ]] && vstacklet::shell::text::error "WordPress requires a database to be installed." && exit 1
		[[ (-z ${nginx}) && (-z ${varnish}) ]] && vstacklet::shell::text::error "WordPress requires a webserver to be installed." && exit 1
	fi
	# @script-note: phpMyAdmin (4.x): served by Nginx on the loopback address, for a database on this server
	[[ -n ${phpmyadmin} && -z ${mariadb}${mysql} ]] && vstacklet::shell::text::error "-pma manages a database server on this server; add -mariadb or -mysql. Nothing was changed." && exit 1
	[[ -n ${phpmyadmin} && -z ${nginx} ]] && vstacklet::shell::text::error "-pma is served by Nginx on this server only; add -nginx. Nothing was changed." && exit 1
	# @script-note: FTPS (4.x): -ftp makes one login for the site, kept to its web root; its options only with it
	[[ -z ${ftp-} && -n ${ftp_user-}${ftp_password_file-}${ftp_port-} ]] && vstacklet::shell::text::error "-ftpU, -ftpPw and -ftpP set up the FTPS server; add -ftp, or leave them out. Nothing was changed." && exit 1
	[[ -n ${ftp-} && -z ${ftp_user-} ]] && vstacklet::shell::text::error "-ftp makes one FTPS login for the site; name it with -ftpU (for example -ftpU siteftp). Nothing was changed." && exit 1
	[[ -n ${ftp-} && -z ${nginx} ]] && vstacklet::shell::text::error "-ftp's login works in the site's web root, served by Nginx; add -nginx. Nothing was changed." && exit 1
	# @script-note: Varnish (4.x): between nginx and the site, so -varnish needs -nginx; -varnishP only with -varnish
	[[ -z ${varnish-} && -n ${varnish_port-} ]] && vstacklet::shell::text::error "-varnishP sets Varnish's port on this server; add -varnish, or leave it out. Nothing was changed." && exit 1
	[[ -n ${varnish-} && -z ${nginx} ]] && vstacklet::shell::text::error "-varnish puts Varnish between nginx and the site; add -nginx. Nothing was changed." && exit 1
	# @script-note: Redis (4.x): -redisPw and -redisP only with -redis
	[[ -z ${redis-} && -n ${redis_password_file-}${redis_port-} ]] && vstacklet::shell::text::error "-redisPw and -redisP set up Redis; add -redis, or leave them out. Nothing was changed." && exit 1
	# @script-note: Let's Encrypt (4.x): -d names the site and asks for its certificate; the other TLS options only with it
	[[ -n ${domain} && -z ${nginx} ]] && vstacklet::shell::text::error "-d sets up the site and its certificate in Nginx; add -nginx. Nothing was changed." && exit 1
	[[ -z ${domain} && -z ${sendmail-} && -n ${email} ]] && vstacklet::shell::text::error "-e gives Let's Encrypt (with -d) and sendmail (with -sendmail) your address; add -d with the site's name or -sendmail, or leave it out. Nothing was changed." && exit 1
	[[ -z ${domain} && -n ${tls_dns}${tls_proxied}${tls_staging} ]] && vstacklet::shell::text::error "--dns, --dns-proxied and --tls-staging set up the Let's Encrypt certificate; add -d with the site's name, or leave them out. Nothing was changed." && exit 1
	[[ -n ${tls_proxied} && ${tls_dns} != "cloudflare" ]] && vstacklet::shell::text::error "--dns-proxied sets up the records vStacklet makes at Cloudflare; use it with --dns cloudflare. Nothing was changed." && exit 1
	# @script-note: PHP is the default version unless -php names one; only an exact version in the tested range is accepted
	[[ -z ${php} ]] && declare -g php="${DEFAULT_PHP}"
	declare php_ok="" v
	for v in "${SUPPORTED_PHP[@]}"; do [[ ${php} == "${v}" ]] && php_ok=1; done
	if [[ -z ${php_ok} ]]; then
		vstacklet::shell::text::error "PHP '${php}' is not in the tested range (${SUPPORTED_PHP[*]}; default ${DEFAULT_PHP}). Versions newer than ${SUPPORTED_PHP[-1]} are not tested yet; older ones are no longer supported." && exit 1
	fi
	# @script-note: no two services on one port (the web ports count with their defaults when a web server is installed)
	declare -A port_owner=()
	# @script-note: with -mysql, MySQL's X Protocol listens on 33060 (on 127.0.0.1), so no option may take it
	[[ -n ${mysql} ]] && port_owner[33060]="mysql_x_protocol"
	declare name port
	for name in ssh_port ftp_port http_port https_port varnish_port mariadb_port mysql_port postgresql_port redis_port sendmail_port; do
		port="${!name}"
		if [[ -z ${port} && (-n ${nginx} || -n ${varnish}) ]]; then
			[[ ${name} == "http_port" ]] && port=80
			[[ ${name} == "https_port" ]] && port=443
			[[ ${name} == "varnish_port" && -n ${varnish} ]] && port=6081
		fi
		[[ -z ${port} && ${name} == "ftp_port" && -n ${ftp-} ]] && port=21
		[[ -z ${port} && ${name} == "mariadb_port" && -n ${mariadb} ]] && port=3306
		[[ -z ${port} && ${name} == "mysql_port" && -n ${mysql} ]] && port=3306
		[[ -z ${port} && ${name} == "sendmail_port" && -n ${sendmail-} ]] && port=587
		[[ -z ${port} && ${name} == "redis_port" && -n ${redis-} ]] && port=6379
		[[ -z ${port} && ${name} == "postgresql_port" && -n ${postgresql-} ]] && port=5432
		[[ -z ${port} ]] && continue
		if [[ -n ${port_owner[${port}]} ]]; then
			vstacklet::shell::text::error "port ${port} is set for both ${port_owner[${port}]} and ${name}; each service needs its own port." && exit 1
		fi
		port_owner[${port}]="${name}"
	done
	# @script-note: -pma serves phpMyAdmin on 127.0.0.1:8306, so no other option may take that port
	if [[ -n ${phpmyadmin} && -n ${port_owner[8306]} ]]; then
		vstacklet::shell::text::error "port 8306 is set for ${port_owner[8306]}, but -pma serves phpMyAdmin there (on this server only); choose another port. Nothing was changed." && exit 1
	fi
	# @script-note: -varnish's admin port, purge listener and the site block Varnish fetches from take 6082, 6091 and 8080 on the loopback address, so no other option may set them
	if [[ -n ${varnish-} ]]; then
		for port in 6082 6091 8080; do
			if [[ -n ${port_owner[${port}]} ]]; then
				vstacklet::shell::text::error "port ${port} is set for ${port_owner[${port}]}, but -varnish uses it on this server (its admin port, its purge listener and the site block it fetches from take 6082, 6091 and 8080); choose another port. Nothing was changed." && exit 1
			fi
		done
	fi
	# @script-note: -sendmail's sendmail also listens on port 25 (on 127.0.0.1), so no other option may take it
	if [[ -n ${sendmail-} && -n ${port_owner[25]} ]]; then
		vstacklet::shell::text::error "port 25 is set for ${port_owner[25]}, but -sendmail's sendmail listens there (on this server only); choose another port. Nothing was changed." && exit 1
	fi
	# @script-note: -ftp takes ports 40000 to 40099 for transfers, so no other option may set one of them
	if [[ -n ${ftp-} ]]; then
		for port in "${!port_owner[@]}"; do
			if ((port >= 40000 && port <= 40099)); then
				vstacklet::shell::text::error "port ${port} is set for ${port_owner[${port}]}, but -ftp uses ports 40000 to 40099 for transfers; choose another port. Nothing was changed." && exit 1
			fi
		done
	fi
	# @script-note: the password files are read last, after every option check, so a refused combination is named before any file is
	if [[ -n ${mariadb_password_file-} ]]; then vstacklet::args::password_file -mariadbPw "${mariadb_password_file}" mariadb_password; fi
	if [[ -n ${mysql_password_file-} ]]; then vstacklet::args::password_file -mysqlPw "${mysql_password_file}" mysql_password; fi
	if [[ -n ${ftp_password_file-} ]]; then vstacklet::args::password_file -ftpPw "${ftp_password_file}" ftp_password; fi
	if [[ -n ${redis_password_file-} ]]; then vstacklet::args::password_file -redisPw "${redis_password_file}" redis_password; fi
	if [[ -n ${postgresql_password_file-} ]]; then vstacklet::args::password_file -postgrePw "${postgresql_password_file}" postgresql_password; fi
}

##################################################################################
# @name: vstacklet::args::need_value (3.b)
# @description: Strict option values. Exits unless the option has a value that is present, not empty and not another option.
# @param: $1 - the option, $2 - the number of words left including the option, $3 - the value
##################################################################################
vstacklet::args::need_value() {
	if [[ $2 -lt 2 || -z $3 || $3 == -* ]]; then
		vstacklet::shell::text::error "option '$1' needs a value." && exit 1
	fi
}

##################################################################################
# @name: vstacklet::args::port (3.c)
# @description: Exits unless the value is a port number from 1 to 65535, checked as text before it is used as a number.
##################################################################################
vstacklet::args::port() {
	if [[ ! $2 =~ ^[0-9]{1,5}$ ]] || ((10#$2 < 1 || 10#$2 > 65535)); then
		vstacklet::shell::text::error "option '$1': '$2' is not a port number from 1 to 65535." && exit 1
	fi
}

##################################################################################
# @name: vstacklet::args::fqdn (3.d)
# @description: Exits unless the value is a fully qualified domain name: letters, digits and inner hyphens per label, a letter-only top level, 253 characters at most.
##################################################################################
vstacklet::args::fqdn() {
	local re='^([A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?\.)+[A-Za-z]{2,63}$'
	if [[ ${#2} -gt 253 || ! $2 =~ ${re} ]]; then
		vstacklet::shell::text::error "option '$1': '$2' is not a valid domain name (for example: example.com)." && exit 1
	fi
}

##################################################################################
# @name: vstacklet::args::email (3.e)
# @description: Exits unless the value is a plain address (local part of letters, digits and _ % + -, with single dots between them, 64 at most, then a domain name).
##################################################################################
vstacklet::args::email() {
	local re='^[A-Za-z0-9_%+-]+(\.[A-Za-z0-9_%+-]+)*@([A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?\.)+[A-Za-z]{2,63}$'
	local lp="${2%@*}"
	if [[ ${#2} -gt 254 || ${#lp} -gt 64 || ! $2 =~ ${re} ]]; then
		vstacklet::shell::text::error "option '$1': '$2' is not a valid email address." && exit 1
	fi
}

##################################################################################
# @name: vstacklet::args::dbuser (3.f)
# @description: Exits unless the value is a database user name (a lowercase letter or underscore, then up to 31 lowercase letters, digits or underscores) other than root.
##################################################################################
vstacklet::args::dbuser() {
	local re='^[a-z_][a-z0-9_]{0,31}$'
	if [[ ! $2 =~ ${re} ]]; then
		vstacklet::shell::text::error "option '$1': '$2' is not a valid user name (lowercase letters, digits and underscores, 32 at most)." && exit 1
	fi
	if [[ $2 == "root" ]]; then
		vstacklet::shell::text::error "option '$1': the database user cannot be 'root'; choose another name." && exit 1
	fi
}

##################################################################################
# @name: vstacklet::args::password_file (3.g)
# @description: For an option that takes its password from a file, so the password never goes on the command line (every user on the server can read a command's arguments): exits unless the value is the absolute path of a regular file, not a symbolic link, owned by root and readable by root only (mode 600 or 400), in folders that are real folders owned by root and writable by root only (so no other account can swap the file between the checks and the read), whose first line is a password of 8 to 128 characters from letters, digits and ! # % * + , . : ; = ? @ ^ _ ~ - (quotes, backslashes, dollar signs, spaces and other shell or SQL characters are refused). Stores the password in the variable named by $3 (mariadb_password, mysql_password, ftp_password, redis_password or postgresql_password); the file itself is left as it is.
##################################################################################
vstacklet::args::password_file() {
	local f="$2" pw="" mode re='^[A-Za-z0-9!#%*+,.:;=?@^_~-]{8,128}$' ex how d
	case "$3" in
	mariadb_password | mysql_password) ex="/root/${3%_password}-admin.pw" ;;
	ftp_password) ex="/root/ftp-login.pw" ;;
	redis_password) ex="/root/redis.pw" ;;
	postgresql_password) ex="/root/postgresql-admin.pw" ;;
	*) printf 'vStacklet: internal error: password_file has no variable for %s. Nothing was changed.\n' "$1" >&2 && exit 1 ;;
	esac
	# @script-note: the recipe keeps the password off the command line and out of the shell's history: read -s does not echo it, printf is a shell builtin
	how="To make the file, run (in bash): (umask 077 && read -rsp 'Password: ' pw && echo && printf '%s\\n' \"\$pw\" >'${ex}'), then add $1 '${ex}' to the command; leave $1 out and vStacklet generates the password. Nothing was changed."
	if [[ ${f} != /* ]]; then
		vstacklet::shell::text::error "option '$1' takes the path of a file holding the password (owned by root, mode 600 or 400), never the password itself, so it stays off the command line. ${how}" && exit 1
	fi
	if [[ -L ${f} || ! -f ${f} ]]; then
		vstacklet::shell::text::error "option '$1': ${f} is not a regular file. ${how}" && exit 1
	fi
	d="${f%/*}"
	while :; do
		[[ -n ${d} ]] || d=/
		if [[ -L ${d} || ! -d ${d} || $(stat -c %u -- "${d}" 2>/dev/null) != 0 || $((0$(stat -c %a -- "${d}" 2>/dev/null) & 022)) -ne 0 ]]; then
			vstacklet::shell::text::error "option '$1': ${d} must be a real folder owned by root and writable by root only, so no other account can swap ${f}; keep the file in a folder such as /root. ${how}" && exit 1
		fi
		[[ ${d} == / ]] && break
		d="${d%/*}"
	done
	mode="$(stat -c '%u %a' -- "${f}" 2>/dev/null)"
	if [[ ${mode} != "0 600" && ${mode} != "0 400" ]]; then
		vstacklet::shell::text::error "option '$1': ${f} must be owned by root and readable by root only (chown root:root ${f} && chmod 600 ${f}). Nothing was changed." && exit 1
	fi
	IFS= read -r pw <"${f}" || [[ -n ${pw} ]] || { vstacklet::shell::text::error "option '$1': ${f} is empty; the password goes on its first line. ${how}" && exit 1; }
	# @script-note: the password is checked here, never shown: a refusal names the rule, not the value
	if [[ ! ${pw} =~ ${re} ]]; then
		vstacklet::shell::text::error "option '$1': the password in ${f} must be 8 to 128 characters from letters, digits and ! # % * + , . : ; = ? @ ^ _ ~ - on its first line. Nothing was changed." && exit 1
	fi
	# @script-note: PostgreSQL stores a password written as md5 and 32 hex digits as a hash as it stands, which no sign-in could then match
	if [[ $3 == postgresql_password && ${pw} =~ ^md5[0-9a-f]{32}$ ]]; then
		vstacklet::shell::text::error "option '$1': the password in ${f} has the form of an md5 hash, which PostgreSQL would store as a hash, not as a password; choose another password. Nothing was changed." && exit 1
	fi
	declare -g "$3=${pw}"
}

##################################################################################
# @name: vstacklet::args::pguser (3.k)
# @description: Exits unless the value is a PostgreSQL role name for -postgreU: a database user name as for -mariadbU, other than postgres (the server's own superuser, which signs in through the socket only) and not starting with pg_ (PostgreSQL keeps those names for itself).
##################################################################################
vstacklet::args::pguser() {
	vstacklet::args::dbuser "$1" "$2"
	if [[ $2 == "postgres" || $2 == pg_* || $2 == "public" || $2 == "none" || $2 == "current_user" || $2 == "session_user" || $2 == "current_role" ]]; then
		vstacklet::shell::text::error "option '$1': the admin role cannot be '$2' (postgres is PostgreSQL's own superuser, which signs in through the socket only; names starting with pg_, and public, none, current_user, session_user and current_role, are PostgreSQL's); choose another name. Nothing was changed." && exit 1
	fi
}

##################################################################################
# @name: vstacklet::args::ftpuser (3.j)
# @description: Exits unless the value is an FTPS login name (a lowercase letter or underscore, then up to 31 lowercase letters, digits, underscores or hyphens) other than root, ftp and anonymous, which FTP servers treat as special.
##################################################################################
vstacklet::args::ftpuser() {
	local re='^[a-z_][a-z0-9_-]{0,31}$'
	if [[ ! $2 =~ ${re} ]]; then
		vstacklet::shell::text::error "option '$1': '$2' is not a valid login name (lowercase letters, digits, underscores and hyphens, 32 at most). Nothing was changed." && exit 1
	fi
	case "$2" in
	root | ftp | anonymous) vstacklet::shell::text::error "option '$1': the FTPS login cannot be '$2'; choose another name (for example siteftp). Nothing was changed." && exit 1 ;;
	esac
}

##################################################################################
# @name: vstacklet::args::webroot (3.h)
# @description: Exits unless the value is a folder under /var/www/ or /srv/ whose every part starts with a letter or digit and holds only letters, digits and . _ - (no .., no hidden parts, no system folders).
##################################################################################
vstacklet::args::webroot() {
	# @script-note: /var/www only in this build: the rollback records and removes /var/www, so a web root elsewhere would survive it
	local re='^/var/www(/[A-Za-z0-9][A-Za-z0-9._-]*)+$'
	if [[ ${#2} -gt 200 || ! $2 =~ ${re} ]]; then
		vstacklet::shell::text::error "option '$1': '$2' is not an allowed web root; use a folder under /var/www/ (for example: /var/www/html/vsapp)." && exit 1
	fi
}
