#!/usr/bin/env bash
# Offline test of the rollback's first step (vstacklet::rollback::restore up to its plan): packages dpkg left reinstall-required are reinstalled before the rest, with dpkg, dpkg-query and apt-get replaced by stubs. Needs no root and changes nothing.
set -uo pipefail
main() {
	local root fails=0 total=0
	root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
	T="$(mktemp -d)" || return 1
	trap 'rm -rf "${T}"' EXIT
	# shellcheck source=/dev/null
	source "${root}/setup/lib/rollback.sh"
	vstacklet::shell::text::white() { printf '%s\n' "$*"; }
	vstacklet::shell::text::warning() { printf 'warning: %s\n' "$*"; }
	vstacklet::shell::text::error() { printf 'ERROR %s\n' "$*"; }
	vstacklet::rollback::check() { return 0; }
	# the step under test ends where the plan is re-read; the stub stops restore there, so nothing past the dpkg step runs
	vstacklet::rollback::plan() {
		printf 'PLAN REACHED\n'
		return 1
	}
	# stub state lives in files, since restore calls dpkg and apt-get in subshells
	dpkg-query() {
		printf 'install ok installed\tbase-files\n'
		while IFS= read -r p; do [[ -n ${p} ]] && printf 'install reinstreq half-installed\t%s\n' "${p}"; done <"${T}/reinst"
	}
	dpkg() {
		case "$1" in
		--configure)
			printf 'configure\n' >>"${T}/calls"
			[[ -s ${T}/conf_err ]] && cat "${T}/conf_err" >&2
			return "$(cat "${T}/conf_rc")"
			;;
		--audit)
			[[ -s ${T}/reinst ]] && printf 'The following packages are in a mess due to serious problems during installation.\n'
			cat "${T}/audit"
			;;
		esac
	}
	apt-get() {
		printf 'apt-get %s\n' "$*" >>"${T}/calls"
		cat "${T}/apt_out"
		# a reinstall that works clears what kept dpkg from finishing
		[[ $(cat "${T}/apt_rc") == 0 ]] && : >"${T}/reinst" && echo 0 >"${T}/conf_rc" && : >"${T}/conf_err"
		return "$(cat "${T}/apt_rc")"
	}
	# setup REINST CONF_RC CONF_ERR APT_RC APT_OUT AUDIT
	setup() {
		local f v i=1
		for f in reinst conf_rc conf_err apt_rc apt_out audit; do
			v="${!i}" && i=$((i + 1))
			if [[ -n ${v} ]]; then printf '%s\n' "${v}" >"${T}/${f}"; else : >"${T}/${f}"; fi
		done
		: >"${T}/calls"
	}
	check() {
		local name="$1" out want
		shift
		out="$(
			vstacklet::rollback::restore 2>/dev/null
			echo "rc=$?"
		)"
		out+=$'\n'"$(cat "${T}/calls")"
		for want in "$@"; do
			total=$((total + 1))
			if [[ ${want} == !* ]]; then
				[[ ${out} != *"${want#!}"* ]] && continue
			elif [[ ${out} == *"${want}"* ]]; then
				continue
			fi
			echo "FAIL ${name}: wanted ${want} in: ${out//$'\n'/ | }"
			fails=$((fails + 1))
			return
		done
		echo "ok   ${name}"
	}
	# a) the parser: only packages whose dpkg status carries reinstreq, with their arch suffix (the stub also lists one installed package)
	total=$((total + 1))
	local got
	printf 'libx265-199\nfoo:amd64\n' >"${T}/reinst"
	got="$(vstacklet::rollback::reinstreq | paste -sd' ')"
	if [[ ${got} == "foo:amd64 libx265-199" ]]; then echo "ok   reinstall-required packages are found by their dpkg status"; else
		echo "FAIL parser: got '${got}'"
		fails=$((fails + 1))
	fi
	# b) nothing reinstall-required: dpkg finishes, no apt call, the plan is reached
	setup "" 0 "" 0 "" ""
	check "nothing reinstall-required: no reinstall, the rollback goes on" "PLAN REACHED" "configure" "!apt-get" "!ERROR"
	# c) the lab case: libx265-199 left reinstall-required, which dpkg --configure -a cannot clear; apt reinstalls it, dpkg runs again, the rollback goes on
	setup "libx265-199" 1 "dpkg: error processing package libx265-199 (--configure): package is in a very bad inconsistent state" 0 "" ""
	check "reinstall-required package is reinstalled, then the rollback goes on" "reinstalling 1 packages" "apt-get -y -o DPkg::Lock::Timeout=300 -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold --no-install-recommends install --reinstall libx265-199" "PLAN REACHED" "!ERROR"
	if [[ $(grep -c '^configure$' "${T}/calls") == 2 ]]; then
		echo "ok   dpkg --configure -a runs again after the reinstall"
	else
		echo "FAIL dpkg --configure -a did not run twice: $(paste -sd' ' "${T}/calls")"
		fails=$((fails + 1))
	fi
	total=$((total + 1))
	# d) apt cannot fetch it: the rollback stops before the plan and names the package and the commands that clear it
	setup "libx265-199" 1 "" 100 "E: Reinstallation of libx265-199 is not possible, it cannot be downloaded." ""
	check "reinstall impossible: stops, names the package and the commands" "ERROR apt could not reinstall libx265-199" "dpkg --purge --force-remove-reinstreq NAME" "E: Reinstallation of libx265-199 is not possible" "rc=1" "!PLAN REACHED"
	# e) another apt holds the lock while dpkg runs: the lock line, no reinstall tried
	setup "libx265-199" 2 "dpkg: error: dpkg frontend lock was locked by another process with pid 4242" 0 "" ""
	check "dpkg locked: the lock line, nothing tried" "another package operation is running" "rc=1" "!apt-get" "!PLAN REACHED"
	# f) apt waits out its lock timeout on the reinstall: the lock line, not the reinstall line
	setup "libx265-199" 0 "" 100 "E: Could not get lock /var/lib/dpkg/lock-frontend. It is held by process 4242 (apt-get)" ""
	check "apt locked on the reinstall: the lock line" "another package operation is running" "rc=1" "!apt could not reinstall" "!PLAN REACHED"
	# g) something else dpkg cannot finish: stops and prints what dpkg --audit says
	setup "" 1 "dpkg: dependency problems prevent configuration of libz" 0 "" " libz    a compression library"
	check "other unfinished state: stops with dpkg --audit's lines" "dpkg could not finish an interrupted package operation" "libz    a compression library" "rc=1" "!apt-get" "!PLAN REACHED"
	echo "test-rollback-reinstreq: $((total - fails))/${total} checks passed"
	[[ ${fails} -eq 0 ]]
}
main "$@"
