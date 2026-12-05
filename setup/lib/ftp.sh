#!/usr/bin/env bash
##################################################################################
# <START METADATA>
# @file_name: ftp.sh
# @version: 4.2.0
# @description: The FTPS server (-ftp): vsftpd with TLS required for every login and transfer, one login kept to the web root.
#
# @project_name: vstacklet
#
# @path: setup/lib/ftp.sh
#
# @brief: The FTPS server (-ftp): vsftpd with TLS required for every login and transfer, one login kept to the web root. Sourced by setup/vstacklet-server-stack.sh through its loader; defines functions only, nothing runs at load time.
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
# @name: vstacklet::ftp::pins
# @description: Where the FTPS server's settings go and the passive ports it uses. vsftpd comes from the release's own archive; vStacklet's settings live in their own folder and reach vsftpd through a systemd drop-in, so the package's /etc/vsftpd.conf is never used or changed.
##################################################################################
vstacklet::ftp::pins() {
	# @script-note: the settings, the certificate and the login list (root only), the PAM service that checks the one login, the systemd drop-in that points vsftpd at the settings, the passive ports the firewall opens, the generated password, vsftpd's log (read by fail2ban) and what the install did (read by the rollback)
	declare -g VSTACKLET_FTP_DIR="/etc/vstacklet/ftp"
	declare -g VSTACKLET_FTP_PAM="/etc/pam.d/vstacklet-ftp"
	declare -g VSTACKLET_FTP_DROPIN="/etc/systemd/system/vsftpd.service.d"
	declare -g VSTACKLET_FTP_PASV_MIN="40000"
	declare -g VSTACKLET_FTP_PASV_MAX="40099"
	declare -g VSTACKLET_FTP_PW="/root/vstacklet-ftp.pw"
	declare -g VSTACKLET_FTP_LOG="/var/log/vsftpd.log"
	declare -g VSTACKLET_FTP_STATE="/etc/vstacklet/ftp/state"
}

##################################################################################
# @name: vstacklet::ftp::gate
# @description: Called by the gate, before any change, with -ftp: refuses a server that already has an FTP server, a listener on the FTPS port or a passive port, or the paths -ftp writes; needs openssl for the certificate. Then shows the warning the owner reads before the install begins.
##################################################################################
vstacklet::ftp::gate() {
	vstacklet::ftp::pins
	local pkg p st port="${ftp_port:-21}"
	# @script-note: any state but not-installed counts, so a server package removed with its settings left (config-files) is refused too: the rollback's purge would remove those settings
	for pkg in vsftpd proftpd-core proftpd-basic pure-ftpd pure-ftpd-common; do
		st="$(dpkg-query -W -f='${db:Status-Status}' "${pkg}" 2>/dev/null)"
		[[ -n ${st} && ${st} != "not-installed" ]] && vstacklet::gate::refuse "an FTP server (${pkg}) is or was installed on this server (dpkg: ${st}; apt-get purge ${pkg} removes what is left). -ftp installs vsftpd on fresh servers only."
	done
	# @script-note: the vsftpd package creates the system user and group ftp, and on Debian 12 and Ubuntu 24.04 its removal deletes them, so an ftp account already on the server would be lost at a rollback
	getent passwd ftp >/dev/null 2>&1 && vstacklet::gate::refuse "a user named ftp already exists; the vsftpd package creates it, and -ftp installs on fresh servers only."
	getent group ftp >/dev/null 2>&1 && vstacklet::gate::refuse "a group named ftp already exists; the vsftpd package creates it, and -ftp installs on fresh servers only."
	command -v ss >/dev/null 2>&1 || vstacklet::gate::refuse "the ss command (iproute2) is missing, so the FTPS ports cannot be checked."
	[[ -n $(ss -Hltn "sport = :${port}" 2>/dev/null) ]] && vstacklet::gate::refuse "port ${port}, where -ftp serves FTPS, is already in use on this server."
	[[ -n $(ss -Hltn "sport >= :${VSTACKLET_FTP_PASV_MIN} and sport <= :${VSTACKLET_FTP_PASV_MAX}" 2>/dev/null) ]] && vstacklet::gate::refuse "a port from ${VSTACKLET_FTP_PASV_MIN} to ${VSTACKLET_FTP_PASV_MAX}, which -ftp uses for transfers, is already in use on this server."
	for p in "${VSTACKLET_FTP_DIR}" "${VSTACKLET_FTP_PAM}" "${VSTACKLET_FTP_DROPIN}"; do
		[[ -e ${p} || -L ${p} ]] && vstacklet::gate::refuse "${p} already exists; -ftp writes it on fresh servers only."
	done
	[[ -z ${ftp_password-} && (-e ${VSTACKLET_FTP_PW} || -L ${VSTACKLET_FTP_PW}) ]] && vstacklet::gate::refuse "${VSTACKLET_FTP_PW} already exists; -ftp writes the login's generated password there. Move it away, or name a password file with -ftpPw."
	command -v openssl >/dev/null 2>&1 || vstacklet::gate::refuse "openssl is not installed on this server; -ftp needs it for the FTPS certificate. Install it with apt-get install openssl, then run vstacklet again."
	vstacklet::gate::notice "-ftp turns on an FTPS server (vsftpd): FTP with TLS required for every login and transfer, on port ${port}, with ports ${VSTACKLET_FTP_PASV_MIN} to ${VSTACKLET_FTP_PASV_MAX} opened in the firewall for transfers. One login (${ftp_user}) reaches the web root only. SFTP, which your SSH server already offers, is simpler and safer: use it unless a tool needs FTP. vsftpd has a flaw (CVE-2026-119568, open in Debian's and Ubuntu's security trackers when this vStacklet was released; apt changelog vsftpd shows a fix once there is one) that lets someone sharing your internet address take over a transfer. Clients must use explicit FTP over TLS and reuse the login's TLS session for each transfer; Cyberduck's documentation says it cannot, so use SFTP there."
}

##################################################################################
# @name: vstacklet::ftp::fail
# @description: Stops the install with the reason.
# @arg: $1 - the reason
##################################################################################
vstacklet::ftp::fail() {
	vstacklet::apt::fail "FTPS: $1"
}

##################################################################################
# @name: vstacklet::ftp::prepare (5.a)
# @description: With -ftp, after the record and before the package install: writes vsftpd's settings, its certificate and its PAM service, and the systemd drop-in that starts vsftpd with them, so the first start of the package's service already requires TLS and accepts no login (the login list is empty until the login step).
#
# notes:
# - the settings: /etc/vstacklet/ftp/vsftpd.conf (root, 600); TLS required for every login and every transfer (anonymous logins off, SSL 2, SSL 3 and TLS 1.0 off, TLS 1.2 ciphers with forward secrecy only, so TLS 1.1 finds no cipher either), each transfer reusing the login's TLS session, no client certificate asked; passive mode only, on ports 40000 to 40099, with the server's public address when the server sits behind NAT; active mode off
# - the certificate: self-signed, RSA 3072, for the hostname, valid ten years, in /etc/vstacklet/ftp (key 600); the end of the install shows its SHA-256 fingerprint, to compare with the one your FTP client shows the first time
# - the login: one FTPS login that is not a server account; its name and password hash in /etc/vstacklet/ftp/passwd, checked by the PAM service /etc/pam.d/vstacklet-ftp only (pam_pwdfile); it works as www-data, the site's owner, kept to the web root
# @break
##################################################################################
vstacklet::ftp::prepare() {
	[[ -n ${ftp-} ]] || return 0
	vstacklet::ftp::pins
	local d="${VSTACKLET_FTP_DIR}" cn pub pasv="" sys="absent" grp="absent" pwsrc="generated" listen="listen=NO" listen6="listen_ipv6=YES"
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white "preparing the FTPS server's settings before its package is installed ... "
	getent passwd ftp >/dev/null 2>&1 && sys="present"
	getent group ftp >/dev/null 2>&1 && grp="present"
	[[ -n ${ftp_password-} ]] && pwsrc="file"
	# @script-note: the state file comes first, so the rollback knows what -ftp added even when a later step stops the install
	{ install -d -m 0700 "${d}" && printf '%s\n' "port=${ftp_port:-21}" "pasv=${VSTACKLET_FTP_PASV_MIN}-${VSTACKLET_FTP_PASV_MAX}" "user=${ftp_user}" "ftp_system_user=${sys}" "ftp_system_group=${grp}" "password=${pwsrc}" >"${VSTACKLET_FTP_STATE}"; } || vstacklet::ftp::fail "could not write ${VSTACKLET_FTP_STATE}"
	cn="${hostname:-$(hostname -f 2>/dev/null)}"
	[[ ${cn} =~ ^[A-Za-z0-9]([A-Za-z0-9.-]{0,251}[A-Za-z0-9])?$ ]] || cn="$(hostname 2>/dev/null)"
	[[ ${cn} =~ ^[A-Za-z0-9]([A-Za-z0-9.-]{0,251}[A-Za-z0-9])?$ ]] || cn="vstacklet-ftps"
	(umask 077 && openssl req -x509 -newkey rsa:3072 -sha256 -days 3650 -nodes -subj "/CN=${cn}" -addext "subjectAltName=DNS:${cn}${domain:+,DNS:${domain}}" -keyout "${d}/key.pem" -out "${d}/cert.pem" >>"${vslog}" 2>&1) || vstacklet::ftp::fail "could not make the FTPS certificate"
	{ chmod 0600 "${d}/key.pem" && chmod 0644 "${d}/cert.pem"; } || vstacklet::ftp::fail "could not set the certificate's modes"
	# @script-note: behind NAT the server's own address is a private one, and inside TLS no router can rewrite the address a passive reply holds, so vsftpd is told the public one; on a server whose public address is on an interface, vsftpd's own answer is right
	pub="$(vstacklet::tls::addr 4)"
	if [[ -n ${pub} ]] && ! ip -4 -o addr show 2>/dev/null | awk '{sub(/\/.*/, "", $4); print $4}' | grep -qxF -- "${pub}"; then pasv="pasv_address=${pub}"; fi
	# @script-note: one socket for IPv6 and IPv4 where the kernel has IPv6 and maps IPv4 onto it; IPv4 only where IPv6 is off (vsftpd cannot open its IPv6 socket) or bindv6only keeps IPv4 clients off an IPv6 socket
	if [[ ! -e /proc/net/if_inet6 || $(sysctl -n net.ipv6.bindv6only 2>/dev/null) == 1 ]]; then listen="listen=YES" listen6="listen_ipv6=NO"; fi
	# @script-note: the login list and the password file start empty, so no one can sign in before the site exists and the firewall is up; the login step fills them
	{ (umask 077 && : >"${d}/passwd" && : >"${d}/users"); } || vstacklet::ftp::fail "could not write the login files"
	(umask 077 && printf '%s\n' "# vStacklet: FTPS only (FTP with TLS required for every login and transfer); vsftpd reads this file through ${VSTACKLET_FTP_DROPIN}/vstacklet.conf, never /etc/vsftpd.conf." \
		"${listen}" \
		"${listen6}" \
		"listen_port=${ftp_port:-21}" \
		"ftpd_banner=FTPS only: use explicit FTP over TLS." \
		"anonymous_enable=NO" \
		"local_enable=YES" \
		"write_enable=YES" \
		"local_umask=022" \
		"guest_enable=YES" \
		"guest_username=www-data" \
		"virtual_use_local_privs=YES" \
		"pam_service_name=${VSTACKLET_FTP_PAM##*/}" \
		"userlist_enable=YES" \
		"userlist_deny=NO" \
		"userlist_file=${d}/users" \
		"chroot_local_user=YES" \
		"local_root=${web_root:-/var/www/html/vsapp}" \
		"allow_writeable_chroot=YES" \
		"secure_chroot_dir=/var/run/vsftpd/empty" \
		"ssl_enable=YES" \
		"allow_anon_ssl=NO" \
		"force_local_logins_ssl=YES" \
		"force_local_data_ssl=YES" \
		"ssl_sslv2=NO" \
		"ssl_sslv3=NO" \
		"ssl_tlsv1=NO" \
		"ssl_ciphers=ECDHE-RSA-AES256-GCM-SHA384:ECDHE-RSA-AES128-GCM-SHA256:ECDHE-RSA-CHACHA20-POLY1305" \
		"require_ssl_reuse=YES" \
		"ssl_request_cert=NO" \
		"rsa_cert_file=${d}/cert.pem" \
		"rsa_private_key_file=${d}/key.pem" \
		"pasv_enable=YES" \
		"pasv_min_port=${VSTACKLET_FTP_PASV_MIN}" \
		"pasv_max_port=${VSTACKLET_FTP_PASV_MAX}" \
		${pasv:+"${pasv}"} \
		"port_enable=NO" \
		"connect_from_port_20=NO" \
		"max_per_ip=10" \
		"xferlog_enable=YES" \
		"xferlog_std_format=NO" \
		"vsftpd_log_file=${VSTACKLET_FTP_LOG}" \
		"use_localtime=NO" >"${d}/vsftpd.conf") || vstacklet::ftp::fail "could not write ${d}/vsftpd.conf"
	# @script-note: the one login, checked against vStacklet's own password file; no server account, so the login opens no SSH session, shell or tunnel, and the server's accounts cannot sign in over FTP
	printf '%s\n' "# vStacklet: the FTPS login, checked against ${d}/passwd only" \
		"auth required pam_pwdfile.so pwdfile=${d}/passwd" \
		"account required pam_permit.so" \
		"session required pam_permit.so" \
		"password required pam_deny.so" >"${VSTACKLET_FTP_PAM}" || vstacklet::ftp::fail "could not write ${VSTACKLET_FTP_PAM}"
	chmod 0644 "${VSTACKLET_FTP_PAM}" || vstacklet::ftp::fail "could not set the mode of ${VSTACKLET_FTP_PAM}"
	{ install -d -m 0755 "${VSTACKLET_FTP_DROPIN}" && printf '%s\n' "# vStacklet: vsftpd runs with vStacklet's FTPS settings, its log in UTC (fail2ban reads it as UTC)" "[Service]" "Environment=TZ=UTC" "ExecStart=" "ExecStart=/usr/sbin/vsftpd ${d}/vsftpd.conf" >"${VSTACKLET_FTP_DROPIN}/vstacklet.conf" && chmod 0644 "${VSTACKLET_FTP_DROPIN}/vstacklet.conf"; } || vstacklet::ftp::fail "could not write the systemd drop-in"
	vstacklet::log systemctl daemon-reload
}

##################################################################################
# @name: vstacklet::ftp::set (18)
# @description: With -ftp: checks that vsftpd runs with vStacklet's settings and listens on its port, and makes its log for fail2ban. Without -ftp nothing is installed and nothing listens for FTP.
# @option: $1 - `-ftp | --ftp` (optional) (takes no arguments): FTPS only, off by default
# @option: $2 - `-ftpP | --ftp_port` (optional) (takes one argument): the FTPS port (default 21)
# @option: $3 - `-ftpU | --ftp_user` (needed with -ftp) (takes one argument): the FTPS login's name
# @option: $4 - `-ftpPw | --ftp_password` (optional) (takes one argument): a file holding the login's password (owned by root, mode 600 or 400); left out, one is generated into /root/vstacklet-ftp.pw
# @example: vstacklet -nginx -ftp -ftpU siteftp
# @example: vstacklet -nginx -ftp -ftpU siteftp -ftpPw /root/ftp-login.pw -ftpP 2121
# @null
# @break
##################################################################################
vstacklet::ftp::set() {
	[[ -n ${ftp-} ]] || return 0
	vstacklet::ftp::pins
	local port="${ftp_port:-21}" i
	vstacklet::shell::text::white "checking the FTPS server (vsftpd) on port ${port} ... "
	if [[ ! -e ${VSTACKLET_FTP_LOG} ]]; then install -m 0640 -o root -g adm /dev/null "${VSTACKLET_FTP_LOG}" || vstacklet::ftp::fail "could not make ${VSTACKLET_FTP_LOG}"; fi
	[[ $(systemctl show -P ExecStart vsftpd 2>/dev/null) == *"/usr/sbin/vsftpd ${VSTACKLET_FTP_DIR}/vsftpd.conf"* ]] || vstacklet::ftp::fail "vsftpd is not set to start with ${VSTACKLET_FTP_DIR}/vsftpd.conf"
	# @script-note: a restart here makes sure the running vsftpd is the one started with vStacklet's settings
	vstacklet::log systemctl restart vsftpd || vstacklet::ftp::fail "vsftpd did not start (journalctl -u vsftpd says why)"
	for i in {1..20}; do
		[[ -n $(ss -Hltn "sport = :${port}" 2>/dev/null) ]] && break
		sleep 0.5
	done
	[[ -n $(ss -Hltn "sport = :${port}" 2>/dev/null) ]] || vstacklet::ftp::fail "vsftpd does not listen on port ${port}"
	vstacklet::log systemctl enable vsftpd
}

##################################################################################
# @name: vstacklet::ftp::login (36.1)
# @description: With -ftp, after the site is in place: makes the one FTPS login (its password from -ftpPw, or generated into /root/vstacklet-ftp.pw, root only), restarts vsftpd so it reads the login list, and shows how to connect, with the certificate's fingerprint. The password reaches openssl on stdin only and is stored only as its SHA-512 crypt hash.
##################################################################################
vstacklet::ftp::login() {
	[[ -n ${ftp-} ]] || return 0
	vstacklet::ftp::pins
	local d="${VSTACKLET_FTP_DIR}" wr="${web_root:-/var/www/html/vsapp}" pw hash tmp fp where
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white "making the FTPS login ${ftp_user} ... "
	[[ -d ${wr} ]] || vstacklet::ftp::fail "the web root ${wr} is missing"
	if [[ -n ${ftp_password-} ]]; then
		pw="${ftp_password}" where="the file you named with -ftpPw"
	else
		pw="$(openssl rand -base64 48 | tr -dc 'A-Za-z0-9' | head -c 24)"
		[[ ${pw} =~ ^[A-Za-z0-9]{24}$ ]] || vstacklet::ftp::fail "could not generate the password"
		tmp="$(umask 077 && mktemp "${VSTACKLET_FTP_PW}.XXXXXX")" || vstacklet::ftp::fail "could not write ${VSTACKLET_FTP_PW}"
		{ printf '%s\n' "${pw}" >"${tmp}" && mv -f "${tmp}" "${VSTACKLET_FTP_PW}"; } || vstacklet::ftp::fail "could not write ${VSTACKLET_FTP_PW}"
		where="${VSTACKLET_FTP_PW} (root only)"
	fi
	hash="$(printf '%s\n' "${pw}" | openssl passwd -6 -stdin 2>>"${vslog}")"
	unset pw ftp_password
	[[ ${hash} =~ ^\$6\$[./A-Za-z0-9]{1,16}\$[./A-Za-z0-9]{86}$ ]] || vstacklet::ftp::fail "could not hash the password"
	tmp="$(umask 077 && mktemp "${d}/.passwd.XXXXXX")" || vstacklet::ftp::fail "could not write the login"
	{ printf '%s:%s\n' "${ftp_user}" "${hash}" >"${tmp}" && mv -f "${tmp}" "${d}/passwd"; } || vstacklet::ftp::fail "could not write the login"
	tmp="$(umask 077 && mktemp "${d}/.users.XXXXXX")" || vstacklet::ftp::fail "could not write the login list"
	{ printf '%s\n' "${ftp_user}" >"${tmp}" && mv -f "${tmp}" "${d}/users"; } || vstacklet::ftp::fail "could not write the login list"
	# @script-note: vsftpd reads the login list when it starts, so it restarts once the login is in place
	vstacklet::log systemctl restart vsftpd || vstacklet::ftp::fail "vsftpd did not restart with the login (journalctl -u vsftpd says why)"
	fp="$(openssl x509 -in "${d}/cert.pem" -noout -fingerprint -sha256 2>/dev/null | cut -d= -f2)"
	declare -g vs_ftp_fingerprint="${fp}"
	vstacklet::shell::text::green "FTPS login ${ftp_user} made: it reaches ${wr} only and writes as www-data, the site's owner; its password is in ${where}."
	vstacklet::shell::text::white " - connect with an FTPS client that reuses the login's TLS session for each transfer: host your server's name or address, port ${ftp_port:-21}, protocol FTP with explicit TLS (explicit FTPS), user ${ftp_user}"
	vstacklet::shell::text::white " - the first time, your client shows the server's certificate (self-signed): accept it only if its SHA-256 fingerprint is ${fp:-unknown}"
}
