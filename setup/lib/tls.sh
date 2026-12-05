#!/usr/bin/env bash
##################################################################################
# <START METADATA>
# @file_name: tls.sh
# @version: 4.2.0
# @description: Let's Encrypt certificates through a pinned acme.sh (-d, -tls, --dns cloudflare).
#
# @project_name: vstacklet
#
# @path: setup/lib/tls.sh
#
# @brief: Let's Encrypt certificates through a pinned acme.sh (-d, -tls, --dns cloudflare). Sourced by setup/vstacklet-server-stack.sh through its loader; defines functions only, nothing runs at load time.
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
# @name: vstacklet::tls::pins
# @description: The acme.sh release vStacklet installs, pinned three ways, and the paths the TLS step uses.
#
# notes:
# - acme.sh is downloaded as GitHub's archive of the pinned commit and checked before anything in it runs: the archive
#   holds only files and folders, the tree's manifest (the SHA-256 of every file, sorted by path) must match
#   VSTACKLET_ACME_TREE, and the version line inside acme.sh must name the pinned tag. Releases before 3.1.7 let values
#   from the certificate authority run shell commands.
# - acme.sh's own --upgrade fetches its newest unreleased code from GitHub without these checks; vStacklet never runs
#   it. A later vStacklet release raises the pin, and `vstacklet --tls-update` installs the pinned release over the
#   one on the server (the account, certificates and cron line stay).
# @break
##################################################################################
vstacklet::tls::pins() {
	# @script-note: acme.sh 3.1.7, released 2026-11-19 (the newest on 2026-12-02); its annotated tag 3.1.7 points at commit 5567d7fe; the tree manifest was read from GitHub's archive of that commit on 2026-12-02
	declare -g VSTACKLET_ACME_TAG="3.1.7"
	declare -g VSTACKLET_ACME_COMMIT="5567d7fe7298fd37aca53194885ba444c6678669"
	declare -g VSTACKLET_ACME_TREE="de015578b24cb967f65e677c41cd7b0b6474bcdf6d30655aec568fedfc188496"
	declare -g VSTACKLET_ACME_HOME="/root/.acme.sh"
	# @script-note: what vStacklet's TLS step did on this server (no secret): the site, the method, the CA, and the DNS records it created or changed at Cloudflare (with the old address); read by -tls, --tls-token, --tls-update and the rollback
	declare -g VSTACKLET_TLS_STATE="/etc/vstacklet/tls"
	# @script-note: why the last TLS check or step failed; set by the functions below, never holds a secret
	[[ -v vstacklet_tls_why ]] || declare -g vstacklet_tls_why=""
}

# @script-note: messages of the -tls, --tls-token and --tls-update modes and of the install's TLS checks
vstacklet::tls::say() {
	printf 'vStacklet TLS: %s\n' "$*"
}
vstacklet::tls::warn() {
	printf 'vStacklet TLS: %s\n' "$*" >&2
}
vstacklet::tls::die() {
	printf 'vStacklet TLS: %s\n' "$*" >&2
	exit 1
}

##################################################################################
# @name: vstacklet::tls::first
# @description: The TLS commands on a finished install, each only with its own options, after the release gates and before the install's own option reader; none returns. `vstacklet -tls` gets the site vStacklet installed its Let's Encrypt certificate (the only way to re-run an install step), with -d (must name that site), -e, --dns cloudflare, --dns-proxied and --tls-staging. `vstacklet --tls-token` replaces the Cloudflare API token acme.sh renews with. `vstacklet --tls-update` installs the acme.sh release this vStacklet pins over the one on the server.
#
# notes:
# - the usual order when moving a site: install, test through a hosts entry, point DNS at the server, then `vstacklet -tls`
# - -tls is refused when the site already has a production certificate from vStacklet, or a certificate vStacklet did not issue
# @break
##################################################################################
vstacklet::tls::first() {
	local a mode=""
	for a in "$@"; do
		case "${a}" in
		-tls | --tls) mode="tls" ;;
		--tls-token) [[ -z ${mode} ]] && mode="token" ;;
		--tls-update) [[ -z ${mode} ]] && mode="update" ;;
		esac
	done
	[[ -n ${mode} ]] || return 0
	vstacklet::tls::pins
	[[ ${EUID} -eq 0 ]] || vstacklet::tls::die "run vstacklet as root."
	vstacklet::tls::args "${mode}" "$@"
	[[ -f ${VSTACKLET_MARKER} ]] || vstacklet::tls::die "this server has no finished vStacklet 4 install (${VSTACKLET_MARKER} is missing). -tls, --tls-token and --tls-update work on a server vStacklet 4 installed; on a new server, use -d at install. Nothing was changed."
	if [[ ${mode} == "update" ]]; then
		vstacklet::tls::update
		exit 0
	fi
	vstacklet::tls::tools
	vstacklet::tls::site
	if [[ ${mode} == "token" ]]; then
		vstacklet::tls::token_replace
		exit 0
	fi
	vstacklet::tls::state_check
	vstacklet::tls::preflight tls
	vstacklet::log::check
	if ! command -v crontab >/dev/null 2>&1; then
		vstacklet::tls::say "installing cron, which runs acme.sh's renewals ..."
		DEBIAN_FRONTEND=noninteractive apt-get -y -q -o DPkg::Lock::Timeout=300 install --no-install-recommends cron >>"${vslog}" 2>&1 || vstacklet::tls::die "cron could not be installed (see ${vslog}). Nothing else was changed."
	fi
	vstacklet::tls::apply
	case $? in
	0) vstacklet::tls::summary ;;
	2)
		vstacklet::tls::summary
		vstacklet::tls::die "${vstacklet_tls_why}. Log: ${vslog}"
		;;
	*) vstacklet::tls::die "no certificate was installed: ${vstacklet_tls_why}. The site keeps its current certificate. Log: ${vslog}" ;;
	esac
	exit 0
}

# @script-note: the tools the TLS checks and steps need; the bootstrap installs jq and curl, the install adds the rest
vstacklet::tls::tools() {
	local t
	for t in curl jq openssl ip; do
		command -v "${t}" >/dev/null 2>&1 || vstacklet::tls::die "${t} is not installed; vStacklet's TLS step needs it (apt-get install ${t/#ip/iproute2}). Nothing was changed."
	done
}

##################################################################################
# @name: vstacklet::tls::args
# @description: Reads the -tls, --tls-token and --tls-update modes' options strictly; anything else is refused before any change.
##################################################################################
vstacklet::tls::args() {
	local mode="$1"
	shift
	declare -g domain="" email="" tls_dns="" tls_proxied="" tls_staging=""
	while (($#)); do
		case "$1" in
		-tls | --tls)
			[[ ${mode} == "tls" ]] || vstacklet::tls::die "use one of -tls, --tls-token and --tls-update at a time. Nothing was changed."
			shift
			;;
		--tls-token | --tls-update)
			[[ $1 == "--tls-${mode}" ]] || vstacklet::tls::die "use one of -tls, --tls-token and --tls-update at a time. Nothing was changed."
			shift
			;;
		-d | --domain | -e | --email | --dns | --dns_provider | --dns-proxied | --tls-staging)
			[[ ${mode} == "tls" ]] || vstacklet::tls::die "'$1' cannot be used with --tls-${mode}, which takes no other options. Nothing was changed."
			case "$1" in
			-d | --domain)
				vstacklet::args::need_value "$1" $# "${2-}"
				vstacklet::args::fqdn "$1" "$2"
				domain="${2,,}"
				shift 2
				;;
			-e | --email)
				vstacklet::args::need_value "$1" $# "${2-}"
				vstacklet::args::email "$1" "$2"
				email="$2"
				shift 2
				;;
			--dns | --dns_provider)
				vstacklet::args::need_value "$1" $# "${2-}"
				vstacklet::tls::dns_value "$1" "$2"
				shift 2
				;;
			--dns-proxied)
				tls_proxied=1
				shift
				;;
			--tls-staging)
				tls_staging=1
				shift
				;;
			esac
			;;
		*)
			[[ ${mode} == "tls" ]] && vstacklet::tls::die "'$1' cannot be used with -tls, which takes -d, -e, --dns cloudflare, --dns-proxied and --tls-staging. Nothing was changed."
			vstacklet::tls::die "'$1' cannot be used with --tls-${mode}, which takes no other options. Nothing was changed."
			;;
		esac
	done
	[[ -n ${tls_proxied} && ${tls_dns} != "cloudflare" ]] && vstacklet::tls::die "--dns-proxied sets up the records vStacklet makes at Cloudflare; use it with --dns cloudflare. Nothing was changed."
	return 0
}

# @script-note: the one DNS provider vStacklet automates; checked by the install's option reader too
vstacklet::tls::dns_value() {
	[[ $2 == "cloudflare" ]] || vstacklet::tls::die "option '$1': '$2' is not offered; vStacklet automates DNS validation through Cloudflare only (--dns cloudflare). Without --dns, Let's Encrypt checks the site over HTTP. Nothing was changed."
	declare -g tls_dns="cloudflare"
}

##################################################################################
# @name: vstacklet::tls::site
# @description: Finds the site vStacklet installed: the name in the install marker (site=), or for an install made before it was recorded, the one site file in /etc/nginx/sites-available whose server_name is its own name. Sets tls_site, tls_file and tls_root (its document root); -d, when given, must name it.
##################################################################################
vstacklet::tls::site() {
	local name="" f n=0 found=""
	name="$(sed -n 's/^site=//p' "${VSTACKLET_MARKER}" 2>/dev/null | head -n 1)"
	if [[ -z ${name} ]]; then
		for f in /etc/nginx/sites-available/*.conf; do
			[[ -f ${f} && ! -L ${f} ]] || continue
			[[ ${f##*/} == "default.conf" ]] && continue
			n=$((n + 1))
			found="${f##*/}"
		done
		((n == 1)) || vstacklet::tls::die "cannot tell which site vStacklet installed: /etc/nginx/sites-available holds ${n} site files. Nothing was changed."
		name="${found%.conf}"
	fi
	[[ ${name} =~ ^[A-Za-z0-9][A-Za-z0-9.-]{0,252}$ ]] || vstacklet::tls::die "the installed site's name (${name}) cannot be read. Nothing was changed."
	declare -g tls_site="${name}" tls_file="/etc/nginx/sites-available/${name}.conf" tls_root=""
	[[ -f ${tls_file} && ! -L ${tls_file} ]] || vstacklet::tls::die "the installed site's file ${tls_file} is missing. Nothing was changed."
	grep -qE "^[[:space:]]*server_name[[:space:]]+${name//./\\.};" "${tls_file}" || vstacklet::tls::die "${tls_file} no longer answers for ${name} (its server_name changed). Nothing was changed."
	if [[ ! ${name,,} =~ ^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}$ ]]; then
		vstacklet::tls::die "the site was installed without a domain name (it is called ${name}), and a certificate needs the name visitors use; -tls does not rename a site. Nothing was changed."
	fi
	if [[ -n ${domain} && ${domain} != "${name,,}" ]]; then
		vstacklet::tls::die "-tls works for the site vStacklet installed, ${name}, not ${domain}. Leave -d out, or name ${name}. Nothing was changed."
	fi
	domain="${name,,}"
	tls_root="$(awk '/^[[:space:]]*root[[:space:]]/ {sub(/;.*/, "", $2); print $2; exit}' "${tls_file}")"
	[[ ${tls_root} =~ ^/var/www(/[A-Za-z0-9][A-Za-z0-9._-]*)+$ && -d ${tls_root} ]] || vstacklet::tls::die "the site's document root (${tls_root:-not found}) is not a folder under /var/www. Nothing was changed."
}

##################################################################################
# @name: vstacklet::tls::state_check
# @description: For -tls: refuses when the site already has a production certificate from vStacklet, or uses a certificate vStacklet did not issue. A staging certificate may be replaced by a production one.
##################################################################################
vstacklet::tls::state_check() {
	local cert ca
	cert="$(awk '/^[[:space:]]*ssl_certificate[[:space:]]/ {sub(/;.*/, "", $2); print $2; exit}' "${tls_file}")"
	ca="$(sed -n 's/^ca=//p' "${VSTACKLET_TLS_STATE}" 2>/dev/null | tail -n 1)"
	case "${cert}" in
	/etc/ssl/certs/ssl-cert-snakeoil.pem) return 0 ;;
	"/etc/nginx/ssl/${domain}/fullchain.pem")
		[[ ${ca} == "letsencrypt_test" && -z ${tls_staging} ]] && return 0
		[[ ${ca} == "letsencrypt_test" ]] && vstacklet::tls::die "${domain} already has a test certificate from Let's Encrypt's staging CA. Run vstacklet -tls without --tls-staging to replace it with a trusted one. Nothing was changed."
		vstacklet::tls::die "${domain} already has its Let's Encrypt certificate; acme.sh renews it (see root's crontab). To replace the Cloudflare token it renews with, use vstacklet --tls-token; to move acme.sh to the release this vStacklet pins, vstacklet --tls-update. Nothing was changed."
		;;
	*) vstacklet::tls::die "${domain} uses a certificate vStacklet did not issue (${cert:-none}); vStacklet leaves it as it is. Nothing was changed." ;;
	esac
}

##################################################################################
# @name: vstacklet::tls::addr
# @description: Prints this server's public IPv4 (4) or IPv6 (6) address as the internet sees it (behind any NAT): Cloudflare's trace service, else ipify; or nothing. IPv6 is asked only where the server has an IPv6 default route.
##################################################################################
vstacklet::tls::addr() {
	local ip="" url
	local -a urls=("https://1.1.1.1/cdn-cgi/trace" "https://api.ipify.org")
	if [[ $1 == 6 ]]; then
		[[ -n $(ip -6 route show default 2>/dev/null) ]] || return 0
		urls=("https://[2606:4700:4700::1111]/cdn-cgi/trace" "https://api6.ipify.org")
	fi
	for url in "${urls[@]}"; do
		ip="$(curl -"$1" -fsS --proto '=https' --tlsv1.2 --max-time 15 "${url}" 2>/dev/null | sed -n -e 's/^ip=//p' -e '/^[0-9a-fA-F:.]*$/p' | head -n 1)"
		if [[ $1 == 4 && ${ip} =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]] || [[ $1 == 6 && ${ip} =~ ^[0-9a-fA-F:]{2,39}$ && ${ip} == *:* ]]; then
			printf '%s\n' "${ip,,}"
			return 0
		fi
	done
}

##################################################################################
# @name: vstacklet::tls::doh
# @description: Prints the public DNS answers of one type (1 for A, 28 for AAAA) for a name, read over HTTPS from Cloudflare's resolver (so the server's own /etc/hosts never answers). Returns 1 when the resolver cannot be asked, 2 when it answers with an error other than "no such name" (SERVFAIL and the like).
##################################################################################
vstacklet::tls::doh() {
	local out st
	out="$(curl -fsS --proto '=https' --tlsv1.2 --max-time 20 -H 'accept: application/dns-json' "https://cloudflare-dns.com/dns-query?name=$1&type=$2" 2>/dev/null)" || return 1
	st="$(jq -r '.Status' 2>/dev/null <<<"${out}")"
	[[ ${st} == 0 || ${st} == 3 ]] || return 2
	jq -r --argjson t "$2" '.Answer[]? | select(.type == $t) | .data' <<<"${out}" | tr 'A-F' 'a-f' | sed 's/\.$//'
}

##################################################################################
# @name: vstacklet::tls::preflight
# @description: Every check before the TLS step changes anything. The server's public address; acme.sh not set up by someone else; then for HTTP validation that the name's public A and AAAA records point at this server (the site serving the challenge files is proved later, just before Let's Encrypt is asked), and for Cloudflare the token (read without echo), the zone, and the plan for the name's records, shown and, when it creates or changes any record, agreed to with a typed yes. In -tls mode a failed check stops with nothing changed; at install a failed DNS check skips the certificate with directions and the install goes on, while a refused token or record plan stops the install before its first change.
##################################################################################
vstacklet::tls::preflight() {
	local how="$1" a4="" a6="" got bad="" rc=0
	declare -g tls_go=0 tls_ip4="" tls_ip6="" vstacklet_tls_why=""
	vstacklet::tls::pins
	vstacklet::tls::tools
	tls_ip4="$(vstacklet::tls::addr 4)"
	tls_ip6="$(vstacklet::tls::addr 6)"
	if [[ -z ${tls_ip4}${tls_ip6} ]]; then
		vstacklet::tls::stop "${how}" "this server's public address could not be read (Cloudflare's trace service and ipify did not answer), so the DNS check cannot run"
		return 0
	fi
	if [[ -e ${VSTACKLET_ACME_HOME} && ! -f ${VSTACKLET_TLS_STATE} ]]; then
		vstacklet::tls::stop "${how}" "acme.sh is already set up in ${VSTACKLET_ACME_HOME} outside vStacklet; vStacklet leaves it as it is, so issue the certificate with it yourself (see the README's Using your own certificate)"
		return 0
	fi
	if [[ ${tls_dns} == "cloudflare" ]]; then
		vstacklet::tls::cf_preflight || vstacklet::tls::die "${vstacklet_tls_why}. Nothing was changed."
		tls_go=1
		return 0
	fi
	# @script-note: HTTP-01: Let's Encrypt connects to port 80 of every address the name has; the name must point here, and only here
	if [[ ${how} == "install" && ${http_port:-80} != 80 ]]; then
		vstacklet::tls::stop "${how}" "the site listens for HTTP on port ${http_port}, and Let's Encrypt checks port 80; use --dns cloudflare, or leave out -http"
		return 0
	fi
	if [[ ${how} == "tls" ]] && ! grep -qE '^[[:space:]]*listen[[:space:]]+(\*:)?80;' "${tls_file}"; then
		vstacklet::tls::stop "${how}" "the site does not listen for HTTP on port 80 (${tls_file}), and Let's Encrypt checks port 80; use --dns cloudflare"
	fi
	a4="$(vstacklet::tls::doh "${domain}" 1)" || rc=$?
	((rc)) || a6="$(vstacklet::tls::doh "${domain}" 28)" || rc=$?
	if ((rc == 1)); then
		vstacklet::tls::stop "${how}" "the public DNS for ${domain} could not be read (Cloudflare's resolver did not answer)"
		return 0
	elif ((rc == 2)); then
		vstacklet::tls::stop "${how}" "the public DNS for ${domain} answered with an error (its name servers may be failing); Let's Encrypt would fail the same way"
		return 0
	fi
	if [[ -z ${a4}${a6} ]]; then
		vstacklet::tls::stop "${how}" "${domain} has no A or AAAA record in public DNS yet; point it at this server (${tls_ip4}${tls_ip6:+ ${tls_ip6}}), then run vstacklet -tls"
		return 0
	fi
	for got in ${a4}; do [[ ${got} == "${tls_ip4}" ]] || bad+=" ${got}"; done
	for got in ${a6}; do [[ ${got} == "${tls_ip6}" ]] || bad+=" ${got}"; done
	if [[ -n ${bad} ]]; then
		vstacklet::tls::stop "${how}" "${domain} points at${bad}, not this server (${tls_ip4:-no IPv4}${tls_ip6:+, ${tls_ip6}}); Let's Encrypt would check another server. Point every A and AAAA record of ${domain} here, then run vstacklet -tls. If the name is proxied through Cloudflare (orange cloud), use --dns cloudflare instead"
		return 0
	fi
	tls_go=1
}

# @script-note: a failed check: -tls stops with nothing changed; the install skips the certificate and says how to get it later
vstacklet::tls::stop() {
	[[ $1 == "tls" ]] && vstacklet::tls::die "$2. Nothing was changed."
	[[ ${tls_go} == "skip" ]] && return 0
	declare -g tls_go="skip"
	vstacklet_tls_why="$2"
	vstacklet::shell::text::warning "Let's Encrypt: no certificate will be issued in this install: $2."
	vstacklet::shell::text::warning "The site keeps a temporary certificate until then; after the install, once the name points here, run: vstacklet -tls"
}

##################################################################################
# @name: vstacklet::tls::token_read
# @description: Reads the Cloudflare API token from standard input without echo (a prompt at a terminal), never from an option or the environment, so it is in no command's arguments, no environment and no log. Accepts only the characters Cloudflare tokens use. Sets vstacklet_cf_token (never exported).
##################################################################################
vstacklet::tls::token_read() {
	local t=""
	if [[ -t 0 ]]; then
		printf 'Cloudflare API token for %s (Zone Read and DNS Edit on this zone; not shown as you type): ' "${domain}" >&2
		IFS= read -rs t || t=""
		printf '\n' >&2
	else
		IFS= read -r t || [[ -n ${t} ]] || t=""
	fi
	t="${t%$'\r'}"
	[[ ${t} =~ ^[A-Za-z0-9_-]{32,128}$ ]] || { vstacklet_tls_why="the Cloudflare API token was empty or not in the form Cloudflare issues (letters, digits, _ and -)"; return 1; }
	declare -g vstacklet_cf_token="${t}"
}

##################################################################################
# @name: vstacklet::tls::cf
# @description: One call to Cloudflare's API: $1 method, $2 path, $3 a JSON body or nothing. The token goes to curl on its standard input as a config line, never in its arguments or environment. Prints the answer; returns 0 when Cloudflare answers success, 1 when it answers with an error, 2 when it does not answer.
##################################################################################
vstacklet::tls::cf() {
	local out
	local -a body=()
	[[ -n ${3-} ]] && body=(--data-binary "$3")
	out="$(printf 'header = "Authorization: Bearer %s"\n' "${vstacklet_cf_token}" | curl -sS --proto '=https' --tlsv1.2 --max-time 30 -K - -X "$1" -H 'Content-Type: application/json' "${body[@]}" "https://api.cloudflare.com/client/v4$2" 2>/dev/null)"
	printf '%s' "${out}"
	[[ -n ${out} ]] || return 2
	[[ $(jq -r '.success' 2>/dev/null <<<"${out}") == "true" ]] || return 1
}

# @script-note: why a Cloudflare call failed, for a message (never holds the token): Cloudflare's first error, or that the API did not answer
vstacklet::tls::cf_error() {
	[[ -n $1 ]] || { printf "Cloudflare's API did not answer"; return 0; }
	jq -r '(.errors[0] | "\(.code): \(.message)") // "an answer vStacklet cannot read"' 2>/dev/null <<<"$1" | head -c 200
}

# @script-note: a Cloudflare id (zone or record) as Cloudflare prints it, checked before it reaches a URL or a file
vstacklet::tls::cf_id() {
	[[ $1 =~ ^[0-9a-f]{32}$ ]]
}

##################################################################################
# @name: vstacklet::tls::cf_zone
# @description: Finds the active Cloudflare zone holding the name, walking up its labels (Zone Read); sets tls_zone and tls_zone_name, or vstacklet_tls_why and returns 1.
##################################################################################
vstacklet::tls::cf_zone() {
	local z="${domain}" out id rc
	declare -g tls_zone="" tls_zone_name=""
	while [[ ${z} == *.* ]]; do
		rc=0
		out="$(vstacklet::tls::cf GET "/zones?name=${z}&status=active")" || rc=$?
		if ((rc == 2)); then vstacklet_tls_why="Cloudflare's API could not be reached from this server"; return 1; fi
		if ((rc == 1)); then vstacklet_tls_why="Cloudflare refused the token ($(vstacklet::tls::cf_error "${out}")); check it is active and has Zone Read and DNS Edit on the zone of ${domain}"; return 1; fi
		id="$(jq -r '.result[0].id // empty' <<<"${out}")"
		if vstacklet::tls::cf_id "${id}"; then tls_zone="${id}" tls_zone_name="${z}" && return 0; fi
		[[ ${z} == *.*.* ]] || break
		z="${z#*.}"
	done
	vstacklet_tls_why="no active Cloudflare zone the token can read holds ${domain}; give the token Zone Read on that zone"
	return 1
}

##################################################################################
# @name: vstacklet::tls::cf_preflight
# @description: For --dns cloudflare: reads the token, finds the zone, reads the name's CNAME, A and AAAA records, and plans them: a missing A record (and AAAA where the server has public IPv6) is created pointing here, DNS only unless --dns-proxied; one that already points here is kept; one that points elsewhere is changed. Any create or change needs a typed yes; a keep-only plan asks nothing. A CNAME, more than one record of a type, or a record of a family the server has no public address in is refused. Changes nothing.
##################################################################################
vstacklet::tls::cf_preflight() {
	local out id n t ip cont prox fam
	vstacklet::tls::token_read || return 1
	declare -ga tls_plan=()
	vstacklet::tls::cf_zone || return 1
	out="$(vstacklet::tls::cf GET "/zones/${tls_zone}/dns_records?type=CNAME&name=${domain}")" || { vstacklet_tls_why="the DNS records of ${tls_zone_name} could not be listed ($(vstacklet::tls::cf_error "${out}")); the token needs DNS Edit on that zone"; return 1; }
	[[ $(jq -r '.result | length' <<<"${out}") == 0 ]] || { vstacklet_tls_why="${domain} is a CNAME at Cloudflare; vStacklet makes A and AAAA records only, so remove the CNAME or point its target here yourself"; return 1; }
	for t in A AAAA; do
		ip="${tls_ip4}" fam="IPv4"
		[[ ${t} == AAAA ]] && ip="${tls_ip6}" fam="IPv6"
		out="$(vstacklet::tls::cf GET "/zones/${tls_zone}/dns_records?type=${t}&name=${domain}")" || { vstacklet_tls_why="the DNS records of ${tls_zone_name} could not be listed ($(vstacklet::tls::cf_error "${out}"))"; return 1; }
		n="$(jq -r '.result | length' <<<"${out}")"
		if ((n > 1)); then vstacklet_tls_why="${domain} has ${n} ${t} records at Cloudflare; vStacklet changes one only, so leave one, pointing here"; return 1; fi
		if ((n == 0)); then
			[[ -n ${ip} ]] && tls_plan+=("create ${t} ${ip} ${tls_proxied:-0}")
			continue
		fi
		id="$(jq -r '.result[0].id' <<<"${out}")" cont="$(jq -r '.result[0].content' <<<"${out}" | tr 'A-F' 'a-f')" prox="$(jq -r '.result[0].proxied' <<<"${out}")"
		if ! vstacklet::tls::cf_id "${id}" || [[ ! ${cont} =~ ^[0-9a-f.:]{2,39}$ ]]; then vstacklet_tls_why="Cloudflare's answer for the ${t} record of ${domain} could not be read"; return 1; fi
		if [[ -z ${ip} ]]; then vstacklet_tls_why="${domain} has an ${t} record at Cloudflare (${cont}), and this server has no public ${fam} address; remove that record, or give the server ${fam}, then run again"; return 1; fi
		if [[ ${cont} == "${ip}" ]]; then tls_plan+=("keep ${t} ${ip} ${id} ${prox}"); else tls_plan+=("change ${t} ${ip} ${id} ${cont}"); fi
	done
	[[ ${#tls_plan[@]} -gt 0 ]] || { vstacklet_tls_why="this server's public address could not be read"; return 1; }
	vstacklet::tls::cf_confirm
}

# @script-note: shows the record plan; creating or changing a record decides where visitors go, so either needs the word yes
vstacklet::tls::cf_confirm() {
	local p ans="" ask=0 when
	local -a w
	# @script-note: records to create go out before the certificate only when nothing in the plan changes a record: a name nobody reached before then points here when the certificate is asked for; when any record points elsewhere, every create and change waits until the certificate is installed, so visitors never split between servers by address family
	declare -g tls_late=0
	local creates=0 a4="" a6="" got why=""
	for p in "${tls_plan[@]}"; do
		[[ ${p} == change* ]] && tls_late=1
		[[ ${p} == create* ]] && creates=1
	done
	# @script-note: a name with no record of its own may still be answered by a wildcard or another record at Cloudflare; any public answer that is not this server, or no answer, moves every create after the certificate
	if ((creates && !tls_late)); then
		if ! a4="$(vstacklet::tls::doh "${domain}" 1)" || ! a6="$(vstacklet::tls::doh "${domain}" 28)"; then
			tls_late=1 why="the public DNS for ${domain} could not be read"
		else
			for got in ${a4}; do [[ ${got} == "${tls_ip4}" ]] || { tls_late=1 why="${domain} already answers in public DNS with ${got} (a wildcard record?)"; }; done
			for got in ${a6}; do [[ ${got} == "${tls_ip6}" ]] || { tls_late=1 why="${domain} already answers in public DNS with ${got} (a wildcard record?)"; }; done
		fi
		[[ -n ${why} ]] && vstacklet::tls::say "${why}, so the records are created only once the certificate is installed"
	fi
	when="before the certificate is asked for"
	((tls_late)) && when="once the certificate is installed"
	vstacklet::tls::say "Cloudflare zone ${tls_zone_name}: the DNS records for ${domain}:"
	for p in "${tls_plan[@]}"; do
		read -ra w <<<"${p}"
		case "${w[0]}" in
		create)
			ask=1
			vstacklet::tls::say " - create ${w[1]}$([[ ${w[1]} == AAAA ]] && echo ' (IPv6)') ${domain} -> ${w[2]} ($([[ ${w[3]} == 1 ]] && echo 'proxied through Cloudflare' || echo 'DNS only')), ${when}"
			;;
		keep) vstacklet::tls::say " - keep ${w[1]} ${domain} -> ${w[2]} (already points here)" ;;
		change)
			ask=1
			vstacklet::tls::say " - change ${w[1]} ${domain} from ${w[4]} to ${w[2]} ${when}: visitors reach this server from then on"
			;;
		esac
	done
	((ask)) || return 0
	if [[ -t 0 ]]; then printf 'vStacklet TLS: type yes to make these DNS changes: ' >&2; fi
	IFS= read -r ans || ans=""
	[[ ${ans} == "yes" ]] || { vstacklet_tls_why="the DNS changes were not agreed to (no yes)"; return 1; }
}

##################################################################################
# @name: vstacklet::tls::cf_records
# @description: Carries out the record plan's steps of the kinds named (create, change) at Cloudflare, notes each record in the TLS state file (created=, or changed= with its old address), then reads it back: it must point here. See vstacklet::tls::cf_confirm for when each runs.
##################################################################################
vstacklet::tls::cf_records() {
	local p out id body
	local -a w
	for p in "${tls_plan[@]}"; do
		read -ra w <<<"${p}"
		[[ " $* " == *" ${w[0]} "* ]] || continue
		if [[ ${w[0]} == "create" ]]; then
			body="$(jq -cn --arg t "${w[1]}" --arg n "${domain}" --arg c "${w[2]}" --argjson p "$([[ ${w[3]} == 1 ]] && echo true || echo false)" '{type: $t, name: $n, content: $c, ttl: 1, proxied: $p, comment: "made by vStacklet for its Let'"'"'s Encrypt certificate"}')"
			out="$(vstacklet::tls::cf POST "/zones/${tls_zone}/dns_records" "${body}")" || { vstacklet_tls_why="Cloudflare refused to create the ${w[1]} record ($(vstacklet::tls::cf_error "${out}")); the token needs DNS Edit on ${tls_zone_name}"; return 1; }
			id="$(jq -r '.result.id' <<<"${out}")"
			vstacklet::tls::cf_id "${id}" || { vstacklet_tls_why="Cloudflare's answer to the ${w[1]} record's creation could not be read"; return 1; }
			printf 'created=%s %s %s %s\n' "${w[1]}" "${domain}" "${tls_zone}" "${id}" >>"${VSTACKLET_TLS_STATE}"
			vstacklet::tls::say "created ${w[1]} ${domain} -> ${w[2]} at Cloudflare"
		else
			body="$(jq -cn --arg c "${w[2]}" '{content: $c}')"
			out="$(vstacklet::tls::cf PATCH "/zones/${tls_zone}/dns_records/${w[3]}" "${body}")" || { vstacklet_tls_why="Cloudflare refused to change the ${w[1]} record ($(vstacklet::tls::cf_error "${out}"))"; return 1; }
			printf 'changed=%s %s %s %s %s\n' "${w[1]}" "${domain}" "${tls_zone}" "${w[3]}" "${w[4]}" >>"${VSTACKLET_TLS_STATE}"
			vstacklet::tls::say "changed ${w[1]} ${domain} from ${w[4]} to ${w[2]} at Cloudflare"
		fi
		out="$(vstacklet::tls::cf GET "/zones/${tls_zone}/dns_records?type=${w[1]}&name=${domain}")" || { vstacklet_tls_why="Cloudflare's ${w[1]} record for ${domain} could not be read back"; return 1; }
		[[ $(jq -r '.result[0].content // empty' <<<"${out}" | tr 'A-F' 'a-f') == "${w[2]}" ]] || { vstacklet_tls_why="the ${w[1]} record of ${domain} at Cloudflare does not read back as this server's address (${w[2]}) after the ${w[0]}"; return 1; }
	done
	return 0
}

##################################################################################
# @name: vstacklet::tls::acme_install
# @description: Installs acme.sh at the pinned release into /root/.acme.sh, without an alias in root's profile and with acme.sh's own cron line, then writes vStacklet's Cloudflare hook beside acme.sh's own DNS plugins. Over an acme.sh vStacklet installed earlier, the account, the certificates and the cron line stay.
##################################################################################
vstacklet::tls::acme_install() {
	local work got ver odd
	work="$(mktemp -d /root/.vstacklet-acme.XXXXXX)" || { vstacklet_tls_why="no private folder for the acme.sh download"; return 1; }
	chmod 700 "${work}"
	if ! curl -fsS --proto '=https' --tlsv1.2 --max-time 120 -o "${work}/acme.tar.gz" "https://codeload.github.com/acmesh-official/acme.sh/tar.gz/${VSTACKLET_ACME_COMMIT}" 2>>"${vslog}"; then
		rm -rf -- "${work}"
		vstacklet_tls_why="acme.sh ${VSTACKLET_ACME_TAG} could not be downloaded from GitHub"
		return 1
	fi
	if ! { mkdir -m 700 "${work}/src" && tar -xzf "${work}/acme.tar.gz" -C "${work}/src" --strip-components=1 --no-same-owner 2>>"${vslog}"; }; then
		rm -rf -- "${work}"
		vstacklet_tls_why="the acme.sh download could not be unpacked"
		return 1
	fi
	odd="$(cd "${work}/src" && find . ! -type f ! -type d -print -quit)"
	got="$(cd "${work}/src" && find . -type f -print0 | LC_ALL=C sort -z | xargs -0 sha256sum | sha256sum | cut -c1-64)"
	ver="$(sed -n "s/^VER=//p" "${work}/src/acme.sh" 2>/dev/null | head -n 1)"
	if [[ -n ${odd} || ${got} != "${VSTACKLET_ACME_TREE}" || ${ver} != "${VSTACKLET_ACME_TAG}" ]]; then
		rm -rf -- "${work}"
		vstacklet_tls_why="the acme.sh download does not match the pinned release ${VSTACKLET_ACME_TAG} (commit ${VSTACKLET_ACME_COMMIT:0:12}); nothing from it was run"
		return 1
	fi
	vstacklet::tls::say "installing acme.sh ${VSTACKLET_ACME_TAG} (checked against its pinned commit) ..."
	if ! (cd "${work}/src" && HOME=/root ./acme.sh --install --home "${VSTACKLET_ACME_HOME}" --noprofile) >>"${vslog}" 2>&1; then
		rm -rf -- "${work}"
		vstacklet_tls_why="acme.sh's install failed (see the log)"
		return 1
	fi
	rm -rf -- "${work}"
	if ! { chmod 700 "${VSTACKLET_ACME_HOME}" && vstacklet::tls::hook; }; then vstacklet_tls_why="vStacklet's Cloudflare hook could not be written into ${VSTACKLET_ACME_HOME}/dnsapi"; return 1; fi
	return 0
}

##################################################################################
# @name: vstacklet::tls::hook
# @description: Writes dns_vstacklet_cf.sh into acme.sh's dnsapi folder (root only). It makes the calls acme.sh's own dns_cf makes (the zone found by name with Zone Read, the _acme-challenge TXT record added, then found and deleted), but hands curl the Authorization header as a config line on its standard input: acme.sh's dns_cf passes it as a curl argument, which every local account can read while it runs. It reads the token from account.conf (SAVED_CF_Token) through acme.sh's own reader and saves nothing.
##################################################################################
vstacklet::tls::hook() {
	local d="${VSTACKLET_ACME_HOME}/dnsapi" t
	[[ -d ${d} ]] || return 1
	t="$(umask 077 && mktemp "${d}/.dns_vstacklet_cf.XXXXXX")" || return 1
	vstacklet::tls::hook_text >"${t}" && chmod 600 "${t}" && mv -f "${t}" "${d}/dns_vstacklet_cf.sh"
}

# @script-note: the hook's text; acme.sh sources it with its own sh (dash on Debian and Ubuntu), where printf is a builtin, so the token is never in a command's arguments
vstacklet::tls::hook_text() {
	cat <<'VSTACKLET_HOOK'
#!/usr/bin/env sh
# vStacklet's Cloudflare DNS hook for acme.sh, written by vStacklet (setup/lib/tls.sh); vstacklet --tls-update writes it again.
# The same calls as acme.sh's dns_cf, but the API token (SAVED_CF_Token in account.conf) reaches curl only as a config line
# on curl's standard input, never in a command's arguments, which every local account can read while a command runs.
# shellcheck disable=SC2034
dns_vstacklet_cf_info='vStacklet: Cloudflare, token on stdin'

dns_vstacklet_cf_add() {
  _vscf_zone "$1" || return 1
  _vscf_body="$(jq -cn --arg n "$1" --arg c "$2" '{type: "TXT", name: $n, content: $c, ttl: 120}')" || return 1
  _vscf_api POST "/zones/$_vscf_zid/dns_records" "$_vscf_body" || { _err "the TXT record for $1 could not be added at Cloudflare (no answer, or refused)"; return 1; }
  return 0
}

dns_vstacklet_cf_rm() {
  _vscf_zone "$1" || return 1
  _vscf_api GET "/zones/$_vscf_zid/dns_records?type=TXT&name=$1" || { _err "the TXT records for $1 could not be listed at Cloudflare (no answer, or refused)"; return 1; }
  for _vscf_id in $(printf '%s' "$_vscf_out" | jq -r --arg c "$2" '.result[] | select(.content == $c or .content == ("\"" + $c + "\"")) | .id'); do
    case "$_vscf_id" in "" | *[!0-9a-f]*) continue ;; esac
    _vscf_api DELETE "/zones/$_vscf_zid/dns_records/$_vscf_id" || _err "the TXT record $_vscf_id could not be deleted"
  done
  return 0
}

_vscf_api() {
  _vscf_tok="$(_readaccountconf_mutable CF_Token)"
  case "$_vscf_tok" in "" | *[!A-Za-z0-9_-]*)
    _err "no usable Cloudflare token in account.conf (SAVED_CF_Token); run vstacklet --tls-token"
    return 1
    ;;
  esac
  if [ -n "${3:-}" ]; then
    _vscf_out="$(printf 'header = "Authorization: Bearer %s"\n' "$_vscf_tok" | curl -sS --proto =https --tlsv1.2 --max-time 30 -K - -X "$1" -H 'Content-Type: application/json' --data-binary "$3" "https://api.cloudflare.com/client/v4$2")"
  else
    _vscf_out="$(printf 'header = "Authorization: Bearer %s"\n' "$_vscf_tok" | curl -sS --proto =https --tlsv1.2 --max-time 30 -K - -X "$1" "https://api.cloudflare.com/client/v4$2")"
  fi
  _vscf_tok=""
  [ "$(printf '%s' "$_vscf_out" | jq -r '.success' 2>/dev/null)" = "true" ]
}

_vscf_zone() {
  _vscf_h="$1"
  _vscf_zid=""
  while :; do
    _vscf_h="${_vscf_h#*.}"
    case "$_vscf_h" in *.*) ;; *) break ;; esac
    _vscf_api GET "/zones?name=$_vscf_h&status=active" || { _err "the zone of $1 could not be looked up at Cloudflare (no answer, or the token was refused)"; return 1; }
    _vscf_zid="$(printf '%s' "$_vscf_out" | jq -r '.result[0].id // empty')"
    case "$_vscf_zid" in "" | *[!0-9a-f]*) _vscf_zid="" ;; *) return 0 ;; esac
  done
  _err "no Cloudflare zone the token can read holds $1"
  return 1
}
VSTACKLET_HOOK
}

# @script-note: one acme.sh call, from its home, output to the log
vstacklet::tls::acme() {
	HOME=/root "${VSTACKLET_ACME_HOME}/acme.sh" --home "${VSTACKLET_ACME_HOME}" "$@" >>"${vslog}" 2>&1
}

# @script-note: the CA first, before any account is registered, so no account and no address ever reach acme.sh's default CA (ZeroSSL); -e goes to Let's Encrypt only
vstacklet::tls::acme_account() {
	vstacklet::tls::acme --set-default-ca --server "${tls_ca}" || { vstacklet_tls_why="acme.sh could not set ${tls_ca} as its CA"; return 1; }
	if [[ -n ${email} ]]; then
		vstacklet::tls::acme --register-account --server "${tls_ca}" -m "${email}" || { vstacklet_tls_why="the account could not be registered with Let's Encrypt"; return 1; }
	else
		vstacklet::tls::acme --register-account --server "${tls_ca}" || { vstacklet_tls_why="the account could not be registered with Let's Encrypt"; return 1; }
	fi
}

##################################################################################
# @name: vstacklet::tls::cf_save
# @description: Writes the Cloudflare token into acme.sh's account.conf as SAVED_CF_Token, the one place vStacklet's hook reads it from at every renewal: a new file made beside it, mode 600, root only, then renamed into place; no command is given the token. No zone ID is saved, and any Cloudflare credential in the certificate's own config is removed, so the token is kept in one place.
##################################################################################
vstacklet::tls::cf_save() {
	vstacklet::tls::cf_strip "${vstacklet_cf_token}"
}

# @script-note: account.conf and the certificate's own config without any Cloudflare credential (SAVED_CF_* and CF_* lines); with $1, SAVED_CF_Token='$1' is added to account.conf
vstacklet::tls::cf_strip() {
	local f="${VSTACKLET_ACME_HOME}/account.conf" c t
	if [[ -f ${f} || -n ${1-} ]]; then
		t="$(umask 077 && mktemp "${VSTACKLET_ACME_HOME}/.account.conf.XXXXXX")" || return 1
		{
			if [[ -f ${f} ]]; then grep -vE '^(SAVED_)?CF_[A-Za-z_]+=' "${f}"; fi
			if [[ -n ${1-} ]]; then printf "SAVED_CF_Token='%s'\n" "$1"; fi
			true
		} >"${t}" && chmod 600 "${t}" && mv -f "${t}" "${f}" || return 1
	fi
	c="${VSTACKLET_ACME_HOME}/${domain}_ecc/${domain}.conf"
	if [[ -f ${c} ]] && grep -qE '^(SAVED_)?CF_[A-Za-z_]+=' "${c}"; then
		t="$(umask 077 && mktemp "${c}.XXXXXX")" || return 1
		grep -vE '^(SAVED_)?CF_[A-Za-z_]+=' "${c}" >"${t}" && chmod 600 "${t}" && mv -f "${t}" "${c}" || return 1
	fi
	return 0
}

# @script-note: after a failed Cloudflare run the token is taken off the server, so none is left that nothing points at
vstacklet::tls::cf_forget() {
	[[ -f ${VSTACKLET_ACME_HOME}/account.conf ]] && grep -qE '^(SAVED_)?CF_Token=' "${VSTACKLET_ACME_HOME}/account.conf" || return 0
	vstacklet::tls::cf_strip && vstacklet_tls_why+="; the Cloudflare token was removed from this server (delete it at Cloudflare if you no longer need it)"
}

# @script-note: a certificate order on acme.sh's list that never reached the site is removed, so acme.sh's cron never retries it
vstacklet::tls::order_drop() {
	[[ -d ${VSTACKLET_ACME_HOME}/${domain}_ecc ]] || return 0
	vstacklet::tls::acme --remove -d "${domain}" --ecc
	rm -rf -- "${VSTACKLET_ACME_HOME:?}/${domain}_ecc"
}

##################################################################################
# @name: vstacklet::tls::http_check
# @description: Before Let's Encrypt is asked by HTTP: writes a random file under the document root's .well-known/acme-challenge/ and fetches it from this server by the site's name on port 80; a mismatch stops the step with nothing issued, so a broken challenge path never spends one of Let's Encrypt's five failed checks an hour.
##################################################################################
vstacklet::tls::http_check() {
	local t got d="${tls_root}/.well-known/acme-challenge"
	t="vstacklet-check-$(openssl rand -hex 16)"
	if ! { install -d -m 0755 "${d}" && printf '%s\n' "${t}" >"${d}/${t}" && chmod 644 "${d}/${t}"; }; then vstacklet_tls_why="${d} could not be written"; return 1; fi
	got="$(curl -fsS --max-time 15 --resolve "${domain}:80:127.0.0.1" "http://${domain}/.well-known/acme-challenge/${t}" 2>/dev/null)"
	rm -f -- "${d:?}/${t}"
	[[ ${got} == "${t}" ]] || { vstacklet_tls_why="this server does not serve the challenge files: http://${domain}/.well-known/acme-challenge/ did not return a test file from ${d} (is the site's ACME location still in ${tls_file}?)"; return 1; }
}

##################################################################################
# @name: vstacklet::tls::apply
# @description: The TLS step after its checks, in the order that leaves the least behind on a failure: acme.sh at the pin with its cron line confirmed, then the account (Let's Encrypt set first); with Cloudflare the token saved for renewals and, when the plan changes no record, the new records created; by HTTP the challenge path proved; then the certificate issued and its chain checked (ECDSA P-256; no fixed --days, so acme.sh renews when Let's Encrypt's renewal window (ARI) opens or by its own schedule), installed with the full chain to /etc/nginx/ssl/<site>/ (folder 700, key 600) with a reload of Nginx at every renewal, and the site pointed at it (nginx -t first, the old file put back on a failure), and only then the state file's site, method and CA lines; when the plan changes a record, every create and change comes last. Returns 0, 1 (no certificate; the site and the state as before, no saved token) or 2 (the certificate is installed; a record step failed), with vstacklet_tls_why set.
##################################################################################
vstacklet::tls::apply() {
	local d="/etc/nginx/ssl/${domain}" rc ca_name="Let's Encrypt" how="HTTP validation" hook="dns_vstacklet_cf" tls_was_staging=0 early=0
	declare -g tls_ca="letsencrypt"
	[[ -n ${tls_staging} ]] && tls_ca="letsencrypt_test" ca_name="Let's Encrypt's staging CA (a test certificate)"
	[[ ${tls_dns} == "cloudflare" ]] && how="DNS validation through Cloudflare"
	# @script-note: the state file exists from the start (empty on a first run), so an acme.sh left by a failed run is still known as vStacklet's and the next -tls goes ahead
	{ install -d -m 0700 /etc/vstacklet && (umask 077 && : >>"${VSTACKLET_TLS_STATE}"); } || { vstacklet_tls_why="${VSTACKLET_TLS_STATE} could not be made"; return 1; }
	# @script-note: a staging certificate's order is removed before the new one is asked for, so a failed run leaves it without renewals; the message says so
	[[ $(sed -n 's/^ca=//p' "${VSTACKLET_TLS_STATE}" | tail -n 1) == "letsencrypt_test" ]] && tls_was_staging=1
	vstacklet::tls::acme_install || return 1
	vstacklet::tls::cron_ok || return 1
	vstacklet::tls::acme_account || return 1
	if [[ ${tls_dns} == "cloudflare" ]]; then
		vstacklet::tls::cf_save || { vstacklet_tls_why="the Cloudflare token could not be saved for acme.sh"; vstacklet::tls::cf_forget; return 1; }
		if ((!tls_late)); then
			early=1
			vstacklet::tls::cf_records create || { vstacklet::tls::fail_notes "${early}" "${tls_was_staging}"; return 1; }
		fi
	else
		vstacklet::tls::cf_strip || { vstacklet_tls_why="an earlier Cloudflare token could not be removed from ${VSTACKLET_ACME_HOME}/account.conf"; return 1; }
		vstacklet::tls::http_check || return 1
	fi
	vstacklet::tls::order_drop
	vstacklet::tls::say "asking ${ca_name} for a certificate for ${domain} by ${how} ..."
	if [[ ${tls_dns} == "cloudflare" ]]; then
		vstacklet::tls::acme --issue --server "${tls_ca}" -d "${domain}" --dns "${hook}" --keylength ec-256
	else
		vstacklet::tls::acme --issue --server "${tls_ca}" -d "${domain}" -w "${tls_root}" --keylength ec-256
	fi
	rc=$?
	if [[ ${rc} != 0 ]]; then
		vstacklet_tls_why="Let's Encrypt did not issue the certificate (acme.sh exit ${rc}; the log names the reason)"
		# @script-note: the chain is checked on acme.sh's own copy before anything is installed where the site reads it
	elif [[ $(grep -c 'BEGIN CERTIFICATE' "${VSTACKLET_ACME_HOME}/${domain}_ecc/fullchain.cer" 2>/dev/null) -lt 2 ]]; then
		vstacklet_tls_why="the issued certificate's full chain is incomplete (${VSTACKLET_ACME_HOME}/${domain}_ecc/fullchain.cer)"
	elif ! { install -d -m 0700 "${d}" && vstacklet::tls::acme --install-cert -d "${domain}" --ecc --key-file "${d}/privkey.pem" --fullchain-file "${d}/fullchain.pem" --reloadcmd "systemctl reload nginx" && chmod 600 "${d}/privkey.pem" && chmod 644 "${d}/fullchain.pem"; }; then
		vstacklet_tls_why="acme.sh could not install the certificate into ${d}"
	elif vstacklet::tls::site_switch "${d}"; then
		# @script-note: the state's site, method and CA lines change only now, so a failed run never makes the server look as if it had a certificate it does not have
		(umask 077 && { grep -vE '^(site|method|ca|issued)=' "${VSTACKLET_TLS_STATE}" 2>/dev/null; printf 'site=%s\nmethod=%s\nca=%s\nissued=%s\n' "${domain}" "${tls_dns:-http}" "${tls_ca}" "$(date -u +%FT%TZ)"; } >"${VSTACKLET_TLS_STATE}.new" && mv -f "${VSTACKLET_TLS_STATE}.new" "${VSTACKLET_TLS_STATE}") || vstacklet::tls::warn "${VSTACKLET_TLS_STATE} could not be written; -tls, --tls-token and the rollback read it"
		if [[ ${tls_dns} == "cloudflare" ]] && ((tls_late)) && ! vstacklet::tls::cf_records create change; then
			vstacklet_tls_why="the certificate is installed and renews, but ${vstacklet_tls_why}; check the A and AAAA records of ${domain} at Cloudflare (${VSTACKLET_TLS_STATE} lists the ones vStacklet created or changed) and point them here yourself"
			return 2
		fi
		return 0
	fi
	vstacklet::tls::order_drop
	vstacklet::tls::fail_notes "${early}" "${tls_was_staging}"
	return 1
}

# @script-note: what a failed run leaves, added to its message: the saved token removed, records created early still at Cloudflare, a staging certificate no longer renewing
vstacklet::tls::fail_notes() {
	[[ ${tls_dns} == "cloudflare" ]] && vstacklet::tls::cf_forget
	if (($1)) && grep -q '^created=' "${VSTACKLET_TLS_STATE}" 2>/dev/null; then vstacklet_tls_why+="; the DNS records created for ${domain} stay at Cloudflare, pointing here (listed in ${VSTACKLET_TLS_STATE}), and the next run keeps them"; fi
	if (($2)); then vstacklet_tls_why+="; the site still has its staging certificate, which no longer renews: run vstacklet -tls again"; fi
	return 0
}

##################################################################################
# @name: vstacklet::tls::site_switch
# @description: Points the site's ssl_certificate at the full chain and ssl_certificate_key at the key, keeps the earlier file, checks with nginx -t and reloads; on a failed check or reload the earlier file is put back.
##################################################################################
vstacklet::tls::site_switch() {
	local d="$1" keep="/etc/vstacklet/site-before-tls.conf"
	install -m 0600 "${tls_file}" "${keep}" || { vstacklet_tls_why="the site file could not be kept before the change"; return 1; }
	sed -i -E -e "s|^([[:space:]]*)ssl_certificate[[:space:]]+[^;]+;|\1ssl_certificate ${d}/fullchain.pem;|" -e "s|^([[:space:]]*)ssl_certificate_key[[:space:]]+[^;]+;|\1ssl_certificate_key ${d}/privkey.pem;|" "${tls_file}"
	if nginx -t >>"${vslog}" 2>&1 && systemctl reload nginx >>"${vslog}" 2>&1; then
		rm -f -- "${keep}"
		return 0
	fi
	cat "${keep}" >"${tls_file}" && rm -f -- "${keep}"
	nginx -t >>"${vslog}" 2>&1 && systemctl reload nginx >>"${vslog}" 2>&1
	vstacklet_tls_why="Nginx refused the site with the new certificate (nginx -t, see the log); the site file was put back"
	return 1
}

##################################################################################
# @name: vstacklet::tls::cron_ok
# @description: Confirms renewal before any certificate is asked for: root's crontab holds acme.sh's own --cron line for /root/.acme.sh (acme.sh's --install writes it), and cron is enabled and running.
##################################################################################
vstacklet::tls::cron_ok() {
	crontab -l -u root 2>/dev/null | grep -F -- "--cron --home \"${VSTACKLET_ACME_HOME}\"" >/dev/null || { vstacklet_tls_why="acme.sh's renewal line is missing from root's crontab"; return 1; }
	if ! systemctl is-enabled --quiet cron 2>/dev/null || ! systemctl is-active --quiet cron 2>/dev/null; then
		vstacklet_tls_why="cron is not enabled and running, so acme.sh would never renew"
		return 1
	fi
	return 0
}

##################################################################################
# @name: vstacklet::tls::summary
# @description: What was installed, when it renews, and, for Cloudflare, where the token is kept and how to replace it.
##################################################################################
vstacklet::tls::summary() {
	local d="/etc/nginx/ssl/${domain}" end
	end="$(openssl x509 -in "${d}/fullchain.pem" -noout -enddate 2>/dev/null | cut -d= -f2)"
	vstacklet::shell::text::green "Let's Encrypt certificate installed for ${domain}$([[ ${tls_ca} == letsencrypt_test ]] && echo ' (staging: a test certificate browsers do not trust; run vstacklet -tls without --tls-staging for a trusted one)')"
	vstacklet::shell::text::white " - certificate with its full chain: ${d}/fullchain.pem; key: ${d}/privkey.pem (root only); valid until ${end:-unknown}"
	vstacklet::shell::text::white " - renewal: acme.sh's own line in root's crontab runs several times a day and renews when Let's Encrypt says to (ARI) or by acme.sh's schedule, then reloads Nginx; acme.sh ${VSTACKLET_ACME_TAG} lives in ${VSTACKLET_ACME_HOME}; vstacklet --tls-update installs the release a later vStacklet pins"
	if [[ ${tls_dns} == "cloudflare" ]]; then
		vstacklet::shell::text::white " - the Cloudflare API token acme.sh renews with is kept in ${VSTACKLET_ACME_HOME}/account.conf (SAVED_CF_Token, root only, mode 600). Replace it with vstacklet --tls-token when it expires, when someone who had it leaves, or if the server or a copy of that file may have been exposed; then delete the old token at Cloudflare."
	fi
}

##################################################################################
# @name: vstacklet::tls::token_replace
# @description: `vstacklet --tls-token`: reads a new Cloudflare token without echo, checks it reads the site's zone and records and can edit them (it creates and deletes a TXT record _vstacklet-check.<site>), then saves it for acme.sh's renewals in place of the old one. The old token is not revoked: delete it at Cloudflare afterwards.
##################################################################################
vstacklet::tls::token_replace() {
	local out id name
	[[ $(sed -n 's/^method=//p' "${VSTACKLET_TLS_STATE}" 2>/dev/null | tail -n 1) == "cloudflare" && -f ${VSTACKLET_ACME_HOME}/account.conf ]] || vstacklet::tls::die "this server's certificate was not issued through Cloudflare by vStacklet, so there is no token to replace. Nothing was changed."
	vstacklet::tls::token_read || vstacklet::tls::die "${vstacklet_tls_why}. Nothing was changed."
	vstacklet::tls::cf_zone || vstacklet::tls::die "the new token: ${vstacklet_tls_why}. Nothing was changed."
	name="_vstacklet-check.${domain}"
	out="$(vstacklet::tls::cf POST "/zones/${tls_zone}/dns_records" "$(jq -cn --arg n "${name}" '{type: "TXT", name: $n, content: "\"vStacklet token check\"", ttl: 120}')")" || vstacklet::tls::die "the new token cannot edit DNS records in ${tls_zone_name} ($(vstacklet::tls::cf_error "${out}")); renewals need DNS Edit. Nothing was changed."
	id="$(jq -r '.result.id' <<<"${out}")"
	if vstacklet::tls::cf_id "${id}"; then
		vstacklet::tls::cf DELETE "/zones/${tls_zone}/dns_records/${id}" >/dev/null || vstacklet::tls::warn "the check record ${name} could not be deleted; delete it in Cloudflare's dashboard."
	else
		vstacklet::tls::warn "Cloudflare's answer for the check record ${name} could not be read; delete it in Cloudflare's dashboard."
	fi
	vstacklet::tls::cf_save || vstacklet::tls::die "the new token could not be saved in ${VSTACKLET_ACME_HOME}/account.conf; the old one is still in use."
	vstacklet::tls::say "the new Cloudflare token is saved in ${VSTACKLET_ACME_HOME}/account.conf (root only) and acme.sh renews with it from now on. Delete the old token at Cloudflare (My Profile, API Tokens) now."
}

##################################################################################
# @name: vstacklet::tls::update
# @description: `vstacklet --tls-update`: on a server where vStacklet installed acme.sh, installs the release this vStacklet pins over it with the same checks as the first install (download by commit, tree digest, version line), writes vStacklet's Cloudflare hook again and confirms the cron line; the account, the certificates and their renewal settings stay. Nothing is done when the pinned release and the current hook are already there.
##################################################################################
vstacklet::tls::update() {
	local have
	local t
	[[ -f ${VSTACKLET_TLS_STATE} && -x ${VSTACKLET_ACME_HOME}/acme.sh ]] || vstacklet::tls::die "vStacklet did not install acme.sh on this server, so there is nothing to update. Nothing was changed."
	for t in curl tar sha256sum crontab; do command -v "${t}" >/dev/null 2>&1 || vstacklet::tls::die "${t} is not installed; --tls-update needs it. Nothing was changed."; done
	have="$(sed -n "s/^VER=//p" "${VSTACKLET_ACME_HOME}/acme.sh" | head -n 1)"
	if [[ ${have} != "${VSTACKLET_ACME_TAG}" && $(printf '%s\n%s\n' "${have}" "${VSTACKLET_ACME_TAG}" | sort -V | tail -n 1) == "${have}" ]]; then
		if cmp -s <(vstacklet::tls::hook_text) "${VSTACKLET_ACME_HOME}/dnsapi/dns_vstacklet_cf.sh"; then
			vstacklet::tls::say "acme.sh ${have} is newer than the release this vStacklet pins (${VSTACKLET_ACME_TAG}); vStacklet leaves it as it is. Nothing was changed."
		else
			vstacklet::tls::hook || vstacklet::tls::die "vStacklet's Cloudflare hook could not be written. Nothing else was changed."
			vstacklet::tls::say "acme.sh ${have} is newer than the release this vStacklet pins (${VSTACKLET_ACME_TAG}) and stays; vStacklet's Cloudflare hook was brought up to date."
		fi
		return 0
	fi
	if [[ ${have} == "${VSTACKLET_ACME_TAG}" ]] && cmp -s <(vstacklet::tls::hook_text) "${VSTACKLET_ACME_HOME}/dnsapi/dns_vstacklet_cf.sh"; then
		vstacklet::tls::say "acme.sh ${have} is the release this vStacklet pins, with the current hook; nothing to do."
		return 0
	fi
	vstacklet::log::check
	vstacklet::tls::acme_install || vstacklet::tls::die "${vstacklet_tls_why}. acme.sh ${have:-unknown} stays in place and keeps renewing. Log: ${vslog}"
	vstacklet::tls::cron_ok || vstacklet::tls::die "${vstacklet_tls_why}. Log: ${vslog}"
	vstacklet::tls::say "acme.sh is now ${VSTACKLET_ACME_TAG} (was ${have:-unknown}), with vStacklet's current hook; the account, the certificates and the renewal line are as before."
}

##################################################################################
# @name: vstacklet::domain::ssl (37)
# @description: The install's TLS step, with -d: runs vstacklet::tls::apply when the checks before the install passed. A failure here leaves the site on its temporary certificate with a warning and the install goes on; `vstacklet -tls` tries again later.
# @option: `-d | --domain` - the site's name, and a Let's Encrypt certificate for it
# @option: `-e | --email` - optional: the Let's Encrypt account's contact address (sent to Let's Encrypt only)
# @option: `--dns cloudflare` - validate through Cloudflare's DNS, the token read without echo; the A and AAAA records are made through Cloudflare's API
# @option: `--dns-proxied` - with --dns cloudflare: records vStacklet creates are proxied through Cloudflare
# @option: `--tls-staging` - a test certificate from Let's Encrypt's staging CA
# @example: vstacklet -nginx -mariadb -d example.com
# @example: vstacklet -nginx -mariadb -d example.com -e you@example.com --dns cloudflare
# @break
##################################################################################
vstacklet::domain::ssl() {
	local rc
	[[ -n ${domain} && ${tls_go} == 1 ]] || return 0
	vstacklet::shell::misc::nl
	systemctl is-active --quiet nginx || systemctl restart nginx >>"${vslog}" 2>&1
	declare -g tls_file="/etc/nginx/sites-available/${domain}.conf" tls_root="${web_root:-/var/www/html/vsapp}/public"
	vstacklet::tls::apply
	rc=$?
	case ${rc} in
	0) vstacklet::tls::summary ;;
	2)
		vstacklet::tls::summary
		vstacklet::shell::text::warning "Let's Encrypt: ${vstacklet_tls_why}."
		;;
	*) vstacklet::shell::text::warning "Let's Encrypt: no certificate was installed: ${vstacklet_tls_why}. The site keeps its temporary certificate; the rest of the install goes on. To try again after the install: vstacklet -tls" ;;
	esac
	unset vstacklet_cf_token
	vstacklet::shell::misc::nl
}
