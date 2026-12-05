#!/usr/bin/env bash
##################################################################################
# <START METADATA>
# @file_name: redis.sh
# @version: 4.2.0
# @description: Redis on the server itself only, with its password in a root-only file (-redis).
#
# @project_name: vstacklet
#
# @path: setup/lib/redis.sh
#
# @brief: Redis on the server itself only, with its password in a root-only file (-redis). Sourced by setup/vstacklet-server-stack.sh through its loader; defines functions only, nothing runs at load time.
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
# @name: vstacklet::redis::pins
# @description: What -redis sets up. Redis comes from the release's own archive and listens on the loopback address only. Its password and port live in vStacklet's own settings file, readable by root only, which systemd hands to Redis at each start (LoadCredential) through a drop-in, so the package's /etc/redis/redis.conf is never changed and the password is never on a command line.
##################################################################################
vstacklet::redis::pins() {
	declare -g VSTACKLET_REDIS_DIR="/etc/vstacklet/redis"
	declare -g VSTACKLET_REDIS_CONF="/etc/vstacklet/redis/redis.conf"
	declare -g VSTACKLET_REDIS_STATE="/etc/vstacklet/redis/state"
	declare -g VSTACKLET_REDIS_DROPIN="/etc/systemd/system/redis-server.service.d"
	declare -g VSTACKLET_REDIS_SYSCTL="/etc/sysctl.d/60-vstacklet-redis.conf"
	declare -g VSTACKLET_REDIS_PORT="${redis_port:-6379}"
}

##################################################################################
# @name: vstacklet::redis::gate
# @description: Called by the gate, before any change, with -redis: refuses a server that has or had Redis or Valkey, Redis's account or folders, vStacklet's Redis files, or a listener on the Redis port. Then shows the notice the owner reads before the install begins.
##################################################################################
vstacklet::redis::gate() {
	vstacklet::redis::pins
	local pkg st p other
	# @script-note: any state but not-installed counts, so a Redis removed with its settings left (config-files) is refused too: the rollback's purge would remove those settings
	for pkg in redis-server redis-tools redis valkey-server valkey-tools; do
		st="$(dpkg-query -W -f='${db:Status-Status}' "${pkg}" 2>/dev/null)"
		if [[ ${st} == "config-files" ]]; then
			vstacklet::gate::refuse "${pkg} was installed on this server and left its settings or data (dpkg: ${st}; apt-get purge ${pkg} removes them, and with them any Redis data in /var/lib/redis). -redis installs Redis on servers without it."
		elif [[ -n ${st} && ${st} != "not-installed" ]]; then
			vstacklet::gate::refuse "${pkg} is installed or partly installed on this server (dpkg: ${st}); -redis installs Redis on servers without it."
		fi
	done
	# @script-note: the redis-tools package creates the system user and group redis, and its purge deletes the user and the folders below, so ones already on the server would be lost at a rollback
	getent passwd redis >/dev/null 2>&1 && vstacklet::gate::refuse "a user named redis already exists; the Redis package creates it, and -redis installs on fresh servers only."
	getent group redis >/dev/null 2>&1 && vstacklet::gate::refuse "a group named redis already exists; the Redis package creates it, and -redis installs on fresh servers only."
	for p in /etc/redis /var/lib/redis /var/log/redis "${VSTACKLET_REDIS_DIR}" "${VSTACKLET_REDIS_DROPIN}" "${VSTACKLET_REDIS_SYSCTL}"; do
		[[ -e ${p} || -L ${p} ]] && vstacklet::gate::refuse "${p} already exists; -redis installs Redis on servers without it."
	done
	command -v ss >/dev/null 2>&1 || vstacklet::gate::refuse "the ss command (iproute2) is missing, so the Redis port cannot be checked."
	[[ -n $(ss -Hltn "sport = :${VSTACKLET_REDIS_PORT}" 2>/dev/null) ]] && vstacklet::gate::refuse "port ${VSTACKLET_REDIS_PORT}, where -redis's Redis listens (on this server only), is already in use."
	[[ $(cat /proc/sys/vm/overcommit_memory 2>/dev/null) =~ ^[0-2]$ ]] || vstacklet::gate::refuse "the kernel's vm.overcommit_memory cannot be read (/proc/sys/vm/overcommit_memory), and -redis sets it."
	other="$(vstacklet::redis::sysctl_others)"
	vstacklet::gate::notice "-redis installs Redis from your release's archive, listening on this server only (127.0.0.1, and ::1 where the server has IPv6; port ${VSTACKLET_REDIS_PORT}), with a password every client must give, and PHP's redis extension. It also sets the kernel's vm.overcommit_memory to 1 for the whole server, as Redis advises, so its background saves do not fail when memory is low.${other:+ These sysctl files also set vm.overcommit_memory: ${other% }; at boot the file read last wins, so check that none sets a value other than 1.}"
}

# @script-note: the sysctl files other than vStacklet's that set vm.overcommit_memory, in every folder sysctl.d(5) reads and in each form it accepts (a leading "-", a dot or a slash); prints them on one line, or nothing
vstacklet::redis::sysctl_others() {
	grep -lE '^[[:space:]]*-?vm[./]overcommit_memory[[:space:]]*=' /etc/sysctl.conf /etc/sysctl.d/*.conf /run/sysctl.d/*.conf /usr/local/lib/sysctl.d/*.conf /usr/lib/sysctl.d/*.conf 2>/dev/null | grep -vxF "${VSTACKLET_REDIS_SYSCTL}" | tr '\n' ' '
}

##################################################################################
# @name: vstacklet::redis::fail
# @description: Stops the install with the reason.
# @arg: $1 - the reason
##################################################################################
vstacklet::redis::fail() {
	# @script-note: a Redis that failed a check is stopped and kept from starting at boot before the install stops
	systemctl disable --now redis-server >/dev/null 2>&1
	vstacklet::apt::fail "Redis: $1"
}

##################################################################################
# @name: vstacklet::redis::prepare (5.c)
# @description: With -redis, after the record and before the package install: writes vStacklet's state file, Redis's settings file (the loopback address, the port and the password; root only) and the systemd drop-in that hands that file to Redis, so the package's first start already listens on the loopback address only and asks for the password.
#
# notes:
# - the password: from the root-only file named with -redisPw, or 32 generated letters and digits; it is written only to /etc/vstacklet/redis/redis.conf (root, 600), and Redis reads it there through systemd's LoadCredential, never from a command line
# - every character a password may hold (letters, digits and ! # % * + , . : ; = ? @ ^ _ ~ -, the set -redisPw accepts; a generated one has letters and digits only) is read by Redis as part of one plain value, so the value is written without quotes
# @break
##################################################################################
vstacklet::redis::prepare() {
	[[ -n ${redis-} ]] || return 0
	vstacklet::redis::pins
	local pw tmp oc
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white "preparing Redis's settings before its package is installed ... "
	oc="$(sysctl -n vm.overcommit_memory 2>/dev/null)"
	[[ ${oc} =~ ^[0-2]$ ]] || vstacklet::redis::fail "could not read vm.overcommit_memory"
	# @script-note: the state file comes first, so the rollback knows what -redis added even when a later step stops the install
	{ install -d -m 0700 "${VSTACKLET_REDIS_DIR}" && printf '%s\n' "port=${VSTACKLET_REDIS_PORT}" "redis_user=absent" "redis_group=absent" "overcommit=${oc}" "password=$([[ -n ${redis_password-} ]] && echo file || echo generated)" >"${VSTACKLET_REDIS_STATE}"; } || vstacklet::redis::fail "could not write ${VSTACKLET_REDIS_STATE}"
	if [[ -n ${redis_password-} ]]; then
		pw="${redis_password}"
	else
		# @script-note: from the kernel's random source, so no package is needed before the install (openssl comes with it)
		pw="$(LC_ALL=C tr -dc 'A-Za-z0-9' </dev/urandom 2>/dev/null | head -c 32)"
		[[ ${pw} =~ ^[A-Za-z0-9]{32}$ ]] || vstacklet::redis::fail "could not generate the password"
	fi
	tmp="$(umask 077 && mktemp "${VSTACKLET_REDIS_DIR}/.redis.conf.XXXXXX")" || vstacklet::redis::fail "could not write ${VSTACKLET_REDIS_CONF}"
	{ (umask 077 && printf '%s\n' "# vStacklet: Redis reads this file after /etc/redis/redis.conf (systemd hands it over at each start, see ${VSTACKLET_REDIS_DROPIN}/vstacklet.conf), so these lines win over the package's." \
		"# The password every client gives (AUTH, or WP_REDIS_PASSWORD in wp-config.php); change it here, then: systemctl restart redis-server" \
		"bind 127.0.0.1 -::1" \
		"port ${VSTACKLET_REDIS_PORT}" \
		"protected-mode yes" \
		"requirepass ${pw}" >"${tmp}") && mv -f "${tmp}" "${VSTACKLET_REDIS_CONF}"; } || vstacklet::redis::fail "could not write ${VSTACKLET_REDIS_CONF}"
	unset pw redis_password
	# @script-note: the unit's own ExecStart (the same on Debian 12, Debian 13, Ubuntu 24.04 and Ubuntu 26.04, read on each) with the credential's include added last, so its lines are the last Redis reads
	{ install -d -m 0755 "${VSTACKLET_REDIS_DROPIN}" && printf '%s\n' "# vStacklet: Redis reads vStacklet's settings (loopback address, port, password) from a root-only file systemd hands it at each start" "[Service]" "LoadCredential=vstacklet-redis.conf:${VSTACKLET_REDIS_CONF}" "ExecStart=" "ExecStart=/usr/bin/redis-server /etc/redis/redis.conf --supervised systemd --daemonize no --include \${CREDENTIALS_DIRECTORY}/vstacklet-redis.conf" >"${VSTACKLET_REDIS_DROPIN}/vstacklet.conf" && chmod 0644 "${VSTACKLET_REDIS_DROPIN}/vstacklet.conf"; } || vstacklet::redis::fail "could not write the systemd drop-in"
	vstacklet::log systemctl daemon-reload
}

##################################################################################
# @name: vstacklet::redis::ask
# @description: Sends commands to Redis on the loopback address through redis-cli's standard input (never its arguments) and prints the replies; with the password when $1 is "auth".
##################################################################################
vstacklet::redis::ask() {
	local how="$1" pw=""
	shift
	if [[ ${how} == "auth" ]]; then
		pw="$(sed -n 's/^requirepass //p' "${VSTACKLET_REDIS_CONF}" | tail -n 1)"
		{ printf 'AUTH %s\n' "${pw}"; printf '%s\n' "$@"; } | timeout 20 redis-cli -h 127.0.0.1 -p "${VSTACKLET_REDIS_PORT}" 2>&1
	else
		printf '%s\n' "$@" | timeout 20 redis-cli -h 127.0.0.1 -p "${VSTACKLET_REDIS_PORT}" 2>&1
	fi
}

##################################################################################
# @name: vstacklet::redis::install (32)
# @description: With -redis: sets vm.overcommit_memory to 1 (its own file in /etc/sysctl.d), restarts Redis, and checks that it runs with vStacklet's settings, listens on the loopback address only, refuses a client without the password and answers one with it, and that PHP has the redis extension. Without -redis nothing is installed and nothing listens.
# @option: $1 - `-redis | --redis` (optional) (takes no arguments): Redis on this server only, off by default
# @option: $2 - `-redisP | --redis_port` (optional) (takes one argument): Redis's port on the loopback address (1024 to 65535; default 6379)
# @option: $3 - `-redisPw | --redis_password` (optional) (takes one argument): a file holding Redis's password (owned by root, mode 600 or 400); left out, one is generated into /etc/vstacklet/redis/redis.conf
# @example: vstacklet -nginx -redis
# @example: vstacklet -nginx -redis -redisPw /root/redis.pw -redisP 6380
# @null
# @break
##################################################################################
vstacklet::redis::install() {
	[[ -n ${redis-} ]] || return 0
	vstacklet::redis::pins
	local port="${VSTACKLET_REDIS_PORT}" i got want out
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white "checking Redis on this server only (port ${port}) ... "
	# @script-note: Redis's own advice: without overcommit a background save can fail when memory is low, and Redis then refuses writes
	{ printf '%s\n' "# vStacklet: for Redis (-redis); Redis's background saves fork, and without overcommit the fork can fail when memory is low" "vm.overcommit_memory = 1" >"${VSTACKLET_REDIS_SYSCTL}" && chmod 0644 "${VSTACKLET_REDIS_SYSCTL}"; } || vstacklet::redis::fail "could not write ${VSTACKLET_REDIS_SYSCTL}"
	vstacklet::log::try sysctl -q -p "${VSTACKLET_REDIS_SYSCTL}" || vstacklet::redis::fail "could not apply ${VSTACKLET_REDIS_SYSCTL} (sysctl -p ${VSTACKLET_REDIS_SYSCTL} says why)"
	[[ $(sysctl -n vm.overcommit_memory 2>/dev/null) == 1 ]] || vstacklet::redis::fail "could not set vm.overcommit_memory"
	# @script-note: at boot the sysctl files apply in name order and the last one wins, so another file that sets the value would undo vStacklet's
	out="$(vstacklet::redis::sysctl_others)"
	[[ -n ${out} ]] && vstacklet::shell::text::warning "vm.overcommit_memory is also set in ${out% }; at boot the file read last wins, so check that it does not set a value other than 1."
	[[ $(systemctl show -P ExecStart redis-server 2>/dev/null) == *"--include \${CREDENTIALS_DIRECTORY}/vstacklet-redis.conf"* ]] || vstacklet::redis::fail "redis-server is not set to start with ${VSTACKLET_REDIS_CONF}"
	# @script-note: the drop-in replaces the unit's ExecStart with a copy of it; a package whose unit starts Redis another way would be overridden for good, so the install stops instead
	out="$(systemctl show -P FragmentPath redis-server 2>/dev/null)"
	grep -qxF 'ExecStart=/usr/bin/redis-server /etc/redis/redis.conf --supervised systemd --daemonize no' "${out}" 2>/dev/null || vstacklet::redis::fail "redis-server's unit (${out:-not found}) no longer starts Redis the way this vStacklet's drop-in copies; run the bootstrap again for the newest vStacklet, or run without -redis"
	# @script-note: a restart here makes sure the running Redis is the one started with vStacklet's settings, and shows that a restart keeps the password
	vstacklet::log::try systemctl restart redis-server || vstacklet::redis::fail "Redis did not start (journalctl -u redis-server says why)"
	for i in {1..20}; do
		[[ -n $(ss -Hltn "sport = :${port}" 2>/dev/null) ]] && break
		sleep 0.5
	done
	# @script-note: 127.0.0.1 always; ::1 too where the loopback interface has IPv6 (the "-" before ::1 lets Redis skip it otherwise); any other address stops the install
	got="$(ss -Hltn "sport = :${port}" 2>/dev/null | awk '{print $4}' | sort -u | tr '\n' ' ')"
	[[ " ${got}" == *" 127.0.0.1:${port} "* ]] || vstacklet::redis::fail "Redis does not listen on 127.0.0.1 port ${port} (listeners: '${got% }')"
	tr ' ' '\n' <<<"${got}" | grep -v '^$' | grep -qvxF -e "127.0.0.1:${port}" -e "[::1]:${port}" && vstacklet::redis::fail "Redis listens on '${got% }', not on the loopback address only"
	out="$(vstacklet::redis::ask none PING)"
	[[ ${out} == *NOAUTH* ]] || vstacklet::redis::fail "Redis answered a client without the password"
	out="$(vstacklet::redis::ask auth PING)"
	[[ ${out} == *PONG* ]] || vstacklet::redis::fail "Redis did not accept its password"
	php -m 2>/dev/null | grep -qx redis || vstacklet::redis::fail "PHP ${php} has no redis extension"
	# @script-note: the package already enabled redis-server; a failed check above stops and disables it (vstacklet::redis::fail), so it is confirmed here only once every check has passed
	vstacklet::log systemctl enable redis-server
	vstacklet::shell::text::green "Redis runs on this server only (127.0.0.1, and ::1 where the server has IPv6; port ${port}) and asks every client for its password, which is in ${VSTACKLET_REDIS_CONF} (root only)."
	vstacklet::shell::text::white " - for WordPress, with an object cache plugin such as Redis Object Cache, add to wp-config.php: define('WP_REDIS_HOST', '127.0.0.1'); define('WP_REDIS_PORT', ${port}); define('WP_REDIS_PASSWORD', 'the password');"
}
