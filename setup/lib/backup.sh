#!/usr/bin/env bash
##################################################################################
# <START METADATA>
# @file_name: backup.sh
# @version: 4.2.0
# @description: vstacklet --backup, --backup-check, --restore and --backup-schedule: encrypted backups of the databases (MariaDB or MySQL, and PostgreSQL), the chosen folders (/var/www by default) and vStacklet's configuration.
#
# @project_name: vstacklet
#
# @path: setup/lib/backup.sh
#
# @brief: vstacklet --backup, --backup-check, --restore and --backup-schedule: encrypted backups of the databases (MariaDB or MySQL, and PostgreSQL), the chosen folders (/var/www by default) and vStacklet's configuration. Sourced by setup/vstacklet-server-stack.sh through its loader; defines functions only, nothing runs at load time.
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
# @name: vstacklet::backup::first
# @description: The backup commands of a finished vStacklet 4 install: `--backup` takes a backup now, `--backup-check` proves a backup can be restored, `--restore` puts one back, `--backup-schedule` runs `--backup` every day. They run before the release gates, after the root check, so a server whose release has left support can still be backed up, and they take only their own `--backup-` options.
#
# notes:
# - a backup is one folder, /backup/vstacklet/<UTC time>, holding the databases (each MariaDB or MySQL database dumped by root through the socket, each PostgreSQL database by postgres through its socket, with no password on any command line), the database accounts that hold grants on them and PostgreSQL's roles, the chosen folders (/var/www by default) and the configuration vStacklet writes, each file encrypted with gpg (AES256) from the key in /root/vstacklet/backup.key, never the database password
# - /backup and its folders are mode 700 and every file in them 600; a backup is built in a private folder (mktemp -d) beside the others and renamed into place only when it is whole
# - the commands change only with vStacklet itself, through its pinned modules; nothing updates itself
# - with `--backup-remote`, each backup is also copied with rclone to a remote set up with `rclone config` (its credentials stay in rclone's own root-only file)
# @option: `--backup` - take a backup now
# @option: `--backup-check [time]` - check a backup (the newest by default): its checksums, every file decrypted, each database (MariaDB, MySQL or PostgreSQL) loaded into a scratch database and dropped again, each archive listed, the remote copy compared
# @option: `--restore <time>` - put a backup back, after a plan and a typed yes; a backup of the same databases and folders is taken first
# @option: `--backup-schedule <HH:MM|off>` - run `--backup` every day at that time (server time), with the options given beside it; `off` removes the schedule
# @option: `--backup-db <name|none>` - back up this database (repeat for more; a name on both MariaDB or MySQL and PostgreSQL takes both); `none` for no database; by default every database
# @option: `--backup-dir <folder|none>` - back up this folder (repeat for more); `none` for no folder; by default /var/www
# @option: `--backup-keep <1-365>` - keep the newest backups, here and at the remote, and remove older ones (the schedule keeps 7 unless told otherwise)
# @option: `--backup-remote <remote:path>` - also copy each backup to this rclone remote
# @example: vstacklet --backup
# @example: vstacklet --backup-schedule 02:30 --backup-keep 14 --backup-remote offsite:vstacklet
# @example: vstacklet --backup-check
# @example: vstacklet --restore 20261201T023000Z
# @break
##################################################################################
vstacklet::backup::first() {
	local a found=0
	for a in "$@"; do
		case "${a}" in --backup | --backup-* | --restore) found=1 ;; esac
	done
	((found)) || return 0
	declare -g vsb_who="vStacklet backup"
	[[ ${EUID} -eq 0 ]] || vstacklet::backup::die "run vstacklet as root."
	declare -g vsb_root=/backup/vstacklet vsb_key=/root/vstacklet/backup.key vsb_rconf=/root/.config/rclone/rclone.conf vsb_unit=/etc/systemd/system/vstacklet-backup vsb_work="" vsb_scratch="" vsb_pg_scratch="" vsb_pg="" vsb_pre="" vsb_new=""
	vstacklet::backup::args "$@"
	local t
	for t in gpg gpgconf flock gzip tar findmnt; do
		command -v "${t}" >/dev/null 2>&1 || vstacklet::backup::die "${t} is not installed; the backup commands need it (apt-get install gpg for gpg and gpgconf). Nothing was changed."
	done
	[[ -f ${VSTACKLET_MARKER} ]] || vstacklet::backup::die "this server has no finished vStacklet 4 install (${VSTACKLET_MARKER} is missing); the backup commands work on servers vStacklet 4 installed. On a vStacklet 3.x server, vs-backup keeps working. Nothing was changed."
	trap 'vstacklet::backup::cleanup' EXIT
	trap 'exit 1' SIGINT SIGTERM SIGHUP
	umask 077
	case "${vsb_mode}" in
	backup)
		vstacklet::backup::lock
		vstacklet::backup::run
		;;
	backup-check)
		vstacklet::backup::lock
		vstacklet::backup::check
		;;
	restore)
		vsb_who="vStacklet restore"
		vstacklet::backup::lock
		vstacklet::backup::restore
		;;
	backup-schedule) vstacklet::backup::schedule ;;
	esac
	exit 0
}

vstacklet::backup::say() {
	printf '%s: %s\n' "${vsb_who}" "$*"
}

vstacklet::backup::die() {
	printf '%s: %s\n' "${vsb_who}" "$*" >&2
	# @script-note: once a restore has begun changing things, every stop names the backup of the state before it
	[[ -n ${vsb_pre} ]] && printf '%s: the restore stopped part way; backup %s holds the state before it: vstacklet --restore %s\n' "${vsb_who}" "${vsb_pre}" "${vsb_pre}" >&2
	exit 1
}

# @script-note: removes the private work folder and a scratch database left by a stopped check; the gpg agent started for the work folder is stopped first
vstacklet::backup::cleanup() {
	if [[ -n ${vsb_scratch} ]]; then
		vstacklet::backup::sql "DROP DATABASE IF EXISTS \`${vsb_scratch}\`;" >/dev/null 2>&1
		vsb_scratch=""
	fi
	if [[ -n ${vsb_pg_scratch-} ]]; then
		vstacklet::backup::pgsql "DROP DATABASE IF EXISTS \"${vsb_pg_scratch}\" WITH (FORCE);" >/dev/null 2>&1
		vsb_pg_scratch=""
	fi
	if [[ -n ${vsb_new} && -d ${vsb_new} ]]; then
		rm -rf --one-file-system -- "${vsb_new}"
		vsb_new=""
	fi
	if [[ -n ${vsb_work} && -d ${vsb_work} ]]; then
		if [[ -d ${vsb_work}/gnupg ]]; then
			gpgconf --homedir "${vsb_work}/gnupg" --kill all >/dev/null 2>&1
			gpgconf --homedir "${vsb_work}/gnupg" --remove-socketdir >/dev/null 2>&1
		fi
		rm -rf -- "${vsb_work}"
	fi
	vsb_work=""
}

##################################################################################
# @name: vstacklet::backup::args
# @description: Reads the backup commands' options strictly: one command, only `--backup-` options beside it, every value checked against a strict pattern before it is used (it may end up in the schedule's unit file).
##################################################################################
vstacklet::backup::args() {
	declare -g vsb_mode="" vsb_set="" vsb_keep="" vsb_remote="" vsb_time=""
	declare -ga vsb_dbs=() vsb_dirs=()
	local d e
	while (($#)); do
		case "$1" in
		--backup | --backup-check | --restore | --backup-schedule)
			[[ -z ${vsb_mode} ]] || vstacklet::backup::die "use one of --backup, --backup-check, --restore and --backup-schedule at a time. Nothing was changed."
			vsb_mode="${1#--}"
			if [[ $1 == --backup-check ]] && (($# > 1)) && [[ $2 != -* ]]; then
				vstacklet::backup::setname "$1" "$2"
				shift
			elif [[ $1 == --restore ]]; then
				vstacklet::backup::need "$@"
				vstacklet::backup::setname "$1" "$2"
				shift
			elif [[ $1 == --backup-schedule ]]; then
				vstacklet::backup::need "$@"
				[[ $2 == off || $2 =~ ^([01][0-9]|2[0-3]):[0-5][0-9]$ ]] || vstacklet::backup::die "--backup-schedule takes a time of day as HH:MM (for example 02:30), or off. Nothing was changed."
				vsb_time="$2"
				shift
			fi
			shift
			;;
		--backup-db)
			vstacklet::backup::need "$@"
			[[ $2 == none || $2 =~ ^[A-Za-z0-9_]{1,63}$ ]] || vstacklet::backup::die "--backup-db takes a database name of letters, digits and _ (63 at most), or none. Nothing was changed."
			vsb_dbs+=("$2")
			shift 2
			;;
		--backup-dir)
			vstacklet::backup::need "$@"
			vstacklet::backup::dirok "$2"
			vsb_dirs+=("$2")
			shift 2
			;;
		--backup-keep)
			vstacklet::backup::need "$@"
			if ! [[ $2 =~ ^[0-9]{1,3}$ ]] || ((10#$2 < 1 || 10#$2 > 365)); then vstacklet::backup::die "--backup-keep takes how many backups to keep, from 1 to 365. Nothing was changed."; fi
			vsb_keep="$((10#$2))"
			shift 2
			;;
		--backup-remote)
			vstacklet::backup::need "$@"
			[[ $2 =~ ^[A-Za-z0-9_][A-Za-z0-9_.-]{0,63}:[A-Za-z0-9_./-]{0,200}$ && $2 != *..* ]] || vstacklet::backup::die "--backup-remote takes an rclone remote and path, such as offsite:vstacklet (letters, digits and _ . - /). Nothing was changed."
			vsb_remote="$2"
			shift 2
			;;
		*)
			vstacklet::backup::die "${1} cannot go with the backup commands; run --backup, --backup-check, --restore or --backup-schedule with only the --backup- options. Nothing was changed."
			;;
		esac
	done
	[[ -n ${vsb_mode} ]] || vstacklet::backup::die "the --backup- options go with --backup or --backup-schedule. Nothing was changed."
	if [[ ${vsb_mode} == backup-check || ${vsb_mode} == restore || ${vsb_time} == off ]]; then
		if ((${#vsb_dbs[@]} + ${#vsb_dirs[@]})) || [[ -n ${vsb_keep}${vsb_remote} ]]; then vstacklet::backup::die "--${vsb_mode}${vsb_time:+ ${vsb_time}} takes no other options. Nothing was changed."; fi
	fi
	if [[ ${vsb_dbs[0]-} == none && ${vsb_dirs[0]-} == none ]]; then vstacklet::backup::die "--backup-db none with --backup-dir none leaves nothing to back up. Nothing was changed."; fi
	if ((${#vsb_dbs[@]} > 1)) && printf '%s\n' "${vsb_dbs[@]}" | grep -qx none; then vstacklet::backup::die "--backup-db none cannot go with database names. Nothing was changed."; fi
	if ((${#vsb_dirs[@]} > 1)) && printf '%s\n' "${vsb_dirs[@]}" | grep -qx none; then vstacklet::backup::die "--backup-dir none cannot go with folders. Nothing was changed."; fi
	for d in "${vsb_dirs[@]}"; do
		for e in "${vsb_dirs[@]}"; do
			[[ ${e} == "${d}"/* ]] && vstacklet::backup::die "--backup-dir ${d} holds ${e}, also given; give the outer folder only. Nothing was changed."
		done
	done
	if (($(printf '%s\n' "${vsb_dbs[@]}" "${vsb_dirs[@]}" | sort | uniq -d | grep -c .))); then vstacklet::backup::die "a database or folder is given twice. Nothing was changed."; fi
	return 0
}

vstacklet::backup::need() {
	if (($# < 2)) || [[ -z $2 || $2 == -* ]]; then vstacklet::backup::die "option '$1' needs a value. Nothing was changed."; fi
}

vstacklet::backup::setname() {
	[[ $2 =~ ^[0-9]{8}T[0-9]{6}Z$ ]] || vstacklet::backup::die "$1 takes a backup's name, the UTC time it was taken (for example 20261201T023000Z); ls ${vsb_root} lists them. Nothing was changed."
	vsb_set="$2"
}

# @script-note: a folder to back up: an absolute path of plain parts, outside the system's own folders, /root and /backup (a restore replaces the whole folder, so a system folder is never one)
vstacklet::backup::dirok() {
	local d="$1" p
	[[ ${d} == none ]] && return 0
	[[ ${#d} -le 200 && ${d} =~ ^(/[A-Za-z0-9][A-Za-z0-9._-]*)+$ && ${d} != *..* ]] || vstacklet::backup::die "--backup-dir takes an absolute folder of letters, digits and . _ - (for example /var/www or /srv/app). Nothing was changed."
	for p in /backup /bin /boot /dev /etc /lib /lib32 /lib64 /libx32 /proc /root /run /sbin /snap /sys /tmp /usr /var/backups /var/cache /var/lib /var/log /var/tmp /opt/vstacklet; do
		[[ ${d} == "${p}" || ${d} == "${p}"/* ]] && vstacklet::backup::die "--backup-dir ${d}: ${p} and the folders in it are the system's or vStacklet's own and are not backed up as a folder (vStacklet's configuration is in every backup). Nothing was changed."
	done
	[[ ${d} == /var || ${d} == /opt || ${d} == /home || ${d} == /srv || ${d} == /mnt || ${d} == /media ]] && vstacklet::backup::die "--backup-dir ${d}: name the folder inside it to back up (for example /var/www). Nothing was changed."
	return 0
}

# @script-note: one backup, check or restore at a time; the lock is in /run/vstacklet, root's only (in the shared /run/lock another user could take it first and stop every backup), and never outlives a reboot
vstacklet::backup::lock() {
	[[ -L /run/vstacklet ]] && vstacklet::backup::die "/run/vstacklet is a symbolic link. Nothing was changed."
	if ! install -d -m 700 -o root -g root /run/vstacklet || [[ $(stat -c '%u %a' /run/vstacklet) != "0 700" ]]; then vstacklet::backup::die "cannot make /run/vstacklet root's only. Nothing was changed."; fi
	exec 8>/run/vstacklet/backup.lock || vstacklet::backup::die "cannot open /run/vstacklet/backup.lock."
	flock -n 8 || vstacklet::backup::die "another vStacklet backup, check or restore is running; wait for it to finish. Nothing was changed."
	# @script-note: with the lock held, a work folder left in /backup/vstacklet is from a run that stopped; it is removed
	if [[ -d ${vsb_root} && ! -L ${vsb_root} ]]; then rm -rf -- "${vsb_root}"/.work-* "${vsb_root}/.rclone.err"; fi
}

# @script-note: /backup and /backup/vstacklet are root's only, whatever made them (the bootstrap makes /backup under umask 022)
vstacklet::backup::folders() {
	local p
	for p in /backup "${vsb_root}"; do
		[[ -L ${p} ]] && vstacklet::backup::die "${p} is a symbolic link; backups go to a real folder. Nothing was changed."
		if [[ -e ${p} && ! -d ${p} ]]; then vstacklet::backup::die "${p} is not a folder. Nothing was changed."; fi
		if ! { mkdir -p "${p}" && chown root:root "${p}" && chmod 700 "${p}"; }; then vstacklet::backup::die "cannot make ${p} root's only (mode 700)."; fi
	done
}

# @script-note: the work folder: private (mktemp -d, mode 700), inside /backup/vstacklet so a finished backup is moved into place by a rename; gpg's own home is in it, so the server's keyrings are never used or changed
vstacklet::backup::workdir() {
	vsb_work="$(mktemp -d "${vsb_root}/.work-XXXXXX")" || vstacklet::backup::die "cannot make a private work folder in ${vsb_root}."
	mkdir -m 700 "${vsb_work}/gnupg" || vstacklet::backup::die "cannot make a private work folder in ${vsb_root}."
}

##################################################################################
# @name: vstacklet::backup::key
# @description: The encryption key: /root/vstacklet/backup.key, owned by root, mode 600, made from 48 random bytes the first time a backup is taken; it is never the database password. With "make" a missing key is made; otherwise a missing key stops the command.
##################################################################################
vstacklet::backup::key() {
	declare -g vsb_newkey=""
	[[ -L ${vsb_key} ]] && vstacklet::backup::die "${vsb_key} is a symbolic link; the key must be a file. Nothing was changed."
	if [[ ! -e ${vsb_key} ]]; then
		[[ ${1-} == make ]] || vstacklet::backup::die "the backup key ${vsb_key} is missing, and no backup can be decrypted without it. Put your copy of the key back (owned by root, mode 600), then run this again. Nothing was changed."
		[[ -d /root/vstacklet && ! -L /root/vstacklet ]] || vstacklet::backup::die "/root/vstacklet is missing; it holds the backup key."
		# @script-note: the key is written by a redirect, never passed as an argument
		(umask 077 && head -c 48 /dev/urandom | base64 -w 0 >"${vsb_key}.new" && printf '\n' >>"${vsb_key}.new" && mv -f "${vsb_key}.new" "${vsb_key}") || { rm -f "${vsb_key}.new"; vstacklet::backup::die "cannot write the backup key ${vsb_key}."; }
		vsb_newkey=1
	fi
	[[ -f ${vsb_key} && $(stat -c '%u %a' "${vsb_key}") =~ ^0\ [46]00$ ]] || vstacklet::backup::die "${vsb_key} must be a file owned by root and readable by root only (chown root:root ${vsb_key} && chmod 600 ${vsb_key}). Nothing was changed."
	(($(head -n 1 "${vsb_key}" | wc -c) > 32)) || vstacklet::backup::die "${vsb_key} holds no key (its first line must be the key). Nothing was changed."
}

# @script-note: encrypts stdin to stdout; the key is read from its file (--passphrase-file), never from a command's arguments
vstacklet::backup::seal() {
	gpg --batch --yes --quiet --no-tty --homedir "${vsb_work}/gnupg" --pinentry-mode loopback --passphrase-file "${vsb_key}" --no-symkey-cache --symmetric --cipher-algo AES256 --s2k-digest-algo SHA512 --s2k-mode 3 --s2k-count 65011712 --compress-algo none --output -
}

# @script-note: decrypts stdin to stdout; gpg fails on a wrong key or a changed file (its integrity check)
vstacklet::backup::open() {
	gpg --batch --quiet --no-tty --homedir "${vsb_work}/gnupg" --pinentry-mode loopback --passphrase-file "${vsb_key}" --no-symkey-cache --decrypt
}

##################################################################################
# @name: vstacklet::backup::engine
# @description: Sets vsb_engine (mariadb or mysql, the database server vStacklet installed, or empty), its client and its dump tool. Every call signs in as root through the socket (or as the admin account in /root/.my.cnf where -mariadbU or -mysqlU made one), so no password is ever in a command's arguments.
##################################################################################
vstacklet::backup::engine() {
	declare -g vsb_engine="" vsb_client="" vsb_dump="" vsb_version=""
	if [[ $(dpkg-query -W -f='${db:Status-Status}' mariadb-server 2>/dev/null) == installed ]]; then
		vsb_engine=mariadb vsb_client=mariadb vsb_dump=mariadb-dump
	elif [[ $(dpkg-query -W -f='${db:Status-Status}' mysql-community-server 2>/dev/null) == installed || $(dpkg-query -W -f='${db:Status-Status}' mysql-server 2>/dev/null) == installed ]]; then
		vsb_engine=mysql vsb_client=mysql vsb_dump=mysqldump
	fi
	[[ -n ${vsb_engine} ]] || return 0
	vsb_version="$(vstacklet::backup::sql 'SELECT VERSION();')" || vstacklet::backup::die "${vsb_engine} does not answer root through its socket (is it running? systemctl status ${vsb_engine}). Nothing was changed."
}

##################################################################################
# @name: vstacklet::backup::pgengine
# @description: Sets vsb_pg (postgresql when vStacklet's PostgreSQL is installed, or empty), the port of its one cluster (main), its version and the folder of its own pg_dump and pg_restore. Every call signs in as postgres through the socket (peer), so no password is ever used or shown.
##################################################################################
vstacklet::backup::pgengine() {
	declare -g vsb_pg="" vsb_pg_port="" vsb_pg_version="" vsb_pg_bin=""
	[[ $(dpkg-query -W -f='${db:Status-Status}' postgresql-common 2>/dev/null) == installed ]] || return 0
	command -v pg_lsclusters >/dev/null 2>&1 || return 0
	local ver name port st
	read -r ver name port st _ < <(pg_lsclusters -h 2>/dev/null | awk '$2 == "main"' | head -n 1)
	[[ ${ver} =~ ^[0-9]{1,3}$ && ${port} =~ ^[0-9]{1,5}$ ]] || return 0
	[[ -x /usr/lib/postgresql/${ver}/bin/pg_dump && -x /usr/lib/postgresql/${ver}/bin/pg_restore ]] || vstacklet::backup::die "PostgreSQL ${ver}'s pg_dump or pg_restore is missing (/usr/lib/postgresql/${ver}/bin). Nothing was changed."
	vsb_pg=postgresql vsb_pg_port="${port}" vsb_pg_bin="/usr/lib/postgresql/${ver}/bin"
	[[ ${st} == online* ]] || vstacklet::backup::die "PostgreSQL ${ver}/main is ${st:-not running} (systemctl status postgresql). Nothing was changed."
	vsb_pg_version="$(vstacklet::backup::pgsql 'SHOW server_version;')" || vstacklet::backup::die "PostgreSQL does not answer postgres through its socket (is it running? systemctl status postgresql). Nothing was changed."
	vsb_pg_version="${vsb_pg_version%% *}"
}

# @script-note: SQL for PostgreSQL on stdin as postgres through the socket, never in arguments; rows unaligned, fields split by a tab, no column names; $2 is the database (postgres by default)
vstacklet::backup::pgsql() {
	printf '%s\n' "$1" | (cd / && runuser -u postgres -- psql -X -q -A -t -F $'\t' -v ON_ERROR_STOP=1 -p "${vsb_pg_port}" -d "${2:-postgres}")
}

# @script-note: loads a plain SQL script from stdin into PostgreSQL database $1, as postgres through the socket, stopping at the first error
vstacklet::backup::pgload() {
	(cd / && runuser -u postgres -- psql -X -q -v ON_ERROR_STOP=1 -p "${vsb_pg_port}" -d "$1" "${@:2}")
}

# @script-note: prints the backup's notes about PostgreSQL roles, memberships and settings it left out, from the lines in file $1
vstacklet::backup::pgnotes() {
	local x
	grep -E '^pg(set|member)?skipped ' "$1" | while IFS= read -r x; do
		case "${x}" in
		pgskipped\ *) x="${x#pgskipped }" && vstacklet::backup::say "note: PostgreSQL role ${x%%: *} is not in the backup: ${x#*: }." ;;
		*) x="${x#* }" && vstacklet::backup::say "note: PostgreSQL role ${x%%: *}: ${x#*: }." ;;
		esac
	done
	return 0
}

# @script-note: SQL on stdin, never in arguments; prints raw rows without column names
vstacklet::backup::sql() {
	printf '%s\n' "$1" | "${vsb_client}" --protocol=socket --batch --skip-column-names --raw
}

# @script-note: the databases a backup takes: those named (from MariaDB or MySQL, PostgreSQL, or both where both have the name), or every database except the servers' own
vstacklet::backup::databases() {
	declare -ga vsb_take_dbs=() vsb_take_pgdbs=()
	local n all="" pgall="" found
	[[ ${vsb_dbs[0]-} == none ]] && return 0
	if [[ -n ${vsb_engine} ]]; then all="$(vstacklet::backup::sql 'SHOW DATABASES;')" || vstacklet::backup::die "cannot list the ${vsb_engine} databases."; fi
	if [[ -n ${vsb_pg-} ]]; then pgall="$(vstacklet::backup::pgsql 'SELECT datname FROM pg_database WHERE datallowconn ORDER BY 1;')" || vstacklet::backup::die "cannot list the PostgreSQL databases."; fi
	if ((${#vsb_dbs[@]})); then
		[[ -n ${vsb_engine}${vsb_pg-} ]] || vstacklet::backup::die "--backup-db names a database, but no MariaDB, MySQL or PostgreSQL server from vStacklet is installed. Nothing was changed."
		for n in "${vsb_dbs[@]}"; do
			found=0
			if [[ -n ${vsb_engine} ]] && printf '%s\n' "${all}" | grep -qxF -- "${n}"; then vsb_take_dbs+=("${n}") && found=1; fi
			if [[ -n ${vsb_pg-} ]] && printf '%s\n' "${pgall}" | grep -qxF -- "${n}"; then
				case "${n}" in postgres | template0 | template1) ((found)) || vstacklet::backup::die "${n} is PostgreSQL's own database and is never backed up (a restore would have to drop it); move your tables to a database of their own. Nothing was changed." ;; *) vsb_take_pgdbs+=("${n}") && found=1 ;; esac
			fi
			((found)) || vstacklet::backup::die "there is no database named ${n}. Nothing was changed."
		done
		return 0
	fi
	while IFS= read -r n; do
		case "${n}" in information_schema | performance_schema | mysql | sys | vstacklet_check_* | "") continue ;; esac
		if [[ ${n} =~ ^[A-Za-z0-9_]{1,63}$ ]]; then vsb_take_dbs+=("${n}"); else vstacklet::backup::say "warning: the database '${n}' is left out: its name has characters other than letters, digits and _ (or more than 63); back it up with ${vsb_dump} yourself."; fi
	done <<<"${all}"
	# @script-note: PostgreSQL's own databases (postgres, template0, template1) are left out, as MariaDB's and MySQL's are; tables kept in postgres are named, since they are not in the backup
	if [[ -n ${vsb_pg-} ]]; then
		n="$(vstacklet::backup::pgsql "SELECT COUNT(*) FROM pg_class c JOIN pg_namespace s ON s.oid = c.relnamespace WHERE c.relkind IN ('r', 'p') AND c.relpersistence <> 't' AND s.nspname NOT IN ('pg_catalog', 'information_schema') AND s.nspname NOT LIKE 'pg\_toast%';" postgres)"
		[[ ${n} =~ ^[0-9]+$ ]] && ((n > 0)) && vstacklet::backup::say "warning: PostgreSQL's own database postgres holds ${n} tables, and it is never backed up; move them to a database of their own (runuser -u postgres -- createdb --owner <role> <name>, then pg_dump and load them there)."
	fi
	while IFS= read -r n; do
		case "${n}" in postgres | template0 | template1 | vstacklet_check_* | "") continue ;; esac
		if [[ ${n} =~ ^[A-Za-z0-9_]{1,63}$ ]]; then vsb_take_pgdbs+=("${n}"); else vstacklet::backup::say "warning: the PostgreSQL database '${n}' is left out: its name has characters other than letters, digits and _; back it up with pg_dump yourself."; fi
	done <<<"${pgall}"
	return 0
}

# @script-note: the mount points inside folder $1, not $1 itself, one per line (findmnt writes a space as \x20)
vstacklet::backup::mounts_in() {
	local m
	while IFS= read -r m; do
		m="$(printf '%b' "${m}")"
		[[ ${m} == "$1"/* ]] && printf '%s\n' "${m}"
	done < <(findmnt -rn -o TARGET 2>/dev/null)
	return 0
}

# @script-note: the folders a backup takes: those named, or /var/www where it exists
vstacklet::backup::directories() {
	declare -ga vsb_take_dirs=()
	local d
	[[ ${vsb_dirs[0]-} == none ]] && return 0
	if ((${#vsb_dirs[@]})); then
		for d in "${vsb_dirs[@]}"; do
			[[ -d ${d} && ! -L ${d} ]] || vstacklet::backup::die "--backup-dir ${d} is not a folder on this server. Nothing was changed."
			vsb_take_dirs+=("${d}")
		done
		return 0
	fi
	[[ -d /var/www && ! -L /var/www ]] && vsb_take_dirs+=(/var/www)
	# @script-note: tar stays on one file system, so a disk mounted inside a folder would be left out without a word; the backup stops and names it
	local m
	for d in "${vsb_take_dirs[@]}"; do
		m="$(vstacklet::backup::mounts_in "${d}")"
		[[ -z ${m} ]] || vstacklet::backup::die "${d} holds another file system mounted at ${m//$'\n'/, }, which a backup of ${d} would leave out; back that up separately (a backup of its own with --backup-dir naming it), or choose folders without mounts inside. Nothing was changed."
	done
	return 0
}

# @script-note: the accounts that hold grants on the databases taken (the server's own accounts and accounts with grants on every database left out), as CREATE USER IF NOT EXISTS and GRANT lines, so a restore on a rebuilt server brings back a site's own database user with its password hash
vstacklet::backup::accounts() {
	local list u h g line db keep q
	local -a grants=()
	# @script-note: every account, and every grant row in mysql.db (a row can outlive its account); an account with privileges on every database is named as left out
	list="$(vstacklet::backup::sql "SELECT User, Host FROM mysql.user WHERE User <> '' UNION SELECT User, Host FROM mysql.db WHERE User <> '' ORDER BY 1, 2;")" || return 1
	while IFS=$'\t' read -r u h; do
		[[ -n ${u} ]] || continue
		case "${u}" in root | mysql | mysql.* | mariadb.sys | debian-sys-maint | healthcheck) continue ;; esac
		[[ ${u} =~ ^[A-Za-z0-9_.-]{1,80}$ && ${h} =~ ^[A-Za-z0-9_.%:-]{1,255}$ ]] || continue
		# @script-note: a grant row left behind by an account removed by hand has no account to show; it is skipped, not a reason to stop every backup
		if ! g="$(vstacklet::backup::sql "SHOW GRANTS FOR '${u}'@'${h}';" 2>/dev/null)"; then printf 'skipped %s@%s: a grant row with no account behind it\n' "${u}" "${h}" >>"${vsb_work}/skipped"; continue; fi
		keep=1 grants=()
		while IFS= read -r line; do
			# @script-note: an account with privileges on every database is the server's own (an admin account); the USAGE line is left out, since MariaDB's carries the password hash and would reset an existing account's password
			if [[ ${line} == *" ON *.* "* && ${line} != "GRANT USAGE ON *.* "* ]]; then keep=0; fi
			for db in "${vsb_take_dbs[@]}"; do
				if [[ ${line} == *" ON \`${db}\`.* "* || ${line} == *" ON \`${db//_/\\_}\`.* "* ]]; then grants+=("${line}") && break; fi
			done
		done <<<"${g}"
		if ((keep == 0)); then printf 'skipped %s@%s: it has privileges on every database; recreate it by hand if a site signs in with it\n' "${u}" "${h}" >>"${vsb_work}/skipped"; continue; fi
		((${#grants[@]})) || continue
		q="SHOW CREATE USER '${u}'@'${h}';"
		[[ ${vsb_engine} == mysql ]] && q="SET print_identified_with_as_hex = ON; ${q}"
		line="$(vstacklet::backup::sql "${q}")" || return 1
		[[ ${line} == "CREATE USER "* ]] || return 1
		printf '%s;\n' "CREATE USER IF NOT EXISTS ${line#CREATE USER }" "${grants[@]}"
	done <<<"${list}"
	return 0
}

# @script-note: PostgreSQL's roles, other than postgres and its own pg_ roles, as statements that create a role only where it is missing (so a restore never changes an existing role's password or settings), with its password hash, attributes and own settings, then its memberships where they are missing; a superuser, replication or BYPASSRLS role is left out and named, as MariaDB's and MySQL's accounts with privileges on every database are, and so is a membership in a pg_ role that reads or writes every table or reaches the server's files or programs. Each kept role's name goes to ${vsb_work}/pgkept for the manifest.
vstacklet::backup::pgroles() {
	local list n su rep byp inh cr cd lg cl pw vu a m r rset g
	local -a kept=()
	: >"${vsb_work}/pgkept"
	list="$(vstacklet::backup::pgsql "SELECT rolname, rolsuper, rolreplication, rolbypassrls, rolinherit, rolcreaterole, rolcreatedb, rolcanlogin, rolconnlimit, coalesce(rolpassword, '-'), coalesce(to_char(rolvaliduntil AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS'), '-') FROM pg_authid WHERE rolname <> 'postgres' AND rolname !~ '^pg_' ORDER BY 1;")" || return 1
	while IFS=$'\t' read -r n su rep byp inh cr cd lg cl pw vu; do
		[[ -n ${n} ]] || continue
		if ! [[ ${n} =~ ^[A-Za-z0-9_]{1,63}$ ]]; then printf 'pgskipped %s: its name has characters other than letters, digits and _\n' "${n//[^A-Za-z0-9_.-]/?}" >>"${vsb_work}/skipped"; continue; fi
		if [[ ${su} == t || ${rep} == t || ${byp} == t ]]; then printf 'pgskipped %s: it is a superuser, replication or BYPASSRLS role; recreate it by hand if a site signs in with it\n' "${n}" >>"${vsb_work}/skipped"; continue; fi
		[[ ${cl} =~ ^-?[0-9]{1,9}$ ]] || return 1
		# @script-note: only a SCRAM or md5 hash is copied (no quote can be in either); a role without a password stays without one
		if [[ ${pw} != - && ! ${pw} =~ ^SCRAM-SHA-256\$[0-9]{1,7}:[A-Za-z0-9+/=]{1,200}\$[A-Za-z0-9+/=]{1,200}:[A-Za-z0-9+/=]{1,200}$ && ! ${pw} =~ ^md5[0-9a-f]{32}$ ]]; then return 1; fi
		[[ ${vu} == - || ${vu} =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}\ [0-9]{2}:[0-9]{2}:[0-9]{2}$ ]] || return 1
		a="$([[ ${lg} == t ]] && echo LOGIN || echo NOLOGIN) $([[ ${inh} == t ]] && echo INHERIT || echo NOINHERIT) $([[ ${cr} == t ]] && echo CREATEROLE || echo NOCREATEROLE) $([[ ${cd} == t ]] && echo CREATEDB || echo NOCREATEDB) CONNECTION LIMIT ${cl}"
		[[ ${pw} != - ]] && a+=" PASSWORD '${pw}'"
		[[ ${vu} != - ]] && a+=" VALID UNTIL '${vu}+00'"
		# @script-note: the role's own settings (ALTER ROLE ... SET), rendered as pg_dump renders them and run only when the role is created, so an existing role keeps its own; settings holding the block's dollar tag are left out and named
		rset="$(vstacklet::backup::pgsql "SELECT $(vstacklet::backup::pgset_sql "format('ALTER ROLE %I SET %I TO ', r.rolname, kv.k)") FROM pg_db_role_setting t JOIN pg_roles r ON r.oid = t.setrole, LATERAL unnest(t.setconfig) c, LATERAL (SELECT split_part(c, '=', 1) AS k, substr(c, strpos(c, '=') + 1) AS v) kv WHERE t.setdatabase = 0 AND r.rolname = '${n}';")" || return 1
		# shellcheck disable=SC2016 # PostgreSQL's dollar quote, not a shell expansion
		if [[ ${rset} == *'$vstacklet$'* ]]; then printf 'pgsetskipped %s: its own settings hold text vStacklet cannot carry; the role is in the backup without them, so set them again by hand\n' "${n}" >>"${vsb_work}/skipped"; rset=""; fi
		# shellcheck disable=SC2016 # PostgreSQL's dollar quotes, not shell expansions
		printf 'DO $vstacklet$ BEGIN IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = %s) THEN CREATE ROLE "%s" WITH %s;\n%s\nEND IF; END $vstacklet$;\n' "'${n}'" "${n}" "${a}" "${rset}"
		kept+=("${n}")
		printf '%s\n' "${n}" >>"${vsb_work}/pgkept"
	done <<<"${list}"
	# @script-note: a membership of a kept role in another kept role or in one of PostgreSQL's own pg_ roles, with its ADMIN, INHERIT and SET options (written TRUE or FALSE: a boolean's own text, t or f, is not GRANT's syntax), granted only where the pair has no membership yet (an existing one is left as it is); memberships that carry superuser-level power or every table are left out and named
	list="$(vstacklet::backup::pgsql "SELECT r.rolname, m.rolname, format('DO \$vstacklet\$ BEGIN IF NOT EXISTS (SELECT 1 FROM pg_auth_members WHERE roleid = %L::regrole AND member = %L::regrole) THEN GRANT %I TO %I WITH ADMIN %s, INHERIT %s, SET %s; END IF; END \$vstacklet\$;', quote_ident(r.rolname), quote_ident(m.rolname), r.rolname, m.rolname, CASE WHEN am.admin_option THEN 'TRUE' ELSE 'FALSE' END, CASE WHEN am.inherit_option THEN 'TRUE' ELSE 'FALSE' END, CASE WHEN am.set_option THEN 'TRUE' ELSE 'FALSE' END) FROM pg_auth_members am JOIN pg_roles r ON r.oid = am.roleid JOIN pg_roles m ON m.oid = am.member ORDER BY 1, 2, am.oid;")" || return 1
	while IFS=$'\t' read -r r m g; do
		[[ " ${kept[*]} " == *" ${m} "* ]] || continue
		case "${r}" in pg_read_all_data | pg_write_all_data | pg_read_server_files | pg_write_server_files | pg_execute_server_program)
			printf 'pgmemberskipped %s: its membership in %s was left out: it reaches every table or the server'"'"'s files or programs; grant it again by hand\n' "${m}" "${r}" >>"${vsb_work}/skipped"
			continue ;;
		esac
		if [[ " ${kept[*]} " == *" ${r} "* || ${r} =~ ^pg_[a-z_]{1,60}$ ]]; then printf '%s\n' "${g}"; else printf 'pgmemberskipped %s: its membership in %s was left out: %s is not in the backup; grant it again by hand\n' "${m}" "${r//[^A-Za-z0-9_.-]/?}" "${r//[^A-Za-z0-9_.-]/?}" >>"${vsb_work}/skipped"; fi
	done <<<"${list}"
	return 0
}

# @script-note: the SQL expression that renders one setting row (kv.k and kv.v) as the end of an ALTER statement whose start is $1, as pg_dump renders it: a list setting (search_path, temp_tablespaces, local_preload_libraries, session_preload_libraries) split into its elements, each a quoted literal (an empty list as ''), anything else as one quoted literal
vstacklet::backup::pgset_sql() {
	local v
	v="$(
		cat <<'SQL'
CASE WHEN kv.k IN ('search_path', 'temp_tablespaces', 'local_preload_libraries', 'session_preload_libraries') THEN coalesce((SELECT string_agg(quote_literal(CASE WHEN left(x.e[1], 1) = '"' THEN replace(substr(x.e[1], 2, length(x.e[1]) - 2), '""', '"') ELSE x.e[1] END), ', ' ORDER BY x.o) FROM regexp_matches(kv.v, '"(?:[^"]|"")*"|[^", ]+', 'g') WITH ORDINALITY AS x(e, o)), quote_literal('')) ELSE quote_literal(kv.v) END
SQL
	)"
	printf '%s' "$1 || ${v} || ';'"
}

# @script-note: a PostgreSQL database's own settings, comment and grants, which a dump without --create leaves out: ALTER DATABASE ... SET, ALTER ROLE ... IN DATABASE ... SET, COMMENT ON DATABASE and, when its grants are not the default, REVOKE ALL FROM PUBLIC and each grant. The database is named by the psql variable vsdb, so the same file is tried on the scratch database and run on the restored one, in one transaction.
vstacklet::backup::pgdbprops() {
	local n="$1"
	vstacklet::backup::pgsql "SELECT $(vstacklet::backup::pgset_sql "CASE WHEN t.setrole = 0 THEN format('ALTER DATABASE :\"vsdb\" SET %I TO ', kv.k) ELSE format('ALTER ROLE %I IN DATABASE :\"vsdb\" SET %I TO ', r.rolname, kv.k) END") FROM pg_db_role_setting t JOIN pg_database d ON d.oid = t.setdatabase LEFT JOIN pg_roles r ON r.oid = t.setrole, LATERAL unnest(t.setconfig) c, LATERAL (SELECT split_part(c, '=', 1) AS k, substr(c, strpos(c, '=') + 1) AS v) kv WHERE d.datname = '${n}';" || return 1
	vstacklet::backup::pgsql "SELECT format('COMMENT ON DATABASE :\"vsdb\" IS %L;', shobj_description(oid, 'pg_database')) FROM pg_database WHERE datname = '${n}' AND shobj_description(oid, 'pg_database') IS NOT NULL;" || return 1
	vstacklet::backup::pgsql "SELECT 'REVOKE ALL ON DATABASE :\"vsdb\" FROM PUBLIC;' FROM pg_database WHERE datname = '${n}' AND datacl IS NOT NULL;" || return 1
	vstacklet::backup::pgsql "SELECT format('GRANT %s ON DATABASE :\"vsdb\" TO %s%s;', a.privilege_type, CASE WHEN a.grantee = 0 THEN 'PUBLIC' ELSE quote_ident(pg_get_userbyid(a.grantee)) END, CASE WHEN a.is_grantable THEN ' WITH GRANT OPTION' ELSE '' END) FROM pg_database d, LATERAL aclexplode(d.datacl) a WHERE d.datname = '${n}' AND a.grantee <> d.datdba ORDER BY a.grantee, a.privilege_type;" || return 1
}

# @script-note: the roles a PostgreSQL database needs (owners of its objects, roles granted on them or on the database, roles with settings in it), other than postgres and PostgreSQL's own pg_ roles, from PostgreSQL's own record of them (pg_shdepend); printed as a comma list, - for none, or ! when one has a name vStacklet does not carry
vstacklet::backup::pgneeds() {
	local n="$1" l
	l="$(vstacklet::backup::pgsql "SELECT DISTINCT r.rolname FROM pg_shdepend d JOIN pg_roles r ON r.oid = d.refobjid WHERE d.refclassid = 'pg_authid'::regclass AND (d.dbid = (SELECT oid FROM pg_database WHERE datname = current_database()) OR (d.dbid = 0 AND d.classid = 'pg_database'::regclass AND d.objid = (SELECT oid FROM pg_database WHERE datname = current_database()))) UNION SELECT r.rolname FROM pg_db_role_setting t JOIN pg_roles r ON r.oid = t.setrole WHERE t.setdatabase = (SELECT oid FROM pg_database WHERE datname = current_database()) ORDER BY 1;" "${n}")" || return 1
	l="$(grep -vxE 'postgres|pg_[a-z_]+' <<<"${l}" | grep -v '^$')"
	if [[ -z ${l} ]]; then printf -- '-\n'; elif grep -qvxE '[A-Za-z0-9_]{1,63}' <<<"${l}"; then printf '!\n'; else tr '\n' ',' <<<"${l}" | sed 's/,$//'; printf '\n'; fi
}

# @script-note: true when the role $1 is on this server or is one of the backup's own roles (its pgrole lines in the manifest, never a text search of the roles file)
vstacklet::backup::pghasrole() {
	[[ $1 == postgres ]] && return 0
	grep -qxF -- "pgrole $1" "${vsb_man}" && return 0
	[[ $(vstacklet::backup::pgsql "SELECT count(*) FROM pg_roles WHERE rolname = '$1';") == 1 ]]
}

# @script-note: checks that every role PostgreSQL database number $1 needs is on this server or among the backup's roles; vsb_why says which is missing
vstacklet::backup::pgneeds_ok() {
	local needs x
	vsb_why=""
	needs="$(sed -n "s/^pgneeds $1 //p" "${vsb_man}")"
	[[ -n ${needs} ]] || { vsb_why="the backup records no roles line for it"; return 1; }
	[[ ${needs} == - ]] && return 0
	[[ ${needs} == '!' ]] && { vsb_why="it needs a role whose name holds characters other than letters, digits and _, which vStacklet's backups do not carry; restore it with pg_restore yourself"; return 1; }
	for x in ${needs//,/ }; do
		vstacklet::backup::pghasrole "${x}" && continue
		vsb_why="it needs the role ${x}, which is not on this server and not in the backup (a superuser, replication or BYPASSRLS role is never in a backup); create it first (runuser -u postgres -- createuser ${x}), then run this again"
		return 1
	done
	return 0
}

##################################################################################
# @name: vstacklet::backup::take
# @description: Takes one backup into a new folder /backup/vstacklet/<UTC time>: each database dumped by root through the socket (one transaction, routines, events and triggers), the accounts that hold grants on them, each folder as a tar archive with owners and modes, and the configuration vStacklet writes, every file compressed and encrypted on the way to disk, so no plain copy is ever written; then SHA256SUMS. Built in the private work folder and renamed into place only when whole. Sets vsb_stamp to the backup's name.
# @arg: $1 - a note for the manifest (for example "before restoring <time>")
##################################################################################
vstacklet::backup::take() {
	local - stamp part i=0 n rc tables count d cfg=() p cs co
	local -a st=()
	set -o pipefail
	stamp="$(date -u +%Y%m%dT%H%M%SZ)"
	while [[ -e ${vsb_root}/${stamp} ]]; do sleep 1 && stamp="$(date -u +%Y%m%dT%H%M%SZ)"; done
	vstacklet::backup::workdir
	part="${vsb_work}/set"
	mkdir -m 700 "${part}" || vstacklet::backup::die "cannot write to ${vsb_work}."
	{
		printf 'format=1\ncreated=%s\nhost=%s\nvstacklet=%s\nengine=%s %s\nnote=%s\n' "${stamp}" "$(hostname)" "$(awk '/^# @version:/ {print $3; exit}' "${vstacklet_base_path}/setup/vstacklet-server-stack.sh" 2>/dev/null)" "${vsb_engine:-none}" "${vsb_version}" "${1-}"
		[[ -n ${vsb_pg-} ]] && printf 'pg=%s\n' "${vsb_pg_version}"
	} >"${part}/manifest"
	for n in "${vsb_take_dbs[@]}"; do
		i=$((i + 1))
		vstacklet::backup::say "database ${n} ..."
		tables="$(vstacklet::backup::sql "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema = '${n}';")" || vstacklet::backup::die "cannot read database ${n}."
		IFS=$'\t' read -r cs co < <(vstacklet::backup::sql "SELECT DEFAULT_CHARACTER_SET_NAME, DEFAULT_COLLATION_NAME FROM information_schema.SCHEMATA WHERE SCHEMA_NAME = '${n}';")
		[[ ${cs} =~ ^[a-z0-9_]{1,64}$ && ${co} =~ ^[a-z0-9_]{1,64}$ ]] || vstacklet::backup::die "cannot read the character set of database ${n}."
		if [[ ${vsb_engine} == mysql ]]; then
			"${vsb_dump}" --protocol=socket --single-transaction --routines --events --triggers --hex-blob --default-character-set=utf8mb4 --skip-dump-date --set-gtid-purged=OFF "${n}" | gzip -6 | vstacklet::backup::seal >"${part}/db-${i}.sql.gz.gpg"
		else
			"${vsb_dump}" --protocol=socket --single-transaction --routines --events --triggers --hex-blob --default-character-set=utf8mb4 --skip-dump-date "${n}" | gzip -6 | vstacklet::backup::seal >"${part}/db-${i}.sql.gz.gpg"
		fi
		st=("${PIPESTATUS[@]}")
		[[ ${st[*]} == "0 0 0" ]] || vstacklet::backup::die "the dump of database ${n} failed (${vsb_dump}, gzip and gpg ended with ${st[*]}); nothing was kept from this run."
		printf 'db %s %s %s %s %s\n' "${i}" "${n}" "${tables}" "${cs}" "${co}" >>"${part}/manifest" || vstacklet::backup::die "cannot write the manifest."
	done
	if ((${#vsb_take_dbs[@]})); then
		vstacklet::backup::say "database accounts ..."
		vstacklet::backup::accounts | gzip -6 | vstacklet::backup::seal >"${part}/accounts.sql.gz.gpg"
		st=("${PIPESTATUS[@]}")
		[[ ${st[*]} == "0 0 0" ]] || vstacklet::backup::die "the database accounts could not be read (${st[*]}); nothing was kept from this run."
		if [[ -s ${vsb_work}/skipped ]]; then
			while IFS= read -r p; do p="${p#skipped }" && vstacklet::backup::say "note: account ${p%%: *} is not in the backup: ${p#*: }."; done <"${vsb_work}/skipped"
			cat "${vsb_work}/skipped" >>"${part}/manifest"
		fi
	fi
	i=0
	local owner enc prov coll ctype loc info
	for n in "${vsb_take_pgdbs[@]}"; do
		i=$((i + 1))
		vstacklet::backup::say "PostgreSQL database ${n} ..."
		info="$(vstacklet::backup::pgsql "SELECT pg_get_userbyid(datdba), pg_encoding_to_char(encoding), datlocprovider, datcollate, datctype, coalesce(datlocale, '-') FROM pg_database WHERE datname = '${n}';")" || vstacklet::backup::die "cannot read the PostgreSQL database ${n}."
		IFS=$'\t' read -r owner enc prov coll ctype loc <<<"${info}"
		[[ ${owner} =~ ^[A-Za-z0-9_]{1,63}$ && ${enc} =~ ^[A-Z0-9_]{1,20}$ && ${prov} =~ ^[cib]$ && ${coll} =~ ^[A-Za-z0-9_.@-]{1,64}$ && ${ctype} =~ ^[A-Za-z0-9_.@-]{1,64}$ && ${loc} =~ ^[A-Za-z0-9_.@-]{1,64}$ ]] || vstacklet::backup::die "the PostgreSQL database ${n} has an owner, encoding or locale this vStacklet does not take (${info//$'\t'/ }); back it up with pg_dump yourself, or leave it out with --backup-db."
		tables="$(vstacklet::backup::pgsql "SELECT COUNT(*) FROM pg_class c JOIN pg_namespace s ON s.oid = c.relnamespace WHERE c.relkind IN ('r', 'p') AND c.relpersistence <> 't' AND s.nspname NOT IN ('pg_catalog', 'information_schema') AND s.nspname NOT LIKE 'pg\_toast%';" "${n}")" || vstacklet::backup::die "cannot read the PostgreSQL database ${n}."
		# @script-note: pg_dump's custom format (compressed by pg_dump) in one snapshot, run as postgres with its output on a pipe to gpg, so no plain copy is written
		(cd / && runuser -u postgres -- "${vsb_pg_bin}/pg_dump" -p "${vsb_pg_port}" -Fc -d "${n}") 2>"${vsb_work}/pgdump.err" | vstacklet::backup::seal >"${part}/pg-${i}.dump.gpg"
		st=("${PIPESTATUS[@]}")
		[[ ${st[*]} == "0 0" ]] || vstacklet::backup::die "the dump of the PostgreSQL database ${n} failed (pg_dump and gpg ended with ${st[*]}: $(head -n 2 "${vsb_work}/pgdump.err" | tr '\n' ' ' | cut -c1-200)); nothing was kept from this run."
		vstacklet::backup::pgdbprops "${n}" | gzip -6 | vstacklet::backup::seal >"${part}/pgdb-${i}.sql.gz.gpg"
		st=("${PIPESTATUS[@]}")
		[[ ${st[*]} == "0 0 0" ]] || vstacklet::backup::die "the settings and grants of the PostgreSQL database ${n} could not be read (${st[*]}); nothing was kept from this run."
		info="$(vstacklet::backup::pgneeds "${n}")" || vstacklet::backup::die "cannot read the roles the PostgreSQL database ${n} needs; nothing was kept from this run."
		[[ ${info} == '!' ]] && vstacklet::backup::say "warning: the PostgreSQL database ${n} needs a role whose name holds characters other than letters, digits and _, which vStacklet's backups do not carry; this backup of it cannot be restored by vStacklet."
		printf 'pgdb %s %s %s %s %s %s %s %s %s\npgneeds %s %s\n' "${i}" "${n}" "${tables}" "${owner}" "${enc}" "${prov}" "${coll}" "${ctype}" "${loc}" "${i}" "${info}" >>"${part}/manifest" || vstacklet::backup::die "cannot write the manifest."
	done
	if ((${#vsb_take_pgdbs[@]})); then
		vstacklet::backup::say "PostgreSQL roles ..."
		: >"${vsb_work}/skipped"
		vstacklet::backup::pgroles | gzip -6 | vstacklet::backup::seal >"${part}/pgroles.sql.gz.gpg"
		st=("${PIPESTATUS[@]}")
		[[ ${st[*]} == "0 0 0" ]] || vstacklet::backup::die "the PostgreSQL roles could not be read (${st[*]}); nothing was kept from this run."
		sed 's/^/pgrole /' "${vsb_work}/pgkept" >>"${part}/manifest" || vstacklet::backup::die "cannot write the manifest."
		if [[ -s ${vsb_work}/skipped ]]; then
			vstacklet::backup::pgnotes "${vsb_work}/skipped"
			cat "${vsb_work}/skipped" >>"${part}/manifest"
		fi
		# @script-note: a role a database needs that the backup leaves out (a superuser such as the -postgreU admin) is named now, not first at the check
		while read -r _ i p; do
			for n in ${p//,/ }; do [[ ${n} == - || ${n} == '!' ]] && continue; grep -qxF -- "${n}" "${vsb_work}/pgkept" || vstacklet::backup::say "warning: PostgreSQL database $(awk -v i="${i}" '$1 == "pgdb" && $2 == i {print $3}' "${part}/manifest") needs the role ${n}, which a backup leaves out; on another server, create it before the restore."; done
		done < <(grep '^pgneeds ' "${part}/manifest")
	fi
	i=0
	for d in "${vsb_take_dirs[@]}"; do
		i=$((i + 1))
		vstacklet::backup::say "folder ${d} ..."
		# @script-note: GNU tar lists each member on stderr when the archive goes to stdout; the count lets the check compare the archive with what was read
		tar -C / --one-file-system -cpvf - "${d#/}" 2>"${vsb_work}/list-${i}" | gzip -6 | vstacklet::backup::seal >"${part}/dir-${i}.tar.gz.gpg"
		st=("${PIPESTATUS[@]}")
		rc="${st[0]}"
		if [[ ${st[1]} != 0 || ${st[2]} != 0 ]] || ((rc > 1)); then vstacklet::backup::die "the archive of ${d} failed (tar, gzip and gpg ended with ${st[*]}: $(grep '^tar: ' "${vsb_work}/list-${i}" | head -n 2 | tr '\n' ' ')); nothing was kept from this run."; fi
		((rc == 1)) && vstacklet::backup::say "warning: files in ${d} changed while they were read; the archive holds them as tar found them."
		count="$(grep -vc '^tar: ' "${vsb_work}/list-${i}")"
		rm -f "${vsb_work}/list-${i}"
		printf 'dir %s %s %s\n' "${i}" "${d}" "${count}" >>"${part}/manifest" || vstacklet::backup::die "cannot write the manifest."
	done
	for p in /etc/vstacklet /etc/nginx /etc/php /etc/mysql /etc/iptables /etc/fail2ban /etc/ssh/sshd_config "${vsb_unit}.service" "${vsb_unit}.timer" /etc/varnish /etc/mail /etc/aliases /etc/systemd/system/varnish.service.d /etc/systemd/system/redis-server.service.d /etc/systemd/system/vsftpd.service.d /etc/sysctl.d/60-vstacklet-redis.conf /etc/pam.d/vstacklet-ftp /opt/phpmyadmin/config.inc.php /usr/local/ioncube /etc/postgresql /etc/postgresql-common/createcluster.d/vstacklet.conf; do
		[[ -e ${p} ]] && cfg+=("${p#/}")
	done
	if ((${#cfg[@]})); then
		vstacklet::backup::say "configuration ..."
		tar -C / -cpf - "${cfg[@]}" 2>"${vsb_work}/list-config" | gzip -6 | vstacklet::backup::seal >"${part}/config.tar.gz.gpg"
		st=("${PIPESTATUS[@]}")
		if [[ ${st[1]} != 0 || ${st[2]} != 0 ]] || ((st[0] > 1)); then vstacklet::backup::die "the configuration archive failed (${st[*]}); nothing was kept from this run."; fi
		rm -f "${vsb_work}/list-config"
		printf 'config /%s\n' "${cfg[@]}" >>"${part}/manifest"
	fi
	[[ -n ${vsb_remote} ]] && printf 'remote %s\nrhost %s\n' "${vsb_remote}" "${vsb_rhost}" >>"${part}/manifest"
	vstacklet::backup::seal <"${part}/manifest" >"${part}/manifest.gpg" || vstacklet::backup::die "cannot encrypt the manifest; nothing was kept from this run."
	rm -f "${part}/manifest"
	(cd "${part}" && sha256sum -- *.gpg >SHA256SUMS) || vstacklet::backup::die "cannot write SHA256SUMS; nothing was kept from this run."
	if ! { chmod 600 "${part}"/* && chmod 700 "${part}"; }; then vstacklet::backup::die "cannot set the backup's modes."; fi
	mv -T "${part}" "${vsb_root}/${stamp}" || vstacklet::backup::die "cannot move the backup into ${vsb_root}; nothing was kept from this run."
	sync
	vstacklet::backup::cleanup
	declare -g vsb_stamp="${stamp}"
}

##################################################################################
# @name: vstacklet::backup::run
# @description: `vstacklet --backup`: the key (made the first time), the folders, one backup, the copy to the remote when one is given, then the old backups removed when `--backup-keep` is given (here and at the remote).
##################################################################################
vstacklet::backup::run() {
	local stamp size
	vstacklet::backup::folders
	vstacklet::backup::key make
	[[ -n ${vsb_newkey} ]] && vstacklet::backup::say "a new backup key was made: ${vsb_key}. Keep a copy of it away from this server: without it no backup can be restored."
	[[ -n ${vsb_remote} ]] && vstacklet::backup::remote_ok
	if [[ ${vsb_dbs[0]-} != none ]]; then vstacklet::backup::engine; vstacklet::backup::pgengine; fi
	vstacklet::backup::databases
	vstacklet::backup::directories
	((${#vsb_take_dbs[@]} + ${#vsb_take_pgdbs[@]} + ${#vsb_take_dirs[@]})) || vstacklet::backup::die "nothing to back up: no database and no folder (by default every database and /var/www). Nothing was changed."
	vstacklet::backup::take ""
	stamp="${vsb_stamp}"
	size="$(du -sh -- "${vsb_root}/${stamp}" | cut -f1)"
	vstacklet::backup::say "backup ${stamp} written to ${vsb_root}/${stamp} (${size}): ${#vsb_take_dbs[@]} databases (${vsb_take_dbs[*]:-none})${vsb_pg:+, ${#vsb_take_pgdbs[@]} PostgreSQL databases (${vsb_take_pgdbs[*]:-none})}, ${#vsb_take_dirs[@]} folders (${vsb_take_dirs[*]:-none}) and the configuration, encrypted with ${vsb_key}."
	# @script-note: a failed copy to the remote still lets the local rotation run, so a remote that stays down does not fill the disk; the run then ends with an error
	local rfail=0
	if [[ -n ${vsb_remote} ]]; then vstacklet::backup::remote_copy "${stamp}" || rfail=1; fi
	if [[ -n ${vsb_keep} ]]; then vstacklet::backup::rotate "${vsb_keep}" "${stamp}" "${rfail}"; fi
	((rfail)) && vstacklet::backup::die "backup ${stamp} is kept here, but its copy to ${vsb_remote} failed (above)."
	vstacklet::backup::say "check that it restores with: vstacklet --backup-check ${stamp}"
}

# @script-note: rclone and the remote are checked before anything is written; its config holds the remote's credentials, so it must be root's only
vstacklet::backup::remote_ok() {
	command -v rclone >/dev/null 2>&1 || vstacklet::backup::die "--backup-remote copies with rclone, which is not installed: apt-get install rclone, then set up the remote with rclone config. Nothing was changed."
	[[ -f ${vsb_rconf} && ! -L ${vsb_rconf} ]] || vstacklet::backup::die "no rclone config at ${vsb_rconf}: set up the remote with rclone config, as root. Nothing was changed."
	[[ $(stat -c '%u %a' "${vsb_rconf}") =~ ^0\ [46]00$ ]] || vstacklet::backup::die "${vsb_rconf} holds the remote's credentials and must be readable by root only (chmod 600 ${vsb_rconf}). Nothing was changed."
	local list
	list="$(rclone --ask-password=false --config "${vsb_rconf}" listremotes 2>/dev/null)" || vstacklet::backup::die "rclone cannot read ${vsb_rconf}; an encrypted rclone config needs its password, which vStacklet does not give it: use an unencrypted config, readable by root only. Nothing was changed."
	grep -qxF -- "${vsb_remote%%:*}:" <<<"${list}" || vstacklet::backup::die "rclone has no remote named ${vsb_remote%%:*} in ${vsb_rconf}: set it up with rclone config, as root. Nothing was changed."
	# @script-note: each server's backups go in a folder of their own at the remote, named by its hostname, so servers sharing a remote never rotate each other's away
	vsb_rhost="$(hostname)"
	[[ ${vsb_rhost} =~ ^[A-Za-z0-9][A-Za-z0-9.-]{0,252}$ ]] || vstacklet::backup::die "this server's hostname '${vsb_rhost}' cannot name its folder at the remote (letters, digits, . and -). Nothing was changed."
}

# @script-note: this server's folder at the remote (remote:path/<hostname>), or a backup in it when $1 names one
vstacklet::backup::remote_path() {
	local b
	if [[ ${vsb_remote} == *: ]]; then b="${vsb_remote}${vsb_rhost}"; else b="${vsb_remote%/}/${vsb_rhost}"; fi
	printf '%s%s' "${b}" "${1:+/$1}"
}

vstacklet::backup::remote_copy() {
	local to
	to="$(vstacklet::backup::remote_path "$1")"
	vstacklet::backup::say "copying ${1} to ${to} ..."
	if ! rclone --ask-password=false --config "${vsb_rconf}" copy --immutable "${vsb_root}/$1" "${to}" >/dev/null 2>"${vsb_root}/.rclone.err"; then
		vstacklet::backup::say "error: the copy to ${to} failed: $(head -n 3 "${vsb_root}/.rclone.err" | tr '\n' ' ' | cut -c1-300)"
		rm -f "${vsb_root}/.rclone.err"
		return 1
	fi
	if ! rclone --ask-password=false --config "${vsb_rconf}" check --one-way "${vsb_root}/$1" "${to}" >/dev/null 2>"${vsb_root}/.rclone.err"; then
		vstacklet::backup::say "error: the copy at ${to} does not match the backup: $(grep -iE 'differ|not found|error' "${vsb_root}/.rclone.err" | head -n 3 | tr '\n' ' ' | cut -c1-300)"
		rm -f "${vsb_root}/.rclone.err"
		return 1
	fi
	rm -f "${vsb_root}/.rclone.err"
	vstacklet::backup::say "copied to ${to} and compared."
}

# @script-note: keeps the newest N backups and removes the rest, here and at the remote (not at the remote when $3 is 1: its copy failed this run); a backup named in $2 is never removed
vstacklet::backup::rotate() {
	local keep="$1" spare="${2-}" s
	local -a sets=() old=()
	mapfile -t sets < <(find "${vsb_root}" -mindepth 1 -maxdepth 1 -type d -regextype posix-extended -regex '.*/[0-9]{8}T[0-9]{6}Z' -printf '%f\n' | LC_ALL=C sort)
	((${#sets[@]} > keep)) && old=("${sets[@]:0:${#sets[@]}-keep}")
	for s in "${old[@]}"; do
		[[ ${s} == "${spare}" ]] && continue
		rm -rf --one-file-system -- "${vsb_root:?}/${s}" && vstacklet::backup::say "removed the old backup ${s} (keeping the newest ${keep})."
	done
	[[ -n ${vsb_remote} && ${3-0} != 1 ]] || return 0
	mapfile -t sets < <(rclone --ask-password=false --config "${vsb_rconf}" lsf --dirs-only "$(vstacklet::backup::remote_path "")" 2>/dev/null | sed 's#/$##' | grep -E '^[0-9]{8}T[0-9]{6}Z$' | LC_ALL=C sort)
	old=()
	((${#sets[@]} > keep)) && old=("${sets[@]:0:${#sets[@]}-keep}")
	for s in "${old[@]}"; do
		if rclone --ask-password=false --config "${vsb_rconf}" purge "$(vstacklet::backup::remote_path "${s}")" >/dev/null 2>&1; then vstacklet::backup::say "removed the old backup ${s} at $(vstacklet::backup::remote_path "")."; else vstacklet::backup::say "warning: could not remove the old backup ${s} at $(vstacklet::backup::remote_path "")."; fi
	done
}

# @script-note: picks the backup to check or restore (the newest when none is named), then checks its files against SHA256SUMS and decrypts its manifest into vsb_man
vstacklet::backup::load() {
	local s
	if [[ -z ${vsb_set} ]]; then
		vsb_set="$(find "${vsb_root}" -mindepth 1 -maxdepth 1 -type d -regextype posix-extended -regex '.*/[0-9]{8}T[0-9]{6}Z' -printf '%f\n' 2>/dev/null | LC_ALL=C sort | tail -n 1)"
		[[ -n ${vsb_set} ]] || vstacklet::backup::die "there is no backup in ${vsb_root}. Nothing was changed."
	fi
	s="${vsb_root}/${vsb_set}"
	[[ -d ${s} && ! -L ${s} ]] || vstacklet::backup::die "there is no backup ${vsb_set} in ${vsb_root} (ls ${vsb_root} lists them; to use a remote copy, fetch it first: rclone copy <remote:path>/${vsb_set} ${s}). Nothing was changed."
	[[ -f ${s}/SHA256SUMS && -f ${s}/manifest.gpg ]] || vstacklet::backup::die "${s} is not a whole backup (SHA256SUMS or the manifest is missing). Nothing was changed."
	(cd "${s}" && sha256sum --quiet --strict -c SHA256SUMS >/dev/null 2>&1) || vstacklet::backup::die "the files of ${vsb_set} do not match its SHA256SUMS: the backup is damaged or incomplete. Nothing was changed."
	vstacklet::backup::key
	vstacklet::backup::workdir
	vstacklet::backup::open <"${s}/manifest.gpg" >"${vsb_work}/manifest" 2>/dev/null || vstacklet::backup::die "the manifest of ${vsb_set} cannot be decrypted with ${vsb_key}: a different key, or a changed file. Nothing was changed."
	grep -qx 'format=1' "${vsb_work}/manifest" || vstacklet::backup::die "${vsb_set} is in a format this vStacklet does not read. Nothing was changed."
	declare -g vsb_man="${vsb_work}/manifest" vsb_set_engine vsb_set_version
	vsb_set_engine="$(sed -n 's/^engine=\([a-z]*\).*/\1/p' "${vsb_man}")"
	vsb_set_version="$(sed -n 's/^engine=[a-z]* //p' "${vsb_man}")"
	# @script-note: the manifest is authenticated by the key, and its names are still checked before they reach SQL or a path
	local x y z
	while read -r _ x y z; do [[ ${x} =~ ^[0-9]{1,4}$ && ${y} =~ ^[A-Za-z0-9_]{1,64}$ && ${z} =~ ^[0-9]{1,6}\ [a-z0-9_]{1,64}\ [a-z0-9_]{1,64}$ ]] || vstacklet::backup::die "the manifest of ${vsb_set} has a database line this vStacklet does not accept. Nothing was changed."; done < <(grep '^db ' "${vsb_man}")
	while read -r _ x y z; do [[ ${x} =~ ^[0-9]{1,4}$ && ${z} =~ ^[0-9]+$ ]] || vstacklet::backup::die "the manifest of ${vsb_set} has a folder line this vStacklet does not accept. Nothing was changed."; vstacklet::backup::dirok "${y}" >/dev/null; done < <(grep '^dir ' "${vsb_man}")
	while read -r _ x y z; do [[ ${x} =~ ^[0-9]{1,4}$ && ${y} =~ ^[A-Za-z0-9_]{1,63}$ && ${z} =~ ^[0-9]{1,6}\ [A-Za-z0-9_]{1,63}\ [A-Z0-9_]{1,20}\ [cib]\ [A-Za-z0-9_.@-]{1,64}\ [A-Za-z0-9_.@-]{1,64}\ [A-Za-z0-9_.@-]{1,64}$ ]] || vstacklet::backup::die "the manifest of ${vsb_set} has a PostgreSQL database line this vStacklet does not accept. Nothing was changed."; done < <(grep '^pgdb ' "${vsb_man}")
	while read -r _ x y; do [[ ${x} =~ ^[0-9]{1,4}$ && ${y} =~ ^(-|!|[A-Za-z0-9_]{1,63}(,[A-Za-z0-9_]{1,63})*)$ ]] || vstacklet::backup::die "the manifest of ${vsb_set} has a PostgreSQL roles line this vStacklet does not accept. Nothing was changed."; done < <(grep '^pgneeds ' "${vsb_man}")
	while read -r _ x; do [[ ${x} =~ ^[A-Za-z0-9_]{1,63}$ ]] || vstacklet::backup::die "the manifest of ${vsb_set} has a PostgreSQL role line this vStacklet does not accept. Nothing was changed."; done < <(grep '^pgrole ' "${vsb_man}")
	grep -qE '^pgdb [0-9]+ (postgres|template0|template1) ' "${vsb_man}" && vstacklet::backup::die "the manifest of ${vsb_set} names PostgreSQL's own database, which this vStacklet never restores. Nothing was changed."
	declare -g vsb_set_pg
	vsb_set_pg="$(sed -n 's/^pg=\([0-9][0-9.]*\).*/\1/p' "${vsb_man}")"
	vsb_rhost="$(sed -n 's/^rhost //p' "${vsb_man}")"
}

# @script-note: streams one encrypted file of the backup to stdout, decrypted only (a PostgreSQL dump, which pg_dump compressed itself)
vstacklet::backup::raw() {
	vstacklet::backup::open <"${vsb_root}/${vsb_set}/$1"
}

# @script-note: the CREATE DATABASE options for a PostgreSQL database from the backup: encoding, locale provider and locales ($1 to $5 as in the manifest), always from template0
vstacklet::backup::pgcreate_opts() {
	local o="TEMPLATE template0 ENCODING '$1' LC_COLLATE '$3' LC_CTYPE '$4'"
	case "$2" in
	c) o+=" LOCALE_PROVIDER libc" ;;
	i) o+=" LOCALE_PROVIDER icu ICU_LOCALE '$5'" ;;
	b) o+=" LOCALE_PROVIDER builtin BUILTIN_LOCALE '$5'" ;;
	esac
	printf '%s' "${o}"
}

# @script-note: the session settings that keep the roles file's password hashes out of PostgreSQL's log and out of pg_stat_activity while it loads
vstacklet::backup::pgquiet() {
	printf 'SET log_min_error_statement = panic;\nSET log_error_verbosity = terse;\nSET log_statement = none;\nSET log_min_duration_statement = -1;\nSET log_min_duration_sample = -1;\nSET log_transaction_sample_rate = 0;\nSET track_activities = off;\nSET pg_stat_statements.track = none;\n'
}

# @script-note: pg_restore's and psql's errors from the last load, pg_restore's first; its "could not write to output file" (a pipe psql closed when it stopped, where SIGPIPE is ignored, as under systemd) is left out, so psql's own reason shows
vstacklet::backup::pgerr() {
	grep -hv 'could not write to output file' "${vsb_work}/restore.err" 2>/dev/null
	cat "${vsb_work}/load.err" 2>/dev/null
}

# @script-note: tries a PostgreSQL database of the backup the way the restore loads it, in one session on a scratch database made with the backup's encoding and locales ($3 to $7), and rolls it all back: the backup's roles, dump number $1 with its owners and grants, then the database's own settings, comment and grants; the table count read inside the transaction must be $2; then the scratch database is dropped. pg_restore wraps the large objects' data in BEGIN and COMMIT unless it runs with --single-transaction, which would commit the trial part way, so those lines are taken out (never inside COPY data), and a deferred foreign key violated at the start makes any COMMIT that still reached the server fail, so nothing of the trial can outlive it. vsb_why says why on failure (the error's first words only, since the roles file holds password hashes)
vstacklet::backup::pgtrial() {
	local got rid rc=0
	vsb_why=""
	rid="$(head -c 6 /dev/urandom | od -An -tx1 | tr -d ' \n')"
	vsb_pg_scratch="vstacklet_check_${rid}"
	rm -f "${vsb_work}/restore.bad"
	if ! vstacklet::backup::pgsql "CREATE DATABASE \"${vsb_pg_scratch}\" $(vstacklet::backup::pgcreate_opts "$3" "$4" "$5" "$6" "$7");" >/dev/null 2>"${vsb_work}/load.err"; then
		vsb_why="this server cannot make a database with its encoding $3 and locale $5 ($(head -n 1 "${vsb_work}/load.err" | cut -c1-160))"
		rc=1
	elif ! got="$({
		vstacklet::backup::pgquiet
		printf '%s\n' 'BEGIN;' 'CREATE TEMP TABLE vstacklet_guard_p (id int PRIMARY KEY);' 'CREATE TEMP TABLE vstacklet_guard_c (p int REFERENCES vstacklet_guard_p DEFERRABLE INITIALLY DEFERRED);' 'INSERT INTO vstacklet_guard_c VALUES (1);'
		vstacklet::backup::cat pgroles.sql.gz.gpg
		{ vstacklet::backup::raw "pg-$1.dump.gpg" | "${vsb_pg_bin}/pg_restore" --no-subscriptions -f - 2>"${vsb_work}/restore.err" || : >"${vsb_work}/restore.bad"; } | awk 'c {print; if ($0 == "\\.") c = 0; next} /^COPY .* FROM stdin;$/ {c = 1; print; next} $0 == "BEGIN;" || $0 == "COMMIT;" {next} {print}' 2>/dev/null
		printf '\\set vsdb %s\n' "${vsb_pg_scratch}"
		vstacklet::backup::cat "pgdb-$1.sql.gz.gpg"
		# @script-note: search_path set first, so the count's operators are pg_catalog's whatever code the dump ran during the load
		printf '%s\n' 'SET search_path = pg_catalog;' "SELECT 'vstacklet-tables', pg_catalog.count(*) FROM pg_catalog.pg_class c JOIN pg_catalog.pg_namespace s ON s.oid = c.relnamespace WHERE c.relkind IN ('r', 'p') AND c.relpersistence <> 't' AND s.nspname NOT IN ('pg_catalog', 'information_schema') AND s.nspname NOT LIKE 'pg\_toast%';" 'ROLLBACK;'
	} | vstacklet::backup::pgload "${vsb_pg_scratch}" -A -t 2>"${vsb_work}/load.err")" || [[ -e ${vsb_work}/restore.bad ]]; then
		if grep -q vstacklet_guard "${vsb_work}/load.err" 2>/dev/null; then
			vsb_why="this PostgreSQL's pg_restore ends its own transaction part way, so vStacklet cannot try the backup safely; nothing of the trial was kept, and the backup itself may be good; restore it with pg_restore yourself"
		else
			vsb_why="it does not load with its roles, owners, grants and settings ($(vstacklet::backup::pgerr | grep -oE '(ERROR|error): +[A-Za-z_ "]{1,80}' | head -n 1))"
		fi
		rc=1
	else
		got="$(sed -n 's/^vstacklet-tables|//p' <<<"${got}" | tail -n 1)"
		[[ ${got} == "$2" ]] || { vsb_why="it loaded with ${got:-no} tables, the backup took $2"; rc=1; }
	fi
	vstacklet::backup::pgsql "DROP DATABASE IF EXISTS \"${vsb_pg_scratch}\" WITH (FORCE);" >/dev/null || rc=1
	vsb_pg_scratch=""
	return "${rc}"
}

# @script-note: PostgreSQL scratch databases a check stopped by a kill left behind; dropped under the lock, where no check is running
vstacklet::backup::pgscratch_sweep() {
	local n
	while IFS= read -r n; do
		[[ ${n} =~ ^vstacklet_check_[0-9a-f]{12}$ ]] && vstacklet::backup::pgsql "DROP DATABASE IF EXISTS \"${n}\" WITH (FORCE);" >/dev/null
	done < <(vstacklet::backup::pgsql "SELECT datname FROM pg_database WHERE datname LIKE 'vstacklet\_check\_%';")
	return 0
}

# @script-note: true when the PostgreSQL major of version $1 is newer than that of $2 (a dump from a newer major may not load into an older one)
vstacklet::backup::pgnewer() {
	[[ $1 =~ ^([0-9]+) ]] || return 1
	local a="${BASH_REMATCH[1]}"
	[[ $2 =~ ^([0-9]+) ]] || return 1
	((a > BASH_REMATCH[1]))
}

# @script-note: streams one encrypted, compressed file of the backup to stdout
vstacklet::backup::cat() {
	vstacklet::backup::open <"${vsb_root}/${vsb_set}/$1" | gzip -dc
}

# @script-note: true when server version $1 is a newer major.minor than $2 (a dump from a newer server may use what an older one lacks, such as a collation)
vstacklet::backup::newer() {
	local a b
	[[ $1 =~ ^([0-9]+)\.([0-9]+) ]] || return 1
	a=$((BASH_REMATCH[1] * 1000 + BASH_REMATCH[2]))
	[[ $2 =~ ^([0-9]+)\.([0-9]+) ]] || return 1
	b=$((BASH_REMATCH[1] * 1000 + BASH_REMATCH[2]))
	((a > b))
}

# @script-note: loads dump number $1 into a scratch database made with the backup's character set $3 and collation $4, compares its table count with $2 and drops it; vsb_why says why on failure (the client's error with any quoted SQL cut, since it may quote data)
vstacklet::backup::trial() {
	local got rid rc=0
	vsb_why=""
	rid="$(head -c 6 /dev/urandom | od -An -tx1 | tr -d ' \n')"
	vsb_scratch="vstacklet_check_${rid}"
	if ! vstacklet::backup::sql "CREATE DATABASE \`${vsb_scratch}\` CHARACTER SET $3 COLLATE $4;" >/dev/null 2>"${vsb_work}/load.err"; then
		vsb_why="this server cannot make a database with its character set $3 and collation $4"
		rc=1
	elif ! vstacklet::backup::cat "db-$1.sql.gz.gpg" | "${vsb_client}" --protocol=socket "${vsb_scratch}" >/dev/null 2>"${vsb_work}/load.err"; then
		vsb_why="it does not load: $(head -n 2 "${vsb_work}/load.err" | sed "s/ near '.*//" | tr '\n' ' ' | cut -c1-200)"
		rc=1
	else
		got="$(vstacklet::backup::sql "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema = '${vsb_scratch}';")"
		[[ ${got} == "$2" ]] || { vsb_why="it loaded with ${got} tables, the backup took $2"; rc=1; }
	fi
	vstacklet::backup::sql "DROP DATABASE IF EXISTS \`${vsb_scratch}\`;" >/dev/null || rc=1
	vsb_scratch=""
	return "${rc}"
}

# @script-note: scratch databases a check stopped by a kill left behind; dropped under the lock, where no check is running
vstacklet::backup::scratch_sweep() {
	local n
	while IFS= read -r n; do
		[[ ${n} =~ ^vstacklet_check_[0-9a-f]{12}$ ]] && vstacklet::backup::sql "DROP DATABASE IF EXISTS \`${n}\`;" >/dev/null
	done < <(vstacklet::backup::sql "SHOW DATABASES LIKE 'vstacklet\\_check\\_%';")
	return 0
}

##################################################################################
# @name: vstacklet::backup::check
# @description: `vstacklet --backup-check [time]`, the restore check: the backup's files against SHA256SUMS, every file decrypted (gpg's integrity check), each database loaded into a scratch database whose table count must match the backup's, then dropped; the accounts read; each folder archive listed in full and its count matched; the configuration listed; and the copy at the remote compared when the backup has one. Changes nothing but the scratch database, which it drops.
##################################################################################
vstacklet::backup::check() {
	local - i n t got d count fails=0 acc cs co x
	set -o pipefail
	vstacklet::backup::load
	vstacklet::backup::say "checking ${vsb_set} ..."
	if grep -q '^db ' "${vsb_man}"; then
		vstacklet::backup::engine
		if [[ -z ${vsb_engine} ]]; then
			vstacklet::backup::say "fail: the backup holds databases, but no MariaDB or MySQL server is installed to load them into."
			fails=$((fails + 1))
		elif [[ ${vsb_engine} != "${vsb_set_engine}" ]]; then
			vstacklet::backup::say "fail: the backup's databases are from ${vsb_set_engine}, and this server runs ${vsb_engine}."
			fails=$((fails + 1))
		else
			vstacklet::backup::scratch_sweep
			vstacklet::backup::newer "${vsb_set_version}" "${vsb_version}" && vstacklet::backup::say "note: the backup was taken on ${vsb_set_engine} ${vsb_set_version%%-*}, newer than this server's ${vsb_version%%-*}; a restore here is refused."
			while read -r _ i n t cs co; do
				if vstacklet::backup::trial "${i}" "${t}" "${cs}" "${co}"; then vstacklet::backup::say "ok: database ${n} loads into a scratch database with all ${t} tables."; else vstacklet::backup::say "fail: database ${n}: ${vsb_why}."; fails=$((fails + 1)); fi
			done < <(grep '^db ' "${vsb_man}")
		fi
		if acc="$(vstacklet::backup::cat accounts.sql.gz.gpg)"; then
			vstacklet::backup::say "ok: the database accounts decrypt ($(grep -c '^CREATE USER IF NOT EXISTS ' <<<"${acc}") accounts with grants on these databases)."
			grep '^skipped ' "${vsb_man}" | while IFS= read -r x; do x="${x#skipped }" && vstacklet::backup::say "note: account ${x%%: *} is not in the backup: ${x#*: }."; done
		else
			vstacklet::backup::say "fail: the database accounts do not decrypt."
			fails=$((fails + 1))
		fi
	fi
	if grep -q '^pgdb ' "${vsb_man}"; then
		vstacklet::backup::pgengine
		if [[ -z ${vsb_pg} ]]; then
			vstacklet::backup::say "fail: the backup holds PostgreSQL databases, but no PostgreSQL server is installed to load them into."
			fails=$((fails + 1))
		else
			vstacklet::backup::pgscratch_sweep
			vstacklet::backup::pgnewer "${vsb_set_pg}" "${vsb_pg_version}" && vstacklet::backup::say "note: the backup was taken on PostgreSQL ${vsb_set_pg}, a newer major than this server's ${vsb_pg_version}; a restore here is refused."
			local owner enc prov coll ctype loc
			while read -r _ i n t owner enc prov coll ctype loc; do
				if ! vstacklet::backup::pgneeds_ok "${i}"; then vstacklet::backup::say "fail: PostgreSQL database ${n}: ${vsb_why}."; fails=$((fails + 1)); continue; fi
				if ! vstacklet::backup::cat "pgdb-${i}.sql.gz.gpg" >/dev/null 2>&1; then vstacklet::backup::say "fail: PostgreSQL database ${n}: its settings and grants do not decrypt."; fails=$((fails + 1)); continue; fi
				if vstacklet::backup::pgtrial "${i}" "${t}" "${enc}" "${prov}" "${coll}" "${ctype}" "${loc}"; then vstacklet::backup::say "ok: PostgreSQL database ${n} loads into a scratch database with all ${t} tables, with its roles, owners, grants and settings, and every role it needs is here or in the backup."; else vstacklet::backup::say "fail: PostgreSQL database ${n}: ${vsb_why}."; fails=$((fails + 1)); fi
			done < <(grep '^pgdb ' "${vsb_man}")
		fi
		if vstacklet::backup::cat pgroles.sql.gz.gpg >/dev/null 2>&1; then
			vstacklet::backup::say "ok: the PostgreSQL roles decrypt ($(grep -c '^pgrole ' "${vsb_man}") roles)."
			vstacklet::backup::pgnotes "${vsb_man}"
		else
			vstacklet::backup::say "fail: the PostgreSQL roles do not decrypt."
			fails=$((fails + 1))
		fi
	fi
	while read -r _ i d count; do
		if got="$(vstacklet::backup::cat "dir-${i}.tar.gz.gpg" | tar -tf - | wc -l)" && [[ ${got} == "${count}" ]]; then vstacklet::backup::say "ok: the archive of ${d} lists all ${count} entries."; else vstacklet::backup::say "fail: the archive of ${d} lists ${got:-no} entries, the backup took ${count}."; fails=$((fails + 1)); fi
	done < <(grep '^dir ' "${vsb_man}")
	if [[ -f ${vsb_root}/${vsb_set}/config.tar.gz.gpg ]]; then
		if got="$(vstacklet::backup::cat config.tar.gz.gpg | tar -tf - | wc -l)" && ((got > 0)); then vstacklet::backup::say "ok: the configuration archive lists ${got} entries."; else vstacklet::backup::say "fail: the configuration archive does not list."; fails=$((fails + 1)); fi
	fi
	vsb_remote="$(sed -n 's/^remote //p' "${vsb_man}")"
	if [[ -n ${vsb_remote} ]]; then
		if ! command -v rclone >/dev/null 2>&1 || [[ ! -f ${vsb_rconf} ]]; then
			vstacklet::backup::say "note: the copy at $(vstacklet::backup::remote_path "${vsb_set}") was not compared (rclone or its config is missing here)."
		elif rclone --ask-password=false --config "${vsb_rconf}" check --one-way "${vsb_root}/${vsb_set}" "$(vstacklet::backup::remote_path "${vsb_set}")" >/dev/null 2>&1; then
			vstacklet::backup::say "ok: the copy at $(vstacklet::backup::remote_path "${vsb_set}") matches."
		else
			vstacklet::backup::say "fail: the copy at $(vstacklet::backup::remote_path "${vsb_set}") is missing or does not match."
			fails=$((fails + 1))
		fi
	fi
	vstacklet::backup::cleanup
	if ((fails)); then vstacklet::backup::die "${vsb_set} failed ${fails} checks (above)."; fi
	vstacklet::backup::say "${vsb_set} passed: it can be restored with vstacklet --restore ${vsb_set}."
}

##################################################################################
# @name: vstacklet::backup::restore
# @description: `vstacklet --restore <time>` puts a backup back. It runs only on that flag, after checking the backup (SHA256SUMS, the key, every file decrypted whole) and what is installed (the same database server, not older than the one the backup was taken on; for PostgreSQL databases, PostgreSQL of the same or a newer major, and every role each database needs on the server or in the backup, its roles, settings and grants tried on a scratch database first; no folder that is, or holds, a mount point), and stops with nothing changed when they do not match. It shows its plan and goes ahead only on the word yes. Before any change it takes a backup of the same databases and folders as they are now, and loads every dump into a scratch database; then it replaces each database (dropped and loaded, with its own character set and collation), creates the accounts that are missing (existing accounts keep their passwords; the backup's grants on these databases are added to them), creates the PostgreSQL roles that are missing (existing roles keep their passwords) and replaces each PostgreSQL database (dropped, created with its owner, encoding and locales, and loaded with its owners and grants in one transaction), and replaces each folder (unpacked beside it, then swapped in). The configuration is unpacked to /root/vstacklet/restore-<time> for comparing and is never applied; the Nginx files that differ from it are listed. A stop after the first change names the backup of the state before.
##################################################################################
vstacklet::backup::restore() {
	local - i n t d count confirm before after parent old cfgdir have="" cs co m diffs pghave="" owner enc prov coll ctype loc
	local -a dbs=() dirs=() pgdbs=()
	set -o pipefail
	vstacklet::backup::folders
	vstacklet::backup::load
	# @script-note: gpg finds a changed file only at its end, after it has streamed what it read, so every file is decrypted whole once before anything is changed
	vstacklet::backup::say "checking that every file of ${vsb_set} decrypts ..."
	for d in "${vsb_root}/${vsb_set}"/*.gpg; do
		vstacklet::backup::open <"${d}" >/dev/null 2>&1 || vstacklet::backup::die "${d##*/} of ${vsb_set} does not decrypt whole (a changed file, a different key, or a backup from a newer GnuPG); nothing was changed."
	done
	while read -r _ i n t cs co; do dbs+=("${i} ${n} ${t} ${cs} ${co}"); done < <(grep '^db ' "${vsb_man}")
	while read -r _ i d count; do dirs+=("${i} ${d}"); done < <(grep '^dir ' "${vsb_man}")
	while read -r _ i n t owner enc prov coll ctype loc; do pgdbs+=("${i} ${n} ${t} ${owner} ${enc} ${prov} ${coll} ${ctype} ${loc}"); done < <(grep '^pgdb ' "${vsb_man}")
	# @script-note: the outer folder first, so a folder inside it is unpacked after it
	mapfile -t dirs < <(printf '%s\n' "${dirs[@]}" | awk 'NF {print length($2), $0}' | sort -n | cut -d' ' -f2-)
	vstacklet::backup::engine
	if ((${#dbs[@]})); then
		[[ -n ${vsb_engine} ]] || vstacklet::backup::die "${vsb_set} holds databases from ${vsb_set_engine}, and no MariaDB or MySQL server is installed here; install the same one with vStacklet first. Nothing was changed."
		[[ ${vsb_engine} == "${vsb_set_engine}" ]] || vstacklet::backup::die "${vsb_set} holds databases from ${vsb_set_engine}, and this server runs ${vsb_engine}; a dump from one does not load reliably into the other. Nothing was changed."
		if vstacklet::backup::newer "${vsb_set_version}" "${vsb_version}"; then vstacklet::backup::die "${vsb_set} was taken on ${vsb_set_engine} ${vsb_set_version%%-*}, newer than this server's ${vsb_version%%-*}; its dumps may use what this version lacks (a collation, for one). Restore it on a server with the same or a newer version. Nothing was changed."; fi
		have="$(vstacklet::backup::sql 'SHOW DATABASES;')" || vstacklet::backup::die "cannot list the databases. Nothing was changed."
		vstacklet::backup::scratch_sweep
	fi
	if ((${#pgdbs[@]})); then
		vstacklet::backup::pgengine
		[[ -n ${vsb_pg} ]] || vstacklet::backup::die "${vsb_set} holds PostgreSQL databases, and no PostgreSQL server is installed here; install it with vStacklet (-postgre) first. Nothing was changed."
		if vstacklet::backup::pgnewer "${vsb_set_pg}" "${vsb_pg_version}"; then vstacklet::backup::die "${vsb_set} was taken on PostgreSQL ${vsb_set_pg}, a newer major than this server's ${vsb_pg_version}; its dumps may not load into it. Restore it on a server with the same or a newer major. Nothing was changed."; fi
		pghave="$(vstacklet::backup::pgsql 'SELECT datname FROM pg_database ORDER BY 1;')" || vstacklet::backup::die "cannot list the PostgreSQL databases. Nothing was changed."
		vstacklet::backup::cat pgroles.sql.gz.gpg >/dev/null 2>&1 || vstacklet::backup::die "the PostgreSQL roles of ${vsb_set} do not decrypt. Nothing was changed."
		# @script-note: each database is created with its owner and loaded with its objects' owners and grants, so every role it needs must be here or come with the backup (a superuser is never in a backup); checked before any change
		for n in "${pgdbs[@]}"; do
			read -r i n _ owner _ <<<"${n}"
			if ! vstacklet::backup::pghasrole "${owner}"; then vstacklet::backup::die "the PostgreSQL database ${n} belongs to the role ${owner}, which is not on this server and not in the backup (a superuser, replication or BYPASSRLS role is never in a backup); create it first (runuser -u postgres -- createuser ${owner}), then restore again. Nothing was changed."; fi
			vstacklet::backup::pgneeds_ok "${i}" || vstacklet::backup::die "the PostgreSQL database ${n}: ${vsb_why}. Nothing was changed."
			vstacklet::backup::cat "pgdb-${i}.sql.gz.gpg" >/dev/null 2>&1 || vstacklet::backup::die "the settings and grants of the PostgreSQL database ${n} in ${vsb_set} do not decrypt. Nothing was changed."
		done
		vstacklet::backup::pgscratch_sweep
	fi
	# @script-note: a folder swapped by rename carries a mount inside it along, and removing the old copy would reach into the mounted disk; such a folder is never restored in place
	for d in "${dirs[@]}"; do
		d="${d#* }"
		[[ -L ${d} ]] && vstacklet::backup::die "${d} is a symbolic link here; restore refuses to replace it. Nothing was changed."
		[[ -e ${d} && ! -d ${d} ]] && vstacklet::backup::die "${d} is not a folder here; restore refuses to replace it. Nothing was changed."
		if [[ -d ${d} ]]; then
			mountpoint -q -- "${d}" && vstacklet::backup::die "${d} is a mount point; restore its files by hand from the archive (see the README's backups item). Nothing was changed."
			m="$(vstacklet::backup::mounts_in "${d}")"
			[[ -z ${m} ]] || vstacklet::backup::die "${d} holds another file system mounted at ${m//$'\n'/, }; unmount it before the restore, or restore by hand. Nothing was changed."
		fi
	done
	vstacklet::backup::say "${vsb_set} ($(sed -n 's/^host=//p' "${vsb_man}"), $(sed -n 's/^engine=//p' "${vsb_man}")) will be restored. It will:"
	vstacklet::backup::say " - first take a backup of these databases and folders as they are now, and load every dump into a scratch database to check it"
	for n in "${dbs[@]}"; do
		read -r _ n _ <<<"${n}"
		if grep -qxF -- "${n}" <<<"${have}"; then vstacklet::backup::say " - replace the database ${n} (its current tables are dropped)"; else vstacklet::backup::say " - create the database ${n}"; fi
	done
	((${#dbs[@]})) && vstacklet::backup::say " - create the database accounts in the backup that are missing here; existing accounts keep their passwords, and the backup's grants on these databases are added to them"
	((${#pgdbs[@]})) && vstacklet::backup::say " - create the PostgreSQL roles in the backup that are missing here, with their settings and memberships; existing roles keep their passwords, settings and memberships, and get the backup's memberships they lack"
	for n in "${pgdbs[@]}"; do
		read -r _ n _ <<<"${n}"
		if grep -qxF -- "${n}" <<<"${pghave}"; then vstacklet::backup::say " - replace the PostgreSQL database ${n} (it is dropped, with every connection to it, and loaded again)"; else vstacklet::backup::say " - create the PostgreSQL database ${n}"; fi
	done
	for d in "${dirs[@]}"; do
		d="${d#* }"
		if [[ -e ${d} ]]; then vstacklet::backup::say " - replace the folder ${d} ($(du -sh -- "${d}" 2>/dev/null | cut -f1)) with the one in the backup"; else vstacklet::backup::say " - create the folder ${d}"; fi
	done
	[[ -f ${vsb_root}/${vsb_set}/config.tar.gz.gpg ]] && vstacklet::backup::say " - unpack the backup's configuration to /root/vstacklet/restore-${vsb_set} for you to compare (nothing in /etc is changed)"
	vstacklet::backup::say "Type yes to restore as listed above (run this inside screen or tmux if your connection may drop):"
	printf '> '
	read -r confirm || confirm=""
	[[ ${confirm} == yes ]] || vstacklet::backup::die "restore cancelled; nothing was changed."
	trap '' SIGHUP
	# @script-note: the backup before the restore: the same databases and folders, where they exist now; no rotation and no remote copy, so nothing is removed
	vsb_take_dbs=() vsb_take_dirs=() vsb_take_pgdbs=()
	for n in "${dbs[@]}"; do read -r _ n _ <<<"${n}"; grep -qxF -- "${n}" <<<"${have}" && vsb_take_dbs+=("${n}"); done
	for n in "${pgdbs[@]}"; do read -r _ n _ <<<"${n}"; grep -qxF -- "${n}" <<<"${pghave}" && vsb_take_pgdbs+=("${n}"); done
	for d in "${dirs[@]}"; do [[ -d ${d#* } ]] && vsb_take_dirs+=("${d#* }"); done
	local keep_set="${vsb_set}" keep_man
	keep_man="$(cat "${vsb_man}")"
	vstacklet::backup::cleanup
	if ((${#vsb_take_dbs[@]} + ${#vsb_take_pgdbs[@]} + ${#vsb_take_dirs[@]})); then
		vsb_remote=""
		vstacklet::backup::key make
		vstacklet::backup::take "before restoring ${keep_set}"
		vstacklet::backup::say "the state before the restore is backup ${vsb_stamp}."
	fi
	local pre="${vsb_stamp-}"
	vsb_set="${keep_set}"
	vstacklet::backup::workdir
	vsb_man="${vsb_work}/manifest"
	printf '%s\n' "${keep_man}" >"${vsb_man}"
	# @script-note: every dump is loaded into a scratch database before the first database is dropped, so a dump this server cannot load stops the restore with nothing changed
	for n in "${dbs[@]}"; do
		read -r i n t cs co <<<"${n}"
		vstacklet::backup::trial "${i}" "${t}" "${cs}" "${co}" || vstacklet::backup::die "database ${n}: ${vsb_why}; nothing was restored."
		vstacklet::backup::say "database ${n} loads into a scratch database."
	done
	for n in "${pgdbs[@]}"; do
		read -r i n t owner enc prov coll ctype loc <<<"${n}"
		vstacklet::backup::pgtrial "${i}" "${t}" "${enc}" "${prov}" "${coll}" "${ctype}" "${loc}" || vstacklet::backup::die "PostgreSQL database ${n}: ${vsb_why}; nothing was restored."
		vstacklet::backup::say "PostgreSQL database ${n} loads into a scratch database."
	done
	vsb_pre="${pre}"
	trap 'vstacklet::backup::die "stopped by a signal."' SIGINT SIGTERM
	for n in "${dbs[@]}"; do
		read -r i n t cs co <<<"${n}"
		vstacklet::backup::say "database ${n} ..."
		vstacklet::backup::sql "DROP DATABASE IF EXISTS \`${n}\`; CREATE DATABASE \`${n}\` CHARACTER SET ${cs} COLLATE ${co};" >/dev/null || vstacklet::backup::die "cannot recreate the database ${n}."
		vstacklet::backup::cat "db-${i}.sql.gz.gpg" | "${vsb_client}" --protocol=socket "${n}" >/dev/null 2>"${vsb_work}/load.err" || vstacklet::backup::die "the database ${n} did not load: $(head -n 2 "${vsb_work}/load.err" | sed "s/ near '.*//" | tr '\n' ' ' | cut -c1-200)."
	done
	if ((${#dbs[@]})); then
		before="$(vstacklet::backup::sql "SELECT COUNT(*) FROM mysql.user;")"
		# @script-note: an error here may quote a password hash, so only its number is shown
		vstacklet::backup::cat accounts.sql.gz.gpg | "${vsb_client}" --protocol=socket >/dev/null 2>"${vsb_work}/load.err" || vstacklet::backup::die "the database accounts did not load ($(grep -oE '^ERROR [0-9]+' "${vsb_work}/load.err" | head -n 1)); the databases are restored."
		after="$(vstacklet::backup::sql "SELECT COUNT(*) FROM mysql.user;")"
		vstacklet::backup::say "database accounts: $((after - before)) created; existing accounts kept their passwords."
		grep '^skipped ' "${vsb_man}" | while IFS= read -r m; do m="${m#skipped }" && vstacklet::backup::say "note: account ${m%%: *} was not in the backup: ${m#*: }."; done
	fi
	if ((${#pgdbs[@]})); then
		before="$(vstacklet::backup::pgsql "SELECT count(*) FROM pg_roles;")"
		# @script-note: an error here may quote a password hash, so only its first words are shown
		{ vstacklet::backup::pgquiet; vstacklet::backup::cat pgroles.sql.gz.gpg; } | vstacklet::backup::pgload postgres >/dev/null 2>"${vsb_work}/load.err" || vstacklet::backup::die "the PostgreSQL roles did not load ($(grep -oE 'ERROR: +[a-z ]{1,40}' "${vsb_work}/load.err" | head -n 1)); the databases above are restored."
		after="$(vstacklet::backup::pgsql "SELECT count(*) FROM pg_roles;")"
		vstacklet::backup::say "PostgreSQL roles: $((after - before)) created; existing roles kept their passwords."
		vstacklet::backup::pgnotes "${vsb_man}"
	fi
	for n in "${pgdbs[@]}"; do
		read -r i n t owner enc prov coll ctype loc <<<"${n}"
		vstacklet::backup::say "PostgreSQL database ${n} ..."
		vstacklet::backup::pgsql "DROP DATABASE IF EXISTS \"${n}\" WITH (FORCE);" >/dev/null || vstacklet::backup::die "cannot drop the PostgreSQL database ${n}."
		vstacklet::backup::pgsql "CREATE DATABASE \"${n}\" OWNER \"${owner}\" $(vstacklet::backup::pgcreate_opts "${enc}" "${prov}" "${coll}" "${ctype}" "${loc}");" >/dev/null 2>"${vsb_work}/load.err" || vstacklet::backup::die "cannot create the PostgreSQL database ${n}: $(head -n 1 "${vsb_work}/load.err" | cut -c1-200)."
		vstacklet::backup::raw "pg-${i}.dump.gpg" | "${vsb_pg_bin}/pg_restore" --no-subscriptions --single-transaction -f - 2>"${vsb_work}/restore.err" | vstacklet::backup::pgload "${n}" >/dev/null 2>"${vsb_work}/load.err" || vstacklet::backup::die "the PostgreSQL database ${n} did not load: $(vstacklet::backup::pgerr | grep -E 'ERROR|error' | head -n 2 | sed 's/: .*LINE .*//' | tr '\n' ' ' | cut -c1-200)."
		{ printf 'BEGIN;\nSET log_min_error_statement = panic;\n'; vstacklet::backup::cat "pgdb-${i}.sql.gz.gpg"; printf 'COMMIT;\n'; } | vstacklet::backup::pgload postgres -v "vsdb=${n}" >/dev/null 2>"${vsb_work}/load.err" || vstacklet::backup::die "the settings and grants of the PostgreSQL database ${n} did not load: $(grep -E 'ERROR' "${vsb_work}/load.err" | head -n 1 | cut -c1-200); its tables are restored."
	done
	for d in "${dirs[@]}"; do
		i="${d%% *}" d="${d#* }"
		vstacklet::backup::say "folder ${d} ..."
		parent="${d%/*}"
		[[ -n ${parent} ]] || parent=/
		mkdir -p "${parent}" || vstacklet::backup::die "cannot make ${parent}."
		vsb_new="$(mktemp -d "${parent%/}/.vstacklet-restore-XXXXXX")" || vstacklet::backup::die "cannot make a folder beside ${d}."
		vstacklet::backup::cat "dir-${i}.tar.gz.gpg" | tar -C "${vsb_new}" -xpf - 2>"${vsb_work}/tar.err" || vstacklet::backup::die "the archive of ${d} did not unpack: $(head -n 2 "${vsb_work}/tar.err" | tr '\n' ' ' | cut -c1-200); ${d} was left as it was."
		[[ -d ${vsb_new}${d} ]] || vstacklet::backup::die "the archive of ${d} does not hold it; ${d} was left as it was."
		if [[ -e ${d} ]]; then
			old="$(mktemp -u "${parent%/}/.vstacklet-old-XXXXXX")"
			mv -T -- "${d}" "${old}" || vstacklet::backup::die "cannot move ${d} aside; it was left as it was."
			mv -T -- "${vsb_new}${d}" "${d}" || { mv -T -- "${old}" "${d}"; vstacklet::backup::die "cannot put ${d} in place; the current one was put back."; }
			rm -rf --one-file-system -- "${old}"
		else
			mv -T -- "${vsb_new}${d}" "${d}" || vstacklet::backup::die "cannot put ${d} in place."
		fi
		rm -rf --one-file-system -- "${vsb_new}"
		vsb_new=""
	done
	if [[ -f ${vsb_root}/${vsb_set}/config.tar.gz.gpg ]]; then
		cfgdir="/root/vstacklet/restore-${vsb_set}"
		if ! { rm -rf --one-file-system -- "${cfgdir}" && mkdir -m 700 "${cfgdir}" && vstacklet::backup::cat config.tar.gz.gpg | tar -C "${cfgdir}" -xpf -; }; then vstacklet::backup::die "the configuration did not unpack to ${cfgdir}; the databases and folders are restored."; fi
		vstacklet::backup::say "the backup's configuration is in ${cfgdir} (compare it with /etc; nothing there was changed)."
		# @script-note: a site restored onto a server installed with other options may need the backup's Nginx files (a WordPress site's wordpress.conf and restrictions.conf includes, for one); they are listed, never copied
		if [[ -d ${cfgdir}/etc/nginx && -d /etc/nginx ]]; then
			diffs="$(diff -rq "${cfgdir}/etc/nginx" /etc/nginx 2>/dev/null | sed -e "s#^Files ${cfgdir}/etc/nginx/\([^ ]*\) and .*#\1#" -e "s#^Only in ${cfgdir}/etc/nginx\(/[^:]*\)\{0,1\}: #only in the backup: \1/#" -e 's#^Only in /etc/nginx\(/[^:]*\)\{0,1\}: #only here: \1/#' | head -n 20)"
			if [[ -n ${diffs} ]]; then
				vstacklet::backup::say "these Nginx files differ from the backup's: ${diffs//$'\n'/; }. If the site needs the backup's (a WordPress site's file in sites-available includes wordpress.conf and restrictions.conf), copy them from ${cfgdir}/etc/nginx, then run nginx -t and systemctl reload nginx."
			fi
		fi
	fi
	vsb_pre=""
	vstacklet::backup::cleanup
	vstacklet::backup::say "${vsb_set} restored: ${#dbs[@]} databases, ${#pgdbs[@]} PostgreSQL databases and ${#dirs[@]} folders.${pre:+ The state before the restore is backup ${pre}.}"
}

##################################################################################
# @name: vstacklet::backup::schedule
# @description: `vstacklet --backup-schedule HH:MM` runs `vstacklet --backup` every day at that time through a systemd timer (Persistent, so a run missed while the server was off happens at the next boot), with the `--backup-` options given beside it and `--backup-keep 7` unless another count is given; its output is in the journal (journalctl -u vstacklet-backup). The options are checked as a run would check them before the timer is written. `vstacklet --backup-schedule off` removes it; vstacklet --rollback removes it too.
##################################################################################
vstacklet::backup::schedule() {
	local -a cmd=(/usr/local/bin/vstacklet --backup) a=()
	local x
	if [[ ${vsb_time} == off ]]; then
		[[ -e ${vsb_unit}.timer || -e ${vsb_unit}.service ]] || { vstacklet::backup::say "no backup schedule is set; nothing was changed." && return 0; }
		systemctl disable --now vstacklet-backup.timer >/dev/null 2>&1
		if ! { rm -f -- "${vsb_unit}.timer" "${vsb_unit}.service" && systemctl daemon-reload; }; then vstacklet::backup::die "cannot remove the backup schedule."; fi
		vstacklet::backup::say "the backup schedule is removed; the backups in ${vsb_root} stay."
		return 0
	fi
	vstacklet::backup::folders
	vstacklet::backup::key make
	[[ -n ${vsb_newkey} ]] && vstacklet::backup::say "a new backup key was made: ${vsb_key}. Keep a copy of it away from this server: without it no backup can be restored."
	[[ -n ${vsb_remote} ]] && vstacklet::backup::remote_ok
	if [[ ${vsb_dbs[0]-} != none ]]; then vstacklet::backup::engine; vstacklet::backup::pgengine; fi
	vstacklet::backup::databases
	vstacklet::backup::directories
	((${#vsb_take_dbs[@]} + ${#vsb_take_pgdbs[@]} + ${#vsb_take_dirs[@]})) || vstacklet::backup::die "nothing to back up: no database and no folder. Nothing was changed."
	for x in "${vsb_dbs[@]}"; do a+=(--backup-db "${x}"); done
	for x in "${vsb_dirs[@]}"; do a+=(--backup-dir "${x}"); done
	a+=(--backup-keep "${vsb_keep:-7}")
	[[ -n ${vsb_remote} ]] && a+=(--backup-remote "${vsb_remote}")
	cmd+=("${a[@]}")
	# @script-note: every value in the unit was checked against a strict pattern (no spaces, quotes, % or $), so systemd reads each as one word
	(
		umask 022
		printf '%s\n' "# Written by vStacklet (vstacklet --backup-schedule); remove with vstacklet --backup-schedule off" "[Unit]" "Description=vStacklet backup" "After=network-online.target mariadb.service mysql.service postgresql.service" "Wants=network-online.target" "" "[Service]" "Type=oneshot" "Environment=HOME=/root" "ExecStart=${cmd[*]}" "UMask=0077" "Nice=10" "IOSchedulingClass=idle" "NoNewPrivileges=yes" "PrivateTmp=yes" >"${vsb_unit}.service.new" &&
			printf '%s\n' "# Written by vStacklet (vstacklet --backup-schedule); remove with vstacklet --backup-schedule off" "[Unit]" "Description=vStacklet backup every day at ${vsb_time}" "" "[Timer]" "OnCalendar=*-*-* ${vsb_time}:00" "Persistent=true" "" "[Install]" "WantedBy=timers.target" >"${vsb_unit}.timer.new" &&
			mv -f "${vsb_unit}.service.new" "${vsb_unit}.service" && mv -f "${vsb_unit}.timer.new" "${vsb_unit}.timer"
	) || { rm -f "${vsb_unit}.service.new" "${vsb_unit}.timer.new"; vstacklet::backup::die "cannot write the backup schedule."; }
	if ! { systemctl daemon-reload && systemctl enable --now vstacklet-backup.timer >/dev/null 2>&1 && systemctl restart vstacklet-backup.timer; }; then vstacklet::backup::die "systemd did not take the backup schedule (systemctl status vstacklet-backup.timer)."; fi
	vstacklet::backup::say "backups run every day at ${vsb_time} (server time): ${cmd[*]}"
	vstacklet::backup::say "next run: $(systemctl show -P NextElapseUSecRealtime vstacklet-backup.timer 2>/dev/null); each run's output is in journalctl -u vstacklet-backup. Take one now with vstacklet --backup."
}
