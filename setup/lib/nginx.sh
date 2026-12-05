#!/usr/bin/env bash
##################################################################################
# <START METADATA>
# @file_name: nginx.sh
# @version: 4.2.0
# @description: Nginx from nginx.org, and Cloudflare's published address ranges for the real visitor address.
#
# @project_name: vstacklet
#
# @path: setup/lib/nginx.sh
#
# @brief: Nginx from nginx.org, and Cloudflare's published address ranges for the real visitor address. Sourced by setup/vstacklet-server-stack.sh through its loader; defines functions only, nothing runs at load time.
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
# @name: vstacklet::nginx::install (25)
# @description: Install NGinx and configure. [see function](https://github.com/JMSDOnline/vstacklet/blob/main/setup/lib/nginx.sh)
#
# notes:
# - The following profiles are included:
#   - Location profiles
#     - cache-busting
#     - cross-domain-fonts
#     - expires
#     - protect-system-files
#     - letsencrypt
#   - Security profiles
#     - ssl
#     - cloudflare-real-ip
#     - common-exploit-prevention
#     - mime-type-security
#     - reflected-xss-prevention
#     - sec-bad-bots
#     - sec-file-injection
#     - sec-php-easter-eggs
#     - server-security-options
#     - socket-settings
# - These config can be found at [/etc/nginx/server.configs/](https://github.com/JMSDOnline/vstacklet/tree/main/config/nginx/server.configs)
# @option: $1 - `-nginx | --nginx` (optional) (takes no arguments)
# @example: vstacklet -nginx
# @example: vstacklet --nginx
# @example: vstacklet -nginx -php 8.4 -varnish
# @example: vstacklet --nginx --php 8.4 --varnish
# @null
# @return_code: 21 - failed to edit NGINX configuration file.
# @return_code: 22 - failed to enable NGINX configuration file.
# @return_code: 23 - failed to generate dhparam file.
# @return_code: 24 - failed to generate self-signed certificate.
# @return_code: 25 - failed to create the web root's public folder.
# @break
##################################################################################
vstacklet::nginx::install() {
	if [[ -n ${nginx} ]]; then
		vstacklet::shell::misc::nl
		vstacklet::shell::text::white "configuring nginx ... "
		# @script-note: install nginx dependencies
		# @script-note: nginx (from nginx.org) is installed by vstacklet::packages::install
		vstacklet::log systemctl stop nginx
		mkdir -p "${local_setup_dir}/nginx/temp"
		[[ -f /etc/nginx/nginx.conf ]] && mv -f /etc/nginx/nginx.conf "${local_setup_dir}/nginx/temp/nginx.conf"
		[[ -f /etc/nginx/sites-enabled/default ]] && mv -f /etc/nginx/sites-enabled/default "${local_setup_dir}/nginx/temp/default"
		mv /etc/nginx /etc/nginx-pre-vstacklet
		mkdir -p /etc/nginx/{conf.d,cache,ssl,sites-enabled,sites-available}
		wr_sanitize=$(echo "${web_root:-/var/www/html/vsapp}" | sed 's/\//\\\//g')
		sed -i "s|{{webroot}}|${wr_sanitize}|g" "${local_nginx_dir}/server.configs/location/letsencrypt.conf"
		sleep 3
		rsync -aP --exclude=LICENSE --exclude=README --exclude=.git "${local_nginx_dir}"/* /etc/nginx/ >/dev/null 2>&1
		# @script-note: trust Cloudflare's ranges as published today when the lists pass vStacklet's checks; otherwise the shipped ranges stay
		vstacklet::nginx::cloudflare::ranges /etc/nginx/server.configs/directives/cloudflare-real-ip.conf
		\cp -rf /etc/nginx-pre-vstacklet/uwsgi_params /etc/nginx-pre-vstacklet/fastcgi_params /etc/nginx/
		chown -R www-data:www-data /etc/nginx/cache
		chmod -R 755 /etc/nginx/cache
		find /etc/nginx -type f -exec chmod 644 {} +
		chmod -R g+rw /etc/nginx/cache
		find /etc/nginx/cache -type d -exec chmod g+s {} +
		# @script-note: import nginx reverse config files from vStacklet
		if [[ ${php} == *"8"* ]]; then
			[[ -z ${varnish} ]] && cp -f "${local_php8_dir}/nginx/default.php8.conf" "/etc/nginx/sites-available/${domain:-${hostname:-vs-site1}}.conf"
			# @script-note: import nginx reverse modified for varnish and nginx ssl termination
			[[ -n ${varnish} ]] && cp -f "${local_php8_dir}/nginx/varnish/default.php8.conf" "/etc/nginx/sites-available/${domain:-${hostname:-vs-site1}}.conf"
		fi
		vstacklet::shell::text::yellow::sl "configuring NGinx and generating self-signed certificates ... " &
		vs::stat::progress::start # start progress status
		# @script-note: post necessary edits to nginx config files
		sed -i "s|{{php}}|${php:-${DEFAULT_PHP}}|g" "/etc/nginx/wordpress.conf" >/dev/null 2>&1
		if [[ -z ${varnish} ]]; then
			sed -i.bak -e "s|{{http_port}}|${http_port:-80}|g" -e "s|{{https_port}}|${https_port:-443}|g" -e "s|{{domain}}|${domain:-${hostname:-vs-site1}}|g" -e "s|{{webroot}}|${wr_sanitize}|g" -e "s|{{php}}|${php:-${DEFAULT_PHP}}|g" "/etc/nginx/sites-available/${domain:-${hostname:-vs-site1}}.conf" || vstacklet::error::display 21
		fi
		if [[ -n ${varnish} ]]; then
			sed -i.bak -e "s|{{http_port}}|${http_port:-80}|g" -e "s|{{https_port}}|${https_port:-443}|g" -e "s|{{varnish_port}}|${varnish_port:-6081}|g" -e "s|{{domain}}|${domain:-${hostname:-vs-site1}}|g" -e "s|{{webroot}}|${wr_sanitize}|g" -e "s|{{php}}|${php:-${DEFAULT_PHP}}|g" "/etc/nginx/sites-available/${domain:-${hostname:-vs-site1}}.conf" || vstacklet::error::display 21
		fi
		# @script-note: enable site
		ln -sf "/etc/nginx/sites-available/${domain:-${hostname:-vs-site1}}.conf" "/etc/nginx/sites-enabled/${domain:-${hostname:-vs-site1}}.conf" >>"${vslog}" 2>&1 || vstacklet::error::display 22
		# @script-note: generate Diffie-Hellman parameters file and self-signed ssl cert
		if [[ ! -f /etc/nginx/ssl/dhparam.pem ]]; then
			openssl dhparam -out /etc/nginx/ssl/dhparam.pem 2048 >>"${vslog}" 2>&1 || vstacklet::error::display 23
		fi
		if [[ ! -f /etc/ssl/certs/ssl-cert-snakeoil.pem ]]; then
			openssl req -config "${vstacklet_base_path}/setup/templates/ssl/openssl.conf" -x509 -nodes -days 720 -newkey rsa:2048 -keyout /etc/ssl/private/ssl-cert-snakeoil.key -out /etc/ssl/certs/ssl-cert-snakeoil.pem >>"${vslog}" 2>&1 || vstacklet::error::display 24
		fi
		vs::stat::progress::stop # stop progress status
		vstacklet::shell::text::yellow::sl "adjusting permissions on ${web_root:-/var/www/html/vsapp} ... " &
		vs::stat::progress::start # start progress status
		# Create the public directory if it doesn't exist
		mkdir -p "${web_root:-/var/www/html/vsapp}/public" || vstacklet::error::display 25
		# @script-note: no public phpinfo() page: it showed the server's full PHP and environment details to anyone
		chown -R www-data:www-data "${web_root:-/var/www/html/vsapp}"
		chmod -R 755 "${web_root:-/var/www/html/vsapp}"
		chmod -R g+rw "${web_root:-/var/www/html/vsapp}"
		find "${web_root:-/var/www/html/vsapp}" -type d -exec chmod g+s {} +
		# @script-note: if wordpress option is enabled, edit nginx config file to include wordpress specific directives
		# no need to log this one as it's not a critical step (helpful, but not critical)
		[[ -n ${wordpress} ]] && sed -i -e '/# include wordpress.conf;/s/#//' -e '/# include restrictions.conf;/s/#//' "/etc/nginx/sites-available/${domain:-${hostname:-vs-site1}}.conf"
		# @dev-note: if varnish option is enabled, comment out location / block from /etc/nginx/wordpress.conf file (archived for reference)
		#[[ -n ${varnish} ]] && sed -i '/location \/ {/,/}/s/^/#/' /etc/nginx/wordpress.conf
		# @dev-note: if varnish option is disabled, remove location / block from /etc/nginx/wordpress.conf file (archived for reference)
		#[[ -n ${varnish} ]] && sed -i '/location \/ {/,/}/d' /etc/nginx/wordpress.conf
		# @script-note: set override for nginx pid file
		mkdir -p /etc/systemd/system/nginx.service.d >/dev/null 2>&1
		printf "[Service]\nExecStartPost=/bin/sleep 1\n" >"/etc/systemd/system/nginx.service.d/override.conf"
		vstacklet::log systemctl daemon-reload && vstacklet::log systemctl restart nginx
		vs::stat::progress::stop # stop progress status
		# @script-note: nginx installation complete
		vstacklet::shell::text::green "NGinx and self-signed certificates installed and configured. see details below:"
		vstacklet::shell::text::white::sl "NGinx config file: "
		vstacklet::shell::text::green "/etc/nginx/sites-available/${domain:-${hostname:-vs-site1}}.conf"
		vstacklet::shell::text::white::sl "self-signed ssl cert: "
		vstacklet::shell::text::green "/etc/ssl/certs/ssl-cert-snakeoil.pem"
		vstacklet::shell::text::white::sl "self-signed ssl key: "
		vstacklet::shell::text::green "/etc/ssl/private/ssl-cert-snakeoil.key"
		vstacklet::shell::text::white::sl "Diffie-Hellman parameters file: "
		vstacklet::shell::text::green "/etc/nginx/ssl/dhparam.pem"
	fi
}

##################################################################################
# @name: vstacklet::nginx::cloudflare::ranges
# @description: Refresh the installed Cloudflare real-IP file from Cloudflare's published lists, so a server installed long after a vStacklet release still trusts exactly Cloudflare's current ranges.
#
# notes:
# - reads https://www.cloudflare.com/ips-v4 and https://www.cloudflare.com/ips-v6 over HTTPS
# - a list passes only when every line is one well-formed range (no host bits set; no private, shared, loopback,
#   link-local, multicast, documentation or other reserved range; none broader than /8 for IPv4 or /16 for IPv6),
#   no range repeats, and it holds 5 to 100 IPv4 or 3 to 100 IPv6 ranges
# - when both lists pass, the file trusts exactly those ranges; when either fails, the ranges vStacklet shipped stay
#   and a warning names the reason
# @arg: $1 - the installed cloudflare-real-ip.conf
# @return_code: 0 - always: a failed fetch or check keeps the shipped ranges
# @break
##################################################################################
vstacklet::nginx::cloudflare::ranges() {
	local conf="$1" fam body why got err tmp
	local -a v4=() v6=()
	[[ -f ${conf} ]] || return 0
	err="$(mktemp)" || return 0
	for fam in 4 6; do
		if ! body="$(curl -fsS --proto '=https' --proto-redir '=https' --tlsv1.2 --max-time 20 --max-filesize 65536 "https://www.cloudflare.com/ips-v${fam}" 2>"${err}")"; then
			why="$(tr -cd '[:print:]' <"${err}" | cut -c1-120)"
			rm -f "${err}"
			vstacklet::shell::text::warning "could not read Cloudflare's IPv${fam} list (${why:-no reason given}); the Cloudflare ranges vStacklet shipped stay in ${conf}."
			return 0
		fi
		if ! got="$(vstacklet::nginx::cloudflare::list "${fam}" "${body}")"; then
			rm -f "${err}"
			vstacklet::shell::text::warning "Cloudflare's IPv${fam} list did not pass vStacklet's checks (${got}); the Cloudflare ranges vStacklet shipped stay in ${conf}."
			return 0
		fi
		if [[ ${fam} == 4 ]]; then mapfile -t v4 <<<"${got}"; else mapfile -t v6 <<<"${got}"; fi
	done
	rm -f "${err}"
	# @script-note: the file's own lines stay as shipped around the ranges; only the set_real_ip_from lines are replaced
	tmp="$(mktemp "${conf}.XXXXXX")" || return 0
	if {
		sed '/^[[:space:]]*set_real_ip_from[[:space:]]/,$d' "${conf}"
		printf '# ranges read from Cloudflare at install, %s\n' "$(date -u +%Y-%m-%d)"
		printf 'set_real_ip_from   %s;\n' "${v4[@]}" "${v6[@]}"
		sed -n '/^[[:space:]]*set_real_ip_from[[:space:]]/,${/^[[:space:]]*set_real_ip_from[[:space:]]/!p;}' "${conf}"
	} >"${tmp}" && chmod 644 "${tmp}" && mv -f "${tmp}" "${conf}"; then
		vstacklet::shell::text::white "Cloudflare real IP: trusting Cloudflare's current ranges (${#v4[@]} IPv4, ${#v6[@]} IPv6)."
	else
		rm -f "${tmp}"
		vstacklet::shell::text::warning "could not write Cloudflare's current ranges; the Cloudflare ranges vStacklet shipped stay in ${conf}."
	fi
	return 0
}

##################################################################################
# @name: vstacklet::nginx::cloudflare::list
# @description: Check one of Cloudflare's published lists. Prints its ranges, one per line, when it passes; prints the reason and returns 1 when it does not. The list's own text is never printed.
# @arg: $1 - the address family, 4 or 6
# @arg: $2 - the list as fetched
# @break
##################################################################################
vstacklet::nginx::cloudflare::list() {
	local fam="$1" line n=0 min=5
	local -A seen=()
	local -a out=()
	[[ ${fam} == 6 ]] && min=3
	while IFS= read -r line || [[ -n ${line} ]]; do
		line="${line%$'\r'}"
		[[ -z ${line//[[:space:]]/} ]] && continue
		n=$((n + 1))
		if ! "vstacklet::nginx::cloudflare::range${fam}" "${line}"; then
			printf 'entry %s is not an allowed IPv%s range\n' "${n}" "${fam}"
			return 1
		fi
		if [[ -n ${seen[${line,,}]:-} ]]; then
			printf 'entry %s repeats a range\n' "${n}"
			return 1
		fi
		seen[${line,,}]=1
		out+=("${line}")
	done <<<"$2"
	if ((${#out[@]} < min || ${#out[@]} > 100)); then
		printf '%s ranges, outside %s to 100\n' "${#out[@]}" "${min}"
		return 1
	fi
	printf '%s\n' "${out[@]}"
}

##################################################################################
# @name: vstacklet::nginx::cloudflare::range4
# @description: True when $1 is an IPv4 range Cloudflare could publish: dotted quad without leading zeros, prefix /8 to /32, no host bits set, and no overlap with a private, shared, loopback, link-local, documentation, benchmark, multicast or reserved block.
# @arg: $1 - the range
# @break
##################################################################################
vstacklet::nginx::cloudflare::range4() {
	local o='(25[0-5]|2[0-4][0-9]|1[0-9][0-9]|[1-9]?[0-9])' n p blk a b c d bp bn m
	[[ $1 =~ ^${o}\.${o}\.${o}\.${o}/([0-9]|[12][0-9]|3[0-2])$ ]] || return 1
	p=${BASH_REMATCH[5]}
	n=$(((BASH_REMATCH[1] << 24) | (BASH_REMATCH[2] << 16) | (BASH_REMATCH[3] << 8) | BASH_REMATCH[4]))
	((p >= 8)) || return 1
	((n & ((1 << (32 - p)) - 1))) && return 1
	for blk in 0.0.0.0/8 10.0.0.0/8 100.64.0.0/10 127.0.0.0/8 169.254.0.0/16 172.16.0.0/12 192.0.0.0/24 192.0.2.0/24 192.168.0.0/16 198.18.0.0/15 198.51.100.0/24 203.0.113.0/24 224.0.0.0/3; do
		IFS=./ read -r a b c d bp <<<"${blk}"
		bn=$(((a << 24) | (b << 16) | (c << 8) | d))
		m=$((p < bp ? p : bp))
		(((n >> (32 - m)) == (bn >> (32 - m)))) && return 1
	done
	return 0
}

##################################################################################
# @name: vstacklet::nginx::cloudflare::range6
# @description: True when $1 is an IPv6 range Cloudflare could publish: well-formed (at most one ::), prefix /16 to /128, no host bits set, inside global unicast (2000::/3) and not documentation (2001:db8::/32).
# @arg: $1 - the range
# @break
##################################################################################
vstacklet::nginx::cloudflare::range6() {
	local addr p head tail g i keep
	local -a hg=() tg=() grp=()
	[[ $1 =~ ^([0-9A-Fa-f:]{2,39})/([1-9][0-9]{0,2})$ ]] || return 1
	addr=${BASH_REMATCH[1]} p=${BASH_REMATCH[2]}
	((p >= 16 && p <= 128)) || return 1
	[[ ${addr} == *:::* || ${addr} =~ ^:[^:] || ${addr} =~ [^:]:$ ]] && return 1
	if [[ ${addr} == *::* ]]; then
		head=${addr%%::*} tail=${addr#*::}
		[[ ${tail} == *::* ]] && return 1
	else
		head=${addr} tail=""
	fi
	[[ -n ${head} ]] && IFS=: read -r -a hg <<<"${head}"
	[[ -n ${tail} ]] && IFS=: read -r -a tg <<<"${tail}"
	if [[ ${addr} == *::* ]]; then
		((${#hg[@]} + ${#tg[@]} <= 7)) || return 1
	else
		((${#hg[@]} == 8)) || return 1
	fi
	for g in "${hg[@]}" "${tg[@]}"; do
		[[ ${g} =~ ^[0-9A-Fa-f]{1,4}$ ]] || return 1
	done
	grp=("${hg[@]}")
	for ((i = ${#hg[@]} + ${#tg[@]}; i < 8; i++)); do grp+=(0); done
	grp+=("${tg[@]}")
	for ((i = 0; i < 8; i++)); do
		g=$((16#${grp[i]}))
		((p >= 16 * (i + 1))) && continue
		keep=$((p > 16 * i ? p - 16 * i : 0))
		((g & ((1 << (16 - keep)) - 1))) && return 1
	done
	g=$((16#${grp[0]}))
	(((g & 0xE000) == 0x2000)) || return 1
	# @script-note: 2001:db8::/32 overlaps when the range's first min(prefix, 32) bits match it
	keep=$((p < 32 ? p - 16 : 16))
	((g == 0x2001 && ((16#${grp[1]}) >> (16 - keep)) == (0x0db8 >> (16 - keep)))) && return 1
	return 0
}
