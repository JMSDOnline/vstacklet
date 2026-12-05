#!/usr/bin/env bash
##################################################################################
# <START METADATA>
# @file_name: ssh.sh
# @version: 4.2.0
# @description: Moves the SSH port (-ssh), with checks before and after and the previous settings put back if one fails.
#
# @project_name: vstacklet
#
# @path: setup/lib/ssh.sh
#
# @brief: Moves the SSH port (-ssh), with checks before and after and the previous settings put back if one fails. Sourced by setup/vstacklet-server-stack.sh through its loader; defines functions only, nothing runs at load time.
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

vstacklet::ssh::restart() {
	if systemctl is-enabled --quiet ssh.socket 2>/dev/null || systemctl is-active --quiet ssh.socket 2>/dev/null; then
		vstacklet::log::try systemctl daemon-reload && vstacklet::log::try systemctl restart ssh.socket
	else
		vstacklet::log::try systemctl restart ssh.service
	fi
}
vstacklet::ssh::listening() {
	local i
	for i in {1..20}; do
		[[ -n "$(ss -Hltn "sport = :$1" 2>/dev/null)" ]] && return 0
		sleep 0.5
	done
	return 1
}

##################################################################################
# @name: vstacklet::ssh::set (17)
# @description: Moves SSH to the -ssh port (when -ssh is not given,
# nothing changes). Sets the Port line in /etc/ssh/sshd_config, or adds
# one when it has none, checks it with sshd -t and that sshd -T names
# the port, then restarts SSH: where sshd starts from ssh.socket (as on
# Ubuntu 24.04 and 26.04) it reloads systemd, so sshd-socket-generator
# writes the new port into the socket's listen lines, and restarts the
# socket; otherwise it restarts ssh.service. Open sessions stay. When a
# check fails or sshd does not listen on the port, the previous
# sshd_config is put back and SSH restarted on it before the installer
# stops. The firewall and fail2ban, set up after this step, follow the
# new port.
# @option: $1 - `-ssh | --ssh_port` (optional) (takes one argument)
# @arg: $2 - `[port]` - the port to set for ssh
# @example: vstacklet -ssh 2222
# @example: vstacklet --ssh_port 2222
# @null
# @return_code: 7 - failed to set SSH port.
# @return_code: 8 - failed to restart SSH daemon service.
# @break
##################################################################################
vstacklet::ssh::set() {
	[[ -n ${ssh_port} ]] || return 0
	local config=/etc/ssh/sshd_config saved="${vstacklet_base_path}/config/system/sshd_config" others="" p
	local -a ports=()
	vstacklet::shell::text::white "setting ssh port to ${ssh_port} ... "
	cp -f "${config}" "${saved}" || vstacklet::error::display 7
	if grep -qE '^[[:space:]#]*Port[[:space:]]' "${config}"; then
		sed -i -E "s/^[[:space:]#]*Port[[:space:]].*/Port ${ssh_port}/" "${config}" || vstacklet::error::display 7
	else
		sed -i "1i Port ${ssh_port}" "${config}" || vstacklet::error::display 7
	fi
	mapfile -t ports < <(sshd -T 2>/dev/null | awk '$1 == "port" {print $2}')
	if ! sshd -t >>"${vslog}" 2>&1 || [[ " ${ports[*]} " != *" ${ssh_port} "* ]]; then
		cp -f "${saved}" "${config}"
		vstacklet::shell::text::error "sshd does not take Port ${ssh_port} from ${config} (sshd -t or sshd -T, see the log); the previous sshd_config is put back."
		vstacklet::error::display 7
	fi
	for p in "${ports[@]}"; do [[ ${p} != "${ssh_port}" ]] && others+="${p} "; done
	[[ -n ${others} ]] && vstacklet::shell::text::yellow "sshd is also set to port ${others% } by a file in /etc/ssh/sshd_config.d; it keeps listening there, and the firewall and fail2ban cover it too."
	if ! vstacklet::ssh::restart || ! vstacklet::ssh::listening "${ssh_port}"; then
		cp -f "${saved}" "${config}"
		vstacklet::ssh::restart
		vstacklet::shell::text::error "sshd is not listening on port ${ssh_port} after the restart; the previous sshd_config is put back and SSH restarted on it."
		vstacklet::error::display 8
	fi
	return 0
}
