#!/usr/bin/env bash
##################################################################################
# <START METADATA>
# @file_name: vsbackup.sh
# @version: 4.2.0
# @description: vsbackup, the standalone backup command: installed by vStacklet as /usr/local/sbin/vsbackup with its library /usr/local/lib/vsbackup/backup.sh, or put on any server by hand; it needs no vStacklet install. Run as root.
#
# @project_name: vstacklet
#
# @path: setup/vsbackup.sh
#
# @brief: vsbackup runs the backup commands of its library (vStacklet's backup module, checked against the SHA-256 pinned here, so a library from another version is refused) on any server, a vStacklet 3.x or 4.x server or none, with the options the schedule saved in /etc/vstacklet/backup.conf: `vsbackup run` takes a backup now, `vsbackup check [set]` checks one, `vsbackup restore <set>` puts one back, `vsbackup schedule <HH:MM|off> [--tz ZONE] [--backup- options]` sets the one daily timer, `vsbackup status [--json]` shows the last run, `vsbackup door` answers the site's run-now request (run by vsbackup-request.service), and `vsbackup heartbeat --url URL` posts the status after each run, signed with the signing key, to URL (`--show-key` prints the key to register there, `--send` posts once now, `--off` stops it). The module's own options (--backup, --backup-check, --restore, --backup-schedule, --backup-status, --backup-heartbeat and the --backup- options) are taken as they are, as the schedule's units run them. Every option is checked by the module; vsbackup reads backup.conf line by line and never runs it.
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
conf=/etc/vstacklet/backup.conf lib=/usr/local/lib/vsbackup/backup.sh
# @script-note: the library's SHA-256, the backup module of the same vStacklet commit; written with the module (developer_resources/pin-modules.sh checks it)
VSBACKUP_LIB_SHA256=4b44b2bc54519889566b6d3a3524fbb3c31bd1f4852abc69ed1a91949b7e6eec

usage() {
	printf '%s\n' "usage: vsbackup <command>" \
		"  run [--final]                        take a backup now with the schedule's options (--final: the final set, kept until you remove it)" \
		"  check [set]                          check a backup (the newest by default); an age-mode set is checked without its identity" \
		"  check <set> --identity FILE|/dev/fd/N (--expect-sha256 HASH | --trust-key KEY | --untrusted)   decrypt an age-mode set and check it under the restore's rules" \
		"  restore <set>                        put a backup back, after a plan and a typed yes" \
		"  restore <set> --identity FILE|/dev/fd/N (--expect-sha256 HASH | --trust-key KEY | --untrusted)   put an age-mode set back (HASH: the SHA-256 of its SHA256SUMS; KEY: the signing key vsbackup status printed)" \
		"  schedule <HH:MM|off> [--tz ZONE] [--backup- options]   back up every day at that time (in ZONE), or remove the schedule" \
		"  status [--json]                      the last run, each stage and remote, the next run and the signing key" \
		"  door                                 answer the site's run-now request (vsbackup-request.service runs it)" \
		"  heartbeat [--url URL|-|--off|--show-key|--send]   after each run post the status, signed, to URL (- reads it from standard input); stop it; print the key to register; post once now" \
		"Options and sets: vstacklet --help and the README's backups item."
}

die() {
	printf 'vsbackup: %s\n' "$*" >&2
	exit 1
}

# the backup module, loaded from its pinned library, run with the options given; it exits when done
vsb() {
	local d="${lib%/*}"
	[[ -d ${d} && ! -L ${d} && -f ${lib} && ! -L ${lib} ]] || die "its library ${lib} is missing; put it back from vStacklet's setup/lib/backup.sh at the same version (the README's backups item says how). Nothing was changed."
	[[ $(stat -c %u "${d}") == 0 && $(( 0$(stat -c %a "${d}") & 022 )) -eq 0 && $(stat -c %u "${lib}") == 0 && $(( 0$(stat -c %a "${lib}") & 022 )) -eq 0 ]] || die "${lib} and its folder must be owned by root and writable only by root. Nothing was changed."
	[[ $(sha256sum "${lib}" | cut -d' ' -f1) == "${VSBACKUP_LIB_SHA256}" ]] || die "${lib} is not the library this vsbackup was made with (another version); install the two from the same vStacklet commit. Nothing was changed."
	set +u
	# shellcheck disable=SC2034 # read by the library (vstacklet::backup::first)
	declare -g vsb_standalone=1
	# shellcheck source=/dev/null
	source "${lib}"
	vstacklet::backup::first "$@"
	exit 0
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
		--backup-recipient\ * | --backup-remote\ * | --backup-db\ * | --backup-dir\ * | --backup-keep\ * | --backup-keep-remote\ *)
			[[ ${l} =~ ^(--backup-[a-z]+(-remote)?)\ ([A-Za-z0-9_./:+-]{1,200})$ ]] || die "${conf} holds a line vsbackup does not take: ${l:0:60}"
			opts+=("${BASH_REMATCH[1]}" "${BASH_REMATCH[3]}")
			[[ ${BASH_REMATCH[1]} == --backup-recipient ]] && age=1
			;;
		*) die "${conf} holds a line vsbackup does not take: ${l:0:60}" ;;
		esac
	done <"${conf}"
	return 0
}

case "${1-}" in help | -h | --help) usage && exit 0 ;; esac
[[ ${EUID} -eq 0 ]] || die "run vsbackup as root."
(($#)) || { usage && exit 1; }
cmd="$1"
shift
case "${cmd}" in
--backup | --backup-* | --restore)
	vsb "${cmd}" "$@"
	;;
run)
	kind=manual
	if (($#)); then
		[[ $1 == --final && $# -eq 1 ]] || die "run takes only --final."
		kind=final
	fi
	saved
	# a schedule from before vsbackup saved no options: run with the defaults it would not be the same backup
	if [[ -e /etc/systemd/system/vstacklet-backup.service ]] && ((${#opts[@]} == 0)); then die "the schedule on this server was set before vsbackup saved its options; run vsbackup schedule (or vstacklet --backup-schedule) again with its options, then vsbackup run uses them. Nothing was changed."; fi
	if [[ -n ${age} ]]; then vsb --backup "${opts[@]}" --backup-kind "${kind}"; fi
	[[ ${kind} == final ]] && die "--final is a kind of age-mode set; set age mode with vsbackup schedule ... --backup-recipient <key>."
	vsb --backup "${opts[@]}"
	;;
check | restore)
	# the set's name, then the identity and its trust anchor, as the backup module's own options
	a=()
	set_name=""
	while (($#)); do
		case "$1" in
		--identity | --expect-sha256 | --trust-key)
			(($# > 1)) || die "${cmd} $1 takes a value."
			a+=("--backup-${1#--}" "$2")
			shift 2
			;;
		--untrusted)
			a+=(--backup-untrusted)
			shift
			;;
		-*) die "${cmd} takes a set name, --identity, --expect-sha256, --trust-key and --untrusted." ;;
		*)
			[[ -z ${set_name} ]] || die "${cmd} takes one set name."
			set_name="$1"
			shift
			;;
		esac
	done
	if [[ ${cmd} == restore ]]; then
		[[ -n ${set_name} ]] || die "restore takes one set name."
		vsb --restore "${set_name}" "${a[@]}"
	fi
	if [[ -n ${set_name} ]]; then vsb --backup-check "${set_name}" "${a[@]}"; fi
	vsb --backup-check "${a[@]}"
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
	vsb --backup-schedule "${t}" "${a[@]}"
	;;
status)
	if (($#)); then
		[[ $1 == --json && $# -eq 1 ]] || die "status takes only --json."
		vsb --backup-status --backup-json
	fi
	vsb --backup-status
	;;
door)
	(($# == 0)) || die "door takes no options."
	vsb --backup-door
	;;
heartbeat)
	(($#)) || vsb --backup-heartbeat
	case "$1" in
	--url)
		(($# == 2)) || die "heartbeat --url takes one URL."
		[[ $2 == https://* || $2 == http://* || $2 == - ]] || die "heartbeat --url takes a URL (https://...), or - to read it from standard input."
		vsb --backup-heartbeat "$2"
		;;
	--off | --show-key | --send)
		(($# == 1)) || die "heartbeat $1 takes nothing else."
		vsb --backup-heartbeat "${1#--}"
		;;
	*) die "heartbeat takes --url URL, --off, --show-key or --send (or nothing, to show it)." ;;
	esac
	;;
help | -h | --help)
	usage
	;;
*)
	usage >&2
	exit 1
	;;
esac
