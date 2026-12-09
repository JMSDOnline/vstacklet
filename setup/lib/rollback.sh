#!/usr/bin/env bash
##################################################################################
# <START METADATA>
# @file_name: rollback.sh
# @version: 4.2.0
# @description: Takes the record of the server before the first change, and vstacklet --rollback undoes an install, or a bootstrap, from it.
#
# @project_name: vstacklet
#
# @path: setup/lib/rollback.sh
#
# @brief: Takes the record of the server before the first change, and vstacklet --rollback undoes an install, or a bootstrap, from it. Sourced by setup/vstacklet-server-stack.sh through its loader; defines functions only, nothing runs at load time.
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

vstacklet::rollback::paths() {
	printf '%s\n' /etc/vstacklet /etc/nginx /etc/nginx-pre-vstacklet /etc/systemd/system/nginx.service.d /etc/php /etc/mysql /var/lib/mysql /var/lib/mariadb /var/lib/mysql-files /var/lib/mysql-keyring /var/log/mysql /run/mysqld /var/backups/sendmail.mc.bak /var/backups/sendmail.cf.bak /var/backups/submit.mc.bak /var/backups/submit.cf.bak /etc/varnish /var/lib/varnish /var/log/varnish /etc/systemd/system/varnish.service.d /etc/systemd/system/varnish.service /etc/default/varnish /etc/redis /var/lib/redis /var/log/redis /etc/systemd/system/redis-server.service.d /etc/sysctl.d/60-vstacklet-redis.conf /etc/postgresql /etc/postgresql-common /var/lib/postgresql /var/log/postgresql /run/postgresql /root/.pgpass /etc/phpmyadmin /usr/share/phpmyadmin /opt/phpmyadmin /var/lib/phpmyadmin /usr/local/ioncube /etc/iptables /etc/fail2ban /var/lib/fail2ban /etc/vsftpd.conf /etc/vsftpd.chroot_list /etc/vsftpd /etc/systemd/system/vsftpd.service.d /etc/pam.d/vstacklet-ftp /var/log/vsftpd.log /root/vstacklet-ftp.pw /srv/ftp /run/vsftpd /etc/mail /var/spool/mqueue /var/spool/mqueue-client /var/lib/sendmail /etc/aliases /etc/mailname /var/log/mail.log /var/log/mail.err /var/log/mail.warn /etc/aliases.vstacklet /root/.my.cnf /root/.acme.sh /root/acme.sh /usr/local/bin/wp /var/www /usr/share/keyrings/nginx-archive-keyring.gpg /usr/share/keyrings/redis-archive-keyring.gpg
}

# @script-note: the AppArmor profiles of the database servers vStacklet installs, one per line as name|profile file|server; their packages' purge removes the file and the server but leaves the profile loaded in the kernel until a reboot (mariadbd on Ubuntu 26.04, /usr/sbin/mysqld from MySQL's packages on Ubuntu 24.04 and 26.04, read on the bench 2026-12-04)
vstacklet::rollback::aa_profiles() {
	printf '%s\n' "mariadbd|/etc/apparmor.d/mariadbd|/usr/sbin/mariadbd" "/usr/sbin/mysqld|/etc/apparmor.d/usr.sbin.mysqld|/usr/sbin/mysqld"
}

vstacklet::rollback::files() {
	printf '%s\n' /etc/hosts /etc/hostname /etc/ssh/sshd_config /root/.bashrc /root/.profile /etc/aliases
}

# @script-note: the apt sources the record keeps and the rollback restores; one list, so the record, the plan and the restore cannot drift
vstacklet::rollback::apt_dirs() {
	printf '%s\n' sources.list sources.list.d keyrings trusted.gpg.d preferences.d
}

# @script-note: installed packages with their versions, one "name version" per line (a separate file, so the name comparisons stay as they are)
vstacklet::rollback::versions() {
	dpkg-query -W -f='${db:Status-Status} ${binary:Package} ${Version}\n' | awk '$1 != "not-installed" && $1 != "config-files" {print $2, $3}' | LC_ALL=C sort -u
}

# @script-note: true when the current sources offer VERSION of NAME (the installed copy alone, /var/lib/dpkg/status, does not count)
vstacklet::rollback::offered() {
	LC_ALL=C apt-cache policy "$1" 2>/dev/null | awk -v v="$2" '/^ (\*\*\*|   ) [^ ]+ -?[0-9]+$/ {cur=($1=="***")?$2:$1; next} /^ +-?[0-9]+ / && cur == v && $2 != "/var/lib/dpkg/status" {f=1} END {exit !f}'
}

vstacklet::rollback::installed() {
	dpkg-query -W -f='${db:Status-Status} ${binary:Package}\n' | awk '$1 != "not-installed" && $1 != "config-files" {print $2}' | LC_ALL=C sort -u
}

# @script-note: packages dpkg marks reinstall-required (an operation cut off while unpacking): dpkg --configure -a cannot finish them and dpkg refuses to remove them, so they are reinstalled first
vstacklet::rollback::reinstreq() {
	dpkg-query -W -f='${Status}\t${binary:Package}\n' | awk -F'\t' '{split($1, s, " ")} s[2] == "reinstreq" {print $2}' | LC_ALL=C sort -u
}

# @script-note: before the install, dpkg must have nothing unfinished; prints why when it has (packages left reinstall-required by name, with the command that clears them, since dpkg --configure -a cannot finish them) and returns 0, or returns 1 when dpkg is clear
vstacklet::rollback::dpkg_unfinished() {
	local -a reinst=()
	[[ -n $(dpkg --audit 2>&1) ]] || return 1
	mapfile -t reinst < <(vstacklet::rollback::reinstreq)
	if ((${#reinst[@]})); then
		printf '%s\n' "an interrupted package operation left ${#reinst[@]} packages needing a reinstall: ${reinst[*]}. dpkg --configure -a cannot finish them; reinstall them with apt-get install --reinstall ${reinst[*]} (when apt no longer offers a package's version, install its .deb with dpkg -i FILE, or remove one you do not need with dpkg --purge --force-remove-reinstreq NAME), then run the installer again."
		return 0
	fi
	printf '%s\n' "apt or dpkg is busy, or a package is half-installed. Wait for it to finish (or run dpkg --configure -a), then run the installer again."
	return 0
}

vstacklet::rollback::units() {
	systemctl list-unit-files --state=enabled --no-legend | awk '{print $1}' | LC_ALL=C sort -u
}

vstacklet::rollback::identity() {
	printf 'machine-id=%s\nrelease=%s %s\narch=%s\n' "$(cat /etc/machine-id 2>/dev/null)" "${distro}" "${codename}" "${vstacklet_arch}"
}

# @script-note: the record setup/vstacklet.sh takes before and after the bootstrap installs its tools is whole when it is a real root-only folder from this machine, complete (every file a regular file, the lists not empty, dpkg, apt and base-files in the list from before, each file's SHA-256 as recorded)
vstacklet::rollback::pre_intact() {
	local -x LC_ALL=C
	local pre="$1" mid rec aft f h p
	[[ -d ${pre} && ! -L ${pre} && -f ${pre}/complete && ! -L ${pre}/complete ]] || return 1
	for f in packages packages.manual packages.after packages.manual.after; do
		[[ -f ${pre}/${f} && ! -L ${pre}/${f} && -s ${pre}/${f} ]] || return 1
	done
	[[ $(stat -c '%u %a' "${pre}") == "0 700" ]] || return 1
	mid="$(sed -n 's/^machine-id=//p' "${pre}/complete")"
	rec="$(sed -n 's/^recorded=//p' "${pre}/complete")"
	aft="$(sed -n 's/^after=//p' "${pre}/complete")"
	[[ -n ${mid} && ${mid} == "$(cat /etc/machine-id 2>/dev/null)" && ${rec} =~ ^[0-9]+$ && ${aft} =~ ^[0-9]+$ ]] || return 1
	((aft >= rec)) || return 1
	for f in packages packages.manual packages.after packages.manual.after files_root_.bashrc files_root_.bashrc.after; do
		h="$(sed -n "s/^sha256=\\([0-9a-f]\\{64\\}\\) ${f}\$/\\1/p" "${pre}/complete")"
		if [[ -e ${pre}/${f} ]]; then
			[[ -n ${h} && ! -L ${pre}/${f} && ${h} == "$(sha256sum <"${pre}/${f}" | cut -d' ' -f1)" ]] || return 1
		else
			[[ -z ${h} ]] || return 1
		fi
	done
	for p in dpkg apt base-files; do
		grep -qxE "${p}(:[a-z0-9]+)?" "${pre}/packages" || return 1
	done
}

# @script-note: the installer's record uses the bootstrap's record only when it is whole (pre_intact), at most 6 hours old, and nothing in the list from before has been removed since
vstacklet::rollback::pre_ok() {
	local -x LC_ALL=C
	local pre="$1" now_pkgs="$2" rec
	vstacklet::rollback::pre_intact "${pre}" || return 1
	rec="$(sed -n 's/^recorded=//p' "${pre}/complete")"
	(($(date +%s) - rec >= 0 && $(date +%s) - rec <= 21600)) || return 1
	[[ -z $(comm -23 <(sort -u "${pre}/packages") <(sort -u "${now_pkgs}")) ]] || return 1
}

# @script-note: the bootstrap's TERM line stays when /root/.bashrc was missing before the bootstrap or was edited after it; prints bashrc=kept for the record's source file, so the rollback says so
vstacklet::rollback::bashrc_kept() {
	if grep -qxF "export TERM=xterm" "${1}/files_root_.bashrc" 2>/dev/null && ! grep -qxF "export TERM=xterm" "${2}/files_root_.bashrc" 2>/dev/null; then printf 'bashrc=kept\n'; fi
	return 0
}

# @script-note: merges the bootstrap's record into the installer's record folder T: packages from before the bootstrap plus those added after it finished; manual marks from before, minus those removed since the bootstrap finished, plus those added since; versions for the recorded names only; the copy of BASHRC from before the bootstrap only when BASHRC still equals the copy taken after the bootstrap
vstacklet::rollback::pre_merge() {
	local -x LC_ALL=C
	local -
	set -o pipefail
	local t="$1" pre="$2" bashrc="$3"
	comm -23 <(sort -u "${t}/packages") <(sort -u "${pre}/packages.after") >"${t}/packages.later" || return 1
	sort -u "${pre}/packages" "${t}/packages.later" >"${t}/packages.new" || return 1
	# manual marks stay in apt-mark's own names and are never matched against a dpkg list (dpkg qualifies a Multi-Arch: same package with its architecture, apt-mark does not): the marks from before the bootstrap, minus any removed since it finished, plus any added since
	{ comm -23 <(sort -u "${pre}/packages.manual") <(comm -23 <(sort -u "${pre}/packages.manual.after") <(sort -u "${t}/packages.manual")); comm -23 <(sort -u "${t}/packages.manual") <(sort -u "${pre}/packages.manual.after"); } | sort -u >"${t}/packages.manual.new" || return 1
	[[ -s ${t}/packages.new && -s ${t}/packages.manual.new ]] || return 1
	mv "${t}/packages.new" "${t}/packages" && mv "${t}/packages.manual.new" "${t}/packages.manual" && rm -f "${t}/packages.later" || return 1
	if [[ -f ${t}/packages.versions ]]; then
		awk 'NR == FNR {k[$1] = 1; next} ($1 in k)' "${t}/packages" "${t}/packages.versions" >"${t}/packages.versions.new" && mv "${t}/packages.versions.new" "${t}/packages.versions" || return 1
	fi
	if [[ -f ${pre}/files_root_.bashrc && -f ${pre}/files_root_.bashrc.after ]] && cmp -s "${pre}/files_root_.bashrc.after" "${bashrc}"; then cp -a "${pre}/files_root_.bashrc" "${t}/files_root_.bashrc" || return 1; fi
}

################################################################################
# @name: vstacklet::rollback::baseline
# @description: Records the server's state before the installer's first change, so vstacklet --rollback can bring it back: every installed or half-installed package by its full name, the manual marks, the apt sources and keys, the enabled units, root's crontab, five system files, and which installer paths existed. Each install that passes the fresh-server gate records afresh; when the bootstrap recorded this server just before and just after adding its own tools (same machine, at most 6 hours earlier, intact, nothing removed since), the record takes the packages and manual marks from before the bootstrap plus anything installed between the bootstrap and the installer, and /root/.bashrc from before unless it was edited after, so a rollback removes the bootstrap's own additions and keeps the rest. The record is built in a temporary folder and ends with a manifest (machine id, release, architecture, a hash of every file) that the rollback checks before it changes anything. Stored in /root/vstacklet/baseline (mode 700).
# @return_code: 1 - the record could not be written; nothing was changed.
################################################################################
vstacklet::rollback::baseline() {
	local -x LC_ALL=C
	local - p
	set -o pipefail
	local root=/root/vstacklet b=/root/vstacklet/baseline t=/root/vstacklet/baseline.new why
	if why="$(vstacklet::rollback::dpkg_unfinished)"; then
		vstacklet::shell::text::error "${why}"
		return 1
	fi
	if [[ -L ${root} || -L ${b} ]]; then
		vstacklet::shell::text::error "${root} or ${b} is a symbolic link; remove it, then run the installer again."
		return 1
	fi
	{ mkdir -p "${root}" && chmod 700 "${root}" && rm -rf "${t}" && mkdir -p "${t}/apt" && chmod 700 "${t}"; } || return 1
	vstacklet::rollback::installed >"${t}/packages" || return 1
	vstacklet::rollback::versions >"${t}/packages.versions" || return 1
	for p in dpkg apt base-files; do
		grep -qxE "${p}(:[a-z0-9]+)?" "${t}/packages" || return 1
	done
	apt-mark showmanual | sort -u >"${t}/packages.manual" || return 1
	vstacklet::rollback::units >"${t}/units.enabled" || return 1
	[[ -s ${t}/packages.manual && -s ${t}/units.enabled ]] || return 1
	crontab -l -u root >"${t}/crontab.root" 2>/dev/null || rm -f "${t}/crontab.root"
	while IFS= read -r p; do
		if [[ -e /etc/apt/${p} ]]; then cp -a "/etc/apt/${p}" "${t}/apt/" || return 1; fi
	done < <(vstacklet::rollback::apt_dirs)
	while IFS= read -r p; do
		if [[ -f ${p} ]]; then cp -a "${p}" "${t}/files${p//\//_}" || return 1; fi
	done < <(vstacklet::rollback::files)
	# @script-note: a fresh install keeps the record the bootstrap took before adding its own tools, so a rollback removes them too; versions stay the current ones for the recorded names, so nothing is downgraded
	# @script-note: the packages become those from before the bootstrap plus anything installed between the bootstrap and the installer (by the owner or a provider agent), so of what came before the installer only the bootstrap's own additions are removed; the manual marks follow the same split, and /root/.bashrc goes back to its copy from before only when nobody edited it after the bootstrap
	local pre=/root/vstacklet/pre-bootstrap
	if vstacklet::rollback::pre_ok "${pre}" "${t}/packages"; then
		vstacklet::rollback::pre_merge "${t}" "${pre}" /root/.bashrc || return 1
		{
			printf 'packages, manual marks and /root/.bashrc as they were before the bootstrap added its tools, plus anything installed between the bootstrap and the installer\n'
			printf 'pre_recorded=%s\n' "$(sed -n 's/^recorded=//p' "${pre}/complete")"
			vstacklet::rollback::bashrc_kept "${t}" "${pre}"
		} >"${t}/source" || return 1
	elif [[ -d ${pre} ]]; then
		vstacklet::shell::text::warning "The bootstrap's record of this server is older than 6 hours or no longer matches, so a rollback will keep the tools the bootstrap installed."
	fi
	vstacklet::rollback::paths >"${t}/paths.checked" || return 1
	while IFS= read -r p; do
		if [[ -e ${p} || -L ${p} ]]; then printf '%s\n' "${p}"; fi
	done <"${t}/paths.checked" >"${t}/paths.present"
	{
		vstacklet::rollback::identity
		printf 'recorded=%s\n' "$(date '+%F %H:%M %Z')"
		(cd "${t}" && find . -type f ! -name 'complete*' -print0 | sort -z | xargs -0 -r sha256sum)
	} >"${t}/complete.tmp" || return 1
	{ sync && mv "${t}/complete.tmp" "${t}/complete" && rm -rf "${b}" && mv "${t}" "${b}" && sync; } || return 1
	rm -rf /root/vstacklet/pre-bootstrap
}

################################################################################
# @name: vstacklet::rollback::check
# @description: Succeeds only when /root/vstacklet/baseline is a complete record of this server: real folders owned by root with mode 700, the same machine id, release and architecture, every file listed in the manifest and every hash matching.
################################################################################
vstacklet::rollback::check() {
	local -x LC_ALL=C
	local root=/root/vstacklet b=/root/vstacklet/baseline f
	[[ -d ${root} && ! -L ${root} && -d ${b} && ! -L ${b} && -f ${b}/complete && ! -L ${b}/complete ]] || return 1
	[[ $(stat -c '%u %a' "${root}") == "0 700" && $(stat -c '%u %a' "${b}") == "0 700" ]] || return 1
	[[ $(head -n 3 "${b}/complete") == "$(vstacklet::rollback::identity)" ]] || return 1
	for f in packages packages.versions packages.manual units.enabled paths.checked paths.present; do
		grep -qE "^[0-9a-f]{64}  \./${f}\$" "${b}/complete" || return 1
	done
	[[ $(cd "${b}" && find . -type f ! -name complete | wc -l) -eq $(grep -cE '^[0-9a-f]{64}  \./' "${b}/complete") ]] || return 1
	(cd "${b}" && grep -E '^[0-9a-f]{64}  \./' complete | sha256sum --quiet --strict -c - >/dev/null 2>&1) || return 1
}

# @script-note: boot, kernel, SSH and package-manager packages added since the record are left in place
vstacklet::rollback::system_pkg() {
	[[ ${1%%:*} =~ ^(linux-(image|modules|headers)|linux-.*-signed|grub|shim|initramfs-tools|firmware-|openssh-|systemd|cloud-init|qemu-guest-agent|sudo$|apt$|dpkg$) ]]
}
# @script-note: candidates (the arguments after KEEP) that a package listed in the file KEEP (or a candidate kept for one) depends on, to a fixed point: an OS upgrade's new dependency, or a package installed later, must keep what it needs
vstacklet::rollback::needed() {
	local -x LC_ALL=C
	local round pairs keep_set
	local -a cand=("${@:2}") need=() more=()
	cand=("${cand[@]%%:*}")
	keep_set="$(sed 's/:.*//' "$1" | sort -u)"
	for round in 1 2 3 4 5 6 7 8; do
		((${#cand[@]})) || break
		# @script-note: "candidate depender" pairs, then the candidates whose depender is recorded (or already kept)
		pairs="$(apt-cache rdepends --installed --no-recommends --no-suggests --no-conflicts --no-breaks --no-replaces --no-enhances "${cand[@]}" 2>/dev/null | awk '/^[^ ]/ {if ($0 != "Reverse Depends:") pkg = $1; next} /^ / {d = $1; sub(/^[|]/, "", d); sub(/:.*/, "", d); print pkg, d}' | sort -u)"
		mapfile -t more < <(awk 'NR == FNR {keep[$1] = 1; next} ($2 in keep) {print $1}' <(printf '%s\n' "${keep_set}") <(printf '%s\n' "${pairs}") | sort -u)
		((${#more[@]})) || break
		need+=("${more[@]}")
		keep_set="$(printf '%s\n' "${keep_set}" "${more[@]}" | sort -u)"
		mapfile -t cand < <(printf '%s\n' "${cand[@]}" | sort -u | comm -23 - <(printf '%s\n' "${need[@]}" | sort -u))
	done
	((${#need[@]})) && printf '%s\n' "${need[@]}" | sort -u
	return 0
}

################################################################################
# @name: vstacklet::rollback::plan
# @description: Works out what a rollback would change and stops before any change when it would remove something that was there before: the packages added since the record (boot, kernel, SSH and package-manager packages are left in place and listed), a simulated purge that must not take any recorded package with it, the units to disable and to enable again, the installer paths to delete (named in plain words when they hold sites or databases), and the files and apt sources that differ. With "quiet" it only refreshes the lists.
################################################################################
vstacklet::rollback::plan() {
	local -x LC_ALL=C
	local - p u out size aa_n aa_f aa_b
	set -o pipefail
	local b=/root/vstacklet/baseline
	local -a added=() lost=()
	declare -ga rb_purge=() rb_kept=() rb_needed=() rb_gone_ok=() rb_units_off=() rb_units_on=() rb_paths=() rb_files=() rb_apt=() rb_versions=()
	# @script-note: what -pma added outside the recorded paths, from vStacklet's state file: the system user it created (removed only while its uid is the one recorded; the gate refuses -pma where the user already existed) and its PHP-FPM pool file (removed on its own, since /etc/php stays when PHP was on the server before the record)
	declare -g rb_pma_user="" rb_pma_uid="" rb_pma_pool=""
	if [[ -f /etc/vstacklet/phpmyadmin && ! -L /etc/vstacklet/phpmyadmin ]]; then
		p="$(sed -n 's/^uid=//p' /etc/vstacklet/phpmyadmin | head -n 1)"
		if grep -qx 'user=created' /etc/vstacklet/phpmyadmin && [[ ${p} =~ ^[0-9]+$ && $(getent passwd phpmyadmin | cut -d: -f3) == "${p}" ]]; then rb_pma_user="phpmyadmin" rb_pma_uid="${p}"; fi
		# @script-note: an install stopped between useradd and the uid line: the user counts as -pma's only when its entry is exactly what -pma's useradd writes (a system uid, home /nonexistent, shell /usr/sbin/nologin)
		if [[ -z ${p} ]] && grep -qx 'user=created' /etc/vstacklet/phpmyadmin && [[ $(getent passwd phpmyadmin | cut -d: -f6,7) == "/nonexistent:/usr/sbin/nologin" ]]; then
			p="$(getent passwd phpmyadmin | cut -d: -f3)"
			[[ ${p} =~ ^[0-9]+$ ]] && ((p < 1000)) && rb_pma_user="phpmyadmin" rb_pma_uid="${p}"
		fi
		p="$(sed -n 's/^pool=//p' /etc/vstacklet/phpmyadmin | head -n 1)"
		[[ ${p} =~ ^/etc/php/[0-9]+\.[0-9]+/fpm/pool\.d/phpmyadmin\.conf$ && -f ${p} ]] && rb_pma_pool="${p}"
	fi
	# @script-note: -ioncube's ini file and its two conf.d links, from vStacklet's state file: removed on their own, since /etc/php stays when PHP was on the server before the record (/usr/local/ioncube is a recorded path); only paths of the form -ioncube writes, and a link only while it points at that ini file
	declare -g rb_ic_php=""
	if [[ -f /etc/vstacklet/ioncube && ! -L /etc/vstacklet/ioncube ]]; then
		p="$(sed -n 's/^php=//p' /etc/vstacklet/ioncube | head -n 1)"
		[[ ${p} =~ ^8\.[0-9]+$ ]] && rb_ic_php="${p}"
	fi
	# @script-note: -ftp: the vsftpd package adds the system user ftp (home /srv/ftp), and on Debian 13 its removal keeps it; the user counts as the package's only when -ftp's state file says it was absent before and its entry is still the package's (a system uid, home /srv/ftp)
	declare -g rb_ftp_uid="" rb_ftp_group=""
	if [[ -f /etc/vstacklet/ftp/state && ! -L /etc/vstacklet/ftp/state ]] && grep -qx 'ftp_system_user=absent' /etc/vstacklet/ftp/state; then
		p="$(getent passwd ftp | cut -d: -f3,6)"
		[[ ${p%%:*} =~ ^[0-9]+$ && ${p#*:} == /srv/ftp ]] && ((${p%%:*} < 1000)) && rb_ftp_uid="${p%%:*}"
		grep -qx 'ftp_system_group=absent' /etc/vstacklet/ftp/state && rb_ftp_group="1"
	fi
	# @script-note: -sendmail: the sendmail package adds the system users smmta and smmsp, and its purge removes them on the tested releases; they count as the package's only when -sendmail's state file says they were absent before (the gate refuses them) and each is still a system account with sendmail's home
	declare -ga rb_sm_users=()
	if [[ -f /etc/vstacklet/sendmail/state && ! -L /etc/vstacklet/sendmail/state ]]; then
		for p in smmta smmsp; do
			grep -qx "${p}=absent" /etc/vstacklet/sendmail/state || continue
			u="$(getent passwd "${p}" | cut -d: -f3,6)"
			[[ ${u%%:*} =~ ^[0-9]+$ && ${u#*:} == /var/lib/sendmail ]] && ((${u%%:*} < 1000)) && rb_sm_users+=("${p}:${u%%:*}")
		done
	fi
	# @script-note: -redis: the Redis package adds the system user and group redis, and its purge deletes the user but keeps the group; each counts as the package's only when -redis's state file says it was absent before (the gate refuses them) and the user is still a system account with Redis's home. The kernel's vm.overcommit_memory goes back to the value the state file recorded.
	# @script-note: -varnish: the Varnish package adds the system users varnish, vcache and varnishlog and the group varnish, and its purge keeps them; each counts as the package's only when -varnish's state file says they were absent before (the gate refuses them) and the user is still a system account with no home (/nonexistent)
	declare -ga rb_vn_users=()
	declare -g rb_vn_group=""
	if [[ -f /etc/vstacklet/varnish/state && ! -L /etc/vstacklet/varnish/state ]]; then
		if grep -qx 'users=absent' /etc/vstacklet/varnish/state; then
			for p in varnish vcache varnishlog; do
				u="$(getent passwd "${p}" | cut -d: -f3,6)"
				[[ ${u%%:*} =~ ^[0-9]+$ && ${u#*:} == /nonexistent ]] && ((${u%%:*} < 1000)) && rb_vn_users+=("${p}:${u%%:*}")
			done
		fi
		grep -qx 'group=absent' /etc/vstacklet/varnish/state && rb_vn_group="1"
	fi
	declare -g rb_redis_uid="" rb_redis_group="" rb_redis_oc=""
	if [[ -f /etc/vstacklet/redis/state && ! -L /etc/vstacklet/redis/state ]]; then
		if grep -qx 'redis_user=absent' /etc/vstacklet/redis/state; then
			u="$(getent passwd redis | cut -d: -f3,6)"
			[[ ${u%%:*} =~ ^[0-9]+$ && ${u#*:} == /var/lib/redis ]] && ((${u%%:*} < 1000)) && rb_redis_uid="${u%%:*}"
		fi
		grep -qx 'redis_group=absent' /etc/vstacklet/redis/state && rb_redis_group="1"
		p="$(sed -n 's/^overcommit=//p' /etc/vstacklet/redis/state | head -n 1)"
		# @script-note: also when the sysctl file is gone (a rollback stopped after deleting it, or the owner deleted it) while the running value still differs
		[[ ${p} =~ ^[0-2]$ ]] && { [[ -e /etc/sysctl.d/60-vstacklet-redis.conf || $(sysctl -n vm.overcommit_memory 2>/dev/null) != "${p}" ]]; } && rb_redis_oc="${p}"
	fi
	# @script-note: -mariadb and -mysql: their packages add the system user and group mysql, and their removal keeps both; each counts as the package's only when the database state file says it was absent before and the user is still a system account with the home the packages give it (/nonexistent, or /var/lib/mysql where a mysql group was already there)
	declare -g rb_db_uid="" rb_db_group="" rb_db_keepgid=""
	if [[ -f /etc/vstacklet/database/state && ! -L /etc/vstacklet/database/state ]]; then
		if grep -qx 'mysql_user=absent' /etc/vstacklet/database/state; then
			u="$(getent passwd mysql | cut -d: -f3,6)"
			[[ ${u%%:*} =~ ^[0-9]+$ && (${u#*:} == /nonexistent || ${u#*:} == /var/lib/mysql) ]] && ((${u%%:*} < 1000)) && rb_db_uid="${u%%:*}"
		fi
		grep -qx 'mysql_group=absent' /etc/vstacklet/database/state && rb_db_group="1"
		# @script-note: the gid of an owner's mysql group from before, to put it back if userdel takes it with the user
		if grep -qx 'mysql_group=present' /etc/vstacklet/database/state; then p="$(getent group mysql | cut -d: -f3)"; [[ ${p} =~ ^[0-9]+$ ]] && rb_db_keepgid="${p}"; fi
	fi
	# @script-note: -postgre: the PostgreSQL packages add the system user and group postgres, and their purge keeps both; each counts as the package's only when -postgre's state file says it was absent before (the gate refuses them) and the user is still a system account with PostgreSQL's home
	declare -g rb_pg_uid="" rb_pg_group=""
	if [[ -f /etc/vstacklet/postgresql/state && ! -L /etc/vstacklet/postgresql/state ]]; then
		if grep -qx 'postgres_user=absent' /etc/vstacklet/postgresql/state; then
			u="$(getent passwd postgres | cut -d: -f3,6)"
			[[ ${u%%:*} =~ ^[0-9]+$ && ${u#*:} == /var/lib/postgresql ]] && ((${u%%:*} < 1000)) && rb_pg_uid="${u%%:*}"
		fi
		grep -qx 'postgres_group=absent' /etc/vstacklet/postgresql/state && rb_pg_group="1"
	fi
	local -a cand=() need=()
	mapfile -t added < <(comm -13 <(sort -u "${b}/packages") <(vstacklet::rollback::installed))
	for p in "${added[@]}"; do
		if vstacklet::rollback::system_pkg "${p}"; then rb_kept+=("${p}"); else cand+=("${p}"); fi
	done
	((${#cand[@]})) && mapfile -t need < <(vstacklet::rollback::needed "${b}/packages" "${cand[@]}")
	for p in "${cand[@]}"; do
		if printf '%s\n' "${need[@]}" | grep -qxF -- "${p%%:*}"; then rb_needed+=("${p}"); else rb_purge+=("${p}"); fi
	done
	# @script-note: recorded versioned kernel packages the system removed itself (unattended-upgrades drops old kernels) are accepted as gone, not reinstalled; any other missing package still counts
	while IFS= read -r p; do
		[[ ${p%%:*} =~ ^linux-(image|modules|modules-extra|headers)-[0-9] ]] && rb_gone_ok+=("${p}")
	done < <(comm -23 <(sort -u "${b}/packages") <(vstacklet::rollback::installed))
	if ((${#rb_purge[@]})); then
		if ! out="$(apt-get -s purge "${rb_purge[@]}" 2>&1)"; then
			vstacklet::shell::text::error "apt could not plan the removal of the added packages; nothing was changed."
			printf '%s\n' "${out}" | tail -n 5
			return 1
		fi
		mapfile -t lost < <(printf '%s\n' "${out}" | awk '$1 == "Purg" || $1 == "Remv" {print $2}' | sed 's/:.*//' | sort -u | comm -12 - <(sed 's/:.*//' "${b}/packages" | sort -u))
		if ((${#lost[@]})); then
			vstacklet::shell::text::error "removing the added packages would also remove packages that were here before: ${lost[*]}. Nothing was changed. Rebuild the server from a fresh image."
			return 1
		fi
	fi
	mapfile -t rb_units_off < <(comm -13 <(sort -u "${b}/units.enabled") <(vstacklet::rollback::units))
	mapfile -t rb_units_on < <(comm -23 <(sort -u "${b}/units.enabled") <(vstacklet::rollback::units))
	while IFS= read -r p; do
		[[ -n ${p} && ${p} == /* ]] || continue
		grep -qxF -- "${p}" "${b}/paths.checked" || continue
		grep -qxF -- "${p}" "${b}/paths.present" && continue
		if [[ -e ${p} || -L ${p} ]]; then rb_paths+=("${p}"); fi
	done < <(vstacklet::rollback::paths)
	while IFS= read -r p; do
		if [[ -f ${b}/files${p//\//_} ]] && ! cmp -s "${b}/files${p//\//_}" "${p}"; then rb_files+=("${p}"); fi
	done < <(vstacklet::rollback::files)
	while IFS= read -r p; do
		if [[ -e ${b}/apt/${p} || -e /etc/apt/${p} ]] && ! diff -rq "${b}/apt/${p}" "/etc/apt/${p}" >/dev/null 2>&1; then rb_apt+=("/etc/apt/${p}"); fi
	done < <(vstacklet::rollback::apt_dirs)
	# @script-note: recorded packages whose installed version changed since the record (by the install, or by the system's own updates)
	mapfile -t rb_versions < <(LC_ALL=C join <(sort "${b}/packages.versions") <(vstacklet::rollback::versions) | awk '$2 != $3 {print $1 " " $2 " " $3}')
	[[ ${1-} == "quiet" ]] && return 0
	vstacklet::shell::misc::nl
	if [[ -f ${b}/source ]]; then
		local pre_at
		pre_at="$(sed -n 's/^pre_recorded=//p' "${b}/source")"
		[[ ${pre_at} =~ ^[0-9]+$ ]] && pre_at="$(date -d "@${pre_at}" '+%F %H:%M %Z')" || pre_at="$(sed -n 's/^recorded=//p' "${b}/complete")"
		vstacklet::shell::text::white "vStacklet will bring this server back to the state before the bootstrap added its tools (${pre_at}); the tools the bootstrap installed are removed too (sudo stays); anything installed between the bootstrap and the installer is kept. It will:"
	else
		vstacklet::shell::text::white "vStacklet will bring this server back to the state it recorded on $(sed -n 's/^recorded=//p' "${b}/complete") (the bootstrap's own tools stay). It will:"
	fi
	local -a reinst=()
	mapfile -t reinst < <(vstacklet::rollback::reinstreq)
	((${#reinst[@]})) && vstacklet::shell::text::white " - first reinstall, from the current sources, ${#reinst[@]} packages an interrupted package operation left needing a reinstall (dpkg --configure -a cannot finish them): ${reinst[*]}; any of them added since then is removed with the rest below"
	vstacklet::shell::text::white " - remove ${#rb_purge[@]} packages added since then: ${rb_purge[*]:-none}"
	((${#rb_kept[@]})) && vstacklet::shell::text::white " - leave in place ${#rb_kept[@]} boot, kernel, SSH or package-manager packages added since then (remove them yourself if you do not want them): ${rb_kept[*]}"
	((${#rb_needed[@]})) && vstacklet::shell::text::white " - leave in place ${#rb_needed[@]} packages added since then that packages from before now need (an OS update brought them in): ${rb_needed[*]}"
	((${#rb_gone_ok[@]})) && vstacklet::shell::text::white " - accept as gone ${#rb_gone_ok[@]} old kernel packages the system removed itself since then: ${rb_gone_ok[*]}"
	vstacklet::shell::text::white " - disable ${#rb_units_off[@]} services added since then: ${rb_units_off[*]:-none}; enable again: ${rb_units_on[*]:-none}"
	vstacklet::shell::text::white " - restore the package sources that differ: ${rb_apt[*]:-none}; restore these files: ${rb_files[*]:-none}"
	if [[ -f ${b}/source ]] && grep -qx 'bashrc=kept' "${b}/source"; then vstacklet::shell::text::white " - keep /root/.bashrc as it is, with the bootstrap's TERM line (export TERM=xterm): the file was missing before the bootstrap or was edited after it"; fi
	if ((${#rb_versions[@]})); then
		vstacklet::shell::text::white " - check ${#rb_versions[@]} packages whose version changed since the record: a version the restored sources still offer is kept (updated by the system since the record); any other moves to the restored release's version (up or back), or to the recorded version when the release offers none (simulated first):"
		for p in "${rb_versions[@]}"; do vstacklet::shell::text::white "   ${p% *} -> now ${p##* }"; done
	fi
	# @script-note: the backup schedule is vStacklet's own and goes; the backups and their key stay, since the rollback deletes the sites and databases they may be the only copy of
	[[ -e /etc/systemd/system/vstacklet-backup.timer || -e /etc/systemd/system/vstacklet-backup.service ]] && vstacklet::shell::text::white " - remove the backup schedule (vstacklet-backup.timer)"
	[[ -e /etc/systemd/system/vsbackup-request.path || -e /etc/systemd/system/vsbackup-request.service || -e /usr/local/sbin/vsbackup || -e /usr/local/lib/vsbackup || -e /var/lib/vsbackup ]] && vstacklet::shell::text::white " - remove vsbackup (/usr/local/sbin/vsbackup and its library /usr/local/lib/vsbackup), its status and run-now folder (/var/lib/vsbackup) and its request units (vsbackup-request.path and .service); the signing key (age mode and the heartbeat) and the heartbeat's URL go with /etc/vstacklet"
	# @script-note: the age-mode trust anchor goes with /etc/vstacklet: its public half, fingerprint and the server id are shown first, to be kept, since a restore on a new server trusts that key and the server id names this server's folders at the remotes, which no later run rotates
	if [[ -f /etc/vstacklet/backup-sign.key ]]; then
		local spub ssid
		spub="$(openssl pkey -in /etc/vstacklet/backup-sign.key -pubout -outform DER 2>/dev/null | base64 -w 0)"
		ssid="$(sed -n 's/^server_id=\([a-z]\{12\}\)$/\1/p' /etc/vstacklet/backup.conf 2>/dev/null)"
		vstacklet::shell::text::warning "keep these before the rollback removes them: the backup signing key's public half ${spub:-unreadable} $([[ -n ${spub} ]] && printf '(SHA256:%s)' "$(printf '%s' "${spub}" | base64 -d 2>/dev/null | sha256sum | cut -c1-64)"), which a restore on a new server trusts (--trust-key), and this server's backup id ${ssid:-none}, the folder vsbackup/${ssid:-?} (and <remote>/${ssid:-?} at a --backup-remote) that holds its sets at each remote and that no later run rotates"
	fi
	local sets
	sets="$(find /backup/vstacklet -mindepth 1 -maxdepth 1 -type d -regextype posix-extended -regex '.*/((nightly|manual|door|prerestore|final)-)?[0-9]{8}T[0-9]{6}Z' 2>/dev/null | wc -l)"
	if ((sets)); then vstacklet::shell::text::white " - keep the ${sets} backups in /backup/vstacklet ($(du -sh /backup/vstacklet 2>/dev/null | cut -f1)), each file encrypted (gpg with the key /root/vstacklet/backup.key, or age to the keys given, whose identities are off this server), and the gpg key: they may be the only copy of the sites and databases below; remove them yourself when you no longer need them"; fi
	if compgen -G '/root/vstacklet/restore-*' >/dev/null; then vstacklet::shell::text::white " - keep the configuration copies a restore unpacked in /root/vstacklet/restore-*; remove them yourself when you no longer need them"; fi
	vstacklet::rollback::dns_note
	[[ -n ${rb_pma_pool} ]] && vstacklet::shell::text::white " - remove phpMyAdmin's PHP pool ${rb_pma_pool}"
	[[ -n ${rb_pma_user} ]] && vstacklet::shell::text::white " - remove the system user ${rb_pma_user} (and its group) that -pma created for phpMyAdmin's PHP pool"
	[[ -n ${rb_ic_php} ]] && vstacklet::shell::text::white " - remove the ionCube Loader's /etc/php/${rb_ic_php}/mods-available/ioncube.ini and its 00-ioncube.ini links for PHP-FPM and the CLI (a link or ini file you replaced is named and left)"
	[[ -n ${rb_ftp_uid} ]] && vstacklet::shell::text::white " - remove the system user ftp (and its group), which the vsftpd package added for -ftp, if removing the package leaves it"
	((${#rb_vn_users[@]})) && vstacklet::shell::text::white " - remove the system users varnish, vcache and varnishlog and the group varnish, which the Varnish package added for -varnish and its removal keeps"
	[[ -n ${rb_redis_uid}${rb_redis_group} ]] && vstacklet::shell::text::white " - remove the system user and group redis, which the Redis package added for -redis, if removing the package leaves them"
	if [[ -n ${rb_db_keepgid} ]]; then
		[[ -n ${rb_db_uid} ]] && vstacklet::shell::text::white " - remove the system user mysql, which the MariaDB or MySQL packages added and their removal keeps; the mysql group that was here before stays"
	elif [[ -n ${rb_db_uid}${rb_db_group} ]]; then
		vstacklet::shell::text::white " - remove the system user and group mysql, which the MariaDB or MySQL packages added and their removal keeps"
	fi
	[[ -n ${rb_pg_uid}${rb_pg_group} ]] && vstacklet::shell::text::white " - remove the system user and group postgres, which the PostgreSQL packages added for -postgre, if removing the packages leaves them"
	[[ -n ${rb_redis_oc} ]] && vstacklet::shell::text::white " - put the kernel's vm.overcommit_memory back to ${rb_redis_oc}, its value before -redis (it is $(sysctl -n vm.overcommit_memory 2>/dev/null) now)"
	((${#rb_sm_users[@]})) && vstacklet::shell::text::white " - remove the system users smmta and smmsp (and their groups), which the sendmail package added for -sendmail, if removing the package leaves them"
	p=""
	while IFS='|' read -r aa_n aa_f aa_b; do
		awk -v n="${aa_n}" '$1 == n {f = 1} END {exit !f}' /sys/kernel/security/apparmor/profiles 2>/dev/null || continue
		[[ (! -e ${aa_f} && ! -e ${aa_b}) || " ${rb_purge[*]} " == *" mariadb-server"* || " ${rb_purge[*]} " == *" mysql-"* ]] && p+="${p:+ }${aa_n}"
	done < <(vstacklet::rollback::aa_profiles)
	[[ -n ${p} ]] && vstacklet::shell::text::white " - remove from the kernel each AppArmor profile of a database server (${p}) left loaded with neither its file nor its server once the packages are removed (a reboot would do the same)"
	for p in "${rb_paths[@]}"; do
		size="$(du -sh -- "${p}" 2>/dev/null | cut -f1)"
		case "${p}" in
		/var/lib/mysql | /var/lib/mariadb | /var/lib/postgresql) vstacklet::shell::text::warning " - delete ${p} (${size:-?}): every database on this server" ;;
		/var/www) vstacklet::shell::text::warning " - delete ${p} (${size:-?}): every site and file under it" ;;
		/root/.acme.sh) vstacklet::shell::text::white " - delete ${p} (${size:-?}): acme.sh, its Let's Encrypt account and any Cloudflare token saved for renewals; its renewal line goes with root's crontab, and the certificate in /etc/nginx/ssl with Nginx (it stays valid until it expires)" ;;
		/var/log/vsftpd.log | /var/log/mail.log | /var/log/mail.err | /var/log/mail.warn) vstacklet::shell::text::white " - delete ${p} (${size:-?}) and its rotated copies" ;;
		*) vstacklet::shell::text::white " - delete ${p} (${size:-?})" ;;
		esac
	done
	return 0
}

################################################################################
# @name: vstacklet::rollback::restore
# @description: Applies the plan: finishes any interrupted dpkg run (reinstalling first any package dpkg left reinstall-required), swaps the recorded apt sources back in, disables the services added since the record and removes the backup schedule (the backups and their key stay), removes the installer's firewall rules and any fail2ban chains left behind (while iptables is still installed), removes exactly the planned packages, reinstalls recorded packages that went missing, applies only the differences in the manual marks, deletes the planned installer paths, removes from the kernel a database server's AppArmor profile left loaded with neither its file nor its server, restores the files, root's crontab and the SSH listener, then compares packages, units, paths and sources with the record. Succeeds only when nothing differs.
################################################################################
vstacklet::rollback::restore() {
	local -x LC_ALL=C DEBIAN_FRONTEND=noninteractive
	local - p u lg rc=0 left gone port purge_ok=1 out aa_name aa_file aa_bin
	set -o pipefail
	local b=/root/vstacklet/baseline s=/etc/apt/.vstacklet-restore
	local -a apt_opts=(-y -o DPkg::Lock::Timeout=300 -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold) missing=()
	vstacklet::rollback::check || { vstacklet::shell::text::error "the install record changed after it was checked; nothing was changed." && return 1; }
	# @script-note: -pma's user and pool, taken once from the plan: the state file goes with /etc/vstacklet below, and later plans are recomputed
	local ic_php="${rb_ic_php-}" ic_ini="" ic_link=""
	local pma_user="${rb_pma_user-}" pma_uid="${rb_pma_uid-}" pma_pool="${rb_pma_pool-}" ftp_uid="${rb_ftp_uid-}" ftp_group="${rb_ftp_group-}"
	local -a sm_users=("${rb_sm_users[@]}")
	local redis_uid="${rb_redis_uid-}" redis_group="${rb_redis_group-}" redis_oc="${rb_redis_oc-}" pg_uid="${rb_pg_uid-}" pg_group="${rb_pg_group-}" db_uid="${rb_db_uid-}" db_group="${rb_db_group-}" db_keepgid="${rb_db_keepgid-}"
	local -a vn_users=("${rb_vn_users[@]}")
	local vn_group="${rb_vn_group-}"
	vstacklet::shell::text::white "finishing any interrupted package operation ..."
	local dpkg_err re_out dpkg_rc=0 lock_msg="another package operation is running (apt or dpkg holds its lock); wait for it to finish, then run vstacklet --rollback again. Nothing was changed."
	local -a reinst=() reinst_added=()
	dpkg_err="$(dpkg --configure -a 2>&1 >/dev/null)" || dpkg_rc=1
	if ((dpkg_rc)) && [[ ${dpkg_err} == *lock* ]]; then
		vstacklet::shell::text::error "${lock_msg}"
		return 1
	fi
	# @script-note: a package left reinstall-required is reinstalled from the current sources (before they are swapped back), then dpkg finishes the rest; when apt cannot fetch it, the rollback stops and names the commands that clear it
	mapfile -t reinst < <(vstacklet::rollback::reinstreq)
	if ((${#reinst[@]})); then
		vstacklet::shell::text::white "reinstalling ${#reinst[@]} packages an interrupted package operation left needing a reinstall: ${reinst[*]} ..."
		if ! re_out="$(apt-get "${apt_opts[@]}" --no-install-recommends install --reinstall "${reinst[@]}" 2>&1)"; then
			if [[ ${re_out} == *"Could not get lock"* || ${re_out} == *"Unable to acquire"* ]]; then
				vstacklet::shell::text::error "${lock_msg}"
				return 1
			fi
			mapfile -t reinst_added < <(printf '%s\n' "${reinst[@]}" | comm -23 - <(sort -u "${b}/packages"))
			vstacklet::shell::text::error "apt could not reinstall ${reinst[*]}, which an interrupted package operation left needing a reinstall (the current sources may no longer offer that version). Reinstall each from its .deb (dpkg -i FILE), or remove one added since the record with dpkg --purge --force-remove-reinstreq NAME (added since the record: ${reinst_added[*]:-none}), then run vstacklet --rollback again. The rollback stopped before changing anything else."
			printf '%s\n' "${re_out}" | grep -E '^(E:|W:)' | head -n 5 | while IFS= read -r p; do vstacklet::shell::text::white "   ${p}"; done
			return 1
		fi
		dpkg_rc=0
		dpkg_err="$(dpkg --configure -a 2>&1 >/dev/null)" || dpkg_rc=1
	fi
	if ((dpkg_rc)) || [[ -n $(dpkg --audit 2>&1) ]]; then
		if [[ ${dpkg_err} == *lock* ]]; then
			vstacklet::shell::text::error "${lock_msg}"
		else
			vstacklet::shell::text::error "dpkg could not finish an interrupted package operation; the rollback stopped before changing anything else. dpkg --audit says:"
			dpkg --audit 2>&1 | head -n 5 | while IFS= read -r p; do vstacklet::shell::text::white "   ${p}"; done
		fi
		return 1
	fi
	vstacklet::rollback::plan quiet || return 1
	vstacklet::shell::text::white "restoring the package sources ..."
	local cur="${s}.current"
	rm -rf "${s}" "${cur}" && mkdir -p "${s}" "${cur}" || return 1
	while IFS= read -r p; do
		if { [[ -e ${b}/apt/${p} ]] && ! cp -a "${b}/apt/${p}" "${s}/"; } || { [[ -e /etc/apt/${p} ]] && ! cp -a "/etc/apt/${p}" "${cur}/"; }; then
			rm -rf "${s}" "${cur}"
			vstacklet::shell::text::error "could not copy the apt sources; nothing was changed."
			return 1
		fi
	done < <(vstacklet::rollback::apt_dirs)
	while IFS= read -r p; do
		rm -rf "/etc/apt/${p:?}"
		if [[ -e ${s}/${p} ]]; then mv "${s}/${p}" /etc/apt/ || rc=1; fi
	done < <(vstacklet::rollback::apt_dirs)
	rm -rf "${s}"
	# @script-note: the restored sources must be readable before anything that cannot be undone (a release past support may have moved to archive.debian.org); when they are not, the current sources go back and the rollback stops
	local upd_out failed
	if ! upd_out="$(apt-get -o DPkg::Lock::Timeout=300 -q update --error-on=any 2>&1)"; then
		while IFS= read -r p; do
			rm -rf "/etc/apt/${p:?}"
			if [[ -e ${cur}/${p} ]]; then mv "${cur}/${p}" /etc/apt/ || rc=1; fi
		done < <(vstacklet::rollback::apt_dirs)
		rm -rf "${cur}"
		apt-get -o DPkg::Lock::Timeout=300 -qq update >/dev/null 2>&1 || true
		failed="$(printf '%s\n' "${upd_out}" | grep -E '^(Err:|E:|W: Failed)' | grep -oE 'https?://[^ ]+' | sed 's#/*$##' | sort -u | paste -sd' ')"
		vstacklet::shell::text::error "the recorded package sources could not all be read (${failed:-see apt-get update}): check the network, a proxy setting, or that source; if this release has moved to archive.debian.org, the rollback cannot restore its sources; rebuild the server from a fresh image. The current sources were kept and nothing else was changed."
		printf '%s\n' "${upd_out}" | grep -E '^(Err:|E:)' | head -n 8 | while IFS= read -r p; do vstacklet::shell::text::white "   ${p}"; done
		return 1
	fi
	rm -rf "${cur}"
	vstacklet::shell::text::white "stopping and disabling services added since the record ..."
	for u in "${rb_units_off[@]}"; do
		systemctl disable --now "${u}" >/dev/null 2>&1 || rc=1
		vstacklet::shell::text::white " - ${u}"
	done
	# @script-note: phpMyAdmin's pool goes before its user; a PHP-FPM from before the record is restarted without it
	if [[ -n ${pma_pool} && -f ${pma_pool} ]]; then
		u="${pma_pool#/etc/php/}" && u="php${u%%/*}-fpm"
		if rm -f -- "${pma_pool}"; then vstacklet::shell::text::white " - phpMyAdmin's PHP pool ${pma_pool} removed"; else rc=1 && vstacklet::shell::text::warning "could not remove phpMyAdmin's PHP pool ${pma_pool}; remove it with: rm ${pma_pool}, then systemctl restart ${u}"; fi
		systemctl try-restart "${u}" >/dev/null 2>&1 || { rc=1 && vstacklet::shell::text::warning "${u} did not restart without phpMyAdmin's pool, so PHP sites from before the install may be down; see: systemctl status ${u}"; }
	fi
	# @script-note: -ioncube's links go before its ini file; a PHP-FPM from before the record is restarted without the loader
	declare -ga vs_ic_left=()
	if [[ -n ${ic_php} ]]; then
		ic_ini="/etc/php/${ic_php}/mods-available/ioncube.ini"
		# @script-note: only vStacklet's own link and ini file go; one the owner replaced is named and left
		for ic_link in "/etc/php/${ic_php}/cli/conf.d/00-ioncube.ini" "/etc/php/${ic_php}/fpm/conf.d/00-ioncube.ini"; do
			if [[ -L ${ic_link} && $(readlink "${ic_link}") == "${ic_ini}" ]]; then rm -f -- "${ic_link}" || rc=1
			elif [[ -e ${ic_link} || -L ${ic_link} ]]; then vs_ic_left+=("${ic_link}") && vstacklet::shell::text::warning "left ${ic_link}: it is no longer vStacklet's link to ${ic_ini}; remove it yourself if it still loads the ionCube Loader, whose file the rollback removes"; fi
		done
		if [[ -f ${ic_ini} && ! -L ${ic_ini} ]]; then rm -f -- "${ic_ini}" || rc=1
		elif [[ -e ${ic_ini} || -L ${ic_ini} ]]; then vs_ic_left+=("${ic_ini}") && vstacklet::shell::text::warning "left ${ic_ini}: it is no longer the file vStacklet wrote"; fi
		if ((${#vs_ic_left[@]} < 3)); then vstacklet::shell::text::white " - the ionCube Loader's ini file and links for PHP ${ic_php} removed$( ((${#vs_ic_left[@]})) && printf ' (%s left, named above)' "${#vs_ic_left[@]}")"; fi
		systemctl try-restart "php${ic_php}-fpm" >/dev/null 2>&1 || { rc=1 && vstacklet::shell::text::warning "php${ic_php}-fpm did not restart without the ionCube Loader, so PHP sites from before the install may be down; see: systemctl status php${ic_php}-fpm"; }
	fi
	# @script-note: the backup schedule's unit files are vStacklet's own, whatever the record lists; the backups in /backup/vstacklet and their key stay
	if [[ -e /etc/systemd/system/vstacklet-backup.timer || -e /etc/systemd/system/vstacklet-backup.service ]]; then
		systemctl disable --now vstacklet-backup.timer >/dev/null 2>&1
		systemctl stop vstacklet-backup.service >/dev/null 2>&1
		rm -f /etc/systemd/system/vstacklet-backup.timer /etc/systemd/system/vstacklet-backup.service || rc=1
		vstacklet::shell::text::white " - the backup schedule (vstacklet-backup.timer) removed"
	fi
	# @script-note: vsbackup, its request units and /var/lib/vsbackup are vStacklet's own, whatever the record lists (a server recorded before they existed has them too); the request path stops first, then a running request
	if [[ -e /etc/systemd/system/vsbackup-request.path || -e /etc/systemd/system/vsbackup-request.service || -e /usr/local/sbin/vsbackup || -e /usr/local/lib/vsbackup || -e /var/lib/vsbackup ]]; then
		systemctl disable --now vsbackup-request.path >/dev/null 2>&1
		systemctl stop vsbackup-request.service >/dev/null 2>&1
		rm -f /etc/systemd/system/vsbackup-request.path /etc/systemd/system/vsbackup-request.service /usr/local/sbin/vsbackup || rc=1
		if [[ -L /usr/local/lib/vsbackup ]]; then rm -f /usr/local/lib/vsbackup || rc=1; elif [[ -d /usr/local/lib/vsbackup ]]; then rm -rf --one-file-system /usr/local/lib/vsbackup || rc=1; fi
		if [[ -L /var/lib/vsbackup ]]; then rm -f /var/lib/vsbackup || rc=1; elif [[ -d /var/lib/vsbackup ]]; then rm -rf --one-file-system /var/lib/vsbackup || rc=1; fi
		systemctl daemon-reload >/dev/null 2>&1
		vstacklet::shell::text::white " - vsbackup, /var/lib/vsbackup and the request units removed"
	fi
	# @script-note: the backup commands' lock folder; removed only while no backup command holds its lock
	if [[ -d /run/vstacklet && ! -L /run/vstacklet ]]; then
		if (flock -n 7 || exit 1) 7>/run/vstacklet/backup.lock; then
			rm -rf /run/vstacklet || rc=1
		else
			vstacklet::shell::text::warning "a vstacklet backup, check or restore is still running (it holds /run/vstacklet/backup.lock); /run/vstacklet is left until it ends."
			rc=1
		fi
	fi
	# @script-note: the installer's firewall rules come out while iptables is still installed (the purge below may remove it, and the rules would stay live until a reboot)
	vstacklet::shell::text::white "removing the installer's firewall rules ..."
	declare -ga vs_fw_left=()
	while iptables -D INPUT -p udp -m udp --dport 1900 -j DROP 2>/dev/null; do :; done
	while iptables -D INPUT -p tcp --destination-port 10090:10100 -j ACCEPT 2>/dev/null; do :; done
	for u in iptables ip6tables; do
		while "${u}" -D INPUT -j vstacklet-input 2>/dev/null; do :; done
		if "${u}" -F vstacklet-input 2>/dev/null; then "${u}" -X vstacklet-input || rc=1; fi
		# @script-note: fail2ban removes its own f2b- chains when it stops (services are disabled above); when fail2ban was added since the record, any it left are removed here
		if printf '%s\n' "${rb_purge[@]}" | grep -qE '^fail2ban(:|$)'; then
			while read -r p; do
				# shellcheck disable=2086 # each rule is split into its words on purpose
				"${u}" -D ${p#-A } 2>/dev/null || rc=1
			done < <("${u}" -S INPUT 2>/dev/null | grep -E -- '-j f2b-[A-Za-z0-9_-]+$')
			while read -r p; do
				if ! { "${u}" -F "${p}" && "${u}" -X "${p}"; } 2>/dev/null; then rc=1; fi
			done < <("${u}" -S 2>/dev/null | awk '$1 == "-N" && $2 ~ /^f2b-/ {print $2}')
			while read -r p; do vs_fw_left+=("${u} ${p}"); done < <("${u}" -S 2>/dev/null | awk '$1 == "-N" && $2 ~ /^f2b-/ {print $2}')
		fi
		# @script-note: a chain that is still there is named, with the command that shows it
		"${u}" -S vstacklet-input >/dev/null 2>&1 && vs_fw_left+=("${u} vstacklet-input")
	done
	if ((${#vs_fw_left[@]})); then
		rc=1
		vstacklet::shell::text::warning "these firewall chains could not be removed: ${vs_fw_left[*]}; see them with: iptables -S | grep -E 'vstacklet-input|f2b-' (and ip6tables -S); a reboot clears them once iptables-persistent is gone"
	fi
	vstacklet::shell::text::white "removing the ${#rb_purge[@]} packages added since the record ..."
	if ((${#rb_purge[@]})); then
		if ! out="$(apt-get "${apt_opts[@]}" purge "${rb_purge[@]}" 2>&1)"; then
			rc=1 && purge_ok=0
			vstacklet::shell::text::warning "apt-get purge reported a problem; the comparison below shows what is left. apt said:"
			p="$(printf '%s\n' "${out}" | grep -E '^(E:|dpkg:)' | head -n 8)"
			[[ -n ${p} ]] || p="$(printf '%s\n' "${out}" | tail -n 3)"
			printf '%s\n' "${p}" | while IFS= read -r lg; do vstacklet::shell::text::white "   ${lg}"; done
		fi
	fi
	mapfile -t missing < <(comm -23 <(sort -u "${b}/packages") <(vstacklet::rollback::installed) | comm -23 - <(printf '%s\n' "${rb_gone_ok[@]}" | sort -u))
	if ((${#missing[@]})); then
		vstacklet::shell::text::white "reinstalling ${#missing[@]} recorded packages that went missing ..."
		apt-get "${apt_opts[@]}" --no-install-recommends install "${missing[@]}" >/dev/null 2>&1 || rc=1
	fi
	vstacklet::rollback::versions_restore || rc=1
	# @script-note: -redis's value goes back right after the purge, before the paths: the recorded value lives in the state file under /etc/vstacklet, which goes with them
	if [[ -n ${redis_oc} ]]; then
		if sysctl -q -w "vm.overcommit_memory=${redis_oc}" >/dev/null 2>&1; then vstacklet::shell::text::white " - vm.overcommit_memory back to ${redis_oc}"; else rc=1 && vstacklet::shell::text::warning "could not set vm.overcommit_memory back; set it with: sysctl -w vm.overcommit_memory=${redis_oc}"; fi
	fi
	vstacklet::shell::text::white "restoring the manual package marks ..."
	comm -12 <(comm -13 <(apt-mark showmanual | sort -u) <(sort -u "${b}/packages.manual")) <(dpkg-query -W -f='${Package}\n' | sort -u) | xargs -r apt-mark manual >/dev/null 2>&1 || rc=1
	comm -23 <(apt-mark showmanual | sort -u) <(sort -u "${b}/packages.manual") | xargs -r apt-mark auto >/dev/null 2>&1 || rc=1
	# @script-note: when the purge failed, the packages it left may still use the installer's paths (their data and settings, the drop-ins that keep Redis and Varnish from starting with the packages' own settings) and run as the accounts below, and /etc/vstacklet holds the state the next run reads to remove those accounts: all of it stays for the run that finishes the purge
	if ((purge_ok)); then
		vstacklet::shell::text::white "removing installer paths that did not exist before the record ..."
		for p in "${rb_paths[@]}"; do
			rm -rf -- "${p}" || rc=1
			vstacklet::shell::text::white " - ${p}"
		done
		# @script-note: -ftp: logrotate's weekly copies of vsftpd's log (client addresses and the login's name) go with it, when the log itself was the install's
		if printf '%s\n' "${rb_paths[@]}" | grep -qx /var/log/vsftpd.log; then
			for p in /var/log/vsftpd.log.[0-9]*; do
				[[ -e ${p} ]] || continue
				rm -f -- "${p}" || rc=1
				vstacklet::shell::text::white " - ${p}"
			done
		fi
		# @script-note: -sendmail: where rsyslog writes mail logs (Ubuntu), logrotate's copies of a mail log that was the install's (recipients and the -e address) go with it
		for p in /var/log/mail.log /var/log/mail.err /var/log/mail.warn; do
			printf '%s\n' "${rb_paths[@]}" | grep -qxF -- "${p}" || continue
			for lg in "${p}".[0-9]*; do
				[[ -e ${lg} ]] || continue
				rm -f -- "${lg}" || rc=1
				vstacklet::shell::text::white " - ${lg}"
			done
		done
		# @script-note: after the purge has stopped PHP-FPM, so no process of the user is left
		if [[ -n ${pma_user} && $(getent passwd "${pma_user}" | cut -d: -f3) == "${pma_uid}" ]]; then
			if userdel "${pma_user}" >/dev/null 2>&1; then vstacklet::shell::text::white " - the system user ${pma_user} removed"; else rc=1 && vstacklet::shell::text::warning "could not remove the system user ${pma_user}; remove it with: userdel ${pma_user}"; fi
			if getent group "${pma_user}" >/dev/null 2>&1; then groupdel "${pma_user}" >/dev/null 2>&1 || { rc=1 && vstacklet::shell::text::warning "could not remove the group ${pma_user}; remove it with: groupdel ${pma_user}"; }; fi
		fi
		# @script-note: after the purge: on Debian 12 and Ubuntu 24.04 the package's removal has already deleted the ftp user; on Debian 13 it is still there
		if [[ -n ${ftp_uid} && $(getent passwd ftp | cut -d: -f3) == "${ftp_uid}" ]]; then
			if userdel ftp >/dev/null 2>&1; then vstacklet::shell::text::white " - the system user ftp removed"; else rc=1 && vstacklet::shell::text::warning "could not remove the system user ftp; remove it with: userdel ftp"; fi
		fi
		if [[ -n ${ftp_uid} && -n ${ftp_group} ]] && getent group ftp >/dev/null 2>&1 && [[ -z $(getent group ftp | cut -d: -f4) ]]; then groupdel ftp >/dev/null 2>&1 || { rc=1 && vstacklet::shell::text::warning "could not remove the group ftp; remove it with: groupdel ftp"; }; fi
		# @script-note: after the purge, which removes smmta and smmsp on the tested releases; a user is removed only while its uid is the one the plan read
		for p in "${sm_users[@]}"; do
			if [[ $(getent passwd "${p%%:*}" | cut -d: -f3) == "${p#*:}" ]]; then
				if userdel "${p%%:*}" >/dev/null 2>&1; then vstacklet::shell::text::white " - the system user ${p%%:*} removed"; else rc=1 && vstacklet::shell::text::warning "could not remove the system user ${p%%:*}; remove it with: userdel ${p%%:*}"; fi
			fi
			if getent group "${p%%:*}" >/dev/null 2>&1 && [[ -z $(getent group "${p%%:*}" | cut -d: -f4) ]]; then groupdel "${p%%:*}" >/dev/null 2>&1 || { rc=1 && vstacklet::shell::text::warning "could not remove the group ${p%%:*}; remove it with: groupdel ${p%%:*}"; }; fi
		done
		# @script-note: after the purge, which keeps Varnish's users and group on the tested releases; a user is removed only while its uid is the one the plan read
		for p in "${vn_users[@]}"; do
			if [[ $(getent passwd "${p%%:*}" | cut -d: -f3) == "${p#*:}" ]]; then
				if userdel "${p%%:*}" >/dev/null 2>&1; then vstacklet::shell::text::white " - the system user ${p%%:*} removed"; else rc=1 && vstacklet::shell::text::warning "could not remove the system user ${p%%:*}; remove it with: userdel ${p%%:*}"; fi
			fi
		done
		if [[ -n ${vn_group} ]] && getent group varnish >/dev/null 2>&1 && [[ -z $(getent group varnish | cut -d: -f4) ]]; then
			if groupdel varnish >/dev/null 2>&1; then vstacklet::shell::text::white " - the group varnish removed"; else rc=1 && vstacklet::shell::text::warning "could not remove the group varnish; remove it with: groupdel varnish"; fi
		fi
		# @script-note: a database server's AppArmor profile left loaded with neither its file nor its server (vstacklet::rollback::aa_profiles) is removed from the kernel, as a reboot would, whatever left it loaded: on Ubuntu 26.04, while mariadbd is loaded, a later MariaDB install makes no system tables and cannot start (read on the bench 2026-12-04)
		while IFS='|' read -r aa_name aa_file aa_bin; do
			[[ ! -e ${aa_file} && ! -e ${aa_bin} && -w /sys/kernel/security/apparmor/.remove ]] || continue
			awk -v n="${aa_name}" '$1 == n {f = 1} END {exit !f}' /sys/kernel/security/apparmor/profiles 2>/dev/null || continue
			if printf '%s' "${aa_name}" >/sys/kernel/security/apparmor/.remove 2>/dev/null; then vstacklet::shell::text::white " - the AppArmor profile ${aa_name}, left loaded with neither its file nor its server, removed from the kernel"; else rc=1 && vstacklet::shell::text::warning "could not remove the AppArmor profile ${aa_name} from the kernel; until a reboot removes it, the database server may not install again"; fi
		done < <(vstacklet::rollback::aa_profiles)
		# @script-note: after the purge, which deletes the user redis on the tested releases and keeps its group
		if [[ -n ${redis_uid} && $(getent passwd redis | cut -d: -f3) == "${redis_uid}" ]]; then
			if userdel redis >/dev/null 2>&1; then vstacklet::shell::text::white " - the system user redis removed"; else rc=1 && vstacklet::shell::text::warning "could not remove the system user redis; remove it with: userdel redis"; fi
		fi
		if [[ -n ${redis_group} ]] && getent group redis >/dev/null 2>&1 && [[ -z $(getent group redis | cut -d: -f4) ]]; then
			if groupdel redis >/dev/null 2>&1; then vstacklet::shell::text::white " - the group redis removed"; else rc=1 && vstacklet::shell::text::warning "could not remove the group redis; remove it with: groupdel redis"; fi
		fi
		# @script-note: after the purge, which keeps the user and group mysql on the tested releases
		if [[ -n ${db_uid} && $(getent passwd mysql | cut -d: -f3) == "${db_uid}" ]]; then
			if userdel mysql >/dev/null 2>&1; then vstacklet::shell::text::white " - the system user mysql removed"; else rc=1 && vstacklet::shell::text::warning "could not remove the system user mysql; remove it with: userdel mysql"; fi
		fi
		# @script-note: an owner's own mysql group, which the packages made the new user's group so userdel (USERGROUPS_ENAB) took it with the user, is put back with its name and gid, not a group password (it had no members, or userdel would have kept it)
		if [[ -n ${db_keepgid} ]] && ! getent group mysql >/dev/null 2>&1; then
			if groupadd -g "${db_keepgid}" mysql >/dev/null 2>&1; then vstacklet::shell::text::white " - the group mysql, which was here before, put back (gid ${db_keepgid})"; else rc=1 && vstacklet::shell::text::warning "could not put back the group mysql that was here before; add it with: groupadd -g ${db_keepgid} mysql"; fi
		fi
		if [[ -n ${db_group} ]] && getent group mysql >/dev/null 2>&1 && [[ -z $(getent group mysql | cut -d: -f4) ]]; then
			if groupdel mysql >/dev/null 2>&1; then vstacklet::shell::text::white " - the group mysql removed"; else rc=1 && vstacklet::shell::text::warning "could not remove the group mysql; remove it with: groupdel mysql"; fi
		fi
		# @script-note: after the purge, which keeps the user and group postgres on the tested releases; removing the user takes it out of ssl-cert too
		if [[ -n ${pg_uid} && $(getent passwd postgres | cut -d: -f3) == "${pg_uid}" ]]; then
			if userdel postgres >/dev/null 2>&1; then vstacklet::shell::text::white " - the system user postgres removed"; else rc=1 && vstacklet::shell::text::warning "could not remove the system user postgres; remove it with: userdel postgres"; fi
		fi
		if [[ -n ${pg_group} ]] && getent group postgres >/dev/null 2>&1 && [[ -z $(getent group postgres | cut -d: -f4) ]]; then
			if groupdel postgres >/dev/null 2>&1; then vstacklet::shell::text::white " - the group postgres removed"; else rc=1 && vstacklet::shell::text::warning "could not remove the group postgres; remove it with: groupdel postgres"; fi
		fi
	else
		vstacklet::shell::text::warning "the removal of the added packages failed (apt's words above), so the installer's paths and the accounts its packages added are kept for the next run; once apt can remove the packages (apt-get purge ${rb_purge[*]} shows what stops it), run vstacklet --rollback again."
	fi
	for p in "${rb_files[@]}"; do
		if [[ ${p} == /etc/ssh/sshd_config ]] && ! sshd -t -f "${b}/files${p//\//_}" >/dev/null 2>&1; then
			vstacklet::shell::text::warning "the recorded ${p} does not pass sshd -t here; the current one is kept."
			rc=1
			continue
		fi
		cp -a "${b}/files${p//\//_}" "${p}" || rc=1
		vstacklet::shell::text::white " - restored ${p}"
	done
	if [[ -f ${b}/crontab.root ]]; then
		crontab -l -u root 2>/dev/null | cmp -s - "${b}/crontab.root" || crontab -u root "${b}/crontab.root" || rc=1
	elif crontab -l -u root >/dev/null 2>&1; then
		crontab -r -u root || rc=1
	fi
	[[ -f /etc/hostname ]] && { hostnamectl set-hostname "$(cat /etc/hostname)" >/dev/null 2>&1 || rc=1; }
	systemctl daemon-reload >/dev/null 2>&1
	for u in "${rb_units_on[@]}"; do systemctl enable "${u}" >/dev/null 2>&1 || rc=1; done
	if systemctl is-enabled --quiet ssh.socket 2>/dev/null; then systemctl restart ssh.socket >/dev/null 2>&1 || rc=1; else systemctl restart ssh.service >/dev/null 2>&1 || rc=1; fi
	apt-get -y autoclean >/dev/null 2>&1
	# @script-note: compare with the record, so "rolled back" means nothing differs
	vstacklet::rollback::plan quiet || rc=1
	left=$(comm -13 <(sort -u "${b}/packages") <(vstacklet::rollback::installed) | wc -l)
	local orphaned=0
	if ((${#rb_versions[@]})); then
		while read -r p _ now; do vstacklet::rollback::offered "${p}" "${now}" || orphaned=$((orphaned + 1)); done < <(printf '%s\n' "${rb_versions[@]}")
	fi
	gone=$(comm -23 <(sort -u "${b}/packages") <(vstacklet::rollback::installed) | comm -23 - <(printf '%s\n' "${rb_gone_ok[@]}" | sort -u) | grep -c . || true)
	vstacklet::shell::text::white "differences from the record: packages ${left} added and ${gone} missing (${#rb_kept[@]} boot or system and ${#rb_needed[@]} needed by packages from before left in place on purpose; ${#rb_gone_ok[@]} old kernels the system removed accepted), ${orphaned} at a version no restored source offers, services ${#rb_units_off[@]} added and ${#rb_units_on[@]} missing, installer paths ${#rb_paths[@]}, package sources ${#rb_apt[@]}, files ${#rb_files[@]}, firewall chains ${#vs_fw_left[@]}"
	port="$(sshd -T 2>/dev/null | awk '$1 == "port" {print $2; exit}')"
	vstacklet::shell::text::white "SSH is configured on port ${port:-unknown}; open a new session to check it before you close this one."
	[[ ${rc} -eq 0 && $((left - ${#rb_kept[@]} - ${#rb_needed[@]})) -eq 0 && ${gone} -eq 0 && ${orphaned} -eq 0 && ${#rb_units_off[@]} -eq 0 && ${#rb_units_on[@]} -eq 0 && ${#rb_paths[@]} -eq 0 && ${#rb_apt[@]} -eq 0 && ${#rb_files[@]} -eq 0 && ${#vs_fw_left[@]} -eq 0 ]]
}

# @script-note: a recorded package whose version changed is kept when the restored sources still offer its version (the system updated it); otherwise it moves to the restored candidate (up or back, so no security fix is dropped), or to the recorded version when there is no candidate, with --allow-downgrades after a simulation that must remove nothing recorded. A version no source offers counts as a difference.
vstacklet::rollback::versions_restore() {
	local b=/root/vstacklet/baseline p rec now target out rc=0
	local -a down=() lost=()
	vstacklet::rollback::plan quiet || return 1
	((${#rb_versions[@]})) || return 0
	vstacklet::shell::text::white "checking ${#rb_versions[@]} packages whose version changed since the record ..."
	while read -r p rec now; do
		if vstacklet::rollback::offered "${p}" "${now}"; then
			vstacklet::shell::text::white " - ${p} ${now}: updated by the system since the record, kept"
			continue
		fi
		# @script-note: the restored candidate first (the release's newest version, security fixes included); the recorded version only when no candidate exists
		target="$(LC_ALL=C apt-cache policy "${p}" 2>/dev/null | awk '/Candidate:/ && $2 != "(none)" {print $2}')"
		if [[ -z ${target} ]] && vstacklet::rollback::offered "${p}" "${rec}"; then target="${rec}"; fi
		if [[ -z ${target} ]]; then
			vstacklet::shell::text::warning " - ${p} ${now}: no restored source offers it or the recorded ${rec}; left as it is"
			rc=1
			continue
		fi
		down+=("${p}=${target}")
	done < <(printf '%s\n' "${rb_versions[@]}")
	((${#down[@]})) || return "${rc}"
	if ! out="$(LC_ALL=C apt-get -s --allow-downgrades --no-install-recommends install "${down[@]}" 2>&1)"; then
		vstacklet::shell::text::warning "apt could not plan returning ${#down[@]} packages to their recorded versions; they are left as they are."
		return 1
	fi
	mapfile -t lost < <(printf '%s\n' "${out}" | awk '$1 == "Purg" || $1 == "Remv" {print $2}' | sed 's/:.*//' | sort -u | comm -12 - <(sed 's/:.*//' "${b}/packages" | sort -u))
	if ((${#lost[@]})); then
		vstacklet::shell::text::warning "returning the packages to their recorded versions would remove recorded packages (${lost[*]}); they are left as they are."
		return 1
	fi
	vstacklet::shell::text::white "moving ${#down[@]} packages to the release's versions: ${down[*]}"
	LC_ALL=C DEBIAN_FRONTEND=noninteractive apt-get -y -o DPkg::Lock::Timeout=300 -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold --allow-downgrades --no-install-recommends install "${down[@]}" >/dev/null 2>&1 || rc=1
	return "${rc}"
}

# @script-note: the bootstrap can be undone when there is no install record, nothing of the installer started (no /etc/vstacklet) and the bootstrap's record is whole; its age does not matter, since only what the bootstrap itself added is removed
vstacklet::rollback::boot_ready() {
	[[ ! -e /root/vstacklet/baseline && ! -L /root/vstacklet/baseline && ! -e /etc/vstacklet && ! -L /etc/vstacklet ]] || return 1
	[[ -d /root/vstacklet && ! -L /root/vstacklet && $(stat -c '%u %a' /root/vstacklet) == "0 700" ]] || return 1
	vstacklet::rollback::pre_intact /root/vstacklet/pre-bootstrap
}

# @script-note: the bootstrap's additions still installed (dpkg's names)
vstacklet::rollback::boot_added() {
	local -x LC_ALL=C
	local pre=/root/vstacklet/pre-bootstrap
	comm -23 <(sort -u "${pre}/packages.after") <(sort -u "${pre}/packages") | comm -12 - <(vstacklet::rollback::installed)
}

vstacklet::rollback::boot_plan() {
	local -x LC_ALL=C
	local - p out at
	set -o pipefail
	local pre=/root/vstacklet/pre-bootstrap
	local -a added=() cand=() need=() lost=()
	declare -ga bt_purge=() bt_kept=() bt_needed=() bt_auto=() bt_manual=()
	declare -g bt_bashrc=""
	mapfile -t added < <(vstacklet::rollback::boot_added)
	for p in "${added[@]}"; do
		if vstacklet::rollback::system_pkg "${p}"; then bt_kept+=("${p}"); else cand+=("${p}"); fi
	done
	# @script-note: everything installed now except the candidates is kept, so a package installed since the bootstrap keeps what it depends on
	((${#cand[@]})) && mapfile -t need < <(vstacklet::rollback::needed <(vstacklet::rollback::installed | comm -23 - <(printf '%s\n' "${cand[@]}" | sort -u)) "${cand[@]}")
	for p in "${cand[@]}"; do
		if printf '%s\n' "${need[@]}" | grep -qxF -- "${p%%:*}"; then bt_needed+=("${p}"); else bt_purge+=("${p}"); fi
	done
	if ((${#bt_purge[@]})); then
		if ! out="$(apt-get -s purge "${bt_purge[@]}" 2>&1)"; then
			vstacklet::shell::text::error "apt could not plan the removal of the packages the bootstrap added; nothing was changed."
			printf '%s\n' "${out}" | tail -n 5
			return 1
		fi
		mapfile -t lost < <(printf '%s\n' "${out}" | awk '$1 == "Purg" || $1 == "Remv" {print $2}' | sed 's/:.*//' | sort -u | comm -23 - <(printf '%s\n' "${bt_purge[@]%%:*}" | sort -u))
		if ((${#lost[@]})); then
			vstacklet::shell::text::error "removing the packages the bootstrap added would also remove packages it did not add: ${lost[*]}. Nothing was changed."
			return 1
		fi
	fi
	# @script-note: manual marks keep apt-mark's names: those the bootstrap set that are still set go back to auto (a package being removed needs none), those it cleared that are installed and auto now go back to manual
	mapfile -t bt_auto < <(comm -23 <(sort -u "${pre}/packages.manual.after") <(sort -u "${pre}/packages.manual") | comm -12 - <(apt-mark showmanual | sort -u) | comm -23 - <(printf '%s\n' "${bt_purge[@]%%:*}" | sort -u))
	mapfile -t bt_manual < <(comm -13 <(sort -u "${pre}/packages.manual.after") <(sort -u "${pre}/packages.manual") | comm -12 - <(dpkg-query -W -f='${Package}\n' | sort -u) | comm -23 - <(apt-mark showmanual | sort -u))
	if [[ ! -f ${pre}/files_root_.bashrc ]]; then
		bt_bashrc=missing
	elif cmp -s "${pre}/files_root_.bashrc" /root/.bashrc; then
		bt_bashrc=same
	elif [[ -f ${pre}/files_root_.bashrc.after ]] && cmp -s "${pre}/files_root_.bashrc.after" /root/.bashrc; then
		bt_bashrc=restore
	else
		bt_bashrc=edited
	fi
	[[ ${1-} == "quiet" ]] && return 0
	at="$(sed -n 's/^recorded=//p' "${pre}/complete")"
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white "No install record was found: the installer stopped before its first change. vStacklet will undo the bootstrap from its own record of this server ($(date -d "@${at}" '+%F %H:%M %Z')), so the server is as it was before the bootstrap added its tools; anything installed since stays. It will:"
	vstacklet::shell::text::white " - remove ${#bt_purge[@]} packages the bootstrap added: ${bt_purge[*]:-none}"
	((${#bt_kept[@]})) && vstacklet::shell::text::white " - leave in place ${#bt_kept[@]} boot, kernel, SSH or package-manager packages the bootstrap added (remove them yourself if you do not want them): ${bt_kept[*]}"
	((${#bt_needed[@]})) && vstacklet::shell::text::white " - leave in place ${#bt_needed[@]} packages the bootstrap added that packages installed since need: ${bt_needed[*]}"
	vstacklet::shell::text::white " - put back the manual marks the bootstrap changed: to auto ${bt_auto[*]:-none}; to manual ${bt_manual[*]:-none}"
	case "${bt_bashrc}" in
	restore) vstacklet::shell::text::white " - restore /root/.bashrc from before the bootstrap (it removes the bootstrap's TERM line)" ;;
	missing) vstacklet::shell::text::white " - keep /root/.bashrc as it is, with the bootstrap's TERM line (export TERM=xterm): the file was missing before the bootstrap" ;;
	edited) vstacklet::shell::text::white " - keep /root/.bashrc as it is, with the bootstrap's TERM line (export TERM=xterm): the file was edited after the bootstrap" ;;
	esac
	vstacklet::shell::text::white " - keep the vStacklet command and its folders (/opt/vstacklet, /usr/local/bin/vstacklet, /root/vstacklet) and the empty /backup folders, as a full rollback does"
	return 0
}

vstacklet::rollback::boot_restore() {
	local -x LC_ALL=C DEBIAN_FRONTEND=noninteractive
	local - p rc=0 left marks bashrc_left=0
	set -o pipefail
	local pre=/root/vstacklet/pre-bootstrap
	local -a apt_opts=(-y -o DPkg::Lock::Timeout=300 -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold) now=()
	vstacklet::rollback::boot_ready || { vstacklet::shell::text::error "the bootstrap's record changed after it was checked; nothing was changed." && return 1; }
	if [[ -n $(dpkg --audit 2>&1) ]]; then
		vstacklet::shell::text::error "a package operation is unfinished (dpkg --audit lists it); finish it with dpkg --configure -a, then run vstacklet --rollback again. Nothing was changed."
		return 1
	fi
	vstacklet::rollback::boot_plan quiet || return 1
	vstacklet::shell::text::white "removing the ${#bt_purge[@]} packages the bootstrap added ..."
	if ((${#bt_purge[@]})); then
		apt-get "${apt_opts[@]}" purge "${bt_purge[@]}" >/dev/null 2>&1 || { rc=1 && vstacklet::shell::text::warning "apt-get purge reported a problem; the comparison below shows what is left."; }
	fi
	vstacklet::shell::text::white "putting back the manual marks the bootstrap changed ..."
	comm -12 <(printf '%s\n' "${bt_auto[@]}" | sort -u) <(apt-mark showmanual | sort -u) | xargs -r apt-mark auto >/dev/null 2>&1 || rc=1
	comm -12 <(printf '%s\n' "${bt_manual[@]}" | sort -u) <(dpkg-query -W -f='${Package}\n' | sort -u) | xargs -r apt-mark manual >/dev/null 2>&1 || rc=1
	if [[ ${bt_bashrc} == restore ]]; then
		cp -a "${pre}/files_root_.bashrc" /root/.bashrc || rc=1
		vstacklet::shell::text::white " - restored /root/.bashrc"
	fi
	apt-get -y autoclean >/dev/null 2>&1
	# @script-note: compare with the bootstrap's record, so "undone" means nothing it changed is left, apart from what the plan keeps on purpose
	mapfile -t now < <(vstacklet::rollback::boot_added)
	left="$(printf '%s\n' "${now[@]}" | grep -vxF -f <(printf '%s\n' "${bt_kept[@]}" "${bt_needed[@]}" | grep .) | grep -c . || true)"
	marks=$(($(comm -12 <(printf '%s\n' "${bt_auto[@]}" | sort -u) <(apt-mark showmanual | sort -u) | grep -c . || true) + $(comm -23 <(printf '%s\n' "${bt_manual[@]}" | sort -u) <(apt-mark showmanual | sort -u) | grep -c . || true)))
	if [[ ${bt_bashrc} == restore ]] && ! cmp -s "${pre}/files_root_.bashrc" /root/.bashrc; then bashrc_left=1; fi
	vstacklet::shell::text::white "differences from the bootstrap's record: packages it added ${left} still installed (${#bt_kept[@]} boot or system and ${#bt_needed[@]} needed by packages installed since left in place on purpose), manual marks ${marks}, /root/.bashrc ${bashrc_left}"
	[[ ${rc} -eq 0 && ${left} -eq 0 && ${marks} -eq 0 && ${bashrc_left} -eq 0 ]]
}

################################################################################
# @name: vstacklet::rollback::boot
# @description: Undoes the bootstrap alone, from its own record (/root/vstacklet/pre-bootstrap), when the installer stopped before its first change (an option or check refused, or the owner left at the prompt), so there is no install record. It removes the packages the bootstrap added, except boot, kernel, SSH and package-manager packages (sudo among them) and any that a package installed since depends on, and a simulated purge must remove nothing else; it puts back the manual marks the bootstrap changed, and /root/.bashrc unless the file was missing before the bootstrap or was edited after it. The vStacklet command, its folders and the empty /backup folders stay, as after a full rollback. It shows the plan first and goes ahead only on the word yes. The record is kept afterwards as /root/vstacklet/pre-bootstrap.undone; the next bootstrap records the server afresh.
################################################################################
vstacklet::rollback::boot() {
	local confirm rc=0 pre=/root/vstacklet/pre-bootstrap
	vstacklet::rollback::boot_plan || exit 1
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white "Type yes to undo the bootstrap as listed above (run this inside screen or tmux if your connection may drop):"
	vstacklet::shell::text::white::sl "> "
	read -r confirm || confirm=""
	[[ ${confirm} == "yes" ]] || { vstacklet::shell::text::error "Rollback cancelled; nothing was changed." && exit 1; }
	vstacklet::rollback::begin
	if vstacklet::rollback::boot_restore; then
		if ! { rm -rf "${pre}.undone" && mv "${pre}" "${pre}.undone"; }; then vstacklet::shell::text::warning "could not move ${pre} to ${pre}.undone; the next bootstrap records the server afresh all the same."; fi
		vstacklet::shell::text::success "The bootstrap was undone: this server is as it was before the bootstrap added its tools. To install, run the bootstrap again; it adds back the tools it needs."
	else
		rc=1
		vstacklet::shell::text::error "The undo stopped before the server matched the bootstrap's record (see above). Run vstacklet --rollback again, or rebuild the server from a fresh image."
	fi
	vstacklet::rollback::apt_resume
	exit "${rc}"
}

# @script-note: DNS records vStacklet created or changed at Cloudflare for the certificate are outside this server: the rollback names them, with the address a changed record held before, and leaves them; printed in the plan and again into the rollback's log, since the state file goes with /etc/vstacklet
vstacklet::rollback::dns_note() {
	local made moved
	made="$(awk '/^created=/ {sub(/^created=/, ""); print $1 " " $2}' /etc/vstacklet/tls 2>/dev/null | sort -u | paste -sd, - | sed 's/,/, /g')"
	moved="$(awk '/^changed=/ {sub(/^changed=/, ""); print $1 " " $2 " (it pointed at " $5 " before)"}' /etc/vstacklet/tls 2>/dev/null | sort -u | paste -sd, - | sed 's/,/, /g')"
	[[ -n ${made} ]] && vstacklet::shell::text::white " - leave the DNS records vStacklet made at Cloudflare (${made}): delete them in Cloudflare's dashboard if you no longer need them, and delete the API token you made for vStacklet there too"
	[[ -n ${moved} ]] && vstacklet::shell::text::white " - leave the DNS records vStacklet changed at Cloudflare (${moved}): point them back in Cloudflare's dashboard if visitors should go there again"
	return 0
}

# @script-note: after the word yes: one rollback at a time, a dropped connection does not stop it, the run is logged in /root/vstacklet, and apt's own timers and unattended-upgrades wait until it ends (vstacklet::rollback::apt_resume)
vstacklet::rollback::begin() {
	local u
	local -a held=()
	exec 9>/root/vstacklet/rollback.lock
	flock -n 9 || { vstacklet::shell::text::error "a rollback is already running on this server." && exit 1; }
	trap '' SIGHUP
	declare -gi rollback_started=1
	exec > >(tee -a "/root/vstacklet/rollback-$(date +%Y%m%d-%H%M%S).log") 2>&1
	for u in apt-daily.timer apt-daily-upgrade.timer unattended-upgrades.service; do
		systemctl is-active --quiet "${u}" 2>/dev/null && held+=("${u}")
	done
	((${#held[@]})) && systemctl stop "${held[@]}" >/dev/null 2>&1
	return 0
}

vstacklet::rollback::apt_resume() {
	local u
	for u in apt-daily.timer apt-daily-upgrade.timer unattended-upgrades.service; do
		if systemctl is-enabled --quiet "${u}" 2>/dev/null; then systemctl start "${u}" >/dev/null 2>&1 || true; fi
	done
}

################################################################################
# @name: vstacklet::rollback
# @description: Brings a server back to the state recorded before vStacklet's first change. When the installer stopped before its first change, so there is no install record, it undoes the bootstrap from the bootstrap's own record instead (vstacklet::rollback::boot). It refuses, changing nothing, when the record is missing (a server set up by an earlier vStacklet version), damaged or from another server. It shows the full plan first, including any sites and databases it would delete, and goes ahead only on the word yes. A lock stops a second rollback, a dropped connection does not stop this one, and the run is logged in /root/vstacklet. The install markers are cleared, so the installer can run again, only when nothing differs from the record afterwards.
# @nooptions
# @noargs
#
# @example: vstacklet --rollback
# @break
################################################################################
vstacklet::rollback() {
	local confirm rc=0 from_pre=0
	[[ -f /root/vstacklet/baseline/source ]] && from_pre=1
	if ! vstacklet::rollback::check; then
		if [[ -e /root/vstacklet/baseline ]]; then
			vstacklet::shell::text::error "this server's install record (/root/vstacklet/baseline) is damaged or belongs to another server; nothing was changed. Rebuild the server from a fresh image."
		elif vstacklet::rollback::boot_ready; then
			vstacklet::rollback::boot
		elif [[ ! -e /etc/vstacklet && -d /root/vstacklet/pre-bootstrap.undone && ! -e /root/vstacklet/pre-bootstrap ]]; then
			vstacklet::shell::text::white "The bootstrap was already undone and nothing was installed since, so there is nothing to roll back; nothing was changed. To install, run the bootstrap again."
			exit 0
		else
			vstacklet::shell::text::error "No install record was found on this server (it was set up by an earlier vStacklet version, or the record was removed). vStacklet 4 cannot roll it back safely; nothing was changed. Rebuild the server from a fresh image."
		fi
		exit 1
	fi
	vstacklet::rollback::plan || exit 1
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white "Type yes to roll back as listed above (run this inside screen or tmux if your connection may drop):"
	vstacklet::shell::text::white::sl "> "
	read -r confirm || confirm=""
	[[ ${confirm} == "yes" ]] || { vstacklet::shell::text::error "Rollback cancelled; nothing was changed." && exit 1; }
	vstacklet::rollback::begin
	vstacklet::rollback::dns_note
	if vstacklet::rollback::restore; then
		rm -rf /root/vstacklet/setup_temp >/dev/null 2>&1
		rm -f /opt/vstacklet/config/system/.install_complete "${VSTACKLET_MARKER}" "${VSTACKLET_STARTED}" >/dev/null 2>&1
		if [[ -d ${VSTACKLET_MARKER%/*} ]]; then rmdir --ignore-fail-on-non-empty "${VSTACKLET_MARKER%/*}" || true; fi
		[[ -d /var/log/vstacklet ]] && mv /var/log/vstacklet "/var/log/vstacklet-rolled-back-$(date +%Y%m%d-%H%M%S)"
		if ((from_pre)); then
			vstacklet::shell::text::success "Server rolled back to its recorded state. To install again, run the bootstrap again; it adds back the tools it needs."
		else
			vstacklet::shell::text::success "Server rolled back to its recorded state. You may run the installer again."
		fi
		# @script-note: a file -ioncube wrote that the owner replaced stays, and may still point PHP at the loader the rollback removed
		for confirm in "${vs_ic_left[@]}"; do vstacklet::shell::text::warning "still on the server: ${confirm} (you replaced it, so the rollback left it); if it loads the ionCube Loader, remove it and restart PHP-FPM."; done
	else
		rc=1
		vstacklet::shell::text::error "The rollback stopped before the server matched its record (see above). The install markers are kept, so the installer stays closed. Run vstacklet --rollback again, or rebuild the server from a fresh image."
	fi
	vstacklet::rollback::apt_resume
	exit "${rc}"
}
