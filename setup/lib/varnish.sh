#!/usr/bin/env bash
##################################################################################
# <START METADATA>
# @file_name: varnish.sh
# @version: 4.2.0
# @description: Varnish 9.1 LTS from the vendor's repository between Nginx and the site, on the server itself only (-varnish).
#
# @project_name: vstacklet
#
# @path: setup/lib/varnish.sh
#
# @brief: Varnish 9.1 LTS from the vendor's repository between Nginx and the site, on the server itself only (-varnish). Sourced by setup/vstacklet-server-stack.sh through its loader; defines functions only, nothing runs at load time.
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
# @name: vstacklet::varnish::pins
# @description: What -varnish sets up. Varnish 9.1 LTS comes from the vendor's repository (its key pinned in the apt module) and runs on the loopback address only: nginx keeps the HTTP and HTTPS ports and passes every request to Varnish, and Varnish's backend is the site's own nginx block on the loopback address. vStacklet's VCL, the admin secret and a systemd drop-in are written before the package is installed, so the package's first start already uses them.
##################################################################################
vstacklet::varnish::pins() {
	declare -g VSTACKLET_VARNISH_DIR="/etc/varnish"
	declare -g VSTACKLET_VARNISH_VCL="/etc/varnish/vstacklet.vcl"
	declare -g VSTACKLET_VARNISH_SECRET="/etc/varnish/secret"
	declare -g VSTACKLET_VARNISH_DROPIN="/etc/systemd/system/varnish.service.d"
	declare -g VSTACKLET_VARNISH_STATE="/etc/vstacklet/varnish/state"
	declare -g VSTACKLET_VARNISH_PORT="${varnish_port:-6081}"
	# @script-note: the admin port, the listener that alone accepts PURGE, and the site block Varnish fetches from, all on the loopback address
	declare -g VSTACKLET_VARNISH_ADMIN="6082"
	declare -g VSTACKLET_VARNISH_PURGE="6091"
	declare -g VSTACKLET_VARNISH_BACKEND="8080"
}

##################################################################################
# @name: vstacklet::varnish::gate
# @description: Called by the gate, before any change, with -varnish: refuses a server that has or had Varnish, its accounts or folders, or a listener on one of the loopback ports -varnish uses. Then shows the notice the owner reads before the install begins.
##################################################################################
vstacklet::varnish::gate() {
	vstacklet::varnish::pins
	local pkg st p u
	# @script-note: the library's package name follows its soname (libvarnishapi2 for 6.x, libvarnishapi3 since 7.0), so every libvarnishapi package dpkg knows counts
	for pkg in varnish varnish-dev varnish-modules varnish-plus $(dpkg-query -W -f='${binary:Package}\n' 'libvarnishapi*' 2>/dev/null); do
		st="$(dpkg-query -W -f='${db:Status-Status}' "${pkg}" 2>/dev/null)"
		[[ ${st} == "installed" ]] && vstacklet::gate::refuse "${pkg} is already installed on this server; -varnish installs Varnish on servers without it."
		[[ -n ${st} && ${st} != "not-installed" && ${st} != "installed" ]] && vstacklet::gate::refuse "${pkg} was installed on this server and left its settings (dpkg: ${st}; apt-get purge ${pkg} removes them). -varnish installs Varnish on servers without it."
	done
	# @script-note: the package adds these accounts and its purge keeps them; ones already on the server would be taken for the install's at a rollback
	for u in varnish vcache varnishlog; do
		getent passwd "${u}" >/dev/null 2>&1 && vstacklet::gate::refuse "a user named ${u} already exists; the Varnish package creates it, and -varnish installs on fresh servers only."
	done
	getent group varnish >/dev/null 2>&1 && vstacklet::gate::refuse "a group named varnish already exists; the Varnish package creates it, and -varnish installs on fresh servers only."
	# @script-note: a unit file in /etc/systemd/system (3.x copied one there, and no package removes it) would sit under vStacklet's drop-in
	for p in "${VSTACKLET_VARNISH_DIR}" /var/lib/varnish /var/log/varnish "${VSTACKLET_VARNISH_DROPIN}" /etc/systemd/system/varnish.service /etc/default/varnish /etc/vstacklet/varnish; do
		[[ -e ${p} || -L ${p} ]] && vstacklet::gate::refuse "${p} already exists; -varnish installs Varnish on servers without it."
	done
	command -v ss >/dev/null 2>&1 || vstacklet::gate::refuse "the ss command (iproute2) is missing, so the Varnish ports cannot be checked."
	for p in "${VSTACKLET_VARNISH_PORT}" "${VSTACKLET_VARNISH_ADMIN}" "${VSTACKLET_VARNISH_PURGE}" "${VSTACKLET_VARNISH_BACKEND}"; do
		[[ -n $(ss -Hltn "sport = :${p}" 2>/dev/null) ]] && vstacklet::gate::refuse "port ${p}, which -varnish uses on this server only, is already in use."
	done
	vstacklet::gate::notice "-varnish installs Varnish 9.1 LTS from the vendor's repository (supported until 2028-04-30), on this server only: nginx keeps ports ${http_port:-80} and ${https_port:-443} and passes every request to Varnish (127.0.0.1, port ${VSTACKLET_VARNISH_PORT}), which fetches pages from the site on 127.0.0.1 port ${VSTACKLET_VARNISH_BACKEND}. Its admin port (${VSTACKLET_VARNISH_ADMIN}) asks for the secret in ${VSTACKLET_VARNISH_SECRET}, and PURGE is accepted only on port ${VSTACKLET_VARNISH_PURGE}. The package brings a C compiler (gcc), which Varnish uses to build its rules. A request with any cookie, and a page that sets one, is not cached."
}

##################################################################################
# @name: vstacklet::varnish::fail
# @description: Stops the install with the reason, after stopping Varnish and keeping it from starting at boot.
# @arg: $1 - the reason
##################################################################################
vstacklet::varnish::fail() {
	systemctl disable --now varnish >/dev/null 2>&1
	vstacklet::apt::fail "Varnish: $1"
}

##################################################################################
# @name: vstacklet::varnish::prepare (5.d)
# @description: With -varnish, after the record and before the package install: writes vStacklet's state file, /etc/varnish with the admin secret (root, 600) and vStacklet's VCL, and the systemd drop-in that starts Varnish with them on the loopback address only, so the package's first start (which would otherwise listen on port 80 on every address) already uses them.
#
# notes:
# - the VCL: the site block on 127.0.0.1:8080 as the backend; PURGE only on the purge listener and from the loopback address, each a ban on the stored address whatever the host (a wildcard purge, X-Purge-Method: regex, from the address's start; any other on the path and its query-string copies), a bad address refused with 400; each page varies on the scheme the visitor used (http or https), so a redirect from one is never served for the other, and one PURGE removes both; otherwise Varnish's built-in rules apply (requests with a cookie or an Authorization header, and responses that set a cookie, are not cached)
# - the secret: 48 random bytes, base64; varnishadm needs it (varnishadm -T 127.0.0.1:6082 -S /etc/varnish/secret)
# @break
##################################################################################
vstacklet::varnish::prepare() {
	[[ -n ${varnish-} ]] || return 0
	vstacklet::varnish::pins
	local tmp
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white "preparing Varnish's settings before its package is installed ... "
	# @script-note: the state file comes first, so the rollback knows what -varnish added even when a later step stops the install
	{ install -d -m 0700 /etc/vstacklet/varnish && printf '%s\n' "port=${VSTACKLET_VARNISH_PORT}" "users=absent" "group=absent" >"${VSTACKLET_VARNISH_STATE}"; } || vstacklet::varnish::fail "could not write ${VSTACKLET_VARNISH_STATE}"
	# @script-note: varnishd reads the VCL as its own unprivileged user, so the folder and the VCL are readable by all; the secret is read by the root process only
	install -d -m 0755 "${VSTACKLET_VARNISH_DIR}" || vstacklet::varnish::fail "could not make ${VSTACKLET_VARNISH_DIR}"
	tmp="$(umask 077 && mktemp "${VSTACKLET_VARNISH_DIR}/.secret.XXXXXX")" || vstacklet::varnish::fail "could not write ${VSTACKLET_VARNISH_SECRET}"
	{ head -c 48 /dev/urandom | base64 -w0 >"${tmp}" && [[ -s ${tmp} ]] && mv -f "${tmp}" "${VSTACKLET_VARNISH_SECRET}"; } || vstacklet::varnish::fail "could not write ${VSTACKLET_VARNISH_SECRET}"
	printf '%s\n' 'vcl 4.1;' \
		'' \
		'import std;' \
		'' \
		'# vStacklet: Varnish between nginx (which answers on the HTTP and HTTPS ports) and the site block on 127.0.0.1:8080.' \
		'# Requests with a cookie or an Authorization header, and responses that set a cookie, are not cached (Varnish'"'"'s built-in rules, which run after these).' \
		'' \
		'backend site {' \
		"	.host = \"127.0.0.1\";" \
		"	.port = \"${VSTACKLET_VARNISH_BACKEND}\";" \
		'	# the site and PHP allow 300 s; Varnish waits as long before it answers 503' \
		'	.first_byte_timeout = 300s;' \
		'	.between_bytes_timeout = 300s;' \
		'}' \
		'' \
		'acl purge_local {' \
		'	"127.0.0.1";' \
		'	"::1";' \
		'}' \
		'' \
		'sub vcl_recv {' \
		'	# PURGE only on the purge listener (port '"${VSTACKLET_VARNISH_PURGE}"'), which nginx never passes to: every request nginx passes comes from 127.0.0.1 too' \
		'	if (req.method == "PURGE") {' \
		'		if (local.socket != "purge" || client.ip !~ purge_local) {' \
		'			return (synth(405, "Not allowed"));' \
		'		}' \
		'		# the address goes into the ban unquoted (a ban compares a quoted value with its quotes), so one holding whitespace, a double quote or a backslash is refused first; over HTTP/2 (feature=+http2) nothing else stops a space in the address' \
		'		# each PURGE is a ban on the stored address, whatever the host (one site per server, so its every name is cleared): a wildcard purge (X-Purge-Method: regex, as the Proxy Cache Purge plugin sends) on the address from its start, any other on the path with all its query-string copies' \
		'		if (req.url !~ "^/" || req.url ~ {"[\s"\\]"}) {' \
		'			return (synth(400, "Bad purge address"));' \
		'		}' \
		'		if (req.http.X-Purge-Method == "regex") {' \
		'			if (std.ban("obj.http.x-url ~ ^" + req.url)) {' \
		'				return (synth(200, "Purged"));' \
		'			}' \
		'		} else if (std.ban("obj.http.x-path == " + regsub(req.url, "\?.*$", ""))) {' \
		'			return (synth(200, "Purged"));' \
		'		}' \
		'		return (synth(400, "Bad purge address: " + std.ban_error()));' \
		'	}' \
		'	if (local.socket == "purge") {' \
		'		return (synth(405, "Only PURGE here"));' \
		'	}' \
		'}' \
		'' \
		'sub vcl_backend_response {' \
		'	# the address and its path without the query, which PURGE bans match (removed again before delivery)' \
		'	set beresp.http.x-url = bereq.url;' \
		'	set beresp.http.x-path = regsub(bereq.url, "\?.*$", "");' \
		'	# a page that varies on everything is never kept, also when nginx has added Accept-Encoding to its Vary (as gzip does)' \
		'	if (beresp.http.Vary ~ "(^|,)\s*\*\s*(,|$)") {' \
		'		set beresp.uncacheable = true;' \
		'		set beresp.ttl = 120s;' \
		'		return (deliver);' \
		'	}' \
		'	# pages are kept apart by the scheme the visitor used (nginx sets X-Forwarded-Proto), so a redirect from http is never served for https; one PURGE removes both' \
		'	if (beresp.http.Vary) {' \
		'		set beresp.http.Vary = beresp.http.Vary + ", X-Forwarded-Proto";' \
		'	} else {' \
		'		set beresp.http.Vary = "X-Forwarded-Proto";' \
		'	}' \
		'}' \
		'' \
		'sub vcl_deliver {' \
		'	# nginx hides its version, and Varnish'"'"'s Via header would name this server and Varnish'"'"'s version (X-Varnish and Age stay, to tell a cache hit)' \
		'	unset resp.http.Via;' \
		'	unset resp.http.x-url;' \
		'	unset resp.http.x-path;' \
		'}' >"${VSTACKLET_VARNISH_VCL}" || vstacklet::varnish::fail "could not write ${VSTACKLET_VARNISH_VCL}"
	chmod 0644 "${VSTACKLET_VARNISH_VCL}" || vstacklet::varnish::fail "could not set the mode of ${VSTACKLET_VARNISH_VCL}"
	# @script-note: the package's ExecStart (the same on Debian 12, Debian 13 and Ubuntu 24.04, read on each) with its listen addresses replaced: the PID file and options the unit's Type=forking relies on are kept
	{ install -d -m 0755 "${VSTACKLET_VARNISH_DROPIN}" && printf '%s\n' "# vStacklet: Varnish on the loopback address only, with vStacklet's VCL and the admin secret" "[Service]" "ExecStart=" "ExecStart=/usr/sbin/varnishd -a 127.0.0.1:${VSTACKLET_VARNISH_PORT} -a purge=127.0.0.1:${VSTACKLET_VARNISH_PURGE} -T 127.0.0.1:${VSTACKLET_VARNISH_ADMIN} -S ${VSTACKLET_VARNISH_SECRET} -f ${VSTACKLET_VARNISH_VCL} -P /run/varnish/varnishd.pid -p feature=+http2 -s malloc,256m" >"${VSTACKLET_VARNISH_DROPIN}/vstacklet.conf" && chmod 0644 "${VSTACKLET_VARNISH_DROPIN}/vstacklet.conf"; } || vstacklet::varnish::fail "could not write the systemd drop-in"
	vstacklet::log systemctl daemon-reload
}

##################################################################################
# @name: vstacklet::varnish::install (26)
# @description: With -varnish (and -nginx): restarts Varnish once the site block it fetches from is in place, and checks that it runs with vStacklet's settings, listens on the loopback address only (its port, the admin port and the purge listener), answers varnishadm with the secret only, and passes a request through to the site. Without -varnish nothing is installed and nothing listens.
# @option: $1 - `-varnish | --varnish` (optional) (takes no arguments): Varnish 9.1 LTS between nginx and the site, on this server only; needs -nginx
# @option: $2 - `-varnishP | --varnish_port` (optional) (takes one argument): Varnish's port on the loopback address (1024 to 65535; default 6081)
# @example: vstacklet -nginx -varnish
# @example: vstacklet -nginx -varnish -varnishP 6090
# @null
# @break
##################################################################################
vstacklet::varnish::install() {
	[[ -n ${varnish-} ]] || return 0
	vstacklet::varnish::pins
	local port="${VSTACKLET_VARNISH_PORT}" i got want out
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white "checking Varnish on this server only (port ${port}) ... "
	[[ $(systemctl show -P ExecStart varnish 2>/dev/null) == *"-f ${VSTACKLET_VARNISH_VCL} "* ]] || vstacklet::varnish::fail "varnish is not set to start with ${VSTACKLET_VARNISH_VCL}"
	vstacklet::log systemctl restart varnish
	for i in {1..20}; do
		[[ -n $(ss -Hltn "sport = :${port}" 2>/dev/null) ]] && break
		sleep 0.5
	done
	got="$(ss -Hltnp 2>/dev/null | grep -F '"varnishd' | awk '{print $4}' | sort -u | tr '\n' ' ')"
	want="127.0.0.1:${port} 127.0.0.1:${VSTACKLET_VARNISH_ADMIN} 127.0.0.1:${VSTACKLET_VARNISH_PURGE} "
	[[ $(tr ' ' '\n' <<<"${got}" | grep -v '^$' | sort | tr '\n' ' ') == "$(tr ' ' '\n' <<<"${want}" | grep -v '^$' | sort | tr '\n' ' ')" ]] || vstacklet::varnish::fail "Varnish listens on '${got% }', not on the loopback address only (${want% })"
	out="$(timeout 20 varnishadm -T "127.0.0.1:${VSTACKLET_VARNISH_ADMIN}" -S "${VSTACKLET_VARNISH_SECRET}" ping 2>&1)"
	[[ ${out} == *PONG* ]] || vstacklet::varnish::fail "varnishadm did not answer with the secret"
	out="$(timeout 20 varnishadm -T "127.0.0.1:${VSTACKLET_VARNISH_ADMIN}" ping 2>&1)"
	[[ ${out} == *"Authentication required"* ]] || vstacklet::varnish::fail "the admin port answered without the secret"
	# @script-note: a request through Varnish to the site block shows the whole path works (any HTTP status from the site counts; 503 is Varnish's own when it cannot reach it)
	out="$(curl -s -o /dev/null -w '%{http_code}' --max-time 20 -H "Host: ${domain:-${hostname:-vs-site1}}" -H 'X-Forwarded-Proto: http' -H "X-Forwarded-Port: ${http_port:-80}" "http://127.0.0.1:${port}/" 2>/dev/null)"
	[[ ${out} =~ ^[1-4][0-9][0-9]$ ]] || vstacklet::varnish::fail "Varnish could not fetch the site from 127.0.0.1:${VSTACKLET_VARNISH_BACKEND} (HTTP ${out:-no answer})"
	# @script-note: the other two halves of the layout: the site block Varnish fetches from listens on 127.0.0.1 only, and nginx's front passes requests to Varnish (its answer carries X-Varnish)
	got="$(ss -Hltn "sport = :${VSTACKLET_VARNISH_BACKEND}" 2>/dev/null | awk '{print $4}' | sort -u | tr '\n' ' ')"
	[[ ${got} == "127.0.0.1:${VSTACKLET_VARNISH_BACKEND} " ]] || vstacklet::varnish::fail "the site block listens on '${got% }', not on 127.0.0.1:${VSTACKLET_VARNISH_BACKEND} only"
	out="$(curl -s -o /dev/null -D - --max-time 20 --resolve "${domain:-${hostname:-vs-site1}}:${http_port:-80}:127.0.0.1" "http://${domain:-${hostname:-vs-site1}}:${http_port:-80}/" 2>/dev/null)"
	[[ ${out,,} == *$'\n'"x-varnish:"* ]] || vstacklet::varnish::fail "nginx on port ${http_port:-80} does not pass requests to Varnish (no X-Varnish in its answer)"
	vstacklet::log systemctl enable varnish
	vstacklet::shell::text::green "Varnish runs on this server only (127.0.0.1, port ${port}) between nginx and the site; its admin port (${VSTACKLET_VARNISH_ADMIN}) asks for the secret in ${VSTACKLET_VARNISH_SECRET}, and PURGE is accepted only on port ${VSTACKLET_VARNISH_PURGE}."
}
