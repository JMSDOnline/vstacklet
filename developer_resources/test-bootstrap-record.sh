#!/usr/bin/env bash
# shellcheck disable=2016,2317
# Checks offline: the bootstrap's TERM line is added once as a line of its own (vstacklet::setup::term_line), and the installer's record takes the bootstrap's earlier record only when it is valid (vstacklet::rollback::pre_ok), while the undo of a bootstrap after a refused install needs it whole at any age (vstacklet::rollback::pre_intact), and the branch guard reads the chosen branch's version before anything is installed and checks the checkout again after the clone (vstacklet::setup::branch_gate, clone_ok), a fresh bootstrap that stops at the clone undoes its own changes (vstacklet::setup::undo), and a server with a vStacklet 3.x install is refused before apt runs (vstacklet::setup::v3_gate).
# Usage: bash developer_resources/test-bootstrap-record.sh
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "${tmp}"' EXIT
pass=0 fail=0
check() {
	local name="$1" want="$2" got="$3"
	if [[ ${got} == "${want}" ]]; then pass=$((pass + 1)) && printf 'ok   %s\n' "${name}"; else fail=$((fail + 1)) && printf 'FAIL %s\n  wanted: %q\n  got: %q\n' "${name}" "${want}" "${got}"; fi
}

# the TERM line: the function alone, taken from the bootstrap
sed -n '/^vstacklet::setup::term_line() {$/,/^}$/p' "${here}/setup/vstacklet.sh" >"${tmp}/term.sh"
# shellcheck source=/dev/null
source "${tmp}/term.sh"
f="${tmp}/bashrc"
printf 'alias ll=ls' >"${f}"
vstacklet::setup::term_line "${f}"
check "a file without a closing newline gets one before the line" $'alias ll=ls\nexport TERM=xterm\nx' "$(cat "${f}"; printf x)"
vstacklet::setup::term_line "${f}"
check "a second run adds nothing" "1" "$(grep -cxF 'export TERM=xterm' "${f}")"
printf 'export TERM=xterm\nmore\n' >"${f}"
vstacklet::setup::term_line "${f}"
check "an exact line already there is left alone" $'export TERM=xterm\nmore\nx' "$(cat "${f}"; printf x)"
rm -f "${f}"
vstacklet::setup::term_line "${f}"
check "a missing file gets just the line" $'export TERM=xterm\nx' "$(cat "${f}"; printf x)"
printf 'echo hi\nexport TERM=xtermPS1=x\n' >"${f}"
vstacklet::setup::term_line "${f}"
check "a line joined to another by an earlier version is not taken as the line" "1" "$(grep -cxF 'export TERM=xterm' "${f}")"

# pre_intact and pre_ok: the two functions alone, with their paths pointed at the test folder
sed -n -e '/^vstacklet::rollback::pre_intact() {$/,/^}$/p' -e '/^vstacklet::rollback::pre_ok() {$/,/^}$/p' "${here}/setup/lib/rollback.sh" | sed -e "s#/etc/machine-id#${tmp}/machine-id#g" >"${tmp}/pre.sh"
# shellcheck source=/dev/null
source "${tmp}/pre.sh"
stat() { if [[ $* == *"%u %a"* ]]; then printf '0 %s\n' "$(command stat -c '%a' "${@: -1}")"; else command stat "$@"; fi; }
printf 'abc\n' >"${tmp}/machine-id"
pre="${tmp}/pre-bootstrap"
sums() { local f; for f in packages packages.manual packages.after packages.manual.after files_root_.bashrc files_root_.bashrc.after; do if [[ -f ${pre}/${f} ]]; then printf 'sha256=%s %s\n' "$(sha256sum <"${pre}/${f}" | cut -d' ' -f1)" "${f}"; fi; done; }
make_pre() {
	rm -rf "${pre}"; mkdir -p "${pre}"; chmod 700 "${pre}"
	printf 'apt\nbase-files\ndpkg\n' >"${pre}/packages"; printf 'apt\n' >"${pre}/packages.manual"
	printf 'apt\nbase-files\ndpkg\ngit\ngnupg\n' >"${pre}/packages.after"; printf 'apt\ngit\n' >"${pre}/packages.manual.after"
	local rec="${2:-$(date +%s)}"
	{ printf 'machine-id=%s\nrecorded=%s\nafter=%s\n' "${1:-abc}" "${rec}" "${rec}"; sums; } >"${pre}/complete"
}
printf 'apt\nbase-files\ndpkg\ngit\ngnupg\n' >"${tmp}/now"
make_pre
vstacklet::rollback::pre_ok "${pre}" "${tmp}/now" && r=yes || r=no
check "a fresh record from this machine with only additions since is taken" "yes" "${r}"
make_pre other
vstacklet::rollback::pre_ok "${pre}" "${tmp}/now" && r=yes || r=no
check "a record from another machine is not taken" "no" "${r}"
make_pre abc "$(($(date +%s) - 30000))"
vstacklet::rollback::pre_ok "${pre}" "${tmp}/now" && r=yes || r=no
check "a record older than 6 hours is not taken" "no" "${r}"
vstacklet::rollback::pre_intact "${pre}" && r=yes || r=no
check "a record older than 6 hours is whole for the undo of a bootstrap" "yes" "${r}"
make_pre other "$(($(date +%s) - 30000))"
vstacklet::rollback::pre_intact "${pre}" && r=yes || r=no
check "a record from another machine is not whole for the undo of a bootstrap" "no" "${r}"
make_pre
printf 'apt
base-files
dpkg
foo
' >"${pre}/packages"
vstacklet::rollback::pre_intact "${pre}" && r=yes || r=no
check "a record changed after its hash was taken is not whole for the undo of a bootstrap" "no" "${r}"
make_pre abc "$(($(date +%s) + 600))"
vstacklet::rollback::pre_ok "${pre}" "${tmp}/now" && r=yes || r=no
check "a record from the future is not taken" "no" "${r}"
make_pre
printf 'apt\ndpkg\ngit\n' >"${tmp}/now2"
vstacklet::rollback::pre_ok "${pre}" "${tmp}/now2" && r=yes || r=no
check "a record holding a package that has gone since is not taken" "no" "${r}"
make_pre
chmod 755 "${pre}"
vstacklet::rollback::pre_ok "${pre}" "${tmp}/now" && r=yes || r=no
check "a record folder that isn't root-only is not taken" "no" "${r}"
rm -rf "${pre}"
vstacklet::rollback::pre_ok "${pre}" "${tmp}/now" && r=yes || r=no
check "no record: nothing is taken" "no" "${r}"
make_pre
rm -f "${pre}/packages.after"
vstacklet::rollback::pre_ok "${pre}" "${tmp}/now" && r=yes || r=no
check "a record with no state from after the bootstrap's install (a crash in between) is not taken" "no" "${r}"
make_pre
: >"${pre}/packages.manual"; { grep -v '^sha256=' "${pre}/complete"; sums; } >"${pre}/c2" && mv "${pre}/c2" "${pre}/complete"
vstacklet::rollback::pre_ok "${pre}" "${tmp}/now" && r=yes || r=no
check "an empty manual-marks file is not intact" "no" "${r}"
make_pre
printf 'apt\nbase-files\n' >"${pre}/packages"; { grep -v '^sha256=' "${pre}/complete"; sums; } >"${pre}/c2" && mv "${pre}/c2" "${pre}/complete"
vstacklet::rollback::pre_ok "${pre}" "${tmp}/now" && r=yes || r=no
check "a list from before without dpkg is not intact" "no" "${r}"
make_pre
printf 'apt\nbase-files\ndpkg\nfoo\n' >"${pre}/packages"
vstacklet::rollback::pre_ok "${pre}" "${tmp}/now" && r=yes || r=no
check "a file changed after its hash was taken is not taken" "no" "${r}"
make_pre
mv "${pre}/packages.manual" "${tmp}/pm"; ln -s "${tmp}/pm" "${pre}/packages.manual"
vstacklet::rollback::pre_ok "${pre}" "${tmp}/now" && r=yes || r=no
check "a symbolic link in place of a file is not taken" "no" "${r}"

# pre_merge: only the bootstrap's own additions go; later packages, marks and an edited .bashrc stay
sed -n '/^vstacklet::rollback::pre_merge() {$/,/^}$/p' "${here}/setup/lib/rollback.sh" >"${tmp}/merge.sh"
# shellcheck source=/dev/null
source "${tmp}/merge.sh"
make_pre
printf 'before\n' >"${pre}/files_root_.bashrc"; printf 'before\nexport TERM=xterm\n' >"${pre}/files_root_.bashrc.after"
rec="${tmp}/rec"; rm -rf "${rec}"; mkdir -p "${rec}"
printf 'apt\nbase-files\ndpkg\ngit\ngnupg\nhtop\n' >"${rec}/packages"; printf 'apt\ngit\nhtop\n' >"${rec}/packages.manual"
printf 'apt 1\nbase-files 1\ndpkg 1\ngit 1\ngnupg 1\nhtop 1\n' >"${rec}/packages.versions"
printf 'before\nexport TERM=xterm\n' >"${tmp}/bashrc-now"
vstacklet::rollback::pre_merge "${rec}" "${pre}" "${tmp}/bashrc-now" && r=yes || r=no
check "the merge runs" "yes" "${r}"
check "packages: those from before plus one added after the bootstrap" $'apt\nbase-files\ndpkg\nhtop' "$(cat "${rec}/packages")"
check "manual marks: from before, plus the later package's own mark" $'apt\nhtop' "$(cat "${rec}/packages.manual")"
check "versions only for the recorded names" "4" "$(wc -l <"${rec}/packages.versions" | tr -d ' ')"
check "an unedited .bashrc goes back to its copy from before" "before" "$(cat "${rec}/files_root_.bashrc")"
rm -rf "${rec}"; mkdir -p "${rec}"
printf 'apt\nbase-files\ndpkg\ngit\ngnupg\n' >"${rec}/packages"; printf 'apt\ngit\n' >"${rec}/packages.manual"
printf 'before\nexport TERM=xterm\nalias x=y\n' >"${tmp}/bashrc-now"
vstacklet::rollback::pre_merge "${rec}" "${pre}" "${tmp}/bashrc-now"
check "a .bashrc edited after the bootstrap is not replaced" "no" "$([[ -e ${rec}/files_root_.bashrc ]] && echo yes || echo no)"

# manual marks keep apt-mark's names: a Multi-Arch: same package is "libfoo:amd64" to dpkg and "libfoo" to apt-mark
make_pre
printf 'apt\nbase-files\ndpkg\nlibfoo:amd64\n' >"${pre}/packages"; printf 'apt\nlibfoo\n' >"${pre}/packages.manual"
printf 'apt\nbase-files\ndpkg\ngit\ngnupg\nlibfoo:amd64\n' >"${pre}/packages.after"; printf 'apt\ngit\nlibfoo\n' >"${pre}/packages.manual.after"
rm -rf "${rec}"; mkdir -p "${rec}"
printf 'apt\nbase-files\ndpkg\ngit\ngnupg\nlibbar:amd64\nlibfoo:amd64\n' >"${rec}/packages"; printf 'apt\ngit\nlibbar\nlibfoo\n' >"${rec}/packages.manual"
printf 'x\n' >"${tmp}/bashrc-now"
vstacklet::rollback::pre_merge "${rec}" "${pre}" "${tmp}/bashrc-now"
check "a manual Multi-Arch: same package from before stays manual" "yes" "$(grep -qx libfoo "${rec}/packages.manual" && echo yes || echo no)"
check "a Multi-Arch: same package marked manual after the bootstrap stays manual" "yes" "$(grep -qx libbar "${rec}/packages.manual" && echo yes || echo no)"
check "the bootstrap's own manual mark is not kept" "no" "$(grep -qx git "${rec}/packages.manual" && echo yes || echo no)"
rm -rf "${rec}"; mkdir -p "${rec}"
printf 'apt\nbase-files\ndpkg\ngit\ngnupg\nlibfoo:amd64\n' >"${rec}/packages"; printf 'apt\ngit\n' >"${rec}/packages.manual"
vstacklet::rollback::pre_merge "${rec}" "${pre}" "${tmp}/bashrc-now"
check "a mark the owner removed after the bootstrap stays removed" "no" "$(grep -qx libfoo "${rec}/packages.manual" && echo yes || echo no)"

# bashrc_kept: the function alone; the record's source file says bashrc=kept only when the bootstrap's TERM line stays after a rollback
sed -n '/^vstacklet::rollback::bashrc_kept() {$/,/^}$/p' "${here}/setup/lib/rollback.sh" >"${tmp}/kept.sh"
# shellcheck source=/dev/null
source "${tmp}/kept.sh"
kt="${tmp}/kept-rec" kp="${tmp}/kept-pre"
rm -rf "${kt}" "${kp}"; mkdir -p "${kt}" "${kp}"
printf 'alias ll=ls\nexport TERM=xterm\n' >"${kt}/files_root_.bashrc"
check "no copy of /root/.bashrc from before the bootstrap: bashrc=kept" "bashrc=kept" "$(vstacklet::rollback::bashrc_kept "${kt}" "${kp}")"
printf 'alias ll=ls\n' >"${kp}/files_root_.bashrc"
check "the record keeps the TERM line the copy from before lacks (edited after the bootstrap): bashrc=kept" "bashrc=kept" "$(vstacklet::rollback::bashrc_kept "${kt}" "${kp}")"
printf 'alias ll=ls\n' >"${kt}/files_root_.bashrc"
check "an unedited file, restored from before the bootstrap: nothing" "" "$(vstacklet::rollback::bashrc_kept "${kt}" "${kp}")"
printf 'alias ll=ls\nexport TERM=xterm\n' >"${kt}/files_root_.bashrc"; cp "${kt}/files_root_.bashrc" "${kp}/files_root_.bashrc"
check "a TERM line that was already there before the bootstrap: nothing" "" "$(vstacklet::rollback::bashrc_kept "${kt}" "${kp}")"

# the branch guard: the bootstrap reads the chosen branch's installer version before installing anything, and checks the checkout again after the clone
for fn in version_of is_v4 holds v3_gate branch_gate clone_ok; do sed -n "/^vstacklet::setup::${fn}() {\$/,/^}\$/p" "${here}/setup/vstacklet.sh"; done >"${tmp}/guard.sh"
# shellcheck source=/dev/null
source "${tmp}/guard.sh"
fx="${tmp}/fixtures" && mkdir -p "${fx}"
printf '#!/bin/bash\n# <START METADATA>\n# @file_name: vstacklet-server-stack.sh\n# @version: 3.1.1897\n' >"${fx}/three"
printf '#!/bin/bash\n# <START METADATA>\n# @file_name: vstacklet-server-stack.sh\n# @version: 4.0.0\n' >"${fx}/four"
printf '#!/bin/bash\n# no version here\n' >"${fx}/none"
printf '#!/bin/bash\n# @version: 4.0.0; rm -rf /\n' >"${fx}/odd"
# a stand-in curl: writes the fixture named by the branch in the URL to -o, or fails like curl -f on a missing branch
curl() { local out="" a; while [[ $# -gt 0 ]]; do a="${1}"; shift; [[ ${a} == "-o" ]] && out="${1}" && shift; done; local b="${a#https://raw.githubusercontent.com/JMSDOnline/vstacklet/}"; b="${b%%/*}"; [[ -f ${fx}/${b} ]] || return 22; cp "${fx}/${b}" "${out}"; }
gate() { local o rc; o="$(TMPDIR="${tmp}/gt" vstacklet::setup::branch_gate "${1}" 2>&1)" && rc=0 || rc=$?; printf '%s\nrc=%s' "${o}" "${rc}"; }
mkdir -p "${tmp}/gt"
check "the guard reads a plain version line" "4.0.0" "$(vstacklet::setup::version_of "${fx}/four")"
check "the guard refuses a version line with anything after the number" "none" "$(vstacklet::setup::version_of "${fx}/odd" || echo none)"
check "a branch holding vStacklet 4 passes the guard before anything is installed" $'\nrc=0' "$(gate four)"
check "a branch holding vStacklet 3 is refused before anything is installed" "Error: Branch 'three' holds vStacklet 3.1.1897; this bootstrap installs vStacklet 4 only. Run it without -b to install from main. Nothing was changed."$'\nrc=1' "$(gate three)"
check "a branch with no version line is refused" "Error: Branch 'none' has no vStacklet version this bootstrap can read; this bootstrap installs vStacklet 4 only. Run it without -b to install from main. Nothing was changed."$'\nrc=1' "$(gate none)"
check "a branch that can't be read is refused" "Error: Unable to read branch 'missing' from GitHub (it may not exist, or this server can't reach GitHub). Nothing was changed."$'\nrc=1' "$(gate missing)"
cp "${fx}/three" "${fx}/main"
check "main holding vStacklet 3 is refused with its own line" "Error: Branch 'main' holds vStacklet 3.1.1897; this bootstrap installs vStacklet 4 only. Nothing was changed."$'\nrc=1' "$(gate main)"
check "the guard leaves no temporary file behind" "0" "$(find "${tmp}/gt" -type f | wc -l | tr -d ' ')"
co="${tmp}/checkout" && mkdir -p "${co}/setup" && cp "${fx}/four" "${co}/setup/vstacklet-server-stack.sh"
vstacklet::setup::clone_ok "${co}" devops >/dev/null && r=kept || r=refused
check "after the clone, a vStacklet 4 checkout is kept" "kept $([[ -d ${co} ]] && echo there)" "${r} $([[ -d ${co} ]] && echo there)"
cp "${fx}/three" "${co}/setup/vstacklet-server-stack.sh"
o="$(vstacklet::setup::clone_ok "${co}" devops)" && r=kept || r=refused
check "after the clone, a branch that moved to vStacklet 3 is refused and its checkout removed" "refused gone Error: Branch 'devops' changed while installing and now holds vStacklet 3.1.1897; this bootstrap installs vStacklet 4 only, so the new checkout was removed." "${r} $([[ -d ${co} ]] && echo there || echo gone) ${o}"
mkdir -p "${co}/setup" && cp "${fx}/none" "${co}/setup/vstacklet-server-stack.sh"
check "after the clone, a checkout with no version line is refused with its own words" "Error: Branch 'devops' changed while installing and now has no vStacklet version this bootstrap can read; this bootstrap installs vStacklet 4 only, so the new checkout was removed." "$(vstacklet::setup::clone_ok "${co}" devops)"
check "the refusal never says to run the bootstrap again" "0" "$(grep -c 'Run the bootstrap again' "${here}/setup/vstacklet.sh")"
mkdir -p "${co}/setup"
vstacklet::setup::clone_ok "${co}" devops >/dev/null && r=kept || r=refused
check "after the clone, a checkout with no installer is refused and removed" "refused gone" "${r} $([[ -d ${co} ]] && echo there || echo gone)"
# the tool paths: with only wget on PATH the guard reads the branch with wget; with neither it asks for curl and leaves no temporary file
unset -f curl
nb="${tmp}/nobin" && mkdir -p "${nb}" && for b in mktemp rm cat cp grep sed awk head; do ln -sf "$(command -v "${b}")" "${nb}/${b}"; done
printf '#!/bin/bash\nout=""; while [[ $# -gt 0 ]]; do a="$1"; shift; [[ $a == "-O" ]] && out="$1" && shift; done; b="${a#https://raw.githubusercontent.com/JMSDOnline/vstacklet/}"; b="${b%%%%/*}"; [[ -f %s/$b ]] || exit 8; cp "%s/$b" "$out"\n' "${fx}" "${fx}" >"${tmp}/wget" && chmod +x "${tmp}/wget"
mkdir -p "${tmp}/wbin" && cp -a "${nb}/." "${tmp}/wbin/" && cp "${tmp}/wget" "${tmp}/wbin/wget"
o="$(PATH="${tmp}/wbin" TMPDIR="${tmp}/gt" vstacklet::setup::branch_gate four 2>&1)" && rc=0 || rc=$?
check "with wget and no curl, a branch holding vStacklet 4 passes" $'\nrc=0' "$(printf '%s\nrc=%s' "${o}" "${rc}")"
o="$(PATH="${tmp}/wbin" TMPDIR="${tmp}/gt" vstacklet::setup::branch_gate three 2>&1)" && rc=0 || rc=$?
check "with wget and no curl, a branch holding vStacklet 3 is refused" "Error: Branch 'three' holds vStacklet 3.1.1897; this bootstrap installs vStacklet 4 only. Run it without -b to install from main. Nothing was changed."$'\nrc=1' "$(printf '%s\nrc=%s' "${o}" "${rc}")"
o="$(PATH="${nb}" TMPDIR="${tmp}/gt" vstacklet::setup::branch_gate four 2>&1)" && rc=0 || rc=$?
check "with neither curl nor wget, the guard asks for curl" "Error: curl is needed to check the branch before installing: run 'apt update && apt -y install curl', then run the bootstrap again. Nothing was changed."$'\nrc=1' "$(printf '%s\nrc=%s' "${o}" "${rc}")"
check "the tool paths leave no temporary file behind" "0" "$(find "${tmp}/gt" -type f | wc -l | tr -d ' ')"
# the 3.x guard: a server with a 3.x install is refused before apt runs; a 4.0 install or a fresh server goes on
srv="${tmp}/srv"
for p3 in /opt/vstacklet/config/system/.install_complete /usr/local/bin/vs-backup /usr/local/bin/vs-perms /var/log/vstacklet; do
	rm -rf "${srv}" && mkdir -p "${srv}$(dirname "${p3}")" && : >"${srv}${p3}"
	o="$(vstacklet::setup::v3_gate "${srv}")" && rc=0 || rc=$?
	check "a server with ${p3} (vStacklet 3.x) is refused" "Error: This server has a vStacklet 3.x install (${p3}). vStacklet 4 installs on fresh servers only and does not upgrade 3.x; the 3.x install was left as it is. Nothing was changed."$'\nrc=1' "$(printf '%s\nrc=%s' "${o}" "${rc}")"
done
rm -rf "${srv}" && mkdir -p "${srv}/etc/vstacklet" "${srv}/opt/vstacklet/config/system" && : >"${srv}/opt/vstacklet/config/system/.install_complete"
check "a server with a vStacklet 4 install (/etc/vstacklet) goes on to the update path" "rc=0" "$(vstacklet::setup::v3_gate "${srv}" && echo rc=0 || echo rc=1)"
rm -rf "${srv}" && mkdir -p "${srv}"
check "a fresh server with neither goes on" "rc=0" "$(vstacklet::setup::v3_gate "${srv}" && echo rc=0 || echo rc=1)"
mainfn="$(sed -n '/^vstacklet::setup::main() {$/,/^}$/p' "${here}/setup/vstacklet.sh")"
gl="$(grep -n 'vstacklet::setup::branch_gate' <<<"${mainfn}" | head -1 | cut -d: -f1)" dl="$(grep -n 'vstacklet::setup::download' <<<"${mainfn}" | head -1 | cut -d: -f1)"
check "the bootstrap runs the guard before its download step" "yes" "$([[ -n ${gl} && -n ${dl} && ${gl} -lt ${dl} ]] && echo yes || echo no)"
vl="$(grep -n 'vstacklet::setup::v3_gate' <<<"${mainfn}" | head -1 | cut -d: -f1)"
check "the bootstrap runs the 3.x guard before its download step" "yes" "$([[ -n ${vl} && -n ${dl} && ${vl} -lt ${dl} ]] && echo yes || echo no)"
check "both clone paths check the checkout after the clone" "2" "$(grep -c 'vstacklet::setup::clone_ok "' "${here}/setup/vstacklet.sh")"
dlfn="$(sed -n '/^vstacklet::setup::download() {$/,/^}$/p' "${here}/setup/vstacklet.sh")"
check "the fresh path undoes the bootstrap after a failed clone and after a refused checkout" "2" "$(grep -c 'vstacklet::setup::undo "${vs_pre_taken}" "${vs_made\[@\]}"' <<<"${dlfn}")"
check "the update path keeps the old checkout and undoes nothing" "1" "$(grep -c 'clone_ok "${vs_new}/vstacklet" "${vstacklet_git_branch}" || { rm -rf "${vs_new}"; printf -- "%s\\n" "The current ${vstacklet_base_path} was kept." && exit 1; }' <<<"${dlfn}")"
check "the folders the bootstrap creates are noted before it creates them" "yes" "$(awk '/vs_made\+=\(\/root\/vstacklet\)/ {a = NR} /vstacklet::setup::pre_record \|\|/ {b = NR} /vs_made\+=\("\$\{vs_p\}"\)/ {c = NR} /mkdir -p \/backup/ {d = NR} END {print (a && b && c && d && a < b && c < d) ? "yes" : "no"}' <<<"${dlfn}")"

# the undo: the bootstrap's own copy of the system-package rule matches the rollback's
check "the bootstrap's system-package rule is the rollback's" "same" "$([[ $(sed -n '/^vstacklet::setup::system_pkg() {$/,/^}$/p' "${here}/setup/vstacklet.sh" | sed 1d) == "$(sed -n '/^vstacklet::rollback::system_pkg() {$/,/^}$/p' "${here}/setup/lib/rollback.sh" | sed 1d)" ]] && echo same || echo differs)"
# the undo itself: the three functions alone, their /root and /backup paths moved into the test folder, with stand-ins for dpkg-query, apt-mark and apt-get that keep their state in files
ut="${tmp}/undo"
for fn in system_pkg installed undo; do sed -n "/^vstacklet::setup::${fn}() {\$/,/^}\$/p" "${here}/setup/vstacklet.sh"; done | sed -e "s#/root/#${ut}/root/#g" -e "s#/backup#${ut}/backup#g" >"${tmp}/undo.sh"
# shellcheck source=/dev/null
source "${tmp}/undo.sh"
st="${tmp}/state"
dpkg-query() { if [[ $* == *'${db:Status-Status}'* ]]; then sed 's/^/installed /' "${st}/installed"; else sed 's/:.*//' "${st}/installed"; fi; }
apt-mark() {
	local a="$1"; shift
	case "${a}" in
	showmanual) cat "${st}/manual" ;;
	auto) printf '%s\n' "$@" | sort -u | comm -23 "${st}/manual" - >"${st}/m.new" && mv "${st}/m.new" "${st}/manual" ;;
	manual) printf '%s\n' "$@" | sort -u -m - "${st}/manual" | sort -u >"${st}/m.new" && mv "${st}/m.new" "${st}/manual" ;;
	esac
}
apt-get() {
	local sim=0 a
	local -a pk=()
	for a in "$@"; do case "${a}" in -s) sim=1 ;; -*|purge|DPkg::*|Dpkg::*) ;; *) pk+=("${a}") ;; esac; done
	if ((sim)); then printf 'Purg %s\n' "${pk[@]}"; cat "${st}/extra" 2>/dev/null; return "$(cat "${st}/sim_rc")"; fi
	printf '%s\n' "${pk[@]}" >>"${st}/purged"
	[[ $(cat "${st}/purge_rc") == 0 ]] || return 100
	printf '%s\n' "${pk[@]}" | sort -u | comm -23 "${st}/installed" - >"${st}/i.new" && mv "${st}/i.new" "${st}/installed"
	printf '%s\n' "${pk[@]%%:*}" | sort -u | comm -23 "${st}/manual" - >"${st}/m.new" && mv "${st}/m.new" "${st}/manual"
}
# a fresh server: apt base-files curl dpkg before (curl auto); the bootstrap added git, gnupg and sudo, marked curl and git manual and added the TERM line to .bashrc; BASHRC is before (keep a copy), missing (no file before) or edited (changed after the bootstrap)
make_undo() {
	local bashrc="${1:-before}"
	rm -rf "${ut}" "${st}" && mkdir -p "${ut}/root/vstacklet/pre-bootstrap" "${ut}/backup/files" "${ut}/backup/databases" "${st}"
	local q="${ut}/root/vstacklet/pre-bootstrap"
	printf 'apt\nbase-files\ncurl\ndpkg\n' >"${q}/packages"; printf 'apt\n' >"${q}/packages.manual"
	printf 'apt\nbase-files\ncurl\ndpkg\ngit\ngnupg\nsudo\n' >"${q}/packages.after"; printf 'apt\ncurl\ngit\n' >"${q}/packages.manual.after"
	cp "${q}/packages.after" "${st}/installed"; cp "${q}/packages.manual.after" "${st}/manual"
	printf '0\n' >"${st}/sim_rc"; printf '0\n' >"${st}/purge_rc"; : >"${st}/purged"
	if [[ ${bashrc} != missing ]]; then printf 'alias ll=ls\n' >"${q}/files_root_.bashrc"; fi
	{ cat "${q}/files_root_.bashrc" 2>/dev/null; printf 'export TERM=xterm\n'; } >"${q}/files_root_.bashrc.after"
	cp "${q}/files_root_.bashrc.after" "${ut}/root/.bashrc"
	if [[ ${bashrc} == edited ]]; then printf 'alias la=ls\n' >>"${ut}/root/.bashrc"; fi
}
made=("${ut}/root/vstacklet" "${ut}/backup" "${ut}/backup/files" "${ut}/backup/databases")
# the output with the test folder taken out of its paths, so the lines read as on a server
undo() { local o rc; o="$(vstacklet::setup::undo "$@" 2>&1)" && rc=0 || rc=$?; printf '%s\nrc=%s' "${o//${ut}/}" "${rc}"; }
make_undo
check "a fresh bootstrap stopped at the clone undoes itself and says what it did" "The bootstrap undid its own changes: it removed the 2 packages it had installed (git gnupg), put back the manual marks it changed (to auto curl), put back /root/.bashrc, and removed the folders it created and its record of this server. It left in place 1 boot, kernel, SSH or package-manager packages it had installed (remove them yourself if you do not want them): sudo. The package upgrades it ran first stay; nothing else was changed."$'\nrc=0' "$(undo 1 "${made[@]}")"
check "its packages are gone, sudo stays" $'apt\nbase-files\ncurl\ndpkg\nsudo' "$(cat "${st}/installed")"
check "the manual marks are as before" "apt" "$(cat "${st}/manual")"
check "/root/.bashrc is as before" "alias ll=ls" "$(cat "${ut}/root/.bashrc")"
check "the folders it created and its record are gone" "gone" "$([[ -e ${ut}/backup || -e ${ut}/root/vstacklet ]] && echo left || echo gone)"
make_undo missing
o="$(undo 1 "${made[@]}")"
check "a /root/.bashrc the bootstrap created is removed" "removed gone" "$([[ ${o} == *", removed the /root/.bashrc it created, "* ]] && echo removed || echo "${o}") $([[ -e ${ut}/root/.bashrc ]] && echo there || echo gone)"
make_undo edited
o="$(undo 1 "${made[@]}")"
check "a /root/.bashrc changed while it ran is kept and the line says so" "said kept" "$([[ ${o} == *"kept /root/.bashrc with its TERM line (export TERM=xterm), since the file changed while it ran"* ]] && echo said || echo "${o}") $(grep -qxF 'alias la=ls' "${ut}/root/.bashrc" && echo kept || echo lost)"
make_undo
: >"${ut}/backup/files/owner.tar"
o="$(undo 1 "${made[@]}")"
check "a /backup folder that holds a file stays, with the file" "kept" "$([[ -f ${ut}/backup/files/owner.tar ]] && echo kept || echo lost)"
make_undo
printf 'Remv curl [1]\n' >"${st}/extra"
check "when a simulated purge would take another package, nothing is removed and the line names what is left" "The bootstrap had already upgraded this server's packages, installed any of its tools that were missing and created /backup, and could not undo all of it (removing them would also remove packages it did not install: curl). It put back the manual marks it changed (to auto curl git), put back /root/.bashrc. Still installed from this run: git gnupg; remove them with: apt-get purge git gnupg. Its record of this server is in /root/vstacklet/pre-bootstrap. Nothing else was installed."$'\nrc=1' "$(undo 1 "${made[@]}")"
check "nothing was purged and the record stays" "0 kept" "$(grep -c . "${st}/purged") $([[ -d ${ut}/root/vstacklet/pre-bootstrap ]] && echo kept || echo gone)"
make_undo
printf '100\n' >"${st}/purge_rc"
o="$(undo 1 "${made[@]}")"
check "a purge that fails is reported with the packages left" "named rc=1" "$([[ ${o} == *"(apt-get purge reported a problem)"*"Still installed from this run: git gnupg; remove them with: apt-get purge git gnupg."* ]] && echo named || echo "${o}") ${o##*$'\n'}"
make_undo
printf '100\n' >"${st}/sim_rc"
o="$(undo 1 "${made[@]}")"
check "a purge apt cannot plan is not run" "planned-not 0" "$([[ ${o} == *"(apt could not plan their removal)"* ]] && echo planned-not || echo "${o}") $(grep -c . "${st}/purged")"
make_undo
check "on a server vStacklet already changed it undoes nothing and says what the bootstrap did" "The bootstrap had already installed any of its tools that were missing and created /backup; nothing else was installed."$'\nrc=0' "$(undo "" "${made[@]}")"
check "and the tools stay" "git" "$(grep -x git "${st}/installed")"
rm -f "${ut}/root/vstacklet/pre-bootstrap/packages.after"
check "with an incomplete record it undoes nothing and says so" "The bootstrap had already upgraded this server's packages, installed any of its tools that were missing and created /backup; its record of this server is incomplete, so it cannot undo them and left them in place. Nothing else was installed."$'\nrc=1' "$(undo 1 "${made[@]}")"
check "and nothing was purged" "0" "$(grep -c . "${st}/purged")"
unset -f dpkg-query apt-mark apt-get

printf '%s passed, %s failed\n' "${pass}" "${fail}"
[[ ${fail} -eq 0 ]]
