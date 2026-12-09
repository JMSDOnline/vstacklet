#!/usr/bin/env bash
# Rewrites the VSTACKLET_MODULE_SHA256 line in setup/vstacklet-server-stack.sh from the modules in setup/lib/, so the installer's loader accepts exactly these files. Run it in the same commit as any module change; --check only reports whether the list is current.
set -euo pipefail
main() {
	local root entry line m sums="" mode="${1:-write}"
	root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
	entry="${root}/setup/vstacklet-server-stack.sh"
	line="$(grep -E '^declare -gar VSTACKLET_MODULES=\(' "${entry}")"
	local -a names
	read -ra names <<<"$(sed -E 's/^declare -gar VSTACKLET_MODULES=\((.*)\)$/\1/; s/"//g' <<<"${line}")"
	for m in "${names[@]}"; do
		[[ ${m} =~ ^[a-z]+$ && -f ${root}/setup/lib/${m}.sh ]] || { printf 'pin-modules: module %s missing\n' "${m}" >&2; exit 1; }
		sums+="[${m}]=\"$(sha256sum "${root}/setup/lib/${m}.sh" | cut -d' ' -f1)\" "
	done
	local new="declare -gA VSTACKLET_MODULE_SHA256=(${sums% })"
	# @script-note: the interim release check lives in two copies (the gate module and the bootstrap); they must allow the same releases
	local a b
	a="$(sed -n '/^vstacklet::gate::interim() {/,/^}/p' "${root}/setup/lib/gate.sh")"
	b="$(sed -n '/^vstacklet::gate::interim() {/,/^}/p' "${root}/setup/vstacklet.sh")"
	if [[ -z ${a} || ${a} != "${b}" ]]; then
		printf 'pin-modules: vstacklet::gate::interim differs between setup/lib/gate.sh and setup/vstacklet.sh (or is missing); make the two copies the same\n' >&2
		exit 1
	fi
	# @script-note: every vstacklet::backup:: function the backup module, vsbackup or the rollback calls is defined in the backup module (bash -n and shellcheck do not see a call to a function that is gone)
	local miss
	miss="$(comm -23 <(grep -hv '^[[:space:]]*#' "${root}/setup/lib/backup.sh" "${root}/setup/vsbackup.sh" "${root}/setup/lib/rollback.sh" "${root}/setup/lib/system.sh" | grep -oE 'vstacklet::backup::[a-z_]+' | sort -u) <(grep -oE '^vstacklet::backup::[a-z_]+\(\)' "${root}/setup/lib/backup.sh" | tr -d '()' | sort -u))"
	[[ -z ${miss} ]] || { printf 'pin-modules: called and not defined in setup/lib/backup.sh: %s\n' "${miss//$'\n'/ }" >&2; exit 1; }
	# @script-note: vsbackup loads the backup module alone, so the module calls no function of another vStacklet module (grep -vx finding no other module is the good case, so it never ends the script under pipefail)
	miss="$(grep -v '^[[:space:]]*#' "${root}/setup/lib/backup.sh" | grep -oE 'vstacklet::[a-z_]+::' | { grep -vx 'vstacklet::backup::' || true; } | sort -u)"
	[[ -z ${miss} ]] || { printf 'pin-modules: setup/lib/backup.sh calls another module (vsbackup loads it alone): %s\n' "${miss//$'\n'/ }" >&2; exit 1; }
	# @script-note: vsbackup (setup/vsbackup.sh) pins its library, the backup module, the same way, and the installer pins vsbackup itself (VSBACKUP_SHA256), which it checks before it installs it
	local vsb="${root}/setup/vsbackup.sh" vline
	vline="VSBACKUP_LIB_SHA256=$(sha256sum "${root}/setup/lib/backup.sh" | cut -d' ' -f1)"
	local sline
	sline="declare -gr VSBACKUP_SHA256=\"__VSB__\""
	if [[ ${mode} == --check ]]; then
		grep -qxF -- "${vline}" "${vsb}" || { echo "pin-modules: VSBACKUP_LIB_SHA256 in setup/vsbackup.sh is stale; run developer_resources/pin-modules.sh" >&2; exit 1; }
		grep -qxF -- "${sline/__VSB__/$(sha256sum "${vsb}" | cut -d' ' -f1)}" "${entry}" || { echo "pin-modules: VSBACKUP_SHA256 in setup/vstacklet-server-stack.sh is stale; run developer_resources/pin-modules.sh" >&2; exit 1; }
		grep -qxF -- "${new}" "${entry}" && { echo "pin-modules: current"; exit 0; }
		echo "pin-modules: the module list in setup/vstacklet-server-stack.sh is stale; run developer_resources/pin-modules.sh" >&2
		exit 1
	fi
	NEW="${new}" perl -i -pe 's/^declare -gA VSTACKLET_MODULE_SHA256=\(.*\)$/$ENV{NEW}/' "${entry}"
	NEW="${vline}" perl -i -pe 's/^VSBACKUP_LIB_SHA256=[0-9a-f]{64}$/$ENV{NEW}/' "${vsb}"
	NEW="${sline/__VSB__/$(sha256sum "${vsb}" | cut -d' ' -f1)}" perl -i -pe 's/^declare -gr VSBACKUP_SHA256="[0-9a-f]{64}"$/$ENV{NEW}/' "${entry}"
	echo "pin-modules: $(grep -c . <<<"${sums// /$'\n'}") module hashes written"
}
main "$@"
