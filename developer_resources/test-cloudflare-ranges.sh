#!/usr/bin/env bash
# shellcheck disable=2016,2034 # the checks are strings ok() evals later, so their variables expand there
# Offline test of vstacklet::nginx::cloudflare::ranges: the installed real-IP file takes Cloudflare's published lists only when they pass the checks, and keeps the shipped ranges with a warning otherwise. curl is replaced by a stub; needs no root and changes nothing outside a temporary folder.
set -uo pipefail
main() {
	local root fails=0 total=0 shipped v4 v6
	root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
	T="$(mktemp -d)" || return 1
	trap 'rm -rf "${T}"' EXIT
	shipped="${root}/config/nginx/server.configs/directives/cloudflare-real-ip.conf"
	# shellcheck source=/dev/null
	source "${root}/setup/lib/nginx.sh"
	vstacklet::shell::text::white() { printf '%s\n' "$*"; }
	vstacklet::shell::text::warning() { printf 'warning: %s\n' "$*"; }
	# the stub answers each list from files: body, exit code and error text per family
	curl() {
		local url="${!#}" fam
		fam="${url##*ips-v}"
		printf '%s\n' "${url}" >>"${T}/urls"
		[[ -s ${T}/err${fam} ]] && cat "${T}/err${fam}" >&2
		cat "${T}/body${fam}"
		return "$(cat "${T}/rc${fam}")"
	}
	v4="$(sed -n 's/^set_real_ip_from[[:space:]]*\([0-9.]*\/[0-9]*\);$/\1/p' "${shipped}")"
	v6="$(sed -n 's/^set_real_ip_from[[:space:]]*\([0-9a-f:]*:[0-9a-f:]*\/[0-9]*\);$/\1/p' "${shipped}")"
	# setup BODY4 BODY6 [RC4 RC6 ERR4 ERR6]
	setup() {
		printf '%s' "$1" >"${T}/body4"
		printf '%s' "$2" >"${T}/body6"
		echo "${3:-0}" >"${T}/rc4"
		echo "${4:-0}" >"${T}/rc6"
		printf '%s' "${5:-}" >"${T}/err4"
		printf '%s' "${6:-}" >"${T}/err6"
		: >"${T}/urls"
		cp "${shipped}" "${T}/real-ip.conf"
	}
	run() { vstacklet::nginx::cloudflare::ranges "${T}/real-ip.conf" 2>&1; }
	ok() {
		total=$((total + 1))
		if eval "$2"; then printf 'ok   %s\n' "$1"; else
			printf 'FAIL %s\n' "$1"
			fails=$((fails + 1))
		fi
	}
	ranges() { sed -n 's/^set_real_ip_from[[:space:]]*\(.*\);$/\1/p' "${T}/real-ip.conf"; }
	kept() { cmp -s "${shipped}" "${T}/real-ip.conf"; }
	# a list that fails must keep the shipped file byte for byte and say why
	refused() {
		local name="$1" b4="$2" b6="$3" want="$4" out
		setup "${b4}" "${b6}"
		out="$(run)"
		ok "${name}: shipped ranges kept" 'kept'
		ok "${name}: warning names the reason" '[[ ${out} == *"did not pass vStacklet'"'"'s checks (${want}"* && ${out} == *"ranges vStacklet shipped stay"* ]]'
	}
	local out lf=$'\n' esc=$'\e'
	# 1: the lists as published when this vStacklet was made
	setup "${v4}${lf}" "${v6}${lf}"
	out="$(run)"
	ok "current lists: ranges equal the published lists in order" '[[ $(ranges) == "${v4}${lf}${v6}" ]]'
	ok "current lists: 15 IPv4 and 7 IPv6" '[[ ${out} == *"(15 IPv4, 7 IPv6)"* ]]'
	ok "current lists: header kept" '[[ $(sed "/set_real_ip_from/,\$d;/ranges read from Cloudflare at install/d" "${T}/real-ip.conf") == $(sed "/set_real_ip_from/,\$d" "${shipped}") ]]'
	ok "current lists: marker line names the install date" 'grep -qx "# ranges read from Cloudflare at install, [0-9]\{4\}-[0-9][0-9]-[0-9][0-9]" "${T}/real-ip.conf"'
	ok "current lists: real_ip_header kept, last" '[[ $(tail -n1 "${T}/real-ip.conf") == "real_ip_header     CF-Connecting-IP;" ]]'
	ok "current lists: one real_ip_header" '[[ $(grep -c real_ip_header "${T}/real-ip.conf") == 1 ]]'
	ok "current lists: file mode 644" '[[ $(stat -c %a "${T}/real-ip.conf") == 644 ]]'
	ok "current lists: no temporary file left" '[[ $(find "${T}" -name "real-ip.conf.*" | wc -l) == 0 ]]'
	ok "current lists: both URLs over https" '[[ $(cat "${T}/urls") == "https://www.cloudflare.com/ips-v4${lf}https://www.cloudflare.com/ips-v6" ]]'
	# 2: Cloudflare changed its lists: a range added, one dropped, CRLF line ends and blank lines
	# shellcheck disable=2086 # one range per word
	setup "$(printf '%s\r\n' ${v4} 45.64.64.0/18 | grep -v '^131\.0\.72\.0/22')${lf}${lf}" "${v6}${lf}2a09:bac0::/29"
	out="$(run)"
	ok "changed lists: added IPv4 range trusted" 'ranges | grep -qx "45.64.64.0/18"'
	ok "changed lists: dropped IPv4 range gone" '! ranges | grep -qx "131.0.72.0/22"'
	ok "changed lists: added IPv6 range trusted" 'ranges | grep -qx "2a09:bac0::/29"'
	ok "changed lists: no carriage return written" '! grep -q $'"'"'\r'"'"' "${T}/real-ip.conf"'
	ok "changed lists: counts reported" '[[ ${out} == *"(15 IPv4, 8 IPv6)"* ]]'
	# 3: refusals, each keeping the shipped file
	refused "HTML page" "<html><body>Attention Required</body></html>" "${v6}" "entry 1 is not an allowed IPv4 range"
	refused "private range" "${v4}${lf}10.0.0.0/8" "${v6}" "entry 16 is not an allowed IPv4 range"
	refused "range inside a private block" "${v4}${lf}172.20.0.0/16" "${v6}" "entry 16 is not an allowed IPv4 range"
	refused "range holding a private block" "172.0.0.0/8${lf}${v4}" "${v6}" "entry 1 is not an allowed IPv4 range"
	refused "loopback" "${v4}${lf}127.0.0.0/8" "${v6}" "entry 16 is not an allowed IPv4 range"
	refused "multicast" "${v4}${lf}224.0.0.0/4" "${v6}" "entry 16 is not an allowed IPv4 range"
	refused "documentation IPv4" "${v4}${lf}203.0.113.0/24" "${v6}" "entry 16 is not an allowed IPv4 range"
	refused "everything" "0.0.0.0/0${lf}${v4}" "${v6}" "entry 1 is not an allowed IPv4 range"
	refused "broader than /8" "${v4}${lf}64.0.0.0/7" "${v6}" "entry 16 is not an allowed IPv4 range"
	refused "host bits set" "173.245.48.1/20${lf}${v4}" "${v6}" "entry 1 is not an allowed IPv4 range"
	refused "leading zero" "${v4}${lf}045.64.64.0/18" "${v6}" "entry 16 is not an allowed IPv4 range"
	refused "octet over 255" "${v4}${lf}45.264.64.0/18" "${v6}" "entry 16 is not an allowed IPv4 range"
	refused "no prefix" "${v4}${lf}45.64.64.0" "${v6}" "entry 16 is not an allowed IPv4 range"
	refused "two ranges on a line" "${v4}${lf}45.64.64.0/18 45.64.128.0/18" "${v6}" "entry 16 is not an allowed IPv4 range"
	refused "an nginx directive" "${v4}${lf}45.64.64.0/18; include /tmp/x" "${v6}" "entry 16 is not an allowed IPv4 range"
	refused "repeated range" "${v4}${lf}104.16.0.0/13" "${v6}" "entry 16 repeats a range"
	refused "short IPv4 list" "173.245.48.0/20${lf}103.21.244.0/22" "${v6}" "2 ranges, outside 5 to 100"
	refused "empty IPv4 list" "" "${v6}" "0 ranges, outside 5 to 100"
	refused "IPv6 in the IPv4 list" "${v4}${lf}2400:cb00::/32" "${v6}" "entry 16 is not an allowed IPv4 range"
	refused "IPv6 link-local" "${v4}" "${v6}${lf}fe80::/10" "entry 8 is not an allowed IPv6 range"
	refused "IPv6 unique local" "${v4}" "fd00::/16${lf}${v6}" "entry 1 is not an allowed IPv6 range"
	refused "IPv6 everything" "${v4}" "::/0${lf}${v6}" "entry 1 is not an allowed IPv6 range"
	refused "IPv6 broader than /16" "${v4}" "${v6}${lf}2a00::/12" "entry 8 is not an allowed IPv6 range"
	refused "IPv6 documentation" "${v4}" "${v6}${lf}2001:db8::/32" "entry 8 is not an allowed IPv6 range"
	refused "IPv6 range holding documentation" "${v4}" "${v6}${lf}2001::/20" "entry 8 is not an allowed IPv6 range"
	refused "IPv6 host bits set" "${v4}" "2400:cb00::1/32${lf}${v6}" "entry 1 is not an allowed IPv6 range"
	refused "IPv6 two ::" "${v4}" "${v6}${lf}2a09::bac0::/29" "entry 8 is not an allowed IPv6 range"
	refused "IPv6 trailing colon" "${v4}" "${v6}${lf}2a09:bac0::1:/128" "entry 8 is not an allowed IPv6 range"
	refused "IPv6 five-digit group" "${v4}" "${v6}${lf}2a09:bac00::/29" "entry 8 is not an allowed IPv6 range"
	refused "IPv6 nine groups" "${v4}" "${v6}${lf}2a09:1:2:3:4:5:6:7:8/128" "entry 8 is not an allowed IPv6 range"
	refused "short IPv6 list" "${v4}" "2400:cb00::/32${lf}2606:4700::/32" "2 ranges, outside 3 to 100"
	# accepted forms
	setup "${v4}" "${v6}${lf}2A09:BAC0::/29${lf}2a09:bac0:1:2:3:4:5:6/128${lf}2001:db9::/32"
	out="$(run)"
	ok "IPv6 upper case, full form and 2001:db9::/32 accepted" '[[ ${out} == *"(15 IPv4, 10 IPv6)"* ]]'
	# 4: the list's own text never reaches the terminal
	setup "${v4}${lf}${esc}]0;owned${esc}\\" "${v6}"
	out="$(run)"
	ok "escape sequence in a list: not printed" '[[ ${out} != *"${esc}"* && ${out} != *owned* ]] && kept'
	# 5: fetch failures
	setup "" "" 6 0 "curl: (6) Could not resolve host: www.cloudflare.com"
	out="$(run)"
	ok "no network: shipped ranges kept" 'kept'
	ok "no network: warning names curl's reason" '[[ ${out} == *"could not read Cloudflare'"'"'s IPv4 list (curl: (6) Could not resolve host: www.cloudflare.com)"* ]]'
	ok "no network: IPv6 list not asked for" '[[ $(wc -l <"${T}/urls") == 1 ]]'
	setup "${v4}" "" 0 22 "" "curl: (22) The requested URL returned error: 503${esc}[31m"
	out="$(run)"
	ok "IPv6 list errors: shipped ranges kept" 'kept'
	ok "IPv6 list errors: reason printed without control characters" '[[ ${out} == *"IPv6 list (curl: (22) The requested URL returned error: 503[31m)"* && ${out} != *"${esc}"* ]]'
	setup "" "" 7 0 ""
	out="$(run)"
	ok "fetch fails silently: warning says no reason given" '[[ ${out} == *"(no reason given)"* ]] && kept'
	# 6: no installed file: nothing fetched, nothing written
	rm -f "${T}/real-ip.conf"
	: >"${T}/urls"
	out="$(vstacklet::nginx::cloudflare::ranges "${T}/real-ip.conf" 2>&1)"
	ok "no installed file: returns quietly" '[[ -z ${out} && ! -e ${T}/real-ip.conf && ! -s ${T}/urls ]]'
	printf '%s/%s passed\n' "$((total - fails))" "${total}"
	((fails == 0))
}
main "$@"
