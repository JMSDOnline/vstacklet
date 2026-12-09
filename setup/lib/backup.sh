#!/usr/bin/env bash
##################################################################################
# <START METADATA>
# @file_name: backup.sh
# @version: 4.2.0
# @description: vstacklet --backup, --backup-check, --restore, --backup-schedule, --backup-status and --backup-heartbeat: encrypted backups of the databases (MariaDB or MySQL, and PostgreSQL), the chosen folders (/var/www by default) and vStacklet's configuration.
#
# @project_name: vstacklet
#
# @path: setup/lib/backup.sh
#
# @brief: vstacklet --backup, --backup-check, --restore, --backup-schedule, --backup-status and --backup-heartbeat: encrypted backups of the databases (MariaDB or MySQL, and PostgreSQL), the chosen folders (/var/www by default) and vStacklet's configuration. Sourced by setup/vstacklet-server-stack.sh through its loader; defines functions only, nothing runs at load time.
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
# @description: The backup commands, run by vstacklet on a finished vStacklet 4 install or by the standalone vsbackup on any server: `--backup` takes a backup now, `--backup-check` proves a backup can be restored, `--restore` puts one back, `--backup-schedule` runs `--backup` every day, `--backup-status` shows the last run and `--backup-heartbeat` posts it, signed, after every run. They run before the release gates, after the root check, so a server whose release has left support can still be backed up, and they take only their own `--backup-` options.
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
# @option: `--backup-heartbeat [URL|-|off|show-key|send]` - after each backup run, post the status, the UTC time and a counter that only goes up to URL, signed with the signing key (/etc/vstacklet/backup-sign.key); `off` stops it, `show-key` prints the public key to register at the URL's owner, `send` posts once now; alone it shows the heartbeat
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
	declare -g vsb_conf=/etc/vstacklet/backup.conf vsb_sign=/etc/vstacklet/backup-sign.key vsb_vconf=/etc/vstacklet/rclone.conf vsb_lib=/var/lib/vsbackup vsb_door=/etc/systemd/system/vsbackup-request vsb_sbin=/usr/local/sbin/vsbackup vsb_libfile=/usr/local/lib/vsbackup/backup.sh vsb_track="" vsb_hbconf=/etc/vstacklet/heartbeat.conf
	vstacklet::backup::args "$@"
	local t
	for t in gpg gpgconf flock gzip tar findmnt; do
		command -v "${t}" >/dev/null 2>&1 || vstacklet::backup::die "${t} is not installed; the backup commands need it (apt-get install gpg for gpg and gpgconf). Nothing was changed."
	done
	# @script-note: age mode encrypts with age, compresses with zstd and signs with openssl's Ed25519, each from the release's own archive
	if ((${#vsb_recips[@]})); then
		for t in age zstd openssl; do
			command -v "${t}" >/dev/null 2>&1 || vstacklet::backup::die "${t} is not installed; --backup-recipient (age mode) needs it: apt-get install age zstd openssl. Nothing was changed."
		done
	fi
	# @script-note: vsbackup's floor on a server vStacklet did not install: systemd 251 or newer (its timer list as JSON gives the next start the run-now door's rule needs), that is Debian 12, Ubuntu 24.04 and later
	if [[ -n ${vsb_standalone-} ]]; then
		t="$(systemctl --version 2>/dev/null | awk 'NR == 1 {print $2}')"
		if ! [[ ${t} =~ ^[0-9]+ ]] || ((${t%%[!0-9]*} < 251)); then vstacklet::backup::die "vsbackup needs systemd 251 or newer (Debian 12, Ubuntu 24.04 and later); this server has ${t:-no systemd}. Nothing was changed."; fi
	fi
	# @script-note: vsbackup runs these commands on any server, whatever installed it (vsb_standalone, set by vsbackup); vstacklet itself runs them on a finished vStacklet 4 install
	if [[ -z ${vsb_standalone-} && ! -f ${VSTACKLET_MARKER-} ]]; then vstacklet::backup::die "this server has no finished vStacklet 4 install (${VSTACKLET_MARKER-} is missing); on any other server use vsbackup, which needs no vStacklet install (the README's backups item says how to put it there). Nothing was changed."; fi
	trap 'vstacklet::backup::onexit' EXIT
	trap 'exit 1' SIGINT SIGTERM SIGHUP
	umask 077
	if ! vstacklet::backup::command; then
		# @script-note: only the schedule needs vsbackup in place (its timer and door run it); every other command warns and goes on
		[[ ${vsb_mode} == backup-schedule ]] && vstacklet::backup::die "could not install vsbackup as ${vsb_sbin} with its library ${vsb_libfile} (checked against the pins of this vStacklet); the schedule and the run-now door run them. Nothing was changed."
		vstacklet::backup::say "warning: could not install vsbackup as ${vsb_sbin} with its library ${vsb_libfile} (checked against the pins of this vStacklet); the schedule needs them."
	fi
	[[ ${vsb_mode} == backup-schedule ]] || vstacklet::backup::oldsched
	case "${vsb_mode}" in
	backup)
		# @script-note: a run refused by the lock leaves the status as it was; the scheduled run (--backup-wait) is tracked from its start, so a lock it waited 3 hours for is recorded
		if [[ -n ${vsb_wait} ]]; then
			vstacklet::backup::track_start
			vstacklet::backup::lock
		else
			vstacklet::backup::lock
			vstacklet::backup::track_start
		fi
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
	backup-status) vstacklet::backup::status_show ;;
	backup-door) vstacklet::backup::door ;;
	backup-heartbeat) vstacklet::backup::heartbeat ;;
	esac
	exit 0
}

# @script-note: installs vsbackup (the standalone command the schedule and the run-now door run) as /usr/local/sbin/vsbackup and this module as its library /usr/local/lib/vsbackup/backup.sh, from this vStacklet's own checkout, at install (vstacklet::bashrc::set) and whenever vstacklet runs a backup command, so both match the installed vStacklet; each source must be root's, writable by root only and match this installer's pins (as the loader checks a module); vsbackup itself never installs anything. Returns 1 when it cannot
vstacklet::backup::command() {
	local src="${vstacklet_base_path-}/setup/vsbackup.sh" lib="${vstacklet_base_path-}/setup/lib/backup.sh" sbin=/usr/local/sbin/vsbackup libfile=/usr/local/lib/vsbackup/backup.sh f
	[[ -z ${vsb_standalone-} && -n ${vstacklet_base_path-} ]] || return 0
	for f in "${src}" "${lib}"; do
		[[ -f ${f} && ! -L ${f} && $(stat -c '%u' "${f}") == 0 && $(( 0$(stat -c '%a' "${f}") & 022 )) -eq 0 ]] || return 1
	done
	[[ $(sha256sum "${src}" | cut -d' ' -f1) == "${VSBACKUP_SHA256-}" && $(sha256sum "${lib}" | cut -d' ' -f1) == "${VSTACKLET_MODULE_SHA256[backup]-}" ]] || return 1
	[[ -L ${sbin} || -L ${libfile} || -L ${libfile%/*} ]] && return 1
	cmp -s "${src}" "${sbin}" 2>/dev/null && cmp -s "${lib}" "${libfile}" 2>/dev/null && return 0
	install -d -m 0755 -o root -g root "${libfile%/*}" && install -m 0644 -o root -g root "${lib}" "${libfile}" && install -m 0755 -o root -g root "${src}" "${sbin}"
}

# @script-note: on any exit: a run still tracked (stopped by a signal, say) records that it stopped, then the work folder is cleaned
vstacklet::backup::onexit() {
	if [[ -n ${vsb_track-} ]]; then
		vsb_track=""
		vstacklet::backup::track_end failed "the run was stopped before it finished"
	fi
	vstacklet::backup::cleanup
}

vstacklet::backup::say() {
	printf '%s: %s\n' "${vsb_who}" "$*"
}

vstacklet::backup::die() {
	printf '%s: %s\n' "${vsb_who}" "$*" >&2
	# @script-note: once a restore has begun changing things, every stop names the backup of the state before it
	[[ -n ${vsb_pre} ]] && printf '%s: the restore stopped part way; backup %s holds the state before it: vstacklet --restore %s\n' "${vsb_who}" "${vsb_pre}" "${vsb_pre}" >&2
	# @script-note: a backup run that stops still writes its status (the stage it reached failed, the reason in one line) for vsbackup status and the companion plugin
	if [[ -n ${vsb_track-} ]]; then
		local why="$*"
		vsb_track=""
		vstacklet::backup::track_end failed "${why}"
	fi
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
	declare -g vsb_mode="" vsb_set="" vsb_keep="" vsb_remote="" vsb_time="" vsb_bundle="" vsb_kind="" vsb_tz="" vsb_delay="" vsb_wait="" vsb_json="" vsb_hb=""
	declare -ga vsb_dbs=() vsb_dirs=() vsb_recips=()
	local d e
	while (($#)); do
		case "$1" in
		--backup | --backup-check | --restore | --backup-schedule | --backup-status | --backup-door | --backup-heartbeat)
			[[ -z ${vsb_mode} ]] || vstacklet::backup::die "use one of --backup, --backup-check, --restore, --backup-schedule, --backup-status and --backup-heartbeat at a time. Nothing was changed."
			vsb_mode="${1#--}"
			if [[ $1 == --backup-heartbeat ]] && (($# > 1)) && [[ $2 == - ]]; then
				# @script-note: the URL from standard input (one line, at most 300 characters), so it is not on the command line
				# @script-note: at a terminal the line is read with the terminal's own editing, not shown and asked for; from a pipe or file one line of at most 301 characters is read; a trailing CR is dropped
				if [[ -t 0 ]]; then
					IFS= read -r -s -p "URL for the heartbeat (not shown): " vsb_hb || [[ -n ${vsb_hb} ]] || { printf '\n' >&2 && vstacklet::backup::die "--backup-heartbeat - reads the URL from standard input, and none came. Nothing was changed."; }
					printf '\n' >&2
				else
					IFS= read -r -n 301 vsb_hb || [[ -n ${vsb_hb} ]] || vstacklet::backup::die "--backup-heartbeat - reads the URL from standard input, and none came. Nothing was changed."
				fi
				vsb_hb="${vsb_hb%$'\r'}"
				[[ -n ${vsb_hb} ]] || vstacklet::backup::die "--backup-heartbeat - reads the URL from standard input, and none came. Nothing was changed."
				vstacklet::backup::hb_urlok "${vsb_hb}" || vstacklet::backup::die "--backup-heartbeat takes an https:// URL (http:// only to this server itself: localhost, 127.0.0.1 or [::1]; letters, digits and . _ ~ / - in its path, 300 characters at most). Nothing was changed."
				shift
			elif [[ $1 == --backup-heartbeat ]] && (($# > 1)) && [[ $2 != -* ]]; then
				[[ $2 == off || $2 == show-key || $2 == send ]] || vstacklet::backup::hb_urlok "$2" || vstacklet::backup::die "--backup-heartbeat takes an https:// URL (http:// only to this server itself: localhost, 127.0.0.1 or [::1]; letters, digits and . _ ~ / - in its path, 300 characters at most), off, show-key or send. Nothing was changed."
				vsb_hb="$2"
				shift
			elif [[ $1 == --backup-check ]] && (($# > 1)) && [[ $2 != -* ]]; then
				vstacklet::backup::setname "$1" "$2" any
				shift
			elif [[ $1 == --restore ]]; then
				vstacklet::backup::need "$@"
				if [[ $2 =~ ^(nightly|manual|door|prerestore|final)-[0-9]{8}T[0-9]{6}Z$ ]] && ! [[ $2 =~ ^door- && -f ${vsb_root}/$2/manifest.gpg ]]; then vstacklet::backup::die "$2 is an age-mode set: it opens only with an age identity, kept off this server, and this vStacklet does not restore one; vstacklet --backup-check $2 checks it without the identity. Nothing was changed."; fi
				vstacklet::backup::setname "$1" "$2" any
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
		--backup-recipient)
			vstacklet::backup::need "$@"
			[[ $2 =~ ^age1[02-9ac-hj-np-z]{58}$ ]] || vstacklet::backup::die "--backup-recipient takes an age public key (age1 followed by 58 letters and digits, as age-keygen prints it). Nothing was changed."
			printf '%s\n' "${vsb_recips[@]}" | grep -qxF -- "$2" && vstacklet::backup::die "--backup-recipient $2 is given twice. Nothing was changed."
			((${#vsb_recips[@]} < 4)) || vstacklet::backup::die "--backup-recipient takes at most 4 keys. Nothing was changed."
			vsb_recips+=("$2")
			shift 2
			;;
		--backup-bundle)
			vsb_bundle=1
			shift
			;;
		--backup-kind)
			vstacklet::backup::need "$@"
			[[ $2 =~ ^(nightly|manual|door|final)$ ]] || vstacklet::backup::die "--backup-kind takes nightly, manual, door or final. Nothing was changed."
			vsb_kind="$2"
			shift 2
			;;
		--backup-tz)
			vstacklet::backup::need "$@"
			[[ ${#2} -le 64 && $2 =~ ^[A-Za-z][A-Za-z0-9_+-]*(/[A-Za-z0-9][A-Za-z0-9_+-]*){0,2}$ && -f /usr/share/zoneinfo/$2 ]] || vstacklet::backup::die "--backup-tz takes a time zone name from /usr/share/zoneinfo (for example America/Chicago, or UTC). Nothing was changed."
			vsb_tz="$2"
			shift 2
			;;
		--backup-delay)
			vstacklet::backup::need "$@"
			if ! [[ $2 =~ ^[0-9]{1,3}$ ]] || ((10#$2 > 120)); then vstacklet::backup::die "--backup-delay takes the most minutes a run may start late, at random (0 to 120). Nothing was changed."; fi
			vsb_delay="$((10#$2))"
			shift 2
			;;
		--backup-wait)
			vsb_wait=1
			shift
			;;
		--backup-json)
			vsb_json=1
			shift
			;;
		*)
			vstacklet::backup::die "${1} cannot go with the backup commands; run --backup, --backup-check, --restore, --backup-schedule, --backup-status or --backup-heartbeat with only the --backup- options. Nothing was changed."
			;;
		esac
	done
	[[ -n ${vsb_mode} ]] || vstacklet::backup::die "the --backup- options go with --backup or --backup-schedule. Nothing was changed."
	if [[ ${vsb_mode} == backup-check || ${vsb_mode} == restore || ${vsb_mode} == backup-status || ${vsb_mode} == backup-door || ${vsb_mode} == backup-heartbeat || ${vsb_time} == off ]]; then
		if ((${#vsb_dbs[@]} + ${#vsb_dirs[@]} + ${#vsb_recips[@]})) || [[ -n ${vsb_keep}${vsb_remote}${vsb_bundle}${vsb_kind}${vsb_tz}${vsb_delay}${vsb_wait} ]]; then vstacklet::backup::die "--${vsb_mode}${vsb_time:+ ${vsb_time}} takes no other options. Nothing was changed."; fi
	fi
	[[ -n ${vsb_json} && ${vsb_mode} != backup-status ]] && vstacklet::backup::die "--backup-json goes with --backup-status. Nothing was changed."
	[[ -n ${vsb_tz}${vsb_delay} && ${vsb_mode} != backup-schedule ]] && vstacklet::backup::die "--backup-tz and --backup-delay go with --backup-schedule. Nothing was changed."
	[[ -n ${vsb_kind}${vsb_wait} && ${vsb_mode} != backup ]] && vstacklet::backup::die "--backup-kind and --backup-wait go with --backup. Nothing was changed."
	if { [[ -n ${vsb_kind} && ${vsb_kind} != door ]] || [[ -n ${vsb_bundle} ]]; } && ((${#vsb_recips[@]} == 0)); then vstacklet::backup::die "--backup-kind and --backup-bundle are for age mode: give the keys with --backup-recipient (in gpg mode only the run-now door's sets have a kind, door). Nothing was changed."; fi
	((${#vsb_recips[@]})) && [[ -z ${vsb_kind} ]] && vsb_kind=manual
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

# @script-note: a backup's name: the UTC time it was taken, or in age mode its kind and that time (nightly-20261201T023000Z); $3 "any" lets the check take either, a restore takes the time alone
vstacklet::backup::setname() {
	if [[ ${3-} == any && $2 =~ ^(nightly|manual|door|prerestore|final)-[0-9]{8}T[0-9]{6}Z$ ]]; then vsb_set="$2" && return 0; fi
	[[ $2 =~ ^[0-9]{8}T[0-9]{6}Z$ ]] || vstacklet::backup::die "$1 takes a backup's name, the UTC time it was taken (for example 20261201T023000Z)${3:+, or an age-mode set name (for example nightly-20261201T023000Z)}; ls ${vsb_root} lists them. Nothing was changed."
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
	# @script-note: the nightly run (--backup-wait) waits up to 3 hours for a backup still running, a long run-now for one, so the night's set is late, not lost; past that it stops and its status says why
	if [[ -n ${vsb_wait-} ]]; then
		if ! flock -n 8; then
			vstacklet::backup::say "another vStacklet backup, check or restore is running; waiting for it (3 hours at most) ..."
			flock -w 10800 8 || vstacklet::backup::die "another vStacklet backup, check or restore held the lock for 3 hours; this run was not taken. Nothing was changed."
		fi
	else
		flock -n 8 || vstacklet::backup::die "another vStacklet backup, check or restore is running; wait for it to finish. Nothing was changed."
	fi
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
		[[ -L /root/vstacklet ]] && vstacklet::backup::die "/root/vstacklet is a symbolic link; it holds the backup key."
		[[ -d /root/vstacklet ]] || install -d -m 700 -o root -g root /root/vstacklet || vstacklet::backup::die "cannot make /root/vstacklet; it holds the backup key."
		# @script-note: the key is written by a redirect, never passed as an argument
		(umask 077 && head -c 48 /dev/urandom | base64 -w 0 >"${vsb_key}.new" && printf '\n' >>"${vsb_key}.new" && mv -f "${vsb_key}.new" "${vsb_key}") || { rm -f "${vsb_key}.new"; vstacklet::backup::die "cannot write the backup key ${vsb_key}."; }
		vsb_newkey=1
	fi
	[[ -f ${vsb_key} && $(stat -c '%u %a' "${vsb_key}") =~ ^0\ [46]00$ ]] || vstacklet::backup::die "${vsb_key} must be a file owned by root and readable by root only (chown root:root ${vsb_key} && chmod 600 ${vsb_key}). Nothing was changed."
	(($(head -n 1 "${vsb_key}" | wc -c) > 32)) || vstacklet::backup::die "${vsb_key} holds no key (its first line must be the key). Nothing was changed."
}

# @script-note: encrypts stdin to stdout; the key is read from its file (--passphrase-file), never from a command's arguments; in age mode with age to the public keys given (no secret key that opens it is on this server)
vstacklet::backup::seal() {
	if ((${#vsb_recips[@]})); then
		age -e "${vsb_age_args[@]}"
		return
	fi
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
	local - stamp name part i=0 n rc tables count d cfg=() p cs co zx=gz.gpg x=gpg
	local -a st=() zip=(gzip -6)
	set -o pipefail
	# @script-note: age mode: compressed with zstd, encrypted with age, each file named by its part and .zst.age; the set is named by its kind and time
	if ((${#vsb_recips[@]})); then zx=zst.age x=age zip=(zstd -q -6 --no-progress); fi
	stamp="$(date -u +%Y%m%dT%H%M%SZ)"
	name="${vsb_kind:+${vsb_kind}-}${stamp}"
	while [[ -e ${vsb_root}/${name} || -e ${vsb_root}/${stamp} ]]; do sleep 1 && stamp="$(date -u +%Y%m%dT%H%M%SZ)" && name="${vsb_kind:+${vsb_kind}-}${stamp}"; done
	vstacklet::backup::workdir
	part="${vsb_work}/set"
	mkdir -m 700 "${part}" || vstacklet::backup::die "cannot write to ${vsb_work}."
	{
		printf 'format=1\ncreated=%s\nhost=%s\nvstacklet=%s\nengine=%s %s\nnote=%s\n' "${stamp}" "$(hostname)" "$(if [[ -n ${vsb_standalone-} ]]; then printf 'vsbackup-%s' "$(awk '/^# @version:/ {print $3; exit}' "${vsb_libfile}" 2>/dev/null)"; else awk '/^# @version:/ {print $3; exit}' "${vstacklet_base_path-}/setup/vstacklet-server-stack.sh" 2>/dev/null; fi)" "${vsb_engine:-none}" "${vsb_version}" "${1-}"
		[[ -n ${vsb_pg-} ]] && printf 'pg=%s\n' "${vsb_pg_version}"
		((${#vsb_recips[@]})) && printf 'mode=age\nkind=%s\nserver=%s\nrecipients=%s\n' "${vsb_kind}" "${vsb_sid}" "${#vsb_recips[@]}"
	} >"${part}/manifest"
	for n in "${vsb_take_dbs[@]}"; do
		i=$((i + 1))
		vstacklet::backup::say "database ${n} ..."
		tables="$(vstacklet::backup::sql "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema = '${n}';")" || vstacklet::backup::die "cannot read database ${n}."
		IFS=$'\t' read -r cs co < <(vstacklet::backup::sql "SELECT DEFAULT_CHARACTER_SET_NAME, DEFAULT_COLLATION_NAME FROM information_schema.SCHEMATA WHERE SCHEMA_NAME = '${n}';")
		[[ ${cs} =~ ^[a-z0-9_]{1,64}$ && ${co} =~ ^[a-z0-9_]{1,64}$ ]] || vstacklet::backup::die "cannot read the character set of database ${n}."
		if [[ ${vsb_engine} == mysql ]]; then
			"${vsb_dump}" --protocol=socket --single-transaction --routines --events --triggers --hex-blob --default-character-set=utf8mb4 --skip-dump-date --set-gtid-purged=OFF "${n}" | "${zip[@]}" | vstacklet::backup::seal >"${part}/db-${i}.sql.${zx}"
		else
			"${vsb_dump}" --protocol=socket --single-transaction --routines --events --triggers --hex-blob --default-character-set=utf8mb4 --skip-dump-date "${n}" | "${zip[@]}" | vstacklet::backup::seal >"${part}/db-${i}.sql.${zx}"
		fi
		st=("${PIPESTATUS[@]}")
		[[ ${st[*]} == "0 0 0" ]] || vstacklet::backup::die "the dump of database ${n} failed (${vsb_dump}, ${zip[0]} and ${x} ended with ${st[*]}); nothing was kept from this run."
		printf 'db %s %s %s %s %s\n' "${i}" "${n}" "${tables}" "${cs}" "${co}" >>"${part}/manifest" || vstacklet::backup::die "cannot write the manifest."
	done
	if ((${#vsb_take_dbs[@]})); then
		vstacklet::backup::say "database accounts ..."
		vstacklet::backup::accounts | "${zip[@]}" | vstacklet::backup::seal >"${part}/accounts.sql.${zx}"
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
		(cd / && runuser -u postgres -- "${vsb_pg_bin}/pg_dump" -p "${vsb_pg_port}" -Fc -d "${n}") 2>"${vsb_work}/pgdump.err" | vstacklet::backup::seal >"${part}/pg-${i}.dump.${x}"
		st=("${PIPESTATUS[@]}")
		[[ ${st[*]} == "0 0" ]] || vstacklet::backup::die "the dump of the PostgreSQL database ${n} failed (pg_dump and ${x} ended with ${st[*]}: $(head -n 2 "${vsb_work}/pgdump.err" | tr '\n' ' ' | cut -c1-200)); nothing was kept from this run."
		vstacklet::backup::pgdbprops "${n}" | "${zip[@]}" | vstacklet::backup::seal >"${part}/pgdb-${i}.sql.${zx}"
		st=("${PIPESTATUS[@]}")
		[[ ${st[*]} == "0 0 0" ]] || vstacklet::backup::die "the settings and grants of the PostgreSQL database ${n} could not be read (${st[*]}); nothing was kept from this run."
		info="$(vstacklet::backup::pgneeds "${n}")" || vstacklet::backup::die "cannot read the roles the PostgreSQL database ${n} needs; nothing was kept from this run."
		[[ ${info} == '!' ]] && vstacklet::backup::say "warning: the PostgreSQL database ${n} needs a role whose name holds characters other than letters, digits and _, which vStacklet's backups do not carry; this backup of it cannot be restored by vStacklet."
		printf 'pgdb %s %s %s %s %s %s %s %s %s\npgneeds %s %s\n' "${i}" "${n}" "${tables}" "${owner}" "${enc}" "${prov}" "${coll}" "${ctype}" "${loc}" "${i}" "${info}" >>"${part}/manifest" || vstacklet::backup::die "cannot write the manifest."
	done
	if ((${#vsb_take_pgdbs[@]})); then
		vstacklet::backup::say "PostgreSQL roles ..."
		: >"${vsb_work}/skipped"
		vstacklet::backup::pgroles | "${zip[@]}" | vstacklet::backup::seal >"${part}/pgroles.sql.${zx}"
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
		tar -C / --one-file-system -cpvf - "${d#/}" 2>"${vsb_work}/list-${i}" | "${zip[@]}" | vstacklet::backup::seal >"${part}/dir-${i}.tar.${zx}"
		st=("${PIPESTATUS[@]}")
		rc="${st[0]}"
		if [[ ${st[1]} != 0 || ${st[2]} != 0 ]] || ((rc > 1)); then vstacklet::backup::die "the archive of ${d} failed (tar, ${zip[0]} and ${x} ended with ${st[*]}: $(grep '^tar: ' "${vsb_work}/list-${i}" | head -n 2 | tr '\n' ' ')); nothing was kept from this run."; fi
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
		# @script-note: the signing key, vsbackup's remote credentials and the heartbeat's URL (which may carry its own secret) never go into a set: whoever opens a set must not be able to sign one, reach the remotes or post as this server
		tar -C / --exclude=etc/vstacklet/backup-sign.key --exclude=etc/vstacklet/backup-sign.key.new --exclude=etc/vstacklet/rclone.conf --exclude=etc/vstacklet/heartbeat.conf --exclude=etc/vstacklet/heartbeat.conf.new -cpf - "${cfg[@]}" 2>"${vsb_work}/list-config" | "${zip[@]}" | vstacklet::backup::seal >"${part}/config.tar.${zx}"
		st=("${PIPESTATUS[@]}")
		if [[ ${st[1]} != 0 || ${st[2]} != 0 ]] || ((st[0] > 1)); then vstacklet::backup::die "the configuration archive failed (${st[*]}); nothing was kept from this run."; fi
		rm -f "${vsb_work}/list-config"
		printf 'config /%s\n' "${cfg[@]}" >>"${part}/manifest"
	fi
	[[ -n ${vsb_remote} ]] && printf 'remote %s\nrhost %s\n' "${vsb_remote}" "${vsb_rhost}" >>"${part}/manifest"
	vstacklet::backup::seal <"${part}/manifest" >"${part}/manifest.${x}" || vstacklet::backup::die "cannot encrypt the manifest; nothing was kept from this run."
	if ((${#vsb_recips[@]})); then
		vstacklet::backup::counts "${part}" "${name}"
		# @script-note: SHA256SUMS lists every encrypted file and the counts file, which stays on this server (its line is the one a remote copy lacks); SHA256SUMS.sig, Ed25519 over SHA256SUMS with this server's signing key, marks the set complete
		if ! { { (cd "${part}" && sha256sum -- *.age) && printf '%s  %s.counts\n' "$(sha256sum <"${vsb_work}/counts" | cut -c1-64)" "${name}"; } >"${part}/SHA256SUMS"; }; then vstacklet::backup::die "cannot write SHA256SUMS; nothing was kept from this run."; fi
		vstacklet::backup::track encrypted ok
		openssl pkeyutl -sign -rawin -inkey "${vsb_sign}" -in "${part}/SHA256SUMS" -out "${part}/SHA256SUMS.sig" 2>/dev/null || vstacklet::backup::die "cannot sign SHA256SUMS with ${vsb_sign}; nothing was kept from this run."
		vstacklet::backup::track signed ok
	else
		(cd "${part}" && sha256sum -- *.gpg >SHA256SUMS) || vstacklet::backup::die "cannot write SHA256SUMS; nothing was kept from this run."
		vstacklet::backup::track encrypted ok
	fi
	rm -f "${part}/manifest"
	if ! { chmod 600 "${part}"/* && chmod 700 "${part}"; }; then vstacklet::backup::die "cannot set the backup's modes."; fi
	if ((${#vsb_recips[@]})); then
		install -m 600 -o root -g root "${vsb_work}/counts" "${vsb_root}/${name}.counts" || vstacklet::backup::die "cannot write ${vsb_root}/${name}.counts; nothing was kept from this run."
	fi
	mv -T "${part}" "${vsb_root}/${name}" || { rm -f "${vsb_root}/${name}.counts"; vstacklet::backup::die "cannot move the backup into ${vsb_root}; nothing was kept from this run."; }
	sync
	vstacklet::backup::track local ok
	vstacklet::backup::cleanup
	declare -g vsb_stamp="${name}"
}

# @script-note: the counts file of an age-mode set, root's only and never uploaded, so the set can be checked here without the age identity: tables per database, entries per folder, each encrypted file's size and how many keys each file is encrypted to; written to the work folder, listed in SHA256SUMS
vstacklet::backup::counts() {
	local part="$1" f
	{
		printf 'set %s\nrecipients %s\nsalt %s\n' "$2" "${#vsb_recips[@]}" "$(head -c 16 /dev/urandom | od -An -tx1 | tr -d ' \n')"
		awk '$1 == "db" || $1 == "pgdb" || $1 == "dir" {print $1, $2, $4}' "${part}/manifest"
		for f in "${part}"/*.age; do printf 'size %s %s\n' "${f##*/}" "$(stat -c %s "${f}")"; done
	} >"${vsb_work}/counts" || vstacklet::backup::die "cannot write the counts file; nothing was kept from this run."
}

##################################################################################
# @name: vstacklet::backup::run
# @description: `vstacklet --backup`: the key (made the first time; in age mode the signing key and this server's id), the folders, one backup, the copy to every remote (the one given with `--backup-remote` and vsbackup's own Dropbox and Google Drive remotes), each verified by name, size and hash, then the old backups removed (here and at each remote whose copy worked), and the status written to /var/lib/vsbackup/status.json.
##################################################################################
vstacklet::backup::run() {
	local stamp size i
	vstacklet::backup::folders
	if ((${#vsb_recips[@]} == 0)); then
		vstacklet::backup::conf_read
		printf '%s\n' "${vsb_saved[@]}" | grep -q '^--backup-recipient ' && vstacklet::backup::die "this server's backups are in age mode (keys saved in ${vsb_conf}); a backup without --backup-recipient would be encrypted with a key kept on this server. Take one with the saved keys: vsbackup run. Nothing was changed."
	fi
	if ((${#vsb_recips[@]})); then
		vstacklet::backup::agemode
	else
		vstacklet::backup::key make
		[[ -n ${vsb_newkey} ]] && vstacklet::backup::say "a new backup key was made: ${vsb_key}. Keep a copy of it away from this server: without it no backup can be restored."
	fi
	vstacklet::backup::remotes
	if [[ ${vsb_dbs[0]-} != none ]]; then vstacklet::backup::engine; vstacklet::backup::pgengine; fi
	vstacklet::backup::databases
	vstacklet::backup::directories
	((${#vsb_take_dbs[@]} + ${#vsb_take_pgdbs[@]} + ${#vsb_take_dirs[@]})) || vstacklet::backup::die "nothing to back up: no database and no folder (by default every database and /var/www). Nothing was changed."
	vstacklet::backup::room
	vstacklet::backup::take ""
	stamp="${vsb_stamp}"
	vsb_t_set="${stamp}"
	size="$(du -sh -- "${vsb_root}/${stamp}" | cut -f1)"
	vsb_t_size="$(du -sb -- "${vsb_root}/${stamp}" | cut -f1)"
	if ((${#vsb_recips[@]})); then
		vstacklet::backup::say "backup ${stamp} written to ${vsb_root}/${stamp} (${size}): ${#vsb_take_dbs[@]} databases${vsb_pg:+, ${#vsb_take_pgdbs[@]} PostgreSQL databases}, ${#vsb_take_dirs[@]} folders and the configuration, each file encrypted with age to ${#vsb_recips[@]} keys and SHA256SUMS signed with ${vsb_sign}; the names are inside its encrypted manifest."
	else
		vstacklet::backup::say "backup ${stamp} written to ${vsb_root}/${stamp} (${size}): ${#vsb_take_dbs[@]} databases (${vsb_take_dbs[*]:-none})${vsb_pg:+, ${#vsb_take_pgdbs[@]} PostgreSQL databases (${vsb_take_pgdbs[*]:-none})}, ${#vsb_take_dirs[@]} folders (${vsb_take_dirs[*]:-none}) and the configuration, encrypted with ${vsb_key}."
	fi
	# @script-note: a failed copy to one remote never stops the copy to another, and still lets the local rotation run, so a remote that stays down does not fill the disk; the run then ends with an error naming each remote that failed
	local -a rfail=() bad=()
	((${#vsb_rn[@]})) && vstacklet::backup::workdir
	for i in "${!vsb_rn[@]}"; do
		if vstacklet::backup::remote_copy "${stamp}" "${i}" && vstacklet::backup::catchup "${stamp}" "${i}"; then rfail[i]=0; else rfail[i]=1 && bad+=("${vsb_rn[i]}"); fi
	done
	declare -g vsb_held=""
	vstacklet::backup::rotate "${vsb_keep}" "${stamp}" "${rfail[@]}"
	vstacklet::backup::cleanup
	[[ -n ${vsb_held} ]] && bad+=("${vsb_held}")
	((${#bad[@]})) && vstacklet::backup::die "backup ${stamp} is kept here, but at ${bad[*]} its copy or the check of the sets there failed (above, with the sets named and the way out)."
	vstacklet::backup::track_end ok ""
	if ((${#vsb_recips[@]})); then vstacklet::backup::say "check it here, without the age identity, with: vstacklet --backup-check ${stamp}"; else vstacklet::backup::say "check that it restores with: vstacklet --backup-check ${stamp}"; fi
}

# @script-note: age mode's own setup: this server's id (made once and kept in /etc/vstacklet/backup.conf; it names the server's folder at each remote, never its host or domain name), the signing key (made on the first age-mode run), and age's arguments for the keys given
vstacklet::backup::agemode() {
	local k
	vstacklet::backup::serverid
	vstacklet::backup::signkey make
	declare -ga vsb_age_args=()
	for k in "${vsb_recips[@]}"; do vsb_age_args+=(-r "${k}"); done
}

# @script-note: this server's backup id, made once (12 random lowercase letters) and kept in backup.conf with the options saved there; age mode names the server's folder at each remote by it, and the heartbeat carries it
vstacklet::backup::serverid() {
	vstacklet::backup::conf_read
	[[ -n ${vsb_sid} ]] && return 0
	vsb_sid="$(LC_ALL=C tr -dc '[:lower:]' </dev/urandom | head -c 12)"
	[[ ${vsb_sid} =~ ^[a-z]{12}$ ]] || vstacklet::backup::die "cannot make this server's backup id."
	vstacklet::backup::conf_write "${vsb_saved[@]}"
}

##################################################################################
# @name: vstacklet::backup::signkey
# @description: The signing key: /etc/vstacklet/backup-sign.key, an Ed25519 key owned by root, mode 600, made on the first age-mode run, or by `vsbackup heartbeat --url` in either mode. Every age-mode set's SHA256SUMS is signed with it (SHA256SUMS.sig), so a set is complete, here and at a remote, only when its signature is there and verifies. Its public half is printed with a line to keep a copy off the server, because a restore on a new server trusts that key; every heartbeat is signed with it too, so the heartbeat's receiver knows this server by it. With "make" a missing key is made; otherwise a missing key stops the command.
##################################################################################
vstacklet::backup::signkey() {
	# @script-note: with "check" it only says whether the key is there, root's only and readable (true or false, no message), for a caller that must not stop
	if [[ ${1-} == check ]]; then
		[[ -f ${vsb_sign} && ! -L ${vsb_sign} && $(stat -c '%u %a' "${vsb_sign}") =~ ^0\ [46]00$ ]] && vstacklet::backup::signpub >/dev/null
		return
	fi
	[[ -L ${vsb_sign} ]] && vstacklet::backup::die "${vsb_sign} is a symbolic link; the signing key must be a file. Nothing was changed."
	if [[ ! -e ${vsb_sign} ]]; then
		[[ ${1-} == make ]] || vstacklet::backup::die "the signing key ${vsb_sign} is missing. Nothing was changed."
		vstacklet::backup::etcdir
		(umask 077 && openssl genpkey -algorithm ed25519 -out "${vsb_sign}.new" 2>/dev/null && mv -f "${vsb_sign}.new" "${vsb_sign}") || { rm -f "${vsb_sign}.new"; vstacklet::backup::die "cannot make the signing key ${vsb_sign}."; }
		vstacklet::backup::say "a new signing key was made: ${vsb_sign}. Its public key is $(vstacklet::backup::signpub); keep a copy of it off this server: a restore on a new server trusts the age-mode sets this key signed, and a heartbeat's receiver knows this server by it."
	fi
	[[ -f ${vsb_sign} && $(stat -c '%u %a' "${vsb_sign}") =~ ^0\ [46]00$ ]] || vstacklet::backup::die "${vsb_sign} must be a file owned by root and readable by root only (chown root:root ${vsb_sign} && chmod 600 ${vsb_sign}). Nothing was changed."
	vstacklet::backup::signpub >/dev/null || vstacklet::backup::die "${vsb_sign} is not an Ed25519 key openssl reads. Nothing was changed."
}

# @script-note: the signing key's public half (base64 of its DER form, one line) and, with "fp", its SHA-256 fingerprint
vstacklet::backup::signpub() {
	local der
	der="$(openssl pkey -in "${vsb_sign}" -pubout -outform DER 2>/dev/null | base64 -w 0)" || return 1
	[[ ${der} =~ ^MCowBQYDK2VwAyEA[A-Za-z0-9+/]{43}=$ ]] || return 1
	if [[ ${1-} == fp ]]; then printf 'SHA256:%s\n' "$(printf '%s' "${der}" | base64 -d | sha256sum | cut -c1-64)"; else printf '%s\n' "${der}"; fi
}

# @script-note: true when signature file $2 is the signing key's over file $1
vstacklet::backup::verify() {
	local pem rc
	pem="$(mktemp)" || return 1
	openssl pkey -in "${vsb_sign}" -pubout -out "${pem}" 2>/dev/null && openssl pkeyutl -verify -pubin -inkey "${pem}" -rawin -in "$1" -sigfile "$2" >/dev/null 2>&1
	rc=$?
	rm -f "${pem}"
	return "${rc}"
}

##################################################################################
# @name: vstacklet::backup::conf
# @description: /etc/vstacklet/backup.conf (root, mode 600) holds this server's backup id and the options the schedule saved, one per line, read line by line against the same patterns the options take and never run as a script. `vsbackup run` and the request door use the saved options.
##################################################################################
vstacklet::backup::conf_read() {
	declare -g vsb_sid=""
	declare -ga vsb_saved=()
	local l
	[[ -e ${vsb_conf} ]] || return 0
	[[ -f ${vsb_conf} && ! -L ${vsb_conf} && $(stat -c '%u %a' "${vsb_conf}") =~ ^0\ [46]00$ ]] || vstacklet::backup::die "${vsb_conf} must be a file owned by root and readable by root only. Nothing was changed."
	while IFS= read -r l || [[ -n ${l} ]]; do
		case "${l}" in
		"" | \#*) ;;
		server_id=*)
			[[ ${l#server_id=} =~ ^[a-z]{12}$ ]] || vstacklet::backup::die "${vsb_conf}: the server_id line is not 12 letters. Nothing was changed."
			vsb_sid="${l#server_id=}"
			;;
		*)
			[[ ${l} =~ ^--backup-(recipient|remote|db|dir|keep|tz|delay)\ [A-Za-z0-9_./:+-]{1,200}$ || ${l} == --backup-bundle ]] || vstacklet::backup::die "${vsb_conf} holds a line vStacklet does not take: ${l:0:60}. Nothing was changed."
			vsb_saved+=("${l}")
			;;
		esac
	done <"${vsb_conf}"
	return 0
}

# @script-note: /etc/vstacklet, where backup.conf, the signing key and vsbackup's remotes live; made (root, 755) on a server vStacklet did not install
vstacklet::backup::etcdir() {
	[[ -L /etc/vstacklet ]] && vstacklet::backup::die "/etc/vstacklet is a symbolic link. Nothing was changed."
	[[ -d /etc/vstacklet ]] || install -d -m 755 -o root -g root /etc/vstacklet || vstacklet::backup::die "cannot make /etc/vstacklet."
}

# @script-note: writes backup.conf whole (this server's id, then the option lines given), by a rename
vstacklet::backup::conf_write() {
	vstacklet::backup::etcdir
	[[ -L ${vsb_conf} ]] && vstacklet::backup::die "${vsb_conf} is a symbolic link. Nothing was changed."
	# @script-note: each part is an if, so an empty id or no options never fails the write
	if ! (
		umask 077
		{
			printf '# Written by vStacklet (vstacklet --backup-schedule, vsbackup schedule); read line by line, never run\n'
			if [[ -n ${vsb_sid} ]]; then printf 'server_id=%s\n' "${vsb_sid}"; fi
			if (($#)); then printf '%s\n' "$@"; fi
		} >"${vsb_conf}.new" && mv -f "${vsb_conf}.new" "${vsb_conf}"
	); then
		rm -f "${vsb_conf}.new"
		vstacklet::backup::die "cannot write ${vsb_conf}."
	fi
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

# @script-note: the pattern of the set names this mode makes and rotates: in gpg mode the time alone (the shipped name) or a door set; in age mode every kind, and the gpg names from before
vstacklet::backup::setre() {
	if ((${#vsb_recips[@]})); then printf '%s' '^((nightly|manual|door|prerestore|final)-)?[0-9]{8}T[0-9]{6}Z$'; else printf '%s' '^(door-)?[0-9]{8}T[0-9]{6}Z$'; fi
}

##################################################################################
# @name: vstacklet::backup::remotes
# @description: The remotes a run copies to. The one given with `--backup-remote` (set up with `rclone config`; its credentials stay in rclone's own root-only file, checked as before) takes every set: in gpg mode in this server's hostname folder, as shipped; in age mode in its server-id folder (`vsb_rh` keeps the hostname folder, where the gpg sets from before age mode are rotated out). vsbackup's own remotes in /etc/vstacklet/rclone.conf (root, mode 600, set and checked here), at most one named dropbox and one named gdrive, take age-mode sets only, in vsbackup/<server id>: a gpg-mode run leaves them out and says so, so no set whose key is on the server and no host name reaches them. A `--backup-remote` with the name of one of vsbackup's own is refused.
# @arg: $1 - "age" to list the remotes of age mode when no key is given (the check)
##################################################################################
vstacklet::backup::remotes() {
	declare -ga vsb_rn=() vsb_rk=() vsb_rc=() vsb_rb=() vsb_rh=()
	local list="" age="" n
	if ((${#vsb_recips[@]})) || [[ ${1-} == age ]]; then age=1; fi
	if [[ -e ${vsb_vconf} ]]; then
		[[ -f ${vsb_vconf} && ! -L ${vsb_vconf} ]] || vstacklet::backup::die "${vsb_vconf} is not a file. Nothing was changed."
		if ! { chown root:root "${vsb_vconf}" && chmod 600 "${vsb_vconf}"; }; then vstacklet::backup::die "cannot make ${vsb_vconf} root's only (mode 600). Nothing was changed."; fi
		command -v rclone >/dev/null 2>&1 || vstacklet::backup::die "${vsb_vconf} names remotes, and rclone is not installed: apt-get install rclone. Nothing was changed."
		list="$(rclone --ask-password=false --config "${vsb_vconf}" listremotes 2>/dev/null)" || vstacklet::backup::die "rclone cannot read ${vsb_vconf}. Nothing was changed."
	fi
	if [[ -n ${vsb_remote} ]]; then
		for n in dropbox gdrive; do
			[[ ${vsb_remote%%:*} == "${n}" ]] && grep -qxF -- "${n}:" <<<"${list}" && vstacklet::backup::die "--backup-remote ${vsb_remote} has the name of vsbackup's own remote ${n} (${vsb_vconf}); give the remote in rclone config another name. Nothing was changed."
		done
		vstacklet::backup::remote_ok
		vsb_rn+=("${vsb_remote%%:*}") vsb_rk+=(rclone) vsb_rc+=("${vsb_rconf}") vsb_rh+=("$(vstacklet::backup::remote_path "")")
		if [[ -n ${age} ]]; then
			[[ ${vsb_sid-} =~ ^[a-z]{12}$ ]] || vstacklet::backup::die "this server has no backup id in ${vsb_conf}. Nothing was changed."
			if [[ ${vsb_remote} == *: ]]; then vsb_rb+=("${vsb_remote}${vsb_sid}"); else vsb_rb+=("${vsb_remote%/}/${vsb_sid}"); fi
		else
			vsb_rb+=("${vsb_rh[-1]}")
		fi
	fi
	for n in dropbox gdrive; do
		grep -qxF -- "${n}:" <<<"${list}" || continue
		if [[ -z ${age} ]]; then
			vstacklet::backup::say "note: vsbackup's own remote ${n} takes age-mode sets only; this gpg-mode run leaves it out."
			continue
		fi
		[[ ${vsb_sid-} =~ ^[a-z]{12}$ ]] || vstacklet::backup::die "this server has no backup id in ${vsb_conf}. Nothing was changed."
		vsb_rn+=("${n}") vsb_rc+=("${vsb_vconf}") vsb_rb+=("${n}:vsbackup/${vsb_sid}") vsb_rh+=("")
		if [[ ${n} == dropbox ]]; then vsb_rk+=(dropbox); else vsb_rk+=(drive); fi
	done
	return 0
}

# @script-note: copies set $1 to remote number $2 and compares it there by name, size and hash. In age mode the files go first, then the bundle (set.tar, with --backup-bundle), then SHA256SUMS.sig last, so a set at a remote with its signature is whole; the free space a remote reports is read first and a set that won't fit is refused with the numbers
vstacklet::backup::remote_copy() {
	local set="$1" i="$2" to from conf free need
	to="${vsb_rb[i]}/${set}" conf="${vsb_rc[i]}" from="${vsb_root}/${set}"
	vstacklet::backup::track "remote ${vsb_rn[i]} uploaded" failed
	vstacklet::backup::track "remote ${vsb_rn[i]} verified" skipped
	vsb_r_free[i]="" vsb_r_sets[i]=""
	((${#vsb_recips[@]})) && vstacklet::backup::stage "${set}" && from="${vsb_stage}"
	vstacklet::backup::say "copying ${set} to ${to} ..."
	free="$(rclone --ask-password=false --config "${conf}" about --json "${vsb_rb[i]%%:*}:" 2>/dev/null | grep -oE '"free": ?[0-9]+' | grep -oE '[0-9]+$')"
	need="$(du -sbL -- "${from}" | cut -f1)"
	if [[ ${free} =~ ^[0-9]+$ ]]; then
		vsb_r_free[i]="${free}"
		((free > need)) || { vstacklet::backup::say "error: ${to} has ${free} bytes free and the set needs ${need}; it was not copied there."; return 1; }
	fi
	if ((${#vsb_recips[@]})); then
		if ! { rclone --ask-password=false --config "${conf}" copy --immutable --exclude SHA256SUMS.sig --exclude set.tar "${from}" "${to}" && { [[ ! -f ${from}/set.tar ]] || rclone --ask-password=false --config "${conf}" copy --immutable --include set.tar "${from}" "${to}"; } && rclone --ask-password=false --config "${conf}" copy --immutable --include SHA256SUMS.sig "${from}" "${to}"; } >/dev/null 2>"${vsb_root}/.rclone.err"; then
			vstacklet::backup::say "error: the copy to ${to} failed: $(head -n 3 "${vsb_root}/.rclone.err" | tr '\n' ' ' | cut -c1-300)"
			rm -f "${vsb_root}/.rclone.err"
			return 1
		fi
	elif ! rclone --ask-password=false --config "${conf}" copy --immutable "${from}" "${to}" >/dev/null 2>"${vsb_root}/.rclone.err"; then
		vstacklet::backup::say "error: the copy to ${to} failed: $(head -n 3 "${vsb_root}/.rclone.err" | tr '\n' ' ' | cut -c1-300)"
		rm -f "${vsb_root}/.rclone.err"
		return 1
	fi
	vstacklet::backup::track "remote ${vsb_rn[i]} uploaded" ok
	if ! rclone --ask-password=false --config "${conf}" check --one-way "${from}" "${to}" >/dev/null 2>"${vsb_root}/.rclone.err"; then
		vstacklet::backup::track "remote ${vsb_rn[i]} verified" failed
		vstacklet::backup::say "error: the copy at ${to} does not match the backup: $(grep -iE 'differ|not found|error' "${vsb_root}/.rclone.err" | head -n 3 | tr '\n' ' ' | cut -c1-300)"
		rm -f "${vsb_root}/.rclone.err"
		return 1
	fi
	rm -f "${vsb_root}/.rclone.err"
	vstacklet::backup::track "remote ${vsb_rn[i]} verified" ok
	vstacklet::backup::say "copied to ${to} and compared."
}

# @script-note: the age-mode set as it goes to the remotes, in the work folder: hard links to the set's files, and with --backup-bundle set.tar, one plain tar of every file of the set (SHA256SUMS and SHA256SUMS.sig included, ciphertext inside), so whoever downloads one file has the whole set; the counts file stays here
vstacklet::backup::stage() {
	declare -g vsb_stage="${vsb_work}/stage-$1"
	local -a files=()
	[[ -d ${vsb_stage} ]] && return 0
	if ! { mkdir -m 700 "${vsb_stage}" && cp -al -- "${vsb_root}/$1/." "${vsb_stage}/"; }; then vstacklet::backup::die "cannot stage ${1} for the remotes."; fi
	[[ -n ${vsb_bundle} ]] || return 0
	mapfile -t files < <(cd "${vsb_root}/$1" && LC_ALL=C ls -1)
	tar -C "${vsb_root}/$1" --owner=0 --group=0 --numeric-owner --mode=600 -cf "${vsb_stage}/set.tar" -- "${files[@]}" || vstacklet::backup::die "cannot write the bundle set.tar for ${1}."
}

# @script-note: catches up remote number $2 after set $1 reached it: every set here that the rules keep and the remote lacks (a night whose copy failed, say) is copied there too, oldest first; in age mode a folder there without its SHA256SUMS.sig is a copy that stopped part way, so it is removed and copied again; each catch-up set's staging goes as soon as it is copied
vstacklet::backup::catchup() {
	local cur="$1" i="$2" s re l
	local -a here=() there=() drop=()
	re="$(vstacklet::backup::setre)"
	mapfile -t here < <(find "${vsb_root}" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' | grep -E "${re}" | grep -vxF -- "${cur}" | awk '{t = $0; sub(/^[a-z]+-/, "", t); print t, $0}' | LC_ALL=C sort | cut -d' ' -f2)
	((${#here[@]})) || return 0
	mapfile -t drop < <(printf '%s\n' "${here[@]}" "${cur}" | vstacklet::backup::prune "${vsb_keep}" "${cur}")
	mapfile -t there < <(rclone --ask-password=false --config "${vsb_rc[i]}" lsf --dirs-only "${vsb_rb[i]}" 2>/dev/null | sed 's#/$##')
	for s in "${here[@]}"; do
		# @script-note: in age mode the gpg sets from before stay in the hostname folder; they are not copied into the server-id folder
		[[ ${s} =~ ^[0-9]{8}T && ${#vsb_recips[@]} -gt 0 ]] && continue
		printf '%s\n' "${drop[@]}" | grep -qxF -- "${s}" && continue
		if printf '%s\n' "${there[@]}" | grep -qxF -- "${s}"; then
			((${#vsb_recips[@]})) || continue
			l="$(rclone --ask-password=false --config "${vsb_rc[i]}" lsf "${vsb_rb[i]}/${s}" 2>/dev/null)" || continue
			grep -qxF SHA256SUMS.sig <<<"${l}" && continue
			rclone --ask-password=false --config "${vsb_rc[i]}" purge "${vsb_rb[i]}/${s}" >/dev/null 2>&1 || continue
			vstacklet::backup::say "removed the copy of ${s} at ${vsb_rb[i]} that stopped part way (no SHA256SUMS.sig); copying it again."
		fi
		# @script-note: only a whole set here is sent: in age mode one whose signature verifies
		if ((${#vsb_recips[@]})); then vstacklet::backup::verify "${vsb_root}/${s}/SHA256SUMS" "${vsb_root}/${s}/SHA256SUMS.sig" || continue; fi
		vstacklet::backup::say "catching up: ${s} is not at ${vsb_rb[i]} yet."
		vstacklet::backup::remote_copy "${s}" "${i}" || return 1
		rm -rf --one-file-system -- "${vsb_work:?}/stage-${s}"
	done
	return 0
}

# @script-note: the free-space rule: before anything is written, /backup/vstacklet must have room for the set: the largest set of this mode kept here and a quarter more (doubled in age mode with the bundle, since set.tar is made beside the set); with no earlier set, the databases and folders as they are now, uncompressed; the run is refused with the numbers otherwise, so a nearly full disk never fills up during a backup
vstacklet::backup::room() {
	local need=0 n d x free last how
	# @script-note: the largest set of this mode kept here, so a small backup taken by hand never lowers the bound for the next nightly
	last="$(find "${vsb_root}" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' 2>/dev/null | grep -E "$(vstacklet::backup::setre)" | while IFS= read -r n; do printf '%s %s\n' "$(du -sb -- "${vsb_root}/${n}" | cut -f1)" "${n}"; done | LC_ALL=C sort -n | tail -n 1)"
	if [[ -n ${last} ]]; then
		x="${last%% *}"
		need=$((x + x / 4)) how="the largest set kept here, ${last#* }, and a quarter more"
	else
		for n in "${vsb_take_dbs[@]}"; do
			x="$(vstacklet::backup::sql "SELECT COALESCE(SUM(data_length + index_length), 0) FROM information_schema.tables WHERE table_schema = '${n}';")"
			[[ ${x} =~ ^[0-9]+$ ]] && need=$((need + x))
		done
		for n in "${vsb_take_pgdbs[@]}"; do
			x="$(vstacklet::backup::pgsql "SELECT pg_database_size('${n}');")"
			[[ ${x} =~ ^[0-9]+$ ]] && need=$((need + x))
		done
		for d in "${vsb_take_dirs[@]}"; do
			x="$(du -sbx -- "${d}" 2>/dev/null | cut -f1)"
			[[ ${x} =~ ^[0-9]+$ ]] && need=$((need + x))
		done
		how="the databases and folders as they are now, uncompressed, with no earlier set to go by"
	fi
	((${#vsb_recips[@]})) && [[ -n ${vsb_bundle} ]] && need=$((need * 2)) how+=", twice with the bundle"
	free="$(df -B1 --output=avail "${vsb_root}" 2>/dev/null | tail -n 1 | tr -d ' ')"
	[[ ${free} =~ ^[0-9]+$ ]] || vstacklet::backup::die "cannot read the free space in ${vsb_root}. Nothing was changed."
	((free > need)) || vstacklet::backup::die "this backup needs up to ${need} bytes (${how}) and ${vsb_root} has ${free} bytes free; nothing was taken. Free some space, or choose less with --backup-db and --backup-dir. Nothing was changed."
}

# @script-note: the set names in a list on stdin that a run removes (one per line), keeping $1 nightly sets (the shipped rule: the newest $1, when $1 is given; sets named by time alone, from before age mode, count as nightly), manual and prerestore sets for 7 days, one door set (the newest), every final set; $2 is never removed
vstacklet::backup::prune() {
	local keep="$1" spare="$2" cut
	cut="$(date -u -d '7 days ago' +%Y%m%dT%H%M%SZ)"
	awk -v keep="${keep}" -v spare="${spare}" -v cut="${cut}" '
		{ t = $0; k = "nightly"; if (match($0, /^[a-z]+-/)) { k = substr($0, 1, RLENGTH - 1); t = substr($0, RLENGTH + 1) } print t, k, $0 }' | LC_ALL=C sort | awk -v keep="${keep}" -v spare="${spare}" -v cut="${cut}" '
		{ t[NR] = $1; k[NR] = $2; n[NR] = $3; if ($2 == "nightly") nn++; if ($2 == "door") last = NR }
		END {
			drop = (keep != "" && nn > keep) ? nn - keep : 0
			for (i = 1; i <= NR; i++) {
				if (n[i] == spare) continue
				if (k[i] == "nightly" && drop > 0) { print n[i]; drop--; continue }
				if ((k[i] == "manual" || k[i] == "prerestore") && t[i] < cut) print n[i]
				if (k[i] == "door" && i != last) print n[i]
			}
		}'
}

##################################################################################
# @name: vstacklet::backup::rotate
# @description: Removes the sets the rules no longer keep (`vstacklet::backup::prune`), here and at each remote whose copy worked this run (a remote whose copy failed keeps all it has). In age mode, at each remote first: a set folder whose listing names no SHA256SUMS.sig is a copy that stopped part way and is removed by its exact name; a set whose signature is there but does not verify with this server's signing key (a key made again, or a changed file), or whose files cannot be read, is kept, that remote's check fails with the reason, and nothing is removed there this run. The gpg sets this server left at the `--backup-remote` before age mode (its hostname folder) count as older nightly sets and are rotated out there. Each remote's set count is kept for the status.
# @arg: $1 - how many nightly sets to keep, or empty for no count rule
# @arg: $2 - the set this run made, never removed
# @arg: $3... - per remote, 1 when its copy failed this run
##################################################################################
vstacklet::backup::rotate() {
	local keep="$1" spare="$2" i s re l sums sig hold
	shift 2
	local -a rfails=("$@") sets=() old=() gsets=()
	re="$(vstacklet::backup::setre)"
	mapfile -t old < <(find "${vsb_root}" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' | grep -E "${re}" | vstacklet::backup::prune "${keep}" "${spare}")
	for s in "${old[@]}"; do
		[[ -n ${s} ]] || continue
		rm -rf --one-file-system -- "${vsb_root:?}/${s}" && rm -f -- "${vsb_root}/${s}.counts" && vstacklet::backup::say "removed the old backup ${s}${keep:+ (keeping the newest ${keep} nightly)}."
	done
	for i in "${!vsb_rn[@]}"; do
		if [[ ${rfails[i]-0} == 1 ]]; then vstacklet::backup::say "the backups at ${vsb_rb[i]} are kept as they are: this run's copy there failed."; continue; fi
		mapfile -t sets < <(rclone --ask-password=false --config "${vsb_rc[i]}" lsf --dirs-only "${vsb_rb[i]}" 2>/dev/null | sed 's#/$##' | grep -E "${re}")
		gsets=() hold=""
		if ((${#vsb_recips[@]})); then
			sums="$(mktemp)" sig="$(mktemp)"
			for s in "${sets[@]}"; do
				[[ ${s} == "${spare}" || ${s} =~ ^[0-9]{8}T ]] && continue
				if ! l="$(rclone --ask-password=false --config "${vsb_rc[i]}" lsf "${vsb_rb[i]}/${s}" 2>/dev/null)"; then hold+="${s} (could not be listed) "; continue; fi
				if ! grep -qxF SHA256SUMS.sig <<<"${l}"; then
					if rclone --ask-password=false --config "${vsb_rc[i]}" purge "${vsb_rb[i]}/${s}" >/dev/null 2>&1; then vstacklet::backup::say "removed the incomplete set ${s} at ${vsb_rb[i]} (a copy that stopped part way: no SHA256SUMS.sig)."; else vstacklet::backup::say "warning: could not remove the incomplete set ${s} at ${vsb_rb[i]}."; fi
					continue
				fi
				if ! { rclone --ask-password=false --config "${vsb_rc[i]}" cat "${vsb_rb[i]}/${s}/SHA256SUMS" >"${sums}" 2>/dev/null && rclone --ask-password=false --config "${vsb_rc[i]}" cat "${vsb_rb[i]}/${s}/SHA256SUMS.sig" >"${sig}" 2>/dev/null; }; then hold+="${s} (its signature could not be read) "; continue; fi
				vstacklet::backup::verify "${sums}" "${sig}" || hold+="${s} (signed by another key or changed) "
			done
			rm -f "${sums}" "${sig}"
			mapfile -t sets < <(rclone --ask-password=false --config "${vsb_rc[i]}" lsf --dirs-only "${vsb_rb[i]}" 2>/dev/null | sed 's#/$##' | grep -E "${re}")
			# @script-note: the gpg sets from before age mode, in the hostname folder of the --backup-remote, count as older nightly sets
			[[ ${vsb_rk[i]} == rclone && -n ${vsb_rh[i]} ]] && mapfile -t gsets < <(rclone --ask-password=false --config "${vsb_rc[i]}" lsf --dirs-only "${vsb_rh[i]}" 2>/dev/null | sed 's#/$##' | grep -E '^[0-9]{8}T[0-9]{6}Z$')
		fi
		if [[ -n ${hold} ]]; then
			vstacklet::backup::say "warning: nothing is removed at ${vsb_rb[i]} this run, and it keeps every set until this is settled: ${hold% }. If the signing key was made again, put the old one back at ${vsb_sign} (its fingerprint is in what vsbackup status and the rollback's plan printed before); or, after looking at them, remove those sets there yourself (rclone purge <remote folder>/<set>)."
			vstacklet::backup::track "remote ${vsb_rn[i]} verified" failed
			vsb_held="${vsb_held:+${vsb_held}, }${vsb_rn[i]}"
		else
			mapfile -t old < <(printf '%s\n' "${sets[@]}" "${gsets[@]}" | grep . | vstacklet::backup::prune "${keep}" "${spare}")
			for s in "${old[@]}"; do
				[[ -n ${s} ]] || continue
				l="${vsb_rb[i]}"
				[[ ${#vsb_recips[@]} -gt 0 && ${s} =~ ^[0-9]{8}T ]] && l="${vsb_rh[i]}"
				if rclone --ask-password=false --config "${vsb_rc[i]}" purge "${l}/${s}" >/dev/null 2>&1; then vstacklet::backup::say "removed the old backup ${s} at ${l}."; else vstacklet::backup::say "warning: could not remove the old backup ${s} at ${l}."; fi
			done
		fi
		vsb_r_sets[i]="$(rclone --ask-password=false --config "${vsb_rc[i]}" lsf --dirs-only "${vsb_rb[i]}" 2>/dev/null | sed 's#/$##' | grep -cE "${re}")"
	done
}

##################################################################################
# @name: vstacklet::backup::status
# @description: The status of the backups for `vsbackup status` and the companion plugin: /var/lib/vsbackup/status.json (root, group the site's PHP-FPM user, mode 640; no secret and no path to a secret), rewritten whole after every run and every request-door decision from two root-only state files beside it (last-run, door). Format 1: written, mode, server_id, last_run (set, kind, started, ended, result, reason), stages, size_bytes, sets_here by kind, remotes (name, kind, sets, free_bytes, result), last_good_nightly, next_run, identity, door (last_request, result, next_allowed); times in UTC.
##################################################################################
vstacklet::backup::track_start() {
	vsb_track=1
	declare -g vsb_t_started vsb_t_set="" vsb_t_size=""
	declare -ga vsb_t_names=() vsb_t_res=() vsb_r_free=() vsb_r_sets=()
	vsb_t_started="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
	vstacklet::backup::track local failed
	((${#vsb_recips[@]})) && vstacklet::backup::track encrypted skipped && vstacklet::backup::track signed skipped
	((${#vsb_recips[@]})) || vstacklet::backup::track encrypted skipped
	return 0
}

# @script-note: sets stage $1's result to $2, adding it in order the first time
vstacklet::backup::track() {
	local i
	for i in "${!vsb_t_names[@]}"; do [[ ${vsb_t_names[i]} == "$1" ]] && vsb_t_res[i]="$2" && return 0; done
	vsb_t_names+=("$1") vsb_t_res+=("$2")
}

# @script-note: ends the run's tracking: $1 ok or failed, $2 the reason; writes the root-only last-run file, then status.json
vstacklet::backup::track_end() {
	local res="$1" why="$2" good="" i ok=1 kind="${vsb_kind}" mode=gpg lr=0
	vsb_track=""
	((${#vsb_recips[@]})) && mode=age
	[[ -n ${vsb_t_started-} ]] || return 0
	vstacklet::backup::libdir || return 0
	for i in "${!vsb_t_res[@]}"; do [[ ${vsb_t_res[i]} == ok ]] || ok=0; done
	[[ ${res} == ok ]] || ok=0
	# @script-note: a good nightly: every stage passed, on the nightly kind in age mode, or on the schedule's run (--backup-wait) in gpg mode
	if ((ok)) && { [[ ${kind} == nightly ]] || [[ ${mode} == gpg && -z ${kind} && -n ${vsb_wait} ]]; }; then good="$(date -u +%Y-%m-%dT%H:%M:%SZ)"; fi
	[[ -z ${good} && -f ${vsb_lib}/last-run ]] && good="$(sed -n 's/^good \(.*\)$/\1/p' "${vsb_lib}/last-run" | head -n 1)"
	(
		umask 077
		{
			printf 'mode %s\nset %s\nkind %s\nstarted %s\nended %s\nresult %s\nsize %s\ngood %s\n' "${mode}" "${vsb_t_set:--}" "${kind:--}" "${vsb_t_started}" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "${res}" "${vsb_t_size:-0}" "${good:--}"
			printf 'reason %s\n' "$(printf '%s' "${why:--}" | sed -e 's#/etc/vstacklet/backup-sign\.key#the signing key#g' -e 's#/root/vstacklet/backup\.key#the backup key#g' -e 's#/etc/vstacklet/rclone\.conf#the remotes file#g' -e 's#/root/\.config/rclone/rclone\.conf#rclone'"'"'s config#g' | LC_ALL=C tr -cd '\040-\176' | cut -c1-300)"
			for i in "${!vsb_t_names[@]}"; do printf 'stage %s %s\n' "${vsb_t_res[i]}" "${vsb_t_names[i]}"; done
			for i in "${!vsb_rn[@]}"; do printf 'remote %s %s %s %s %s\n' "${vsb_rn[i]}" "${vsb_rk[i]}" "${vsb_r_sets[i]:--}" "${vsb_r_free[i]:--}" "$(vstacklet::backup::remote_result "${vsb_rn[i]}")"; done
		} >"${vsb_lib}/last-run.new" && mv -f "${vsb_lib}/last-run.new" "${vsb_lib}/last-run"
	) || lr=1
	((lr)) && vstacklet::backup::say "warning: could not write ${vsb_lib}/last-run."
	vstacklet::backup::status_write
	# @script-note: the heartbeat goes after every run, a failed one too; a heartbeat that is not kept is a warning and never changes the run's result. Without this run's last-run the status would carry the run before, so then no heartbeat is sent
	if ((lr)); then
		vstacklet::backup::hb_read && [[ -n ${vsb_hburl} ]] && vstacklet::backup::say "warning: no heartbeat was sent: this run's result could not be written, and an older one is not posted as this run's."
	else
		vstacklet::backup::hb_post || true
	fi
}

# @script-note: ok when both of remote $1's stages passed, else failed
vstacklet::backup::remote_result() {
	local i r=ok n=0
	for i in "${!vsb_t_names[@]}"; do
		[[ ${vsb_t_names[i]} == "remote $1 "* ]] || continue
		n=$((n + 1))
		[[ ${vsb_t_res[i]} == ok ]] || r=failed
	done
	((n)) || r=failed
	printf '%s' "${r}"
}

# @script-note: /var/lib/vsbackup (root, 755) and its group: the PHP-FPM pools' user when one is set up, else root
vstacklet::backup::libdir() {
	local u f
	declare -g vsb_grp=root
	# @script-note: the user of the pool that serves the site, www.conf's (vStacklet's and the distribution's site pool), never phpMyAdmin's own pool (-pma); without a www.conf, the first other pool that is not phpMyAdmin's
	u="$(grep -hE '^[[:space:]]*user[[:space:]]*=' /etc/php/*/fpm/pool.d/www.conf 2>/dev/null | head -n 1 | sed 's/^[^=]*=[[:space:]]*//; s/[[:space:]]*$//')"
	if [[ -z ${u} ]]; then
		for f in /etc/php/*/fpm/pool.d/*.conf; do
			[[ -f ${f} && ${f##*/} != phpmyadmin.conf ]] || continue
			u="$(grep -hE '^[[:space:]]*user[[:space:]]*=' "${f}" | head -n 1 | sed 's/^[^=]*=[[:space:]]*//; s/[[:space:]]*$//')"
			[[ -n ${u} ]] && break
		done
	fi
	[[ ${u} =~ ^[a-z_][a-z0-9_-]{0,31}$ ]] && getent group "${u}" >/dev/null 2>&1 && vsb_grp="${u}"
	[[ -L ${vsb_lib} ]] && { vstacklet::backup::say "warning: ${vsb_lib} is a symbolic link; no status is written." && return 1; }
	install -d -m 755 -o root -g root "${vsb_lib}" || { vstacklet::backup::say "warning: cannot make ${vsb_lib}." && return 1; }
}

# @script-note: a JSON string from $1 (printable ASCII only, so it is always valid UTF-8; quotes and backslashes escaped), or null for - or empty
vstacklet::backup::jstr() {
	local v="$1"
	[[ -z ${v} || ${v} == - ]] && { printf 'null'; return 0; }
	v="$(printf '%s' "${v}" | LC_ALL=C tr -cd '\040-\176')"
	v="${v//\\/\\\\}"
	v="${v//\"/\\\"}"
	printf '"%s"' "${v}"
}

# @script-note: a whole number from $1, or null
vstacklet::backup::jnum() {
	if [[ $1 =~ ^[0-9]{1,19}$ ]]; then printf '%s' "$((10#$1))"; else printf 'null'; fi
}

# @script-note: the timer's next start as a Unix time, or nothing without a schedule; read from systemctl's JSON timer list (microseconds), since systemctl show prints this property as a local date whatever --timestamp says
vstacklet::backup::nextstart() {
	local t
	[[ -e ${vsb_unit}.timer ]] || return 0
	t="$(systemctl list-timers --all -o json vstacklet-backup.timer 2>/dev/null | grep -oE '"next":[0-9]+' | head -n 1)"
	t="${t#\"next\":}"
	[[ ${t} =~ ^[0-9]{15,17}$ ]] && printf '%s' "$((t / 1000000))"
	return 0
}

# @script-note: the timer's next start in UTC, or empty without a schedule
vstacklet::backup::next_run() {
	local t
	t="$(vstacklet::backup::nextstart)"
	[[ -n ${t} ]] && date -u -d "@${t}" +%Y-%m-%dT%H:%M:%SZ
	return 0
}

# @script-note: composes status.json from the last-run and door files and what is here now (sets by kind, the next run), writes it beside and renames it into place
vstacklet::backup::status_write() {
	local f="${vsb_lib}/last-run" d="${vsb_lib}/door" mode set kind st en res reason size good k v first=1 n x
	local -A here=([nightly]=0 [manual]=0 [door]=0 [prerestore]=0 [final]=0 [older]=0)
	vstacklet::backup::libdir || return 0
	mode="$(sed -n 's/^mode //p' "${f}" 2>/dev/null)"
	[[ -n ${mode} ]] || { vstacklet::backup::conf_read && printf '%s\n' "${vsb_saved[@]}" | grep -q '^--backup-recipient ' && mode=age; }
	[[ -n ${mode} ]] || mode=gpg
	[[ -n ${vsb_sid-} ]] || vstacklet::backup::conf_read
	set="$(sed -n 's/^set //p' "${f}" 2>/dev/null)" kind="$(sed -n 's/^kind //p' "${f}" 2>/dev/null)" st="$(sed -n 's/^started //p' "${f}" 2>/dev/null)" en="$(sed -n 's/^ended //p' "${f}" 2>/dev/null)"
	res="$(sed -n 's/^result //p' "${f}" 2>/dev/null)" reason="$(sed -n 's/^reason //p' "${f}" 2>/dev/null)" size="$(sed -n 's/^size //p' "${f}" 2>/dev/null)" good="$(sed -n 's/^good //p' "${f}" 2>/dev/null)"
	while IFS= read -r n; do
		if [[ ${n} =~ ^(nightly|manual|door|prerestore|final)-[0-9]{8}T[0-9]{6}Z$ ]]; then here[${n%%-*}]=$((here[${n%%-*}] + 1)); elif [[ ${mode} == age ]]; then here[older]=$((here[older] + 1)); else here[nightly]=$((here[nightly] + 1)); fi
	done < <(find "${vsb_root}" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' 2>/dev/null | grep -E '^((nightly|manual|door|prerestore|final)-)?[0-9]{8}T[0-9]{6}Z$')
	{
		printf '{\n  "format": 1,\n  "written": "%s",\n  "mode": "%s",\n  "server_id": %s,\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "${mode}" "$([[ ${mode} == age ]] && vstacklet::backup::jstr "${vsb_sid-}" || printf null)"
		if [[ -n ${res} ]]; then
			printf '  "last_run": {"set": %s, "kind": %s, "started": %s, "ended": %s, "result": %s, "reason": %s},\n' "$(vstacklet::backup::jstr "${set}")" "$(vstacklet::backup::jstr "${kind}")" "$(vstacklet::backup::jstr "${st}")" "$(vstacklet::backup::jstr "${en}")" "$(vstacklet::backup::jstr "${res}")" "$(vstacklet::backup::jstr "${reason}")"
		else
			printf '  "last_run": null,\n'
		fi
		printf '  "stages": ['
		while read -r _ v k; do
			((first)) || printf ','
			first=0
			printf '\n    {"name": %s, "result": %s}' "$(vstacklet::backup::jstr "${k}")" "$(vstacklet::backup::jstr "${v}")"
		done < <(grep '^stage ' "${f}" 2>/dev/null)
		printf '\n  ],\n  "size_bytes": %s,\n' "$(vstacklet::backup::jnum "${size}")"
		printf '  "sets_here": {"nightly": %s, "manual": %s, "door": %s, "prerestore": %s, "final": %s, "older": %s},\n' "${here[nightly]}" "${here[manual]}" "${here[door]}" "${here[prerestore]}" "${here[final]}" "${here[older]}"
		printf '  "remotes": ['
		first=1
		while read -r _ n k v x res; do
			((first)) || printf ','
			first=0
			printf '\n    {"name": %s, "kind": %s, "sets": %s, "free_bytes": %s, "result": %s}' "$(vstacklet::backup::jstr "${n}")" "$(vstacklet::backup::jstr "${k}")" "$(vstacklet::backup::jnum "${v}")" "$(vstacklet::backup::jnum "${x}")" "$(vstacklet::backup::jstr "${res}")"
		done < <(grep '^remote ' "${f}" 2>/dev/null)
		printf '\n  ],\n  "last_good_nightly": %s,\n  "next_run": %s,\n  "identity": %s,\n' "$(vstacklet::backup::jstr "${good}")" "$(vstacklet::backup::jstr "$(vstacklet::backup::next_run)")" "$([[ ${mode} == age ]] && printf '"not-proven"' || printf null)"
		x="$(sed -n 's/^result //p' "${d}" 2>/dev/null)"
		[[ ${x} == running && ! $(systemctl show -P ActiveState vsbackup-request.service 2>/dev/null) =~ ^(active|activating)$ ]] && x=failed
		v="$(sed -n 's/^next_allowed //p' "${d}" 2>/dev/null)"
		[[ ${v} =~ ^[0-9]{4}- && $(date -u -d "${v}" +%s 2>/dev/null || echo 0) -le $(date -u +%s) ]] && v=""
		printf '  "door": {"last_request": %s, "result": %s, "next_allowed": %s}\n}\n' "$(vstacklet::backup::jstr "$(sed -n 's/^last_request //p' "${d}" 2>/dev/null)")" "$(vstacklet::backup::jstr "${x}")" "$(vstacklet::backup::jstr "${v}")"
	} >"${vsb_lib}/status.json.new" || { rm -f "${vsb_lib}/status.json.new"; vstacklet::backup::say "warning: could not write ${vsb_lib}/status.json." && return 0; }
	if ! { chown "root:${vsb_grp}" "${vsb_lib}/status.json.new" && chmod 640 "${vsb_lib}/status.json.new" && mv -f "${vsb_lib}/status.json.new" "${vsb_lib}/status.json"; }; then rm -f "${vsb_lib}/status.json.new"; vstacklet::backup::say "warning: could not write ${vsb_lib}/status.json."; fi
	return 0
}

##################################################################################
# @name: vstacklet::backup::status_show
# @description: `vstacklet --backup-status` (vsbackup status) prints the backups' status in words: the mode, the last run and each stage, the sets kept here, each remote, the next run, in age mode the signing key's public half and fingerprint with a line to keep a copy off the server, and the identity warning; with `--backup-json` it prints status.json as written.
##################################################################################
vstacklet::backup::status_show() {
	local f="${vsb_lib}/last-run" x
	vstacklet::backup::oldsched
	vstacklet::backup::status_write
	if [[ -n ${vsb_json} ]]; then cat "${vsb_lib}/status.json" 2>/dev/null || vstacklet::backup::die "no status yet (${vsb_lib}/status.json)."; return 0; fi
	if [[ ! -f ${f} ]]; then
		vstacklet::backup::say "no backup has run yet."
	else
		vstacklet::backup::say "mode: $(sed -n 's/^mode //p' "${f}"); last run: $(sed -n 's/^set //p' "${f}") ($(sed -n 's/^kind //p' "${f}")), started $(sed -n 's/^started //p' "${f}"), ended $(sed -n 's/^ended //p' "${f}"), $(sed -n 's/^result //p' "${f}")"
		x="$(sed -n 's/^reason //p' "${f}")"
		[[ ${x} != - ]] && vstacklet::backup::say "reason: ${x}"
		while read -r _ x n; do vstacklet::backup::say " - ${n}: ${x}"; done < <(grep '^stage ' "${f}")
		while read -r _ n k v x _; do vstacklet::backup::say " - remote ${n} (${k}): ${v} sets, ${x} bytes free"; done < <(grep '^remote ' "${f}")
		vstacklet::backup::say "last good nightly set: $(sed -n 's/^good //p' "${f}")"
	fi
	vstacklet::backup::say "sets here: $(find "${vsb_root}" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' 2>/dev/null | grep -cE '^((nightly|manual|door|prerestore|final)-)?[0-9]{8}T[0-9]{6}Z$') in ${vsb_root}; next run: $(x="$(vstacklet::backup::next_run)" && printf '%s' "${x:-none (no schedule)}")"
	if [[ -f ${vsb_sign} ]]; then vstacklet::backup::signpub_say; fi
	grep -q '^mode age' "${f}" 2>/dev/null && vstacklet::backup::say "warning: age identity not yet proven: no set has been decrypted with it yet (the identity stays off this server)."
	vstacklet::backup::hb_say
	return 0
}

# @script-note: a schedule set before vsbackup (its unit runs the vstacklet installer, not vsbackup) has no door, waits for no lock and records no good nightly: every command says so, once, with the way out
vstacklet::backup::oldsched() {
	[[ -f ${vsb_unit}.service ]] && ! grep -q "^ExecStart=${vsb_sbin} " "${vsb_unit}.service" && vstacklet::backup::say "note: this server's schedule was set before vsbackup; run vsbackup schedule (or vstacklet --backup-schedule) again with its options, so the timer runs vsbackup, the run-now door opens and the status records good nights."
	return 0
}

# @script-note: prints the signing key's public half and fingerprint, and why to keep a copy off the server
vstacklet::backup::signpub_say() {
	vstacklet::backup::say "signing key: $(vstacklet::backup::signpub) ($(vstacklet::backup::signpub fp)). Keep a copy of this public key off this server: a restore on a new server trusts the sets it signed."
}

##################################################################################
# @name: vstacklet::backup::door
# @description: `vsbackup door`, run as root by vsbackup-request.service when /var/lib/vsbackup/requests/ is not empty (the PHP user can only create entries there: root, group the PHP-FPM user, mode 1730). It first removes every entry, whatever its type, without following links and without reading any (any entry is one request), then decides: one door run per 24 hours; none from 60 minutes before the next nightly start, nor while the nightly runs; otherwise one backup with the schedule's saved options, as a door set in either mode (door-<UTC time>; it replaces the previous door set here and at each remote). The decision goes to status.json's door object.
##################################################################################
vstacklet::backup::door() {
	local q="${vsb_lib}/requests" n now last next res="" allowed="" t
	local -a opts=() w=()
	[[ -d ${q} && ! -L ${q} ]] || return 0
	n="$(find "${q}" -mindepth 1 -maxdepth 1 -printf . 2>/dev/null | wc -c)"
	find "${q}" -mindepth 1 -maxdepth 1 -exec rm -rf --one-file-system -- {} + 2>/dev/null
	((n)) || return 0
	vstacklet::backup::libdir || return 1
	vstacklet::backup::doorfolder
	now="$(date -u +%s)"
	last="$(sed -n 's/^last_epoch \([0-9]\{9,11\}\)$/\1/p' "${vsb_lib}/door" 2>/dev/null)"
	next="$(vstacklet::backup::nextstart)"
	if [[ -n ${last} ]] && ((now - last < 86400)); then
		res=dropped-daily-limit allowed="$(date -u -d "@$((last + 86400))" +%Y-%m-%dT%H:%M:%SZ)"
	elif [[ $(systemctl show -P ActiveState vstacklet-backup.service 2>/dev/null) =~ ^(active|activating|reloading)$ ]] || { [[ -n ${next-} ]] && ((next - now < 3600)); }; then
		res=dropped-nightly-window
		[[ -n ${next-} ]] && allowed="$(date -u -d "@${next}" +%Y-%m-%dT%H:%M:%SZ)"
	fi
	if [[ -n ${res} ]]; then
		vstacklet::backup::door_state "${now}" "${res}" "${allowed}" "${last}"
		vstacklet::backup::say "a run-now request was dropped (${res})."
		return 0
	fi
	vstacklet::backup::door_state "${now}" running "" "${now}"
	vstacklet::backup::conf_read
	for t in "${vsb_saved[@]}"; do
		case "${t}" in --backup-tz\ * | --backup-delay\ *) continue ;; esac
		read -r -a w <<<"${t}"
		opts+=("${w[@]}")
	done
	# @script-note: a door set is its own kind in both modes (door-<UTC time>), one kept, so a site asking every day never pushes a nightly out; it waits for a backup still running, as the nightly does
	opts+=(--backup-kind door --backup-wait)
	if "${vsb_sbin}" --backup "${opts[@]}"; then res=ran; else res=failed; fi
	vstacklet::backup::door_state "${now}" "${res}" "$(date -u -d "@$((now + 86400))" +%Y-%m-%dT%H:%M:%SZ)" "${now}"
	# @script-note: a request made while this door run ran is dropped by the daily rule, and the status says so (the service's stop empties the folder after)
	if find "${q}" -mindepth 1 -maxdepth 1 -printf . 2>/dev/null | grep -q .; then
		[[ ${res} == ran ]] && vstacklet::backup::door_state "$(date -u +%s)" dropped-daily-limit "$(date -u -d "@$((now + 86400))" +%Y-%m-%dT%H:%M:%SZ)" "${now}"
	fi
	[[ ${res} == ran ]]
}

# @script-note: writes the root-only door file ($1 the request's time, $2 the decision, $3 when the next request is taken, $4 the last door run's start) and status.json
vstacklet::backup::door_state() {
	(umask 077 && printf 'last_request %s\nresult %s\nnext_allowed %s\nlast_epoch %s\n' "$(date -u -d "@$1" +%Y-%m-%dT%H:%M:%SZ)" "$2" "${3:--}" "${4:--}" >"${vsb_lib}/door.new" && mv -f "${vsb_lib}/door.new" "${vsb_lib}/door") || vstacklet::backup::say "warning: could not write ${vsb_lib}/door."
	vstacklet::backup::status_write
}

# @script-note: the request folder: root, group the PHP-FPM user, mode 1730, so that user can create an entry and never list or read the folder
vstacklet::backup::doorfolder() {
	local q="${vsb_lib}/requests"
	[[ -L ${q} ]] && vstacklet::backup::die "${q} is a symbolic link. Nothing was changed."
	if ! { install -d -m 1730 -o root -g "${vsb_grp}" "${q}" && chmod 1730 "${q}" && chown "root:${vsb_grp}" "${q}"; }; then vstacklet::backup::die "cannot make ${q}."; fi
}

##################################################################################
# @name: vstacklet::backup::heartbeat
# @description: `vsbackup heartbeat` (vstacklet --backup-heartbeat): after each backup run, a failed one too, vsbackup posts the run's status (status.json, format 1), the UTC time and a counter that only goes up to one URL, signed with the server's Ed25519 signing key (/etc/vstacklet/backup-sign.key, the key age mode signs sets with; made here when it is missing, in either mode), so the URL's owner can tell this server's word from anyone else's and a replayed post from a new one. The URL is kept in /etc/vstacklet/heartbeat.conf (root, mode 600: a URL may carry its own secret), never in a set, the status or curl's command line, and vsbackup never writes it to the journal; given as `-` it is read from standard input (at a terminal, asked for and not shown), so it is not on vsbackup's command line either, where ps, the shell's history and sudo's log see it.
#
# notes:
# - the post: POST with the headers X-Vsbackup-Key (SHA256:<hex>, the signing key's fingerprint as vsbackup status prints it) and X-Vsbackup-Signature (base64 of the Ed25519 signature over the body's exact bytes); the body, at most 16 KiB, is {"format": 1, "server_id": <this server's backup id>, "time": "YYYY-MM-DDTHH:MM:SSZ", "counter": <whole number>, "status": <status.json>}
# - the counter is the time in microseconds, or one more than the last one sent when that is higher (a clock set back), kept in /var/lib/vsbackup/heartbeat (root, 600) before the post; a server whose state was lost sends a higher counter than before once the clock has caught up with any time it was set back
# - the answer: 204 means kept; any other is recorded with its status and, when the answer is {"error": tag}, the tag alone, never any other text of the answer; vsbackup status shows the last one
# - an https:// URL, or http:// only to this server itself (localhost, 127.0.0.1, [::1]); redirects are never followed
# @option: `--backup-heartbeat <URL|->` - post to URL after each run (replaces the URL set before; `-` reads it from standard input); prints the public key and fingerprint to register there. The URL: https:// to any host, or http:// only to this server itself (localhost, 127.0.0.1, [::1]); a path of letters, digits and . _ ~ / -, no query and no user; 300 characters at most
# @option: `--backup-heartbeat off` - stop the heartbeat (the signing key and the counter stay)
# @option: `--backup-heartbeat show-key` - print the signing key's public half and fingerprint
# @option: `--backup-heartbeat send` - post the current status now, once (to check the key is registered); ends in an error when it is not kept
# @option: `--backup-heartbeat` - show the URL's host, the last post and its answer
# @example: vsbackup heartbeat --url https://backups.example.com/api/backups/heartbeat
# @example: vsbackup heartbeat --send
# @break
##################################################################################
vstacklet::backup::heartbeat() {
	local t was=""
	case "${vsb_hb}" in
	"")
		vstacklet::backup::hb_read || vstacklet::backup::die "${vsb_hbconf} is not as vStacklet writes it (above). Nothing was changed."
		[[ -n ${vsb_hburl} ]] || vstacklet::backup::say "no heartbeat is set; set one with vsbackup heartbeat --url URL (vstacklet --backup-heartbeat URL)."
		vstacklet::backup::hb_say
		[[ -f ${vsb_sign} ]] && vstacklet::backup::signpub_say
		;;
	off)
		[[ -e ${vsb_hbconf} || -L ${vsb_hbconf} ]] || { vstacklet::backup::say "no heartbeat is set; nothing was changed." && return 0; }
		rm -f -- "${vsb_hbconf}" || vstacklet::backup::die "cannot remove ${vsb_hbconf}."
		vstacklet::backup::say "the heartbeat is off; the signing key ${vsb_sign} and the counter stay, so turning it on again goes on from here."
		;;
	show-key)
		[[ -e ${vsb_sign} || -L ${vsb_sign} ]] || vstacklet::backup::die "this server has no signing key yet; vsbackup heartbeat --url URL makes it, as does the first age-mode backup. Nothing was changed."
		vstacklet::backup::signkey
		vstacklet::backup::signpub_say
		;;
	send)
		vstacklet::backup::hb_read || vstacklet::backup::die "${vsb_hbconf} is not as vStacklet writes it (above). Nothing was changed."
		[[ -n ${vsb_hburl} ]] || vstacklet::backup::die "no heartbeat is set; set one with vsbackup heartbeat --url URL. Nothing was sent."
		vstacklet::backup::signkey
		vstacklet::backup::status_write
		vstacklet::backup::hb_post || vstacklet::backup::die "the heartbeat was not kept (above)."
		;;
	*)
		vstacklet::backup::hb_tools || vstacklet::backup::die "the heartbeat needs curl and openssl: apt-get install curl openssl. Nothing was changed."
		vstacklet::backup::hb_read || vstacklet::backup::die "${vsb_hbconf} is not as vStacklet writes it (above); remove it with vsbackup heartbeat --off, then set the URL again. Nothing was changed."
		[[ -n ${vsb_hburl} && ${vsb_hburl} != "${vsb_hb}" ]] && was="$(vstacklet::backup::hb_host "${vsb_hburl}")"
		vstacklet::backup::serverid
		vstacklet::backup::signkey make
		vstacklet::backup::etcdir
		[[ -L ${vsb_hbconf} ]] && vstacklet::backup::die "${vsb_hbconf} is a symbolic link. Nothing was changed."
		if ! (umask 077 && printf '# Written by vStacklet (vsbackup heartbeat, vstacklet --backup-heartbeat); read line by line, never run\nurl=%s\n' "${vsb_hb}" >"${vsb_hbconf}.new" && mv -f "${vsb_hbconf}.new" "${vsb_hbconf}"); then
			rm -f "${vsb_hbconf}.new"
			vstacklet::backup::die "cannot write ${vsb_hbconf}."
		fi
		vstacklet::backup::say "heartbeat set${was:+ (it replaces the one to ${was})}: after each backup run the status is posted to $(vstacklet::backup::hb_host "${vsb_hb}"), signed with the signing key."
		vstacklet::backup::say "register this public key with the heartbeat's owner: $(vstacklet::backup::signpub) ($(vstacklet::backup::signpub fp)); then check it with vsbackup heartbeat --send."
		;;
	esac
}

# @script-note: true when curl and openssl, the heartbeat's tools, are both installed
vstacklet::backup::hb_tools() {
	command -v curl >/dev/null 2>&1 && command -v openssl >/dev/null 2>&1
}

# @script-note: true when $1 is a URL the heartbeat takes: https:// to any host, http:// only to this server itself, a path of letters, digits and . _ ~ / - (no query, no user, no spaces or quotes, so it is safe in curl's config and the conf file), 300 characters at most
vstacklet::backup::hb_urlok() {
	local re='^(https://[A-Za-z0-9]([A-Za-z0-9.-]{0,251}[A-Za-z0-9])?|http://(localhost|127\.0\.0\.1|\[::1\]))(:[0-9]{1,5})?(/[A-Za-z0-9._~/-]*)?$'
	[[ ${#1} -le 300 && $1 =~ ${re} ]]
}

# @script-note: the URL's scheme and host (and port), never its path, which may carry a secret
vstacklet::backup::hb_host() {
	local h="${1#*://}"
	printf '%s://%s' "${1%%://*}" "${h%%/*}"
}

# @script-note: reads heartbeat.conf (root's, mode 600, one url= line checked as the option is) into vsb_hburl, empty when there is none; returns 1, saying why, when the file is not as vStacklet writes it
vstacklet::backup::hb_read() {
	local l
	declare -g vsb_hburl=""
	[[ -e ${vsb_hbconf} || -L ${vsb_hbconf} ]] || return 0
	if ! [[ -f ${vsb_hbconf} && ! -L ${vsb_hbconf} && $(stat -c '%u %a' "${vsb_hbconf}") =~ ^0\ [46]00$ ]]; then vstacklet::backup::say "warning: ${vsb_hbconf} must be a file owned by root and readable by root only." && return 1; fi
	while IFS= read -r l || [[ -n ${l} ]]; do
		case "${l}" in
		"" | \#*) ;;
		url=*)
			if [[ -n ${vsb_hburl} ]] || ! vstacklet::backup::hb_urlok "${l#url=}"; then vsb_hburl="" && vstacklet::backup::say "warning: ${vsb_hbconf} holds a url line vStacklet does not take, or two." && return 1; fi
			vsb_hburl="${l#url=}"
			;;
		*) vsb_hburl="" && vstacklet::backup::say "warning: ${vsb_hbconf} holds a line vStacklet does not take." && return 1 ;;
		esac
	done <"${vsb_hbconf}"
	return 0
}

# @script-note: one line on the heartbeat for vsbackup status: where it goes (the host only) and the last post's time, counter and answer
vstacklet::backup::hb_say() {
	local f="${vsb_lib}/heartbeat"
	vstacklet::backup::hb_read || return 0
	[[ -n ${vsb_hburl} ]] || return 0
	if [[ -f ${f} ]] && grep -q '^sent ' "${f}"; then
		vstacklet::backup::say "heartbeat: to $(vstacklet::backup::hb_host "${vsb_hburl}"); last sent $(sed -n 's/^sent //p' "${f}") with counter $(sed -n 's/^counter //p' "${f}"), answer: $(sed -n 's/^answer //p' "${f}")"
	else
		vstacklet::backup::say "heartbeat: to $(vstacklet::backup::hb_host "${vsb_hburl}"); not sent yet (vsbackup heartbeat --send sends one now)."
	fi
}

##################################################################################
# @name: vstacklet::backup::hb_post
# @description: Posts one heartbeat when a URL is set (nothing, and true, when none is): status.json as written, this server's id, the UTC time and the next counter, signed with the signing key, to the URL through curl, whose URL and headers go in on its standard input (a URL may carry a secret, and a command line is readable by every user). True when the answer is 204 (kept); else it says why in one line and returns 1. It never stops the command it runs in.
##################################################################################
vstacklet::backup::hb_post() {
	local d rc
	vstacklet::backup::hb_read || { vstacklet::backup::say "warning: no heartbeat was sent." && return 1; }
	[[ -n ${vsb_hburl} ]] || return 0
	vstacklet::backup::libdir || { vstacklet::backup::say "warning: no heartbeat was sent (${vsb_lib})." && return 1; }
	d="$(umask 077 && mktemp -d)" || { vstacklet::backup::say "warning: no heartbeat was sent (no private folder)." && return 1; }
	vstacklet::backup::hb_send "${d}"
	rc=$?
	rm -rf -- "${d}"
	return "${rc}"
}

# @script-note: hb_post's work in private folder $1: the counter, the body, the signature, the post and its answer, under the heartbeat's own lock so two posts never take one counter
vstacklet::backup::hb_send() {
	local d="$1" f="${vsb_lib}/heartbeat" host fp sig n us now code tag ans lk t p=https
	host="$(vstacklet::backup::hb_host "${vsb_hburl}")"
	vstacklet::backup::hb_tools || { vstacklet::backup::say "warning: curl or openssl is not installed; no heartbeat was sent to ${host} (apt-get install curl openssl)." && return 1; }
	if ! vstacklet::backup::signkey check || ! fp="$(vstacklet::backup::signpub fp)"; then vstacklet::backup::say "warning: the signing key ${vsb_sign} is missing or not root's only; no heartbeat was sent to ${host} (vsbackup heartbeat --url URL makes the key)." && return 1; fi
	[[ -n ${vsb_sid-} ]] || vstacklet::backup::conf_read
	[[ ${vsb_sid-} =~ ^[a-z]{12}$ ]] || { vstacklet::backup::say "warning: this server has no backup id in ${vsb_conf}; no heartbeat was sent to ${host} (vsbackup heartbeat --url URL makes it)." && return 1; }
	[[ -f ${vsb_lib}/status.json && ! -L ${vsb_lib}/status.json ]] || { vstacklet::backup::say "warning: ${vsb_lib}/status.json is missing; no heartbeat was sent to ${host}." && return 1; }
	# @script-note: status.json is written right before every post; one older than 10 minutes was not rewritten (the write failed), and an old status is never signed as new
	(($(date -u +%s) - $(stat -c %Y "${vsb_lib}/status.json") <= 600)) || { vstacklet::backup::say "warning: ${vsb_lib}/status.json was not rewritten for this run; no heartbeat was sent to ${host}, so an old status is not posted as new." && return 1; }
	[[ -L ${f} || -L ${f}.lock ]] && { vstacklet::backup::say "warning: ${f} or its lock is a symbolic link; no heartbeat was sent to ${host}." && return 1; }
	exec {lk}>>"${f}.lock" || { vstacklet::backup::say "warning: cannot open ${f}.lock; no heartbeat was sent to ${host}." && return 1; }
	if ! flock -w 120 "${lk}"; then exec {lk}>&- && vstacklet::backup::say "warning: another heartbeat held ${f}.lock for 2 minutes; none was sent to ${host}." && return 1; fi
	# @script-note: the counter: the time in microseconds, or one more than the last sent when the clock went back; saved before the post, so a post that stops part way never lets one counter go out twice
	n="$(sed -n 's/^counter \([0-9]\{1,16\}\)$/\1/p' "${f}" 2>/dev/null | head -n 1)"
	us="$(date -u +%s%6N)"
	[[ ${us} =~ ^[0-9]{16}$ ]] || { exec {lk}>&- && vstacklet::backup::say "warning: cannot read the clock; no heartbeat was sent to ${host}." && return 1; }
	now="${us:0:10}"
	[[ -n ${n} ]] && ((10#${n} >= 10#${us})) && us="$((10#${n} + 1))"
	us="$((10#${us}))"
	t="$(date -u -d "@${now}" +%Y-%m-%dT%H:%M:%SZ)"
	vstacklet::backup::hb_state "${us}" "$(sed -n 's/^sent //p' "${f}" 2>/dev/null | head -n 1)" "$(sed -n 's/^answer //p' "${f}" 2>/dev/null | head -n 1)" || { exec {lk}>&- && vstacklet::backup::say "warning: cannot write ${f}; no heartbeat was sent to ${host}." && return 1; }
	{ printf '{"format":1,"server_id":"%s","time":"%s","counter":%s,"status":' "${vsb_sid}" "${t}" "${us}" && cat -- "${vsb_lib}/status.json" && printf '}'; } >"${d}/body" || { exec {lk}>&- && vstacklet::backup::say "warning: cannot compose the heartbeat; none was sent to ${host}." && return 1; }
	(($(stat -c %s "${d}/body") <= 16384)) || { exec {lk}>&- && vstacklet::backup::say "warning: the heartbeat is over 16 KiB; none was sent to ${host}." && return 1; }
	sig="$(openssl pkeyutl -sign -rawin -inkey "${vsb_sign}" -in "${d}/body" 2>/dev/null | base64 -w 0)"
	[[ ${sig} =~ ^[A-Za-z0-9+/]{86}==$ ]] || { exec {lk}>&- && vstacklet::backup::say "warning: openssl did not sign the heartbeat; none was sent to ${host}." && return 1; }
	[[ ${vsb_hburl} == http://* ]] && p=http
	code="$(printf 'url = "%s"\nheader = "Content-Type: application/json"\nheader = "X-Vsbackup-Key: %s"\nheader = "X-Vsbackup-Signature: %s"\n' "${vsb_hburl}" "${fp}" "${sig}" | curl -q -sS -K - --proto "=${p}" --max-redirs 0 --connect-timeout 10 --max-time 30 --max-filesize 65536 -A vsbackup -o "${d}/answer" -w '%{http_code}' --data-binary "@${d}/body" 2>"${d}/err")"
	rc=$?
	if [[ ${code} == 204 && ${rc} -eq 0 ]]; then
		ans=204
	elif [[ ${code} =~ ^[1-5][0-9][0-9]$ ]]; then
		tag="$(head -c 256 "${d}/answer" 2>/dev/null | sed -nE '1s/^\{ *"error" *: *"([a-z_]{1,24})" *\}$/\1/p')"
		ans="${code} ${tag:-other}"
	else
		ans="no answer (curl exit ${rc})"
	fi
	vstacklet::backup::hb_state "${us}" "${t}" "${ans}" || vstacklet::backup::say "warning: could not write ${f}."
	exec {lk}>&-
	if [[ ${ans} == 204 ]]; then
		vstacklet::backup::say "heartbeat kept at ${host} (counter ${us})."
		return 0
	fi
	vstacklet::backup::say "warning: the heartbeat to ${host} was not kept: ${ans}$([[ ${ans} == no\ answer* ]] && printf ': %s' "$(head -c 200 "${d}/err" | LC_ALL=C tr -cd '\040-\176')")."
	return 1
}

# @script-note: writes the heartbeat's root-only state file: $1 the counter, $2 when the last post was sent, $3 its answer
vstacklet::backup::hb_state() {
	(umask 077 && printf 'counter %s\nsent %s\nanswer %s\n' "$1" "${2:--}" "${3:--}" >"${vsb_lib}/heartbeat.new" && mv -f "${vsb_lib}/heartbeat.new" "${vsb_lib}/heartbeat")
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
	# @script-note: the newest set when none is named, of either mode (by the time in its name); an age-mode set is checked without its identity
	if [[ -z ${vsb_set} ]]; then
		vsb_set="$(find "${vsb_root}" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' 2>/dev/null | grep -E '^((nightly|manual|door|prerestore|final)-)?[0-9]{8}T[0-9]{6}Z$' | awk '{t = $0; sub(/^[a-z]+-/, "", t); print t, $0}' | LC_ALL=C sort | tail -n 1 | cut -d' ' -f2)"
		[[ -n ${vsb_set} ]] || vstacklet::backup::die "there is no backup in ${vsb_root}. Nothing was changed."
	fi
	if [[ ${vsb_set} =~ ^[a-z]+- && ! -f ${vsb_root}/${vsb_set}/manifest.gpg ]]; then
		vstacklet::backup::agecheck
		return
	fi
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
# @name: vstacklet::backup::agecheck
# @description: `vstacklet --backup-check <set>` (vsbackup check) on an age-mode set, without the age identity, which stays off the server: SHA256SUMS.sig verifies with this server's signing key; every file of the set matches SHA256SUMS and no file is missing or added; the counts file (/backup/vstacklet/<set>.counts) matches its line in SHA256SUMS and the sizes it records; every file's age header is whole and names as many keys as the set was encrypted to; and the copy at each remote matches. Decrypting and loading the set needs the identity and is not done here.
##################################################################################
vstacklet::backup::agecheck() {
	local s="${vsb_root}/${vsb_set}" c="${vsb_root}/${vsb_set}.counts" fails=0 f n want got sum name rec i x
	[[ -d ${s} && ! -L ${s} ]] || vstacklet::backup::die "there is no backup ${vsb_set} in ${vsb_root} (ls ${vsb_root} lists them). Nothing was changed."
	[[ -f ${s}/SHA256SUMS && -f ${s}/SHA256SUMS.sig ]] || vstacklet::backup::die "${vsb_set} is not a whole set (SHA256SUMS or SHA256SUMS.sig is missing). Nothing was changed."
	vstacklet::backup::say "checking ${vsb_set} without its age identity ..."
	command -v openssl >/dev/null 2>&1 || vstacklet::backup::die "openssl is not installed; the check of an age-mode set verifies its signature with it (apt-get install openssl). Nothing was changed."
	vstacklet::backup::signkey
	if vstacklet::backup::verify "${s}/SHA256SUMS" "${s}/SHA256SUMS.sig"; then vstacklet::backup::say "ok: SHA256SUMS.sig verifies with ${vsb_sign}."; else vstacklet::backup::say "fail: SHA256SUMS.sig does not verify with ${vsb_sign}."; fails=$((fails + 1)); fi
	while read -r sum name; do
		if [[ ${name} == "${vsb_set}.counts" ]]; then f="${c}"; elif [[ ${name} =~ ^(db-[0-9]{1,4}\.sql|accounts\.sql|dir-[0-9]{1,4}\.tar|config\.tar|pgdb-[0-9]{1,4}\.sql|pgroles\.sql)\.zst\.age$|^(pg-[0-9]{1,4}\.dump|manifest)\.age$ ]]; then f="${s}/${name}"; else vstacklet::backup::say "fail: SHA256SUMS names ${name:0:80}, which is not a set file."; fails=$((fails + 1)); continue; fi
		if [[ -f ${f} && $(sha256sum <"${f}" | cut -c1-64) == "${sum}" ]]; then :; else vstacklet::backup::say "fail: ${name} is missing or does not match SHA256SUMS."; fails=$((fails + 1)); fi
	done <"${s}/SHA256SUMS"
	for f in "${s}"/*; do
		n="${f##*/}"
		[[ ${n} == SHA256SUMS || ${n} == SHA256SUMS.sig ]] && continue
		awk -v n="${n}" '$2 == n {f = 1} END {exit !f}' "${s}/SHA256SUMS" || { vstacklet::backup::say "fail: ${n} is in the set and not in SHA256SUMS."; fails=$((fails + 1)); }
	done
	awk -v n="${vsb_set}.counts" '$2 == n {f = 1} END {exit !f}' "${s}/SHA256SUMS" || { vstacklet::backup::say "fail: SHA256SUMS has no line for the counts file."; fails=$((fails + 1)); }
	rec="$(sed -n 's/^recipients \([1-4]\)$/\1/p' "${c}" 2>/dev/null)"
	[[ -n ${rec} ]] || { vstacklet::backup::say "fail: the counts file ${c} is missing or names no key count."; fails=$((fails + 1)); }
	i=0
	for f in "${s}"/*.age; do
		n="${f##*/}"
		i=$((i + 1))
		want="$(awk -v n="${n}" '$1 == "size" && $2 == n {print $3}' "${c}" 2>/dev/null)"
		got="$(stat -c %s "${f}")"
		[[ ${want} == "${got}" ]] || { vstacklet::backup::say "fail: ${n} is ${got} bytes; the counts file says ${want:-nothing}."; fails=$((fails + 1)); }
		# @script-note: an age header is text up to its --- line: the version line, then one stanza per key; the payload after it is not read
		got="$(head -c 8192 "${f}" | LC_ALL=C awk 'NR == 1 && $0 != "age-encryption.org/v1" {print "bad"; exit} /^-> X25519 / {k++} /^--- / {print "end", k + 0; exit}')"
		[[ ${got} == "end ${rec}" ]] || { vstacklet::backup::say "fail: ${n}'s age header is not whole or names ${got#end } keys, not ${rec:-?}."; fails=$((fails + 1)); }
	done
	((fails)) || vstacklet::backup::say "ok: ${i} encrypted files match SHA256SUMS, the counts file and their age headers (each encrypted to ${rec} keys)."
	# @script-note: the remotes the schedule saved, and vsbackup's own, each compared in this server's folder there
	vstacklet::backup::conf_read
	for x in "${vsb_saved[@]}"; do [[ ${x} == "--backup-remote "* ]] && vsb_remote="${x#--backup-remote }"; done
	vstacklet::backup::remotes age
	for i in "${!vsb_rn[@]}"; do
		if rclone --ask-password=false --config "${vsb_rc[i]}" check --one-way "${s}" "${vsb_rb[i]}/${vsb_set}" >/dev/null 2>&1; then vstacklet::backup::say "ok: the copy at ${vsb_rb[i]}/${vsb_set} matches."; else vstacklet::backup::say "fail: the copy at ${vsb_rb[i]}/${vsb_set} is missing or does not match."; fails=$((fails + 1)); fi
	done
	if ((fails)); then vstacklet::backup::die "${vsb_set} failed ${fails} checks (above)."; fi
	vstacklet::backup::say "${vsb_set} passed the checks that need no identity; its contents are decrypted only with the age identity, kept off this server."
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
# @description: `vstacklet --backup-schedule HH:MM` (and `vsbackup schedule HH:MM`, which writes the same one timer; the later replaces the earlier and says so) runs `vstacklet --backup` every day at that time through a systemd timer (Persistent, so a run missed while the server was off happens at the next boot), in the server's time zone or the one `--backup-tz` names, starting up to `--backup-delay` minutes late at random, with the `--backup-` options given beside it and `--backup-keep 7` unless another count is given; the scheduled run waits up to 3 hours for a backup still running. Its output is in the journal (journalctl -u vstacklet-backup). The options are checked as a run would check them before the timer is written, and saved in /etc/vstacklet/backup.conf for `vsbackup run` and the run-now door (/var/lib/vsbackup/requests, watched by vsbackup-request.path). `vstacklet --backup-schedule off` removes the timer and the door; vstacklet --rollback removes them too.
##################################################################################
vstacklet::backup::schedule() {
	local -a cmd=("${vsb_sbin}" --backup --backup-wait) a=() save=()
	local x had=""
	if [[ ${vsb_time} == off ]]; then
		[[ -e ${vsb_unit}.timer || -e ${vsb_unit}.service || -e ${vsb_door}.path || -e ${vsb_door}.service ]] || { vstacklet::backup::say "no backup schedule is set; nothing was changed." && return 0; }
		systemctl disable --now vstacklet-backup.timer vsbackup-request.path >/dev/null 2>&1
		if ! { rm -f -- "${vsb_unit}.timer" "${vsb_unit}.service" "${vsb_door}.path" "${vsb_door}.service" && systemctl daemon-reload; }; then vstacklet::backup::die "cannot remove the backup schedule."; fi
		[[ -d ${vsb_lib}/requests && ! -L ${vsb_lib}/requests ]] && rm -rf --one-file-system -- "${vsb_lib}/requests"
		vstacklet::backup::say "the backup schedule and its run-now door are removed; the backups in ${vsb_root} stay."
		return 0
	fi
	[[ -e ${vsb_unit}.timer ]] && had=1
	vstacklet::backup::folders
	[[ -x ${vsb_sbin} && -f ${vsb_libfile} ]] || vstacklet::backup::die "the schedule runs ${vsb_sbin} with its library ${vsb_libfile}, and they are not both here; run this with vstacklet (which installs them) or put vsbackup in place first. Nothing was changed."
	vstacklet::backup::conf_read
	if ((${#vsb_recips[@]} == 0)) && printf '%s\n' "${vsb_saved[@]}" | grep -q '^--backup-recipient '; then vstacklet::backup::die "this server's schedule is in age mode ($(printf '%s\n' "${vsb_saved[@]}" | grep -c '^--backup-recipient ') keys saved in ${vsb_conf}); a schedule without --backup-recipient would encrypt with a key kept on this server. Give the keys again with --backup-recipient, or, to go back to gpg mode on purpose, run --backup-schedule off first. Nothing was changed."; fi
	if ((${#vsb_recips[@]})); then
		vstacklet::backup::agemode
	else
		vstacklet::backup::key make
		[[ -n ${vsb_newkey} ]] && vstacklet::backup::say "a new backup key was made: ${vsb_key}. Keep a copy of it away from this server: without it no backup can be restored."
	fi
	vstacklet::backup::remotes
	if [[ ${vsb_dbs[0]-} != none ]]; then vstacklet::backup::engine; vstacklet::backup::pgengine; fi
	vstacklet::backup::databases
	vstacklet::backup::directories
	((${#vsb_take_dbs[@]} + ${#vsb_take_pgdbs[@]} + ${#vsb_take_dirs[@]})) || vstacklet::backup::die "nothing to back up: no database and no folder. Nothing was changed."
	for x in "${vsb_recips[@]}"; do a+=(--backup-recipient "${x}"); done
	for x in "${vsb_dbs[@]}"; do a+=(--backup-db "${x}"); done
	for x in "${vsb_dirs[@]}"; do a+=(--backup-dir "${x}"); done
	a+=(--backup-keep "${vsb_keep:-7}")
	[[ -n ${vsb_remote} ]] && a+=(--backup-remote "${vsb_remote}")
	[[ -n ${vsb_bundle} ]] && a+=(--backup-bundle)
	# @script-note: backup.conf keeps the same options, one per line, for vsbackup run and the door; every value was checked against its option's pattern above
	for ((x = 0; x < ${#a[@]}; x++)); do
		if [[ ${a[x]} == --backup-bundle ]]; then save+=(--backup-bundle); else save+=("${a[x]} ${a[x + 1]}") && x=$((x + 1)); fi
	done
	[[ -n ${vsb_tz} ]] && save+=("--backup-tz ${vsb_tz}")
	[[ -n ${vsb_delay} ]] && save+=("--backup-delay ${vsb_delay}")
	((${#vsb_recips[@]})) && cmd+=(--backup-kind nightly)
	cmd+=("${a[@]}")
	vstacklet::backup::conf_write "${save[@]}"
	vstacklet::backup::libdir || vstacklet::backup::die "cannot make ${vsb_lib}."
	vstacklet::backup::doorfolder
	# @script-note: every value in the units was checked against a strict pattern (no spaces, quotes, % or $; a time zone is one word from /usr/share/zoneinfo), so systemd reads each as one word
	(
		umask 022
		printf '%s\n' "# Written by vStacklet (vstacklet --backup-schedule, vsbackup schedule); remove with vstacklet --backup-schedule off" "[Unit]" "Description=vStacklet backup" "After=network-online.target mariadb.service mysql.service postgresql.service" "Wants=network-online.target" "" "[Service]" "Type=oneshot" "Environment=HOME=/root" "ExecStart=${cmd[*]}" "UMask=0077" "Nice=10" "IOSchedulingClass=idle" "NoNewPrivileges=yes" "PrivateTmp=yes" >"${vsb_unit}.service.new" &&
			printf '%s\n' "# Written by vStacklet (vstacklet --backup-schedule, vsbackup schedule); remove with vstacklet --backup-schedule off" "[Unit]" "Description=vStacklet backup every day at ${vsb_time}${vsb_tz:+ ${vsb_tz}}" "" "[Timer]" "OnCalendar=*-*-* ${vsb_time}:00${vsb_tz:+ ${vsb_tz}}" "Persistent=true" ${vsb_delay:+"RandomizedDelaySec=${vsb_delay}min"} "" "[Install]" "WantedBy=timers.target" >"${vsb_unit}.timer.new" &&
			printf '%s\n' "# Written by vStacklet (vstacklet --backup-schedule, vsbackup schedule): a run-now request from the site; remove with vstacklet --backup-schedule off" "[Unit]" "Description=vsbackup run-now requests" "" "[Path]" "DirectoryNotEmpty=${vsb_lib}/requests" "Unit=vsbackup-request.service" "TriggerLimitIntervalSec=0" "" "[Install]" "WantedBy=paths.target" >"${vsb_door}.path.new" &&
			printf '%s\n' "# Written by vStacklet (vstacklet --backup-schedule, vsbackup schedule); remove with vstacklet --backup-schedule off" "[Unit]" "Description=vsbackup run-now request" "After=network-online.target mariadb.service mysql.service postgresql.service" "StartLimitIntervalSec=0" "" "[Service]" "Type=oneshot" "Environment=HOME=/root" "ExecStart=${vsb_sbin} door" "ExecStopPost=/usr/bin/find ${vsb_lib}/requests -mindepth 1 -maxdepth 1 -exec rm -rf --one-file-system -- {} +" "TimeoutStartSec=6h" "UMask=0077" "Nice=10" "IOSchedulingClass=idle" "NoNewPrivileges=yes" "PrivateTmp=yes" >"${vsb_door}.service.new" &&
			mv -f "${vsb_unit}.service.new" "${vsb_unit}.service" && mv -f "${vsb_unit}.timer.new" "${vsb_unit}.timer" && mv -f "${vsb_door}.service.new" "${vsb_door}.service" && mv -f "${vsb_door}.path.new" "${vsb_door}.path"
	) || { rm -f "${vsb_unit}.service.new" "${vsb_unit}.timer.new" "${vsb_door}.service.new" "${vsb_door}.path.new"; vstacklet::backup::die "cannot write the backup schedule."; }
	if ! { systemctl daemon-reload && systemctl enable --now vstacklet-backup.timer >/dev/null 2>&1 && systemctl restart vstacklet-backup.timer && systemctl enable --now vsbackup-request.path >/dev/null 2>&1; }; then vstacklet::backup::die "systemd did not take the backup schedule (systemctl status vstacklet-backup.timer vsbackup-request.path)."; fi
	[[ -n ${had} ]] && vstacklet::backup::say "this schedule replaces the one set before (vsbackup schedule and vstacklet --backup-schedule write the same one timer)."
	vstacklet::backup::say "backups run every day at ${vsb_time} (${vsb_tz:-server time})${vsb_delay:+, up to ${vsb_delay} minutes late at random}: ${cmd[*]}"
	vstacklet::backup::say "next run: $(x="$(vstacklet::backup::next_run)" && printf '%s UTC' "${x:-unknown}"); each run's output is in journalctl -u vstacklet-backup. Take one now with vsbackup run; the site can ask for one through ${vsb_lib}/requests (vsbackup-request.path)."
	((${#vsb_recips[@]})) && vstacklet::backup::signpub_say
	vstacklet::backup::status_write
}
