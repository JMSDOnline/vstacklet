#!/usr/bin/env bash
# shellcheck disable=2016,2034 # the gate reads the globals set here, and dpkg-query's format is matched as literal text
# Offline test of the installer's pre-install dpkg check (vstacklet::rollback::dpkg_unfinished, called by vstacklet::gate::install before the package check and by the install record): packages dpkg left reinstall-required are named with the command that clears them, any other unfinished state keeps the dpkg --configure -a advice, and a clear dpkg goes on. dpkg, dpkg-query, gpg, curl and mkdir are replaced by stubs; changes nothing.
set -uo pipefail
main() {
	local root fails=0 total=0
	root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
	T="$(mktemp -d)" || return 1
	trap 'rm -rf "${T}"' EXIT
	# shellcheck source=/dev/null
	source "${root}/setup/lib/rollback.sh"
	# shellcheck source=/dev/null
	source "${root}/setup/lib/gate.sh"
	vstacklet::shell::text::error() { printf 'ERROR %s\n' "$*"; }
	vstacklet::gate::refuse() {
		printf 'REFUSED %s\n' "$*"
		exit 1
	}
	vstacklet::apt::gate() { printf 'PACKAGE CHECK REACHED\n'; }
	# the record stops at its first write, so a check that let it through writes nothing
	mkdir() {
		printf 'RECORD REACHED\n'
		return 1
	}
	# stub state lives in files, since the checks call dpkg and dpkg-query in subshells
	dpkg-query() {
		[[ $* == *'${binary:Package}'* ]] || return 0
		printf 'install ok installed\tbase-files\n'
		while IFS= read -r p; do [[ -n ${p} ]] && printf 'install reinstreq half-installed\t%s\n' "${p}"; done <"${T}/reinst"
	}
	dpkg() { [[ $1 == --audit ]] && cat "${T}/audit"; }
	install -d "${T}/bin"
	printf '#!/bin/sh\nexit 0\n' >"${T}/bin/gpg" && cp "${T}/bin/gpg" "${T}/bin/curl" && chmod 755 "${T}/bin/gpg" "${T}/bin/curl"
	PATH="${T}/bin:${PATH}"
	declare -ga VSTACKLET_GATE_PHP=()
	php="" ioncube="" nginx="" varnish="" vstacklet_arch=amd64 VSTACKLET_MARKER="${T}/none/marker" VSTACKLET_STARTED="${T}/none/started"
	# setup REINST AUDIT
	setup() {
		if [[ -n $1 ]]; then printf '%s\n' "$1" >"${T}/reinst"; else : >"${T}/reinst"; fi
		if [[ -n $2 ]]; then printf '%s\n' "$2" >"${T}/audit"; else : >"${T}/audit"; fi
	}
	# check NAME STEP WANT...: STEP is helper, gate or record; a WANT starting with ! must be absent
	check() {
		local name="$1" step="$2" out want
		shift 2
		case "${step}" in
		helper) out="$(
			vstacklet::rollback::dpkg_unfinished
			echo "rc=$?"
		)" ;;
		gate) out="$(
			vstacklet::gate::install
			echo "rc=$?"
		)" ;;
		record) out="$(
			vstacklet::rollback::baseline
			echo "rc=$?"
		)" ;;
		esac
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
	local mess="The following packages are in a mess due to serious problems during installation.  They must be reinstalled for them (and any packages that depend on them) to function properly:"
	local named="an interrupted package operation left 2 packages needing a reinstall: curl libx265-199:amd64. dpkg --configure -a cannot finish them; reinstall them with apt-get install --reinstall curl libx265-199:amd64 (when apt no longer offers a package's version, install its .deb with dpkg -i FILE, or remove one you do not need with dpkg --purge --force-remove-reinstreq NAME), then run the installer again."
	local busy="apt or dpkg is busy, or a package is half-installed. Wait for it to finish (or run dpkg --configure -a), then run the installer again."
	# a) dpkg clear: nothing printed, the checks go on
	setup "" ""
	check "dpkg clear: the helper says nothing" helper "rc=1" "!reinstall" "!busy"
	check "dpkg clear: the gate goes on to the package check" gate "PACKAGE CHECK REACHED" "rc=0" "!REFUSED"
	check "dpkg clear: the record goes on" record "RECORD REACHED" "!ERROR"
	# b) the lab case: two packages left reinstall-required (one with its architecture); named with the command that clears them
	setup $'libx265-199:amd64\ncurl' "${mess}"$'\n curl    command line tool'
	check "reinstall-required: the helper names them and the command" helper "${named}" "rc=0" "!Wait for it to finish"
	check "reinstall-required: the gate refuses before the package check" gate "REFUSED ${named}" "!PACKAGE CHECK REACHED"
	check "reinstall-required: the record stops before writing" record "ERROR ${named}" "rc=1" "!RECORD REACHED"
	# c) something else unfinished (dpkg --audit lists it, nothing reinstall-required): the dpkg --configure -a advice
	setup "" " libz    a compression library (half-configured)"
	check "other unfinished state: the configure advice" helper "${busy}" "rc=0" "!--reinstall"
	check "other unfinished state: the gate refuses with it" gate "REFUSED ${busy}" "!PACKAGE CHECK REACHED"
	check "other unfinished state: the record stops with it" record "ERROR ${busy}" "rc=1" "!RECORD REACHED"
	echo "test-preinstall-dpkg: $((total - fails))/${total} checks passed"
	[[ ${fails} -eq 0 ]]
}
main "$@"
