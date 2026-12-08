#!/usr/bin/env bash
##################################################################################
# <START METADATA>
# @file_name: system.sh
# @version: 4.2.0
# @description: Root's shell profile, the hostname, the web root and its permissions, the locale, the SSDP block, the firewall, and fail2ban for SSH (and FTPS with -ftp).
#
# @project_name: vstacklet
#
# @path: setup/lib/system.sh
#
# @brief: Root's shell profile, the hostname, the web root and its permissions, the locale, the SSDP block, the firewall, and fail2ban for SSH (and FTPS with -ftp). Sourced by setup/vstacklet-server-stack.sh through its loader; defines functions only, nothing runs at load time.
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
# @name: vstacklet::bashrc::set (14)
# @description: Set ~/.bashrc and ~/.profile for vstacklet. [see function](https://github.com/JMSDOnline/vstacklet/blob/main/setup/lib/system.sh)
#
# ![@dev-note: This function is required](https://img.shields.io/badge/%40dev--note-This%20function%20is%20required-blue)
# @nooptions
# @noargs
# @break
##################################################################################
vstacklet::bashrc::set() {
	vstacklet::shell::text::white "setting ~/.bashrc and ~/.profile for vstacklet ... "
	bashrc_path="${HOME}/.bashrc"
	profile_path="${HOME}/.profile"
	[[ -f "${bashrc_path}" ]] && mv "${bashrc_path}" "${vstacklet_base_path}/config/system/bashrc"
	[[ -f "${profile_path}" ]] && mv "${profile_path}" "${vstacklet_base_path}/config/system/profile"
	\cp -f "${local_setup_dir}/templates/bashrc" "${bashrc_path}"
	\cp -f "${local_setup_dir}/templates/profile" "${profile_path}"
	# @script-note: vsbackup (the vsb alias) is there from the install on, not only after a first backup command
	vstacklet::backup::command || vstacklet::shell::text::warning "could not install vsbackup as /usr/local/sbin/vsbackup; vstacklet --backup-schedule installs it later."
}

##################################################################################
# @name: vstacklet::hostname::set (15)
# @description: Set system hostname. [see function](https://github.com/JMSDOnline/vstacklet/blob/main/setup/lib/system.sh)
#
# notes:
# - hostname must be a valid hostname.
#   - It can contain only letters, numbers, and hyphens.
#   - It must start with a letter and end with a letter or number.
#   - It must not contain consecutive hyphens.
#   - If hostname is not provided, the server keeps its hostname (-d names the site, not the server).
# @option: $1 - `-hn | --hostname` (optional) (takes one argument)
# @arg: $2 - `[hostname]` - the hostname to set for the system (optional)
# @example: vstacklet -hn myhostname
# @example: vstacklet --hostname myhostname
# @null
# @return: 6 - failed to set hostname
# @break
##################################################################################
vstacklet::hostname::set() {
	local name="${hostname}"
	# @script-note: nothing changes unless -hn names the host; -d names the site only, so a server keeps its own name
	[[ -n ${name} ]] || return 0
	vstacklet::shell::text::white "setting hostname to ${name} ... "
	hostnamectl set-hostname "${name}" >>"${vslog}" 2>&1 || vstacklet::error::display 6
	if grep -qE '^127\.0\.1\.1[[:space:]]' /etc/hosts; then
		sed -i -E "s/^127\.0\.1\.1[[:space:]].*/127.0.1.1\t${name} ${name%%.*}/" /etc/hosts || vstacklet::error::display 6
	else
		printf '127.0.1.1\t%s %s\n' "${name}" "${name%%.*}" >>/etc/hosts || vstacklet::error::display 6
	fi
	vstacklet::shell::misc::nl
}

##################################################################################
# @name: vstacklet::webroot::set (16)
# @description: Set main web root directory. [see function](https://github.com/JMSDOnline/vstacklet/blob/main/setup/lib/system.sh)
#
# notes:
# - if the directory already exists, it will be used.
# - if the directory does not exist, it will be created.
# - the addition of subdirectories will be handled by the vStacklet software.
#   the subdirectories created in the web root directory will be:
#   - ~/public
#   - ~/logs
#   - ~/ssl
# - if `-wr | --web_root` is not set, the default directory will be used.
#   e.g. `/var/www/html/vsapp/{public,logs,ssl}`
# @option: $1 - `-wr | --web_root` (optional) (takes one argument)
# @arg: $2 - `[web_root_directory]` - (optional) (default: /var/www/html/vsapp)
# @example: vstacklet -wr /var/www/mydirectory
# @example: vstacklet --web_root /srv/www/mydirectory
# @break
##################################################################################
vstacklet::webroot::set() {
	if [[ -n ${web_root} ]]; then
		vstacklet::shell::text::white "setting web root directory to ${web_root:-/var/www/html/vsapp} ... "
		mkdir -p "${web_root:-/var/www/html/vsapp}"/{public,logs,ssl}
		vstacklet::log chown -R www-data:www-data "${web_root:-/var/www/html/vsapp}"
		vstacklet::log chmod -R 755 "${web_root:-/var/www/html/vsapp}"
	fi
}

##################################################################################
# @name: vstacklet::block::ssdp (19)
# @description: Blocks an insecure port 1900 that may lead to
# DDoS masked attacks. Only remove this function if you absolutely
# need port 1900. In most cases, this is a junk port. [see function](https://github.com/JMSDOnline/vstacklet/blob/main/setup/lib/system.sh)
# @noargs
# @nooptions
# @return_code: 11 - failed to block SSDP port.
# @return_code: 12 - failed to save iptables rules.
# @break
##################################################################################
vstacklet::block::ssdp() {
	vstacklet::shell::text::white "blocking port 1900 ..."
	mkdir -p /etc/iptables/
	vstacklet::log iptables -I INPUT 1 -p udp -m udp --dport 1900 -j DROP || vstacklet::error::display 11
	iptables-save >/etc/iptables/rules.v4 || vstacklet::error::display 12
}

vstacklet::firewall::ssh_ports() {
	{
		[[ -n ${ssh_port} ]] && printf '%s\n' "${ssh_port}"
		sshd -T 2>/dev/null | awk '$1 == "port" {print $2}'
		ss -Hltnp 2>/dev/null | awk '/users:\(\("sshd"/ {sub(/.*:/, "", $4); print $4}'
		systemctl is-active --quiet ssh.socket 2>/dev/null && systemctl show -P Listen ssh.socket 2>/dev/null | awk '{sub(/.*:/, "", $1); print $1}'
	} | grep -xE '[0-9]+' | sort -nu
}

##################################################################################
# @name: vstacklet::firewall::set (19.1)
# @description: Sets up the firewall for IPv4 and IPv6: inbound traffic
# is dropped unless it is loopback, a reply to the server's own
# connections, ICMP, a DHCP reply, or TCP to the SSH, HTTP or HTTPS
# ports, and with -ftp the FTPS port and its passive ports 40000 to
# 40099. The SSH ports are those sshd is configured for (after -ssh),
# those it listens on and ssh.socket's when active, so a session is not
# cut off. The rules live in their own chain, vstacklet-input, joined
# to INPUT only once complete; INPUT's policy stays ACCEPT. Saved to
# /etc/iptables/rules.v4 and rules.v6, which netfilter-persistent loads
# at boot. Outbound traffic is not limited.
# @noargs
# @nooptions
# @return_code: 14 - failed to set up the firewall.
# @break
##################################################################################
vstacklet::firewall::set() {
	local fw p r ssh_list ftp_list=""
	local -a ssh_ports=() tcp_ports=() rules=()
	mapfile -t ssh_ports < <(vstacklet::firewall::ssh_ports)
	((${#ssh_ports[@]})) || ssh_ports=(22)
	mapfile -t tcp_ports < <(printf '%s\n' "${ssh_ports[@]}" "${http_port:-80}" "${https_port:-443}" ${ftp:+"${ftp_port:-21}"} | sort -nu)
	ssh_list="$(printf '%s, ' "${ssh_ports[@]}")"
	# @script-note: -ftp only: the FTPS port and the passive range its transfers use (inside TLS no firewall can read which port a transfer takes, so the whole range is open)
	[[ -n ${ftp-} ]] && vstacklet::ftp::pins && ftp_list=", FTPS (${ftp_port:-21}) and its transfers (${VSTACKLET_FTP_PASV_MIN} to ${VSTACKLET_FTP_PASV_MAX})"
	vstacklet::shell::text::white "setting up the firewall: inbound open on SSH (${ssh_list%, }), HTTP (${http_port:-80}) and HTTPS (${https_port:-443})${ftp_list} only ... "
	mkdir -p /etc/iptables/
	for fw in iptables ip6tables; do
		if [[ ${fw} == "ip6tables" ]] && ! ip6tables -S INPUT >/dev/null 2>&1; then
			vstacklet::shell::text::yellow "IPv6 filtering is not available on this server; the firewall covers IPv4 only."
			continue
		fi
		rules=("-i lo -j ACCEPT" "-m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT")
		if [[ ${fw} == "iptables" ]]; then
			rules+=("-p icmp -j ACCEPT" "-p udp --sport 67 --dport 68 -j ACCEPT")
		else
			# @script-note: ICMPv6 carries neighbour discovery, without which IPv6 stops working
			rules+=("-p ipv6-icmp -j ACCEPT" "-p udp -s fe80::/10 --sport 547 -d fe80::/10 --dport 546 -j ACCEPT")
		fi
		for p in "${tcp_ports[@]}"; do rules+=("-p tcp --dport ${p} -j ACCEPT"); done
		[[ -n ${ftp-} ]] && rules+=("-p tcp --dport ${VSTACKLET_FTP_PASV_MIN}:${VSTACKLET_FTP_PASV_MAX} -j ACCEPT")
		rules+=("-j DROP")
		"${fw}" -N vstacklet-input >>"${vslog}" 2>&1 || "${fw}" -F vstacklet-input >>"${vslog}" 2>&1 || vstacklet::error::display 14
		for r in "${rules[@]}"; do
			# shellcheck disable=2086 # each rule is split into its words on purpose
			"${fw}" -A vstacklet-input ${r} >>"${vslog}" 2>&1 || vstacklet::error::display 14
		done
		"${fw}" -C INPUT -j vstacklet-input >/dev/null 2>&1 || "${fw}" -A INPUT -j vstacklet-input >>"${vslog}" 2>&1 || vstacklet::error::display 14
		if [[ ${fw} == "iptables" ]]; then
			iptables-save >/etc/iptables/rules.v4 || vstacklet::error::display 12
		else
			ip6tables-save >/etc/iptables/rules.v6 || vstacklet::error::display 12
		fi
	done
}

##################################################################################
# @name: vstacklet::fail2ban::set (19.2)
# @description: Sets up fail2ban for sshd: after repeated failed logins
# an address is refused on the SSH ports, the same ports the firewall
# opens (after -ssh). fail2ban reads sshd's lines from the systemd
# journal (python3-systemd), which works whether or not the server also
# writes /var/log/auth.log, and matches them by the ssh unit or by the
# sshd and sshd-session processes, so OpenSSH 9 and 10 and socket
# activation are covered. Bans go through iptables and ip6tables, which
# vStacklet installs, ahead of the vstacklet-input chain. The jail is
# /etc/fail2ban/jail.d/vstacklet.local; fail2ban's own ban time, find
# time and retry count are kept and shown. With -ftp a second jail,
# vsftpd, reads vsftpd's failed logins from /var/log/vsftpd.log and
# refuses the address on the FTPS port and its passive ports.
# @noargs
# @nooptions
# @return_code: 16 - failed to set up fail2ban for SSH.
# @break
##################################################################################
vstacklet::fail2ban::set() {
	local jail=/etc/fail2ban/jail.d/vstacklet.local i ssh_list
	local -a ssh_ports=()
	mapfile -t ssh_ports < <(vstacklet::firewall::ssh_ports)
	((${#ssh_ports[@]})) || ssh_ports=(22)
	ssh_list="$(printf '%s, ' "${ssh_ports[@]}")"
	vstacklet::shell::text::white "setting up fail2ban for SSH (${ssh_list%, }), reading sshd's log from the journal ... "
	mkdir -p /etc/fail2ban/jail.d || vstacklet::error::display 16
	printf '%s\n' "# vStacklet: fail2ban for sshd on the SSH ports vStacklet set up. Edit this file, then run: systemctl restart fail2ban" "[sshd]" "enabled = true" "port = $(printf '%s,' "${ssh_ports[@]}" | sed 's/,$//')" "backend = systemd" "journalmatch = _SYSTEMD_UNIT=ssh.service + _SYSTEMD_UNIT=sshd.service + _COMM=sshd + _COMM=sshd-session" "banaction = iptables-multiport" >"${jail}.tmp" || vstacklet::error::display 16
	# @script-note: -ftp: vsftpd writes failed logins to its own log, not the journal, so this jail reads the file (fail2ban's own vsftpd filter)
	if [[ -n ${ftp-} ]]; then
		vstacklet::ftp::pins
		printf '%s\n' "" "[vsftpd]" "enabled = true" "port = ${ftp_port:-21},${VSTACKLET_FTP_PASV_MIN}:${VSTACKLET_FTP_PASV_MAX}" "backend = polling" "logpath = ${VSTACKLET_FTP_LOG}" "logtimezone = UTC" "banaction = iptables-multiport" >>"${jail}.tmp" || vstacklet::error::display 16
	fi
	chmod 644 "${jail}.tmp" || vstacklet::error::display 16
	mv -f "${jail}.tmp" "${jail}" || vstacklet::error::display 16
	vstacklet::log systemctl enable fail2ban || vstacklet::error::display 16
	vstacklet::log systemctl restart fail2ban || vstacklet::error::display 16
	# @script-note: the server takes a moment to open its socket after a restart
	for i in {1..20}; do
		fail2ban-client status sshd >/dev/null 2>&1 && break
		sleep 0.5
	done
	fail2ban-client status sshd >>"${vslog}" 2>&1 || vstacklet::error::display 16
	if [[ -n ${ftp-} ]]; then
		for i in {1..20}; do
			fail2ban-client status vsftpd >/dev/null 2>&1 && break
			sleep 0.5
		done
		fail2ban-client status vsftpd >>"${vslog}" 2>&1 || vstacklet::error::display 16
		vstacklet::shell::text::white "fail2ban: an address is refused on FTPS for $(fail2ban-client get vsftpd bantime 2>/dev/null) seconds after $(fail2ban-client get vsftpd maxretry 2>/dev/null) failed logins within $(fail2ban-client get vsftpd findtime 2>/dev/null) seconds."
	fi
	vstacklet::shell::text::white "fail2ban: an address is refused on SSH for $(fail2ban-client get sshd bantime 2>/dev/null) seconds after $(fail2ban-client get sshd maxretry 2>/dev/null) failed logins within $(fail2ban-client get sshd findtime 2>/dev/null) seconds."
}

##################################################################################
# @name: vstacklet::locale::set (22)
# @description: This function sets the locale to en_US.UTF-8
# and sets the timezone to UTC. [see function](https://github.com/JMSDOnline/vstacklet/blob/main/setup/lib/system.sh)
#
# ![@dev-note: This function is required](https://img.shields.io/badge/%40dev--note-This%20function%20is%20required-blue)
#
# todo: This function is still a work in progress.
# - [ ] implement arguments to set the locale
# - [ ] implement arguments to set the timezone (or a separate function)
# @noargs
# @nooptions
# @return_code: 13 - failed to set locale.
# @break
##################################################################################
vstacklet::locale::set() {
	vstacklet::shell::text::white "setting locale to en_US.UTF-8 ..."
	# @script-note: locales (and language-pack-en-base on Ubuntu) come in the one package install
	if [[ ${distro,,} == "debian" ]]; then
		sed -i 's/^# *\(en_US.UTF-8 UTF-8\)/\1/' /etc/locale.gen || vstacklet::error::display 13
		vstacklet::log locale-gen
	else
		vstacklet::log locale-gen en_US.UTF-8
	fi
	vstacklet::log update-locale LANG=en_US.UTF-8 LANGUAGE=en_US.UTF-8
	declare -xg LANGUAGE="en_US.UTF-8"
}

##################################################################################
# @name: vstacklet::permissions::adjust (27)
# @description: Adjust permissions for the web root. [see function](https://github.com/JMSDOnline/vstacklet/blob/main/setup/lib/system.sh)
#
# notes:
# - Permissions are adjusted based the following variables:
#   - adjustments are made to the assigned web root on the `-wr | --web-root`
#    option
#   - adjustments are made to the default web root of `/var/www/html/vsapp`
#   if the `-wr | --web-root` option is not used
# - permissions are adjusted to the following:
#   - `www-data:www-data` (user:group)
#   - `755` (directory)
#   - `644` (file)
#   - `g+rw` (group read/write)
#   - `g+s` (group sticky)
#   - `600` for `public/wp-config.php` when it exists (it holds the database password; owner www-data, the PHP-FPM user)
# @nooptions
# @noargs
# @break
##################################################################################
vstacklet::permissions::adjust() {
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white "adjusting permissions ... "
	chown -R www-data:www-data "${web_root:-/var/www/html/vsapp}"
	chmod -R 755 "${web_root:-/var/www/html/vsapp}"
	find "${web_root:-/var/www/html/vsapp}" -type f -exec chmod 644 {} +
	chmod -R g+rw "${web_root:-/var/www/html/vsapp}"
	find "${web_root:-/var/www/html/vsapp}" -type d -exec chmod g+s {} +
	if [[ -f "${web_root:-/var/www/html/vsapp}/public/wp-config.php" ]]; then
		chmod 600 "${web_root:-/var/www/html/vsapp}/public/wp-config.php"
	fi
}
