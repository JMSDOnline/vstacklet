#!/usr/bin/env bash
##################################################################################
# <START METADATA>
# @file_name: mail.sh
# @version: 4.2.0
# @description: sendmail on the server itself only (-sendmail).
#
# @project_name: vstacklet
#
# @path: setup/lib/mail.sh
#
# @brief: sendmail on the server itself only (-sendmail). Sourced by setup/vstacklet-server-stack.sh through its loader; defines functions only, nothing runs at load time.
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
# @name: vstacklet::sendmail::pins
# @description: What -sendmail sets up. sendmail comes from the release's own archive and listens on the loopback address only: port 25, where the server's own programs hand it mail, and the submission port (587, or the -sendmailP port). vStacklet's state file says what was on the server before, for the rollback.
##################################################################################
vstacklet::sendmail::pins() {
	declare -g VSTACKLET_SM_DIR="/etc/vstacklet/sendmail"
	declare -g VSTACKLET_SM_STATE="/etc/vstacklet/sendmail/state"
	declare -g VSTACKLET_SM_MC="/etc/mail/sendmail.mc"
	declare -g VSTACKLET_SM_PORT="${sendmail_port:-587}"
}

##################################################################################
# @name: vstacklet::sendmail::fqdn
# @description: Prints the name sendmail will know the server by: the -hn name, which the installer sets before sendmail is configured, or else the server's own fully qualified name.
##################################################################################
vstacklet::sendmail::fqdn() {
	if [[ -n ${hostname-} ]]; then printf '%s\n' "${hostname}"; else timeout 10 hostname --fqdn 2>/dev/null; fi
}

##################################################################################
# @name: vstacklet::sendmail::gate
# @description: Called by the gate, before any change, with -sendmail: refuses a server that has or had another mail server, sendmail's accounts or folders, a listener on port 25 or the submission port, or no fully qualified name (sendmail waits on every start without one, and local mail is not delivered: seen on all three tested releases). Then shows the notice the owner reads before the install begins.
##################################################################################
vstacklet::sendmail::gate() {
	vstacklet::sendmail::pins
	local pkg st u p name
	# @script-note: any state but not-installed counts, so a mail server removed with its settings left (config-files) is refused too
	for pkg in sendmail-base sendmail-bin exim4-base exim4-config postfix msmtp-mta dma nullmailer opensmtpd courier-mta ssmtp; do
		st="$(dpkg-query -W -f='${db:Status-Status}' "${pkg}" 2>/dev/null)"
		[[ -n ${st} && ${st} != "not-installed" ]] && vstacklet::gate::refuse "a mail server (${pkg}) is or was installed on this server (dpkg: ${st}; apt-get purge ${pkg} removes what is left). -sendmail installs sendmail on servers with no other mail server."
	done
	for u in smmta smmsp; do
		getent passwd "${u}" >/dev/null 2>&1 && vstacklet::gate::refuse "a user named ${u} already exists; the sendmail package creates it, and -sendmail installs on fresh servers only."
		getent group "${u}" >/dev/null 2>&1 && vstacklet::gate::refuse "a group named ${u} already exists; the sendmail package creates it, and -sendmail installs on fresh servers only."
	done
	for p in /etc/mail /usr/sbin/sendmail /var/spool/mqueue /var/spool/mqueue-client /var/lib/sendmail "${VSTACKLET_SM_DIR}"; do
		[[ -e ${p} || -L ${p} ]] && vstacklet::gate::refuse "${p} already exists; -sendmail installs sendmail on servers with no other mail program."
	done
	command -v ss >/dev/null 2>&1 || vstacklet::gate::refuse "the ss command (iproute2) is missing, so the mail ports cannot be checked."
	for p in 25 "${VSTACKLET_SM_PORT}"; do
		[[ -n $(ss -Hltn "sport = :${p}" 2>/dev/null) ]] && vstacklet::gate::refuse "port ${p}, where -sendmail's sendmail listens (on this server only), is already in use."
	done
	name="$(vstacklet::sendmail::fqdn)"
	if [[ ${name} != *.* || ${#name} -gt 253 || ! ${name} =~ ^([A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?\.)+[A-Za-z]{2,63}$ ]]; then
		vstacklet::gate::refuse "sendmail needs this server's fully qualified name (such as server.example.com), and the name found is '${name:-none}'. Add -hn with one (for example -hn server.example.com). Without it, sendmail waits on every start and local mail is not delivered."
	fi
	# @script-note: sendmail keeps mail for its own names on the server, so an -e address at the server's name, or at localhost, would never leave it
	p="${email##*@}" p="${p,,}"
	if [[ ${p} == "${name,,}" || ${p} == localhost.* ]]; then
		vstacklet::gate::refuse "-e ${email} is at this server's own name (${name}) or at localhost, and sendmail keeps mail for those names on the server, so it would never reach you. Use an address at another domain, or give the server another name with -hn."
	fi
	vstacklet::gate::notice "-sendmail installs sendmail from your release's archive (on Ubuntu from universe), listening on this server only (127.0.0.1, ports 25 and ${VSTACKLET_SM_PORT}): the server can send its own mail, and mail for root goes to ${email}. Nothing outside can send mail through it. Many hosting providers block outgoing port 25, and mail sent straight from a server may be refused or marked as spam; your mail provider's SMTP service (for WordPress, an SMTP plugin) is the usual route for a site's mail."
}

##################################################################################
# @name: vstacklet::sendmail::fail
# @description: Stops the install with the reason.
# @arg: $1 - the reason
##################################################################################
vstacklet::sendmail::fail() {
	vstacklet::apt::fail "sendmail: $1"
}

##################################################################################
# @name: vstacklet::sendmail::prepare (5.b)
# @description: With -sendmail, after the record and before the package install: writes vStacklet's state file, so the rollback knows sendmail's accounts were not on the server before (the gate refuses them), even when a later step stops the install.
##################################################################################
vstacklet::sendmail::prepare() {
	[[ -n ${sendmail-} ]] || return 0
	vstacklet::sendmail::pins
	{ install -d -m 0700 "${VSTACKLET_SM_DIR}" && printf '%s\n' "port=${VSTACKLET_SM_PORT}" "smmta=absent" "smmsp=absent" >"${VSTACKLET_SM_STATE}"; } || vstacklet::sendmail::fail "could not write ${VSTACKLET_SM_STATE}"
	# @script-note: the -hn name is set after the package step, and sendmail's first start inside it waits for a fully qualified name until it gives up, so the screen would look stuck
	if [[ -n ${hostname-} && $(timeout 10 hostname --fqdn 2>/dev/null) != *.* ]]; then
		vstacklet::shell::text::white "this server's current name has no domain part, so sendmail's first start inside the package step waits about a minute before it goes on; the -hn name (${hostname-}) is set after that step."
	fi
}

##################################################################################
# @name: vstacklet::sendmail::set (35)
# @description: With -sendmail: keeps sendmail on the loopback address only, moves its submission port to the -sendmailP port, sends mail for root to the -e address, rebuilds sendmail's settings and checks what it listens on. Without -sendmail nothing is installed and nothing listens for mail.
#
# notes:
# - sendmail comes from the release's archive (the sendmail package, with libsasl2-modules for a relay that asks for a login); Debian's and Ubuntu's sendmail.mc already binds both listeners to 127.0.0.1, and this step refuses to go on if any listener is bound elsewhere
# - /etc/aliases: on a server with none (or an empty one), the usual system names (postmaster, webmaster, abuse and others) go to root and root goes to the -e address; an existing file keeps its lines and only root's line is set
# - the settings are rebuilt from /etc/mail/sendmail.mc with make in /etc/mail, as Debian's sendmail README describes
# @option: $1 - `-sendmail | --sendmail` (optional) (takes no arguments): sendmail on this server only; needs -e
# @option: $2 - `-sendmailP | --sendmail_port` (optional) (takes one argument): the submission port on 127.0.0.1 (default 587)
# @option: $3 - `-e | --email` (needed with -sendmail) (takes one argument): the address mail for root goes to
# @example: vstacklet -hn server.example.com -nginx -sendmail -e you@example.com
# @example: vstacklet -hn server.example.com -nginx -sendmail -e you@example.com -sendmailP 2587
# @null
# @break
##################################################################################
vstacklet::sendmail::set() {
	[[ -n ${sendmail-} ]] || return 0
	vstacklet::sendmail::pins
	local mc="${VSTACKLET_SM_MC}" port="${VSTACKLET_SM_PORT}" bad i out
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white "configuring sendmail on this server only (127.0.0.1, ports 25 and ${port}) ... "
	[[ -f ${mc} && ! -L ${mc} ]] || vstacklet::sendmail::fail "${mc} is missing"
	# @script-note: the package's two listeners, MTA-v4 on port 25 and MSP-v4 on the submission port, both on 127.0.0.1; any other active listener line (an IPv6 or all-address one) stops the install
	bad="$(grep -E '^[[:space:]]*DAEMON_OPTIONS' "${mc}" | grep -vE "Name=(MTA|MSP)-v4,.*Addr=127\.0\.0\.1'")"
	[[ -z ${bad} ]] || vstacklet::sendmail::fail "${mc} has a listener that is not on 127.0.0.1: ${bad}"
	[[ $(grep -cE "^DAEMON_OPTIONS\(\`Family=inet, +Name=MTA-v4, +Port=smtp, +Addr=127\.0\.0\.1'\)" "${mc}") == 1 ]] || vstacklet::sendmail::fail "${mc} does not have the package's port 25 listener on 127.0.0.1"
	[[ $(grep -cE "^DAEMON_OPTIONS\(\`Family=inet, +Name=MSP-v4, +Port=submission, +M=Ea, +Addr=127\.0\.0\.1'\)" "${mc}") == 1 ]] || vstacklet::sendmail::fail "${mc} does not have the package's submission listener on 127.0.0.1"
	if [[ ${port} != 587 ]]; then
		sed -i -E "/^DAEMON_OPTIONS\(\`Family=inet, +Name=MSP-v4,/s/Port=submission, /Port=${port}, /" "${mc}" || vstacklet::sendmail::fail "could not set the submission port in ${mc}"
		[[ $(grep -cE "^DAEMON_OPTIONS\(\`Family=inet, +Name=MSP-v4, +Port=${port}, +M=Ea, +Addr=127\.0\.0\.1'\)" "${mc}") == 1 ]] || vstacklet::sendmail::fail "the submission port in ${mc} is not ${port}"
	fi
	# @script-note: mail for root goes to the -e address; a fresh server's /etc/aliases is missing or empty, so the usual system names are pointed at root first
	if [[ ! -s /etc/aliases ]]; then
		printf '%s\n' "# vStacklet (-sendmail): mail for these names goes to root, and root's to the address given with -e. Run newaliases after editing." "mailer-daemon: postmaster" "postmaster: root" "nobody: root" "hostmaster: root" "usenet: root" "news: root" "webmaster: root" "www: root" "ftp: root" "abuse: root" "noc: root" "security: root" "root: ${email}" >/etc/aliases || vstacklet::sendmail::fail "could not write /etc/aliases"
	else
		# @script-note: an existing root entry (any case, with the lines that continue it, which begin with white space) is commented out, and the new one added at the end
		if ! { awk -v e="${email}" 'in_root && /^[ \t]/ { print "# vStacklet (-sendmail): " $0; next } { in_root = 0 } tolower($0) ~ /^root[ \t]*:/ { print "# vStacklet (-sendmail): " $0; in_root = 1; next } { print } END { print "root: " e }' /etc/aliases >/etc/aliases.vstacklet && cat /etc/aliases.vstacklet >/etc/aliases && rm -f /etc/aliases.vstacklet; }; then
			vstacklet::sendmail::fail "could not set root's entry in /etc/aliases"
		fi
	fi
	chmod 0644 /etc/aliases || vstacklet::sendmail::fail "could not set /etc/aliases's mode"
	vstacklet::log make -C /etc/mail || vstacklet::sendmail::fail "could not rebuild sendmail's settings (make -C /etc/mail)"
	vstacklet::log newaliases || vstacklet::sendmail::fail "newaliases failed"
	vstacklet::log systemctl restart sendmail || vstacklet::sendmail::fail "sendmail did not start (journalctl -u sendmail says why)"
	vstacklet::log systemctl enable sendmail
	for i in {1..30}; do
		[[ -n $(ss -Hltn "sport = :25" 2>/dev/null) && -n $(ss -Hltn "sport = :${port}" 2>/dev/null) ]] && break
		sleep 0.5
	done
	# @script-note: every socket sendmail listens on must be on 127.0.0.1, ports 25 and the submission port
	out="$(ss -Hltnp 2>/dev/null | grep -F '"sendmail' | awk '{print $4}' | sort -u | tr '\n' ' ')"
	[[ ${out} == "127.0.0.1:${port} 127.0.0.1:25 " || ${out} == "127.0.0.1:25 127.0.0.1:${port} " ]] || vstacklet::sendmail::fail "sendmail listens on '${out% }', not 127.0.0.1 ports 25 and ${port} only"
	# @script-note: sendmail's own check of where mail for root goes; it sends nothing
	out="$(timeout 60 sendmail -bv root 2>&1)"
	[[ ${out,,} == *"deliverable: mailer esmtp, "*", user ${email,,}"* && $(grep -c 'deliverable' <<<"${out}") == 1 ]] || vstacklet::sendmail::fail "mail for root does not leave the server for ${email} (sendmail -bv root says where it goes)"
	vstacklet::shell::text::green "sendmail listens on this server only (127.0.0.1, ports 25 and ${port}); mail for root goes to ${email}."
}
