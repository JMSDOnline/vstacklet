#!/usr/bin/env bash
##################################################################################
# <START METADATA>
# @file_name: vsbackup.sh
# @version: 4.2.0
# @description: vsbackup, the short command over vStacklet's backups: installed by vStacklet as /usr/local/sbin/vsbackup and run as root.
#
# @project_name: vstacklet
#
# @path: setup/vsbackup.sh
#
# @brief: vsbackup runs vStacklet's backup commands with the options the schedule saved in /etc/vstacklet/backup.conf: `vsbackup run` takes a backup now, `vsbackup check [set]` checks one, `vsbackup restore <set>` puts one back, `vsbackup schedule <HH:MM|off> [--tz ZONE] [--backup- options]` sets the one daily timer, `vsbackup status [--json]` shows the last run, and `vsbackup door` answers the site's run-now request (run by vsbackup-request.service). Every command runs `vstacklet` itself, which checks each option; vsbackup reads backup.conf line by line and never runs it.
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
set -u
export LC_ALL=C PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
vs=/usr/local/bin/vstacklet conf=/etc/vstacklet/backup.conf

usage() {
	printf '%s\n' "usage: vsbackup <command>" \
		"  run [--final]                        take a backup now with the schedule's options (--final: the final set, kept until you remove it)" \
		"  check [set]                          check a backup (the newest by default); an age-mode set is checked without its identity" \
		"  restore <set>                        put a backup back, after a plan and a typed yes" \
		"  schedule <HH:MM|off> [--tz ZONE] [--backup- options]   back up every day at that time (in ZONE), or remove the schedule" \
		"  status [--json]                      the last run, each stage and remote, the next run and the signing key" \
		"  door                                 answer the site's run-now request (vsbackup-request.service runs it)" \
		"Options and sets: vstacklet --help and the README's backups item."
}

die() {
	printf 'vsbackup: %s\n' "$*" >&2
	exit 1
}

# the options the schedule saved, as words for vstacklet: every line but the server id and the schedule's own (time zone, delay)
saved() {
	local l
	declare -ga opts=()
	declare -g age=""
	[[ -f ${conf} ]] || return 0
	while IFS= read -r l || [[ -n ${l} ]]; do
		case "${l}" in
		"" | \#* | server_id=* | --backup-tz\ * | --backup-delay\ *) ;;
		--backup-bundle) opts+=(--backup-bundle) ;;
		--backup-recipient\ * | --backup-remote\ * | --backup-db\ * | --backup-dir\ * | --backup-keep\ *)
			[[ ${l} =~ ^(--backup-[a-z]+)\ ([A-Za-z0-9_./:+-]{1,200})$ ]] || die "${conf} holds a line vsbackup does not take: ${l:0:60}"
			opts+=("${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}")
			[[ ${BASH_REMATCH[1]} == --backup-recipient ]] && age=1
			;;
		*) die "${conf} holds a line vsbackup does not take: ${l:0:60}" ;;
		esac
	done <"${conf}"
	return 0
}

[[ ${EUID} -eq 0 ]] || die "run vsbackup as root."
[[ -x ${vs} ]] || die "${vs} is missing; vsbackup runs vStacklet's backup commands."
(($#)) || { usage && exit 1; }
cmd="$1"
shift
case "${cmd}" in
run)
	kind=manual
	if (($#)); then
		[[ $1 == --final && $# -eq 1 ]] || die "run takes only --final."
		kind=final
	fi
	saved
	if [[ -n ${age} ]]; then exec "${vs}" --backup "${opts[@]}" --backup-kind "${kind}"; fi
	[[ ${kind} == final ]] && die "--final is a kind of age-mode set; set age mode with vsbackup schedule ... --backup-recipient <key>."
	exec "${vs}" --backup "${opts[@]}"
	;;
check)
	(($# <= 1)) || die "check takes at most one set name."
	exec "${vs}" --backup-check "$@"
	;;
restore)
	(($# == 1)) || die "restore takes one set name."
	exec "${vs}" --restore "$1"
	;;
schedule)
	(($#)) || die "schedule takes a time of day (HH:MM) or off."
	t="$1"
	shift
	a=()
	while (($#)); do
		case "$1" in
		--tz)
			(($# > 1)) || die "--tz takes a time zone name (for example America/Chicago)."
			a+=(--backup-tz "$2")
			shift 2
			;;
		*)
			a+=("$1")
			shift
			;;
		esac
	done
	exec "${vs}" --backup-schedule "${t}" "${a[@]}"
	;;
status)
	if (($#)); then
		[[ $1 == --json && $# -eq 1 ]] || die "status takes only --json."
		exec "${vs}" --backup-status --backup-json
	fi
	exec "${vs}" --backup-status
	;;
door)
	(($# == 0)) || die "door takes no options."
	exec "${vs}" --backup-door
	;;
help | -h | --help)
	usage
	;;
*)
	usage >&2
	exit 1
	;;
esac
