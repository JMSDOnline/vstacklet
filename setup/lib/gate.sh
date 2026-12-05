#!/usr/bin/env bash
##################################################################################
# <START METADATA>
# @file_name: gate.sh
# @version: 4.2.0
# @description: The checks before any change that are not in the entry script: the four proven releases only, the PHP version's support dates, fresh servers only (no earlier install, Docker, apache2, active ufw or unfinished dpkg run), each option's own check and the package check; and --rollback run ahead of the release gates, so a server whose release left support can still roll back.
#
# @project_name: vstacklet
#
# @path: setup/lib/gate.sh
#
# @brief: The checks before any change that are not in the entry script: the four proven releases only, the PHP version's support dates, fresh servers only (no earlier install, Docker, apache2, active ufw or unfinished dpkg run), each option's own check and the package check; and --rollback run ahead of the release gates, so a server whose release left support can still roll back. Sourced by setup/vstacklet-server-stack.sh through its loader; defines functions only, nothing runs at load time.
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

# @script-note: the releases whose pairs are proven on the bench: Debian 12 and 13 and Ubuntu 24.04 and 26.04; a release added to the release table stays refused here, before any change, until its pairs are proven
vstacklet::gate::interim() {
	[[ ${1-} == "bookworm" || ${1-} == "trixie" || ${1-} == "noble" || ${1-} == "resolute" ]] || vstacklet::gate::refuse "vStacklet installs on Debian 12 and 13 and Ubuntu 24.04 and 26.04; this release is not supported yet, and vStacklet refuses it before making any change."
}

vstacklet::gate::release_name() {
	local row r_id r_ver r_code r_rest
	for row in "${VSTACKLET_GATE_RELEASES[@]}"; do
		IFS='|' read -r r_id r_ver r_code r_rest <<<"${row}"
		[[ ${r_code} == "${2-}" ]] && { printf '%s %s (%s)' "${1-}" "${r_ver}" "${r_code}" && return 0; }
	done
	printf '%s %s' "${1-}" "${2-}"
}

##################################################################################
# @name: vstacklet::gate::rollback_first
# @description: With --rollback, runs the rollback before the release gates, after the root check, so a server whose release has left support since its install can still roll back. --rollback runs on its own only. The release is worked out from /etc/os-release the way vstacklet::gate::system does (by ID and VERSION_ID through the release table); a server whose release changed since the install (an OS upgrade) is refused by name, because a rollback would put back the old release's packages, and the refusal lists, read-only, what vStacklet added so it can be removed by hand.
##################################################################################
vstacklet::gate::rollback_first() {
	local a found=0 key value os_id="" os_version="" os_codename="" row r_id r_ver r_code r_rest rec rec_code f
	for a in "$@"; do [[ ${a} == "--rollback" ]] && found=1; done
	((found)) || return 0
	[[ ${EUID} -eq 0 ]] || { printf 'vStacklet: run the installer as root.\n' >&2 && exit 1; }
	(($# == 1)) || { printf 'vStacklet: --rollback takes no other options; run vstacklet --rollback on its own. Nothing was changed.\n' >&2 && exit 1; }
	[[ -r /etc/os-release ]] || { printf 'vStacklet: cannot read /etc/os-release, so the release cannot be checked; nothing was changed.\n' >&2 && exit 1; }
	# @script-note: read three keys only, as vstacklet::gate::system does; the file is never sourced
	while IFS='=' read -r key value; do
		value="${value%\"}" && value="${value#\"}"
		case "${key}" in
		ID) os_id="${value}" ;;
		VERSION_ID) os_version="${value}" ;;
		VERSION_CODENAME) os_codename="${value}" ;;
		esac
	done </etc/os-release
	declare -g distro="" codename="" vstacklet_arch
	for row in "${VSTACKLET_GATE_RELEASES[@]}"; do
		IFS='|' read -r r_id r_ver r_code r_rest <<<"${row}"
		[[ ${os_id} == "${r_id}" && ${os_version} == "${r_ver}" ]] && codename="${r_code}" && break
	done
	[[ -n ${codename} ]] || codename="${os_codename}"
	[[ -n ${codename} ]] || { printf "vStacklet: cannot read this server's release codename, so the release cannot be checked against the install record; nothing was changed.\n" >&2 && exit 1; }
	[[ ${os_id} == "debian" ]] && distro="Debian"
	[[ ${os_id} == "ubuntu" ]] && distro="Ubuntu"
	vstacklet_arch="$(dpkg --print-architecture 2>/dev/null)"
	if [[ -f /root/vstacklet/baseline/complete ]]; then
		rec="$(sed -n '2p' /root/vstacklet/baseline/complete)"
		if [[ ${rec} == release=* && ${rec} != "release=${distro} ${codename}" ]]; then
			rec="${rec#release=}" && rec_code="${rec##* }"
			printf 'vStacklet: this server was recorded on %s and now runs %s; a rollback would put back the packages of the old release, so nothing was changed.\n' "$(vstacklet::gate::release_name "${rec% *}" "${rec_code}")" "$(vstacklet::gate::release_name "${distro}" "${codename}")" >&2
			printf 'vStacklet: what this install added, to remove by hand (nothing here was changed):\n' >&2
			for f in /etc/apt/sources.list.d/vstacklet-*.sources /etc/apt/keyrings/vstacklet-*.gpg /etc/apt/preferences.d/vstacklet-*; do
				[[ -e ${f} ]] && printf '  %s\n' "${f}" >&2
			done
			if [[ -f /root/vstacklet/baseline/paths.checked ]]; then
				while IFS= read -r f; do
					[[ -n ${f} && -e ${f} ]] || continue
					grep -qxF -- "${f}" /root/vstacklet/baseline/paths.present 2>/dev/null || printf '  %s\n' "${f}" >&2
				done </root/vstacklet/baseline/paths.checked
			fi
			for f in /root/vstacklet/setup_temp/vstacklet_install_command.*.txt; do
				[[ -f ${f} ]] && printf '  the install options: %s\n' "$(sed -n '1s/^Command://p' "${f}")" >&2
			done
			printf 'vStacklet: remove these by hand, or rebuild the server from a fresh image.\n' >&2
			exit 1
		fi
	fi
	declare -gi rollback=1
	vstacklet::rollback
	exit 1
}

# @script-note: a vStacklet 3.x install leaves its install record or its log folder, never /etc/vstacklet or a 4.0 install record (vStacklet 4 writes /etc/vstacklet before its first log), so the installer can name a 3.x server, most likely after 3.x's own --check_update
vstacklet::gate::is_v3() {
	[[ ! -e /etc/vstacklet && ! -f /root/vstacklet/baseline/complete ]] || return 1
	[[ ${1-} == /opt/vstacklet/config/system/.install_complete || ${1-} == /var/log/vstacklet ]]
}

##################################################################################
# @name: vstacklet::gate::install (3.i)
# @description: Runs after the options are read and before anything on the server is changed: the PHP version's support dates, fresh servers only (no earlier vStacklet install, no apache2, no nginx site of its own, the web ports free), then dpkg's state (nothing unfinished; packages left reinstall-required are named with the command that clears them), then the package check (vstacklet::apt::gate: the server's sources, the vendor keys, and a simulated install of the whole package list in a private apt state).
##################################################################################
vstacklet::gate::install() {
	local row r_ver r_active r_security today f p
	today="$(date +%F)"
	for row in "${VSTACKLET_GATE_PHP[@]}"; do
		IFS='|' read -r r_ver r_active r_security <<<"${row}"
		[[ ${php} == "${r_ver}" ]] || continue
		[[ ${today} > "${r_security}" ]] && vstacklet::gate::refuse "PHP ${php} reached the end of its security support on ${r_security}; choose a newer version with -php."
		[[ ${today} > "${r_active}" ]] && vstacklet::gate::notice "PHP ${php} receives security fixes only (until ${r_security}); a newer version gets bug fixes too."
	done
	# @script-note: Docker's published ports bypass ufw and its rules conflict with direct nftables use, so the firewall vStacklet sets up could not be trusted
	if command -v docker >/dev/null 2>&1 || [[ $(dpkg-query -W -f='${Status}' docker-ce docker.io moby-engine 2>/dev/null) == *"ok installed"* ]]; then
		vstacklet::gate::refuse "Docker is installed on this server. Docker's published ports bypass the host firewall rules, so vStacklet installs on servers without Docker only."
	fi
	# @script-note: fresh servers only
	for f in "${VSTACKLET_MARKER}" "${VSTACKLET_STARTED}" /opt/vstacklet/config/system/.install_complete /var/log/vstacklet; do
		[[ -e ${f} ]] || continue
		if [[ -f /root/vstacklet/baseline/complete ]]; then
			vstacklet::gate::refuse "an earlier vStacklet install or install attempt was found (${f}). vStacklet 4 installs on fresh servers only: run vstacklet --rollback to undo it, or rebuild the server."
		fi
		vstacklet::gate::is_v3 "${f}" && vstacklet::gate::refuse "this server has a vStacklet 3.x install (${f}). vStacklet 4 does not run on 3.x servers, and your 3.x install was not changed. To get the 3.x command back, see the README's question on upgrading a 3.x server."
		vstacklet::gate::refuse "an earlier vStacklet install was found (${f}) with no install record to roll back. vStacklet 4 installs on fresh servers only: rebuild the server."
	done
	if [[ -n ${nginx} || -n ${varnish} ]]; then
		[[ $(dpkg-query -W -f='${Status}' apache2 2>/dev/null) == *"ok installed"* ]] && vstacklet::gate::refuse "apache2 is installed. vStacklet installs nginx on fresh servers only."
		[[ -e /etc/nginx ]] && vstacklet::gate::refuse "nginx is already installed on this server (/etc/nginx). vStacklet installs nginx on fresh servers only."
		command -v ss >/dev/null 2>&1 || vstacklet::gate::refuse "the ss command (iproute2) is missing, so the web ports cannot be checked."
		for p in "${http_port:-80}" "${https_port:-443}" ${varnish:+"${varnish_port:-6081}"}; do
			[[ -n $(ss -Hltn "sport = :${p}" 2>/dev/null) ]] && vstacklet::gate::refuse "port ${p} is already in use on this server."
		done
	fi
	if [[ -n ${phpmyadmin-} ]]; then
		vstacklet::phpmyadmin::pins
		[[ -n $(ss -Hltn "sport = :${VSTACKLET_PMA_PORT}" 2>/dev/null) ]] && vstacklet::gate::refuse "port ${VSTACKLET_PMA_PORT}, where -pma serves phpMyAdmin on this server only, is already in use."
		for p in "${VSTACKLET_PMA_DIR}" "${VSTACKLET_PMA_DATA}"; do
			[[ -e ${p} || -L ${p} ]] && vstacklet::gate::refuse "${p} already exists; -pma installs phpMyAdmin there on fresh servers only."
		done
		getent passwd "${VSTACKLET_PMA_USER}" >/dev/null 2>&1 && vstacklet::gate::refuse "a ${VSTACKLET_PMA_USER} user already exists; -pma creates it for phpMyAdmin's own PHP pool, on fresh servers only."
		getent group "${VSTACKLET_PMA_USER}" >/dev/null 2>&1 && vstacklet::gate::refuse "a ${VSTACKLET_PMA_USER} group already exists; -pma creates it for phpMyAdmin's own PHP pool, on fresh servers only."
		[[ -e /etc/php/${php}/fpm/pool.d/phpmyadmin.conf ]] && vstacklet::gate::refuse "/etc/php/${php}/fpm/pool.d/phpmyadmin.conf already exists; -pma writes phpMyAdmin's own PHP pool there, on fresh servers only."
		[[ -z ${mariadb_user-}${mysql_user-}${wordpress-} ]] && vstacklet::gate::notice "-pma without -mariadbU, -mysqlU or -wp: no database account can sign in to phpMyAdmin until you make one (root signs in through the socket only); the phpMyAdmin step's output and the README's phpMyAdmin item say how."
	fi
	# @script-note: -ftp: an FTP server, its ports or its paths already on the server stop the install here; then the warning, read before the owner's go
	[[ -n ${ftp-} ]] && vstacklet::ftp::gate
	# @script-note: -sendmail: another mail server, sendmail's accounts, folders or ports, or a hostname that is not fully qualified stop the install here; then the notice, read before the owner's go
	[[ -n ${sendmail-} ]] && vstacklet::sendmail::gate
	# @script-note: -redis: Redis or Valkey, Redis's account, folders or port, or vStacklet's Redis files already on the server stop the install here; then the notice, read before the owner's go
	[[ -n ${redis-} ]] && vstacklet::redis::gate
	# @script-note: -varnish: Varnish, its accounts, folders or loopback ports already on the server stop the install here; then the notice, read before the owner's go
	[[ -n ${varnish-} ]] && vstacklet::varnish::gate
	# @script-note: -postgre: a PostgreSQL server, its account, folders or port, or vStacklet's PostgreSQL files already on the server stop the install here; then the notice, read before the owner's go
	[[ -n ${postgresql-} ]] && vstacklet::postgre::gate
	# @script-note: -ioncube: /usr/local/ioncube, or an ini file under /etc/php naming ionCube, stops the install here
	[[ -n ${ioncube-} ]] && vstacklet::ioncube::gate
	local t why
	for t in gpg curl; do
		command -v "${t}" >/dev/null 2>&1 || vstacklet::gate::refuse "${t} is not installed on this server; install it with apt-get install ${t}, then run vstacklet again."
	done
	# @script-note: iptables-persistent, which saves vStacklet's firewall, removes ufw; an active ufw holds the owner's own rules, so the install stops, while an inactive one (Ubuntu's default) is removed and vstacklet --rollback reinstalls it
	if [[ $(dpkg-query -W -f='${Status}' ufw 2>/dev/null) == *"ok installed"* && $(LC_ALL=C ufw status 2>/dev/null) == *"Status: active"* ]]; then
		vstacklet::gate::refuse "ufw is active on this server. vStacklet sets up its own firewall, and the package that saves it (iptables-persistent) removes ufw and its rules. Turn ufw off (ufw disable) to let vStacklet replace it, then run vstacklet again."
	fi
	# @script-note: apt's simulated install passes over a package dpkg left reinstall-required, so dpkg's own state is read first
	why="$(vstacklet::rollback::dpkg_unfinished)" && vstacklet::gate::refuse "${why}"
	vstacklet::apt::gate
	# @script-note: -pma: the release is downloaded and checked here, before any change, so a failed download or check stops the install with nothing to undo
	[[ -n ${phpmyadmin-} ]] && vstacklet::phpmyadmin::fetch
	# @script-note: -ioncube: the pinned download is fetched and checked here, before any change, so a changed or failed download stops the install with nothing to undo
	[[ -n ${ioncube-} ]] && vstacklet::ioncube::fetch
	return 0
}
