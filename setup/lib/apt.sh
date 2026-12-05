#!/usr/bin/env bash
##################################################################################
# <START METADATA>
# @file_name: apt.sh
# @version: 4.2.0
# @description: Package sources and the vendor keys vStacklet pins by fingerprint (with their expiry checks), the package plan and its install, and vstacklet --refresh-keys.
#
# @project_name: vstacklet
#
# @path: setup/lib/apt.sh
#
# @brief: Package sources and the vendor keys vStacklet pins by fingerprint (with their expiry checks), the package plan and its install, and vstacklet --refresh-keys. Sourced by setup/vstacklet-server-stack.sh through its loader; defines functions only, nothing runs at load time.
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
# @name: vstacklet::apt::pins
# @description: The vendor repositories vStacklet may add, and the primary-key fingerprints it trusts for each.
#
# notes:
# - a key file holding any other primary key is refused; a pinned key that is expired or revoked, or whose signing
#   subkeys have all expired or been revoked, is left out of the keyring with a notice, and the repository is refused
#   when no pinned key is left
# - a vendor that moves to a new primary key needs an updated vStacklet, because the pins live here
# @break
##################################################################################
vstacklet::apt::pins() {
	declare -gA VS_REPO_KEY_URL=(
		[nginx]="https://nginx.org/keys/nginx_signing.key"
		[sury]="https://packages.sury.org/php/apt.gpg"
		[mysql]="https://repo.mysql.com/RPM-GPG-KEY-mysql-2025"
		[varnish]="https://packages.varnish-software.com/varnish/varnish.pub.asc"
		[pgdg]="https://www.postgresql.org/media/keys/ACCC4CF8.asc"
	)
	# @script-note: nginx: read from the vendor's key file on 2026-11-24. 573BFD6B... is the fingerprint nginx.org publishes; 8540A6F1... and 9E9BE90E... carry its certification, and 8540A6F1... signs the repository's Release files.
	# @script-note: sury: read from the vendor's key file on 2026-11-24 (no fingerprint is published); the same key ships in the vendor's debsuryorg-archive-keyring 2025.11.18 package.
	# @script-note: mysql: BCA43417... is the fingerprint MySQL's 8.4 manual prints (Signature Checking Using GnuPG; key ID B7B3B788A8D3785C for 8.4.7 and later); read from the vendor's 2025 key file on 2026-12-01, valid to 2027-10-23, and it signs the Release files of bookworm, trixie and noble, and of resolute (read 2026-12-04).
	declare -gA VS_REPO_FPRS=(
		[nginx]="573BFD6B3D8FBC641079A6ABABF5BD827BD9BF62 8540A6F18833A80E9C1653A42FD21310B49F6B46 9E9BE90EACBCDE69FE9B204CBCDCD8A38D88A2B3"
		[sury]="15058500A0235D97F5D10063B188E2B695BD4743"
		[mysql]="BCA43417C3B485DD128EC6D4B7B3B788A8D3785C"
		[varnish]="694566269779DFAC975ED9BDD0525EAE838B3344"
		[pgdg]="B97B0AFCAA1A47F044F244A07FCC7D46ACCC4CF8"
	)
	# @script-note: the Origin field of each vendor's Release file, as apt reports it (o=)
	# @script-note: varnish: 694566269779... is the primary key of the vendor's key file (no fingerprint is published), read from the file on 2026-12-03 on Debian 12, Debian 13 and Ubuntu 24.04 (valid to 2050-12-12); its signing subkey 27D2BF21..., valid to 2027-12-18, signs the Release files of bookworm, trixie and noble, and of resolute (read 2026-12-04).
	# @script-note: pgdg: B97B0AFC... is the fingerprint postgresql.org's Debian and Ubuntu download pages publish (rsa4096, created 2011-10-13, no expiry), read from the key file on 2026-12-03 on Debian 12, Debian 13 and Ubuntu 24.04; it signs the Release files of bookworm-pgdg, trixie-pgdg and noble-pgdg, and of resolute-pgdg (read 2026-12-04).
	declare -gA VS_REPO_ORIGIN=([nginx]="nginx" [sury]="deb.sury.org" [mysql]="MySQL" [varnish]="Varnish" [pgdg]="apt.postgresql.org")
	# @script-note: vendor libraries that may replace an installed release package, per release and PHP, read from the vendor's package index; none is needed for bookworm with PHP 8.4 (read 2026-11-24), and none for bookworm with 8.3 or 8.5 (lab install and rollback, 2026-11-24), none for trixie with PHP 8.4 (lab install and rollback, 2026-11-25), and none for trixie with 8.3 or 8.5 (read 2026-11-29: their library needs are met by Debian 13's own versions), and none for resolute with 8.3 or 8.4 (lab install and rollback, 2026-12-04: apart from PHP's own packages, only php-common came from the vendor). A pair whose plan replaces any other installed package from a vendor is refused.
	declare -gA VS_PHP_LIBS=()
}

##################################################################################
# @name: vstacklet::php::origin
# @description: Where the chosen PHP comes from on this release: the release's own archive when it ships that version, otherwise packages.sury.org. Prints "os" or "sury".
##################################################################################
vstacklet::php::origin() {
	case "${codename}-${php}" in
	trixie-8.4 | noble-8.3 | resolute-8.5) printf 'os\n' ;;
	*) printf 'sury\n' ;;
	esac
}

##################################################################################
# @name: vstacklet::dependencies::array (11)
# @description: The one list of packages the install adds through apt, for the options chosen: the installer's own tools, PHP and its extensions, nginx, and MariaDB or MySQL. The gate checks this list and the install installs exactly it, in one apt call.
#
# notes:
# - PHP extensions are split into required (a missing one stops the install) and optional (a missing one is skipped with a message)
# - no 3.x build tools, no NFS client, no PPA tooling; the FTP server (vsftpd, with pam_pwdfile for its one login) only with -ftp; sendmail (with libsasl2-modules, for a relay that asks for a login) only with -sendmail; Varnish 9.1 (with the compiler it builds its rules with) only with -varnish; Redis (redis-server, from the release's archive) and PHP's redis extension only with -redis; PostgreSQL 18 (server and client, from apt.postgresql.org) and PHP's pgsql extension only with -postgre
# @break
##################################################################################
vstacklet::dependencies::array() {
	declare -ga vs_packages=() vs_php_required=() vs_php_optional=() vs_php_skipped=()
	vs_packages=("lsb-release" "curl" "wget" "git" "gpg" "bind9-dnsutils" "dialog" "ssl-cert" "openssl" "ca-certificates" "apache2-utils" "sudo" "debconf-utils" "locales" "net-tools" "iproute2" "rsync" "dos2unix" "jq" "bc" "nano" "zip" "unzip" "htop" "vnstat" "vnstati" "iptables" "iptables-persistent" "openssh-server" "fail2ban" "python3-systemd")
	[[ ${distro} == "Ubuntu" ]] && vs_packages+=("language-pack-en-base")
	if [[ -n ${php} ]]; then
		vs_php_required=("fpm" "cli" "common" "xml" "mbstring" "curl" "zip" "gd" "intl")
		[[ -n ${mariadb} || -n ${mysql} ]] && vs_php_required+=("mysql")
		[[ -n ${redis-} ]] && vs_php_required+=("redis")
		[[ -n ${postgresql-} ]] && vs_php_required+=("pgsql")
		vs_php_optional=("bcmath" "gmp" "readline" "soap" "igbinary" "msgpack" "imagick" "memcached")
		# @script-note: PHP 8.5 builds OPcache into PHP itself, so there is no package to install; its php.ini settings apply either way (seen on a lab install)
		[[ ${php} == "8.3" || ${php} == "8.4" ]] && vs_php_optional=("opcache" "${vs_php_optional[@]}")
	fi
	[[ -n ${nginx} ]] && vs_packages+=("nginx")
	# @script-note: -d: acme.sh renews from root's crontab, so cron must be installed
	[[ -n ${domain} ]] && vs_packages+=("cron")
	[[ -n ${mariadb} ]] && vs_packages+=("mariadb-server" "mariadb-client")
	[[ -n ${mysql} ]] && vs_packages+=("mysql-server" "mysql-client")
	[[ -n ${varnish-} ]] && vs_packages+=("varnish")
	[[ -n ${ftp-} ]] && vs_packages+=("vsftpd" "libpam-pwdfile")
	[[ -n ${sendmail-} ]] && vs_packages+=("sendmail" "libsasl2-modules")
	[[ -n ${redis-} ]] && vs_packages+=("redis-server")
	[[ -n ${postgresql-} ]] && vs_packages+=("postgresql-${VSTACKLET_PG_MAJOR}" "postgresql-client-${VSTACKLET_PG_MAJOR}")
	return 0
}

##################################################################################
# @name: vstacklet::apt::repos
# @description: The vendor repositories this install adds, from the options and the release.
##################################################################################
vstacklet::apt::repos() {
	declare -ga vs_repos=()
	[[ -n ${nginx} ]] && vs_repos+=("nginx")
	[[ -n ${php} && $(vstacklet::php::origin) == "sury" ]] && vs_repos+=("sury")
	[[ -n ${mysql} ]] && vs_repos+=("mysql")
	[[ -n ${varnish-} ]] && vs_repos+=("varnish")
	[[ -n ${postgresql-} ]] && vs_repos+=("pgdg")
	return 0
}

##################################################################################
# @name: vstacklet::apt::sources_text
# @description: The deb822 source file for a vendor repository. The gate's private copy and the file written to the server come from here; only the Signed-By path differs.
# @arg: $1 - repository name; $2 - keyring path for Signed-By
##################################################################################
vstacklet::apt::sources_text() {
	local uri comp suite="${codename}"
	case "$1" in
	nginx) uri="https://nginx.org/packages/${distro,,}" comp="nginx" ;;
	sury) uri="https://packages.sury.org/php" comp="main" ;;
	# @script-note: MySQL 8.4 LTS, the one series MySQL publishes for all four releases (8.0 left support on 2026-04-21 and has no trixie build)
	mysql) uri="https://repo.mysql.com/apt/${distro,,}" comp="mysql-8.4-lts" ;;
	# @script-note: one suite per release holds every Varnish line (6.0 to 9.1); the preferences keep the 9.1 LTS line
	varnish) uri="https://packages.varnish-software.com/varnish/${distro,,}" comp="main" ;;
	# @script-note: PostgreSQL's own repository has one suite per release (bookworm-pgdg, trixie-pgdg, noble-pgdg, resolute-pgdg) holding every supported major; the preferences keep PostgreSQL 18
	pgdg) uri="https://apt.postgresql.org/pub/repos/apt" comp="main" suite="$(vstacklet::apt::suite pgdg)" ;;
	*) return 1 ;;
	esac
	printf 'Types: deb\nURIs: %s\nSuites: %s\nComponents: %s\nArchitectures: %s\nSigned-By: %s\n' "${uri}" "${suite}" "${comp}" "${vstacklet_arch}" "$2"
}

# @script-note: the suite a vendor repository uses for this release (its Codename as apt reads it, n=)
vstacklet::apt::suite() {
	case "$1" in
	pgdg) printf '%s-pgdg\n' "${codename}" ;;
	*) printf '%s\n' "${codename}" ;;
	esac
}

##################################################################################
# @name: vstacklet::apt::prefs_text
# @description: The apt preferences file for a vendor repository.
##################################################################################
vstacklet::apt::prefs_text() {
	local libs="${VS_PHP_LIBS[${codename}-${php}]-}"
	case "$1" in
	nginx) printf '%s\n' "# vStacklet: nginx comes from nginx.org, never from the release's own archive." "Package: *" "Pin: origin nginx.org" "Pin-Priority: 900" ;;
	sury) printf '%s\n' "# vStacklet: PHP ${php} comes from packages.sury.org; every other package there stays below the release's own archive." "# The order matters: apt uses the first stanza that matches a package." "Package: php${php} php${php}-* php-common${libs:+ ${libs}}" "Pin: origin packages.sury.org" "Pin-Priority: 990" "" "Package: *" "Pin: origin packages.sury.org" "Pin-Priority: 100" ;;
	mysql) printf '%s\n' "# vStacklet: the MySQL server and client come from repo.mysql.com, never from the release's own archive; every other package there stays below the release's own archive." "# The order matters: apt uses the first stanza that matches a package." "Package: mysql-server mysql-client mysql-common mysql-community-*" "Pin: origin repo.mysql.com" "Pin-Priority: 990" "" "Package: *" "Pin: origin repo.mysql.com" "Pin-Priority: 100" ;;
	pgdg) printf '%s\n' "# vStacklet: PostgreSQL ${VSTACKLET_PG_MAJOR}, its common tools and its client library come from apt.postgresql.org, never from the release's own archive; every other package there stays below the release's own archive (its unnumbered postgresql package points at a newer major and is never installed)." "# The order matters: apt uses the first stanza that matches a package." "Package: postgresql-${VSTACKLET_PG_MAJOR} postgresql-client-${VSTACKLET_PG_MAJOR} postgresql-common postgresql-client-common libpq5" "Pin: origin apt.postgresql.org" "Pin-Priority: 990" "" "Package: *" "Pin: origin apt.postgresql.org" "Pin-Priority: 100" ;;
	varnish) printf '%s\n' "# vStacklet: Varnish 9.1 LTS from packages.varnish-software.com (supported until 2028-04-30); the release's own Varnish is never taken, a later line in the same suite is never taken, and every other package there stays below the release's own archive." "# The order matters: apt uses the first stanza that matches a package." "Package: varnish varnish-dev varnish-modules" "Pin: release o=${distro}" "Pin-Priority: -1" "" "Package: varnish varnish-dev varnish-modules" "Pin: version 9.1.*" "Pin-Priority: 990" "" "Package: *" "Pin: origin packages.varnish-software.com" "Pin-Priority: 100" ;;
	*) return 1 ;;
	esac
}

##################################################################################
# @name: vstacklet::apt::conflicts
# @description: Reads the server's own package sources (never writes them) and refuses, before any change, a CD-ROM source or an existing entry for a repository vStacklet would add or that would pull the stack away from the release's archive.
##################################################################################
vstacklet::apt::conflicts() {
	local f line host
	local -a files=()
	[[ -f /etc/apt/sources.list ]] && files+=("/etc/apt/sources.list")
	while IFS= read -r -d '' f; do files+=("${f}"); done < <(find /etc/apt/sources.list.d -maxdepth 1 -type f \( -name '*.list' -o -name '*.sources' \) -print0 2>/dev/null | sort -z)
	for f in "${files[@]}"; do
		# @script-note: active lines only: comments dropped; in deb822 files, a stanza with "Enabled: no" is skipped
		while IFS= read -r line; do
			[[ ${line} == *cdrom:* ]] && vstacklet::gate::refuse "this server lists a CD-ROM as a package source (${f}). Remove or comment out that line, then run vstacklet again."
			for host in packages.sury.org ppa.launchpadcontent.net/ondrej ppa.launchpad.net/ondrej nginx.org/packages packages.redis.io apt.postgresql.org packagecloud.io/varnishcache packages.varnish-software.com mariadb.org dlm.mariadb.com /mariadb/repo repo.mysql.com; do
				[[ ${line} == *"${host}"* ]] && vstacklet::gate::refuse "this server already has a package source for ${host%%/*} (${f}). vStacklet adds the repositories it needs itself and installs on fresh servers only."
			done
		done < <(awk 'BEGIN{RS=""; FS="\n"} { if ($0 ~ /(^|\n)[Ee]nabled:[ \t]*no/) next; n=split($0, l, "\n"); for (i=1;i<=n;i++) if (l[i] !~ /^[ \t]*#/) print l[i] }' "${f}")
	done
	return 0
}

##################################################################################
# @name: vstacklet::apt::key
# @description: Fetches a vendor key once into the gate's private folder, checks every primary key in it against the pins, and exports only the valid pinned keys as a binary keyring. Refuses an unpinned primary key, and a repository left with no valid pinned key; warns 90 days before a pinned key expires.
# @arg: $1 - repository name
##################################################################################
vstacklet::apt::key() {
	local name="$1" home="${vs_apt_tmp}/gnupg-$1" raw="${vs_apt_tmp}/keys/$1.raw" out="${vs_apt_tmp}/keys/$1.gpg"
	local -a pins valid=() seen=()
	local rec fpr validity expires now soon p cur="" caps last="" had_s="" pcaps="" vs_nosign="" k
	local -a keep=()
	read -r -a pins <<<"${VS_REPO_FPRS[${name}]}"
	install -d -m 0700 "${home}" || "${vs_refuse:-vstacklet::gate::refuse}" "could not prepare the key check for ${name}."
	curl -fsSL --proto '=https' --tlsv1.2 --max-time 60 -o "${raw}" "${VS_REPO_KEY_URL[${name}]}" || "${vs_refuse:-vstacklet::gate::refuse}" "could not download the ${name} repository key from ${VS_REPO_KEY_URL[${name}]}."
	gpg --homedir "${home}" --batch --quiet --no-autostart --import "${raw}" >/dev/null 2>&1 || "${vs_refuse:-vstacklet::gate::refuse}" "the ${name} repository key could not be read."
	now="$(date +%s)" soon=$(($(date +%s) + 90 * 86400))
	# @script-note: one "pub" record per primary key, followed by its "fpr" record; the second field is its validity (e expired, r revoked); "sub" records follow with each subkey's expiry and capabilities (s signs)
	while IFS=: read -r rec validity _ _ _ _ expires _ _ fpr _ caps _; do
		case "${rec}" in
		pub)
			vstacklet::apt::subkey_soon "${name}" "${cur}" "${last}" "${now}" "${soon}" "${had_s}" "${pcaps}"
			vstacklet::apt::drop_nosign
			p="${validity}|${expires}" cur="" last="" had_s="" pcaps="${caps}"
			;;
		sub)
			# @script-note: a valid signing subkey of a valid pinned key; the newest expiry counts (none means it does not expire)
			[[ -n ${cur} && ${caps} == *s* ]] || continue
			had_s=1
			[[ ${validity} != "e" && ${validity} != "r" && (-z ${expires} || ${expires} -gt ${now}) ]] || continue
			if [[ -z ${expires} ]]; then last="never"; elif [[ ${last} != "never" && (-z ${last} || ${expires} -gt ${last}) ]]; then last="${expires}"; fi
			;;
		fpr)
			[[ -n ${p} ]] || continue
			validity="${p%%|*}" expires="${p#*|}" p=""
			seen+=("${fpr}")
			[[ " ${pins[*]} " == *" ${fpr} "* ]] || "${vs_refuse:-vstacklet::gate::refuse}" "the ${name} repository key holds a key vStacklet does not trust (${fpr}). If the vendor changed its key, update vStacklet."
			if [[ ${validity} == "e" || ${validity} == "r" || (-n ${expires} && ${expires} -le ${now}) ]]; then
				"${vs_notice:-vstacklet::gate::notice}" "the ${name} key ${fpr} is expired or revoked and is left out."
				continue
			fi
			if [[ -n ${expires} && ${expires} -le ${soon} ]]; then
				"${vs_notice:-vstacklet::gate::notice}" "the ${name} key ${fpr} expires on $(date -d "@${expires}" +%F); run vstacklet --refresh-keys after the vendor renews it."
				# @script-note: kept for the end summary, where it will be read
				vs_key_expiry+=("the ${name} key ${fpr} expires on $(date -d "@${expires}" +%F)")
			fi
			valid+=("${fpr}")
			cur="${fpr}"
			;;
		esac
	done < <(gpg --homedir "${home}" --batch --with-colons --fixed-list-mode --list-keys 2>/dev/null)
	vstacklet::apt::subkey_soon "${name}" "${cur}" "${last}" "${now}" "${soon}" "${had_s}" "${pcaps}"
	vstacklet::apt::drop_nosign
	((${#seen[@]})) || "${vs_refuse:-vstacklet::gate::refuse}" "the ${name} repository key file holds no key."
	((${#valid[@]})) || "${vs_refuse:-vstacklet::gate::refuse}" "the ${name} repository has no valid trusted key left; update vStacklet."
	if ! gpg --homedir "${home}" --batch --quiet --export-options export-clean --export "${valid[@]}" >"${out}" 2>/dev/null || [[ ! -s ${out} ]]; then
		"${vs_refuse:-vstacklet::gate::refuse}" "the ${name} repository key could not be exported."
	fi
	gpgconf --homedir "${home}" --kill all >/dev/null 2>&1 || true
	return 0
}

# @script-note: takes the key subkey_soon left out (vs_nosign) off the caller's valid list
vstacklet::apt::drop_nosign() {
	[[ -n ${vs_nosign} ]] || return 0
	keep=()
	for k in "${valid[@]}"; do [[ ${k} == "${vs_nosign}" ]] || keep+=("${k}"); done
	valid=("${keep[@]}")
	vs_nosign=""
}

# @script-note: a vendor signs its Release files with a subkey, which can expire before the pinned key itself (apt then stops reading that repository): a notice and a line in the end summary when the newest valid signing subkey of pinned key $2 expires within 90 days ($3: its expiry, "never", or empty when it has none valid), on the reading that the vendor signs with its newest subkey; the key left out (vs_nosign, which drop_nosign reads) when every signing subkey has expired or been revoked ($6 set, $3 empty); nothing when the primary key signs itself ($7, its own capabilities, hold s)
vstacklet::apt::subkey_soon() {
	local name="$1" fpr="$2" last="$3" now="$4" soon="$5" had_s="${6-}" pcaps="${7-}"
	[[ -n ${fpr} && ${pcaps} != *s* ]] || return 0
	# @script-note: a key whose signing subkeys have all expired or been revoked is left out (its fingerprint in vs_nosign); the repository is refused below only when no valid pinned key is left
	if [[ -n ${had_s} && -z ${last} ]]; then
		"${vs_notice:-vstacklet::gate::notice}" "the ${name} key ${fpr}'s signing subkeys have all expired or been revoked; it is left out (run vstacklet --refresh-keys once the vendor publishes a renewed key)."
		vs_nosign="${fpr}"
		return 0
	fi
	[[ ${last} =~ ^[0-9]+$ && ${last} -le ${soon} ]] || return 0
	"${vs_notice:-vstacklet::gate::notice}" "the ${name} key ${fpr} signs with a subkey that expires on $(date -d "@${last}" +%F); run vstacklet --refresh-keys after the vendor renews it."
	vs_key_expiry+=("the ${name} key ${fpr}'s signing subkey expires on $(date -d "@${last}" +%F)")
}

##################################################################################
# @name: vstacklet::apt::private::setup
# @description: A private apt state for the gate: copies of the server's sources, preferences and package lists, plus the candidate vendor sources, keys and pins, so the check reads exactly what the install would use and writes nothing outside its own temporary folder.
##################################################################################
vstacklet::apt::private::setup() {
	local t f
	t="$(mktemp -d /tmp/vstacklet-apt.XXXXXXXX)" || vstacklet::gate::refuse "could not make a temporary folder for the package check."
	declare -g vs_apt_tmp="${t}"
	trap 'vstacklet::exit::cleanup' EXIT
	chmod 0755 "${t}"
	mkdir -p "${t}/etc/sources.list.d" "${t}/etc/preferences.d" "${t}/etc/apt.conf.d" "${t}/state/lists" "${t}/cache/archives/partial" "${t}/log" || vstacklet::gate::refuse "could not prepare the package check."
	install -d -m 0700 "${t}/keys"
	if [[ -f /etc/apt/sources.list ]]; then cp -p /etc/apt/sources.list "${t}/etc/sources.list"; else : >"${t}/etc/sources.list"; fi
	[[ -f /etc/apt/preferences ]] && cp -p /etc/apt/preferences "${t}/etc/preferences"
	find /etc/apt/sources.list.d -maxdepth 1 -type f \( -name '*.list' -o -name '*.sources' \) -exec cp -p -t "${t}/etc/sources.list.d" {} + 2>/dev/null
	find /etc/apt/preferences.d -maxdepth 1 -type f -exec cp -p -t "${t}/etc/preferences.d" {} + 2>/dev/null
	find /etc/apt/apt.conf.d -maxdepth 1 -type f -exec cp -p -t "${t}/etc/apt.conf.d" {} + 2>/dev/null
	# @script-note: the main /etc/apt/apt.conf is read after the parts, so it is copied in as an early part instead and the real one is skipped (Dir::Etc::main below); the private settings in the last part then win
	[[ -f /etc/apt/apt.conf ]] && cp -p /etc/apt/apt.conf "${t}/etc/apt.conf.d/00vstacklet-main-apt.conf"
	# @script-note: the package lists are seeded from the server's own (read only), so only changed indexes download again
	find /var/lib/apt/lists -maxdepth 1 -type f ! -name lock -exec cp -p -t "${t}/state/lists" {} + || vstacklet::gate::refuse "could not copy the package lists into ${t} (is /tmp full?)."
	[[ -f /var/lib/apt/extended_states ]] && cp -p /var/lib/apt/extended_states "${t}/state/extended_states"
	install -d -m 0700 "${t}/state/lists/partial"
	if id -u _apt >/dev/null 2>&1; then chown _apt:root "${t}/state/lists/partial" "${t}/cache/archives/partial"; chmod 0700 "${t}/cache/archives/partial"; fi
	chmod 0755 "${t}/state" "${t}/state/lists" "${t}/cache" "${t}/cache/archives"
	# @script-note: APT_CONFIG is read before the configuration parts, so it can point apt at the private copy of them; the last part clears every hook, so no hook runs or writes during the check
	{
		printf 'Dir::Etc::Parts "%s";\nDir::Etc::main "/dev/null";\n' "${t}/etc/apt.conf.d"
	} >"${t}/apt.conf"
	{
		printf '#clear APT::Update::Pre-Invoke;\n#clear APT::Update::Post-Invoke;\n#clear APT::Update::Post-Invoke-Success;\n#clear APT::Update::Post-Invoke-Stats;\n#clear DPkg::Pre-Invoke;\n#clear DPkg::Post-Invoke;\n#clear DPkg::Pre-Install-Pkgs;\n'
		printf 'Dir::State "%s";\nDir::State::status "/var/lib/dpkg/status";\nDir::Cache "%s";\nDir::Log "%s";\n' "${t}/state" "${t}/cache" "${t}/log"
		printf 'Dir::Etc::SourceList "%s";\nDir::Etc::SourceParts "%s";\nDir::Etc::Preferences "%s";\nDir::Etc::PreferencesParts "%s";\n' "${t}/etc/sources.list" "${t}/etc/sources.list.d" "${t}/etc/preferences" "${t}/etc/preferences.d"
	} >"${t}/etc/apt.conf.d/zzzz-vstacklet-private"
	for f in "${vs_repos[@]}"; do
		vstacklet::apt::key "${f}"
		vstacklet::apt::sources_text "${f}" "${t}/keys/${f}.gpg" >"${t}/etc/sources.list.d/vstacklet-${f}.sources"
		vstacklet::apt::prefs_text "${f}" >"${t}/etc/preferences.d/vstacklet-${f}"
	done
	chmod 0644 "${t}"/keys/*.gpg 2>/dev/null || true
	chmod 0755 "${t}/keys"
	return 0
}

vstacklet::apt::private::cleanup() {
	[[ -n ${vs_apt_tmp-} && -d ${vs_apt_tmp} && ${vs_apt_tmp} == /tmp/vstacklet-apt.* ]] || return 0
	local h
	for h in "${vs_apt_tmp}"/gnupg-*; do
		[[ -d ${h} ]] && gpgconf --homedir "${h}" --kill all >/dev/null 2>&1
	done
	rm -rf -- "${vs_apt_tmp}"
}

# @script-note: apt in the private state (the gate) or the real one (the install); every call has the same options
vstacklet::apt::priv() { APT_CONFIG="${vs_apt_tmp}/apt.conf" LC_ALL=C DEBIAN_FRONTEND=noninteractive "$@"; }
# @script-note: the real one runs without TMPDIR: maintainer scripts start services as their own users (MySQL's postinst runs mysqld --initialize as mysql), which cannot write to a root-only TMPDIR such as the one libpam-tmpdir sets, so they use /tmp
vstacklet::apt::real() { env -u TMPDIR LC_ALL=C DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=l "$@"; }

##################################################################################
# @name: vstacklet::apt::plan
# @description: Simulates the install of the whole list in the given state ("priv" or "real") and prints one line per package it would install: name, version, origin (o= of the source apt would use) and "new" or "replace".
##################################################################################
vstacklet::apt::plan() {
	local mode="$1" out
	shift
	local -A src_origin=()
	local key o name ver old
	if ! out="$(vstacklet::apt::"${mode}" apt-get -s -o DPkg::Lock::Timeout=300 install --no-install-recommends "$@" 2>&1)"; then
		printf 'FAIL\t%s\n' "$(printf '%s\n' "${out}" | grep -E '^E: ' | head -n 5 | tr '\n' ' ')"
		return 0
	fi
	printf '%s\n' "${out}" | awk '$1 == "Remv" {print "REMOVE\t" $2}'
	# @script-note: the origin of each source, from apt's own policy (o=), never from the label in the simulate output
	while IFS=$'\t' read -r key o; do src_origin["${key}"]="${o}"; done < <(vstacklet::apt::"${mode}" apt-cache policy 2>/dev/null | awk '/^ *-?[0-9]+ / && $2 ~ /^[a-z+]+:/ {k=$2" "$3; next} /^ +release / && k != "" {o=""; s=""; n=split($2, a, ","); for (i=1;i<=n;i++) {if (a[i] ~ /^o=/) o=substr(a[i],3); if (a[i] ~ /^n=/) s=substr(a[i],3)}; print k "\t" o "@" s; k=""}')
	local -a names=()
	local -A newver=() oldver=()
	local -a w
	while read -r -a w; do
		name="${w[1]%%:*}"
		if [[ ${w[2]} == \[* ]]; then old="${w[2]#[}" old="${old%]}" ver="${w[3]#(}"; else old="" ver="${w[2]#(}"; fi
		names+=("${name}") newver["${name}"]="${ver}" oldver["${name}"]="${old}"
	done < <(printf '%s\n' "${out}" | grep -E '^Inst ')
	((${#names[@]})) || return 0
	local pkg v s
	local -A origin_of=()
	while IFS=$'\t' read -r pkg v s; do
		[[ -n ${origin_of[${pkg}]-} || ${v} != "${newver[${pkg}]-}" ]] && continue
		origin_of["${pkg}"]="${src_origin[${s}]-unknown}"
	done < <(vstacklet::apt::"${mode}" apt-cache policy "${names[@]}" 2>/dev/null | awk '/^[^ ]/ {p=$1; sub(/:$/,"",p); sub(/:[a-z0-9]+$/,"",p); next} /^ (\*\*\*|   ) [^ ]+ -?[0-9]+$/ {v=($1=="***")?$2:$1; next} /^ +-?[0-9]+ / && $2 ~ /^[a-z+]+:/ {print p "\t" v "\t" $2" "$3}')
	for name in "${names[@]}"; do
		printf '%s\t%s\t%s\t%s\n' "${name}" "${newver[${name}]}" "${origin_of[${name}]-unknown}" "$([[ -n ${oldver[${name}]} ]] && echo replace || echo new)"
	done
}

##################################################################################
# @name: vstacklet::apt::plan::check
# @description: The rules every plan must meet: nothing removed but an inactive ufw (the gate refuses an active one; iptables-persistent removes it); exactly the chosen PHP version, never another; PHP from the origin the matrix picks; nginx from nginx.org; the MySQL server and client from repo.mysql.com; PostgreSQL 18, its common tools and libpq5 from apt.postgresql.org; no installed package replaced from a vendor unless the release's library list allows it.
##################################################################################
vstacklet::apt::plan::check() {
	local plan="$1" fail="$2" name ver origin kind want_php os_o o n removes
	[[ ${distro} == "Debian" ]] && os_o="Debian" || os_o="Ubuntu"
	[[ $(vstacklet::php::origin) == "sury" ]] && want_php="${VS_REPO_ORIGIN[sury]}" || want_php="${os_o}"
	local -a bad=()
	[[ -s ${plan} ]] || { "${fail}" "apt planned no packages; the package lists may be empty."; return 1; }
	grep -q '^FAIL' "${plan}" && { "${fail}" "apt cannot install the package list on this server: $(cut -f2 "${plan}" | head -n 1)"; return 1; }
	removes="$(awk -F'\t' '$1 == "REMOVE" && $2 !~ /^ufw(:|$)/ {printf "%s ", $2}' "${plan}")"
	[[ -n ${removes} ]] && { "${fail}" "installing would remove packages already on this server: ${removes}"; return 1; }
	while IFS=$'\t' read -r name ver origin kind; do
		o="${origin%@*}" n="${origin#*@}"
		# @script-note: a package from the release's own archive must come from this release (its own, -updates or -security suite), never from another release the server lists
		if [[ ${o} == "${os_o}" && ${n} != "${codename}" && ${n} != "${codename}-updates" && ${n} != "${codename}-security" ]]; then bad+=("${name} would come from ${o} ${n}, not ${codename}"); continue; fi
		origin="${o}"
		if [[ ${name} =~ ^php([0-9]+\.[0-9]+)(-|$) && ${BASH_REMATCH[1]} != "${php}" ]]; then bad+=("${name} is PHP ${BASH_REMATCH[1]}, not ${php}"); continue; fi
		if [[ ${name} == "php${php}" || ${name} == php${php}-* || ${name} == "php-common" ]]; then
			[[ ${origin} == "${want_php}" ]] || bad+=("${name} would come from ${origin}, not ${want_php}")
			continue
		fi
		if [[ -n ${nginx} && (${name} == "nginx" || ${name} == nginx-*) ]]; then
			[[ ${origin} == "${VS_REPO_ORIGIN[nginx]}" ]] || bad+=("${name} would come from ${origin}, not nginx.org")
			continue
		fi
		# @script-note: Varnish comes from the vendor's repository, at 9.1 only
		if [[ -n ${varnish-} && (${name} == "varnish" || ${name} == varnish-*) ]]; then
			[[ ${origin} == "${VS_REPO_ORIGIN[varnish]}" && ${ver} == 9.1.* ]] || bad+=("${name} ${ver} would come from ${origin}, not Varnish 9.1 from packages.varnish-software.com")
			continue
		fi
		# @script-note: PostgreSQL, its common tools and its client library come from PostgreSQL's repository, at the pinned major; its libpq5 may replace the release's own (PostgreSQL's packages are made to)
		if [[ -n ${postgresql-} && (${name} == postgresql-* || ${name} == "libpq5") ]]; then
			[[ ${origin} == "${VS_REPO_ORIGIN[pgdg]}" ]] || bad+=("${name} would come from ${origin}, not apt.postgresql.org")
			[[ ${name} =~ ^postgresql-(client-)?([0-9]+)$ && ${BASH_REMATCH[2]} != "${VSTACKLET_PG_MAJOR}" ]] && bad+=("${name} is PostgreSQL ${BASH_REMATCH[2]}, not ${VSTACKLET_PG_MAJOR}")
			continue
		fi
		# @script-note: the MySQL packages come from MySQL's repository only; its mysql-common may replace the release's own (MySQL's packages are made to)
		if [[ -n ${mysql} && (${name} == "mysql-server" || ${name} == "mysql-client" || ${name} == "mysql-common" || ${name} == mysql-community-*) ]]; then
			[[ ${origin} == "${VS_REPO_ORIGIN[mysql]}" ]] || bad+=("${name} would come from ${origin}, not repo.mysql.com")
			continue
		fi
		if [[ ${kind} == "replace" && ${origin} != "${os_o}" && " ${VS_PHP_LIBS[${codename}-${php}]-} " != *" ${name} "* ]]; then
			bad+=("${name} is installed and would be replaced from ${origin}")
		fi
		[[ ${origin} == "unknown" ]] && bad+=("${name}: apt reports no source")
	done < <(grep -vE '^(FAIL|REMOVE)' "${plan}")
	((${#bad[@]})) && { "${fail}" "the package plan breaks vStacklet's rules: ${bad[*]}"; return 1; }
	return 0
}

##################################################################################
# @name: vstacklet::apt::gate
# @description: The package check, before any change (called from vstacklet::gate::install): the server's sources, the vendor keys, one update in the private state, the release's suites, the PHP extensions on offer, and a simulated install of the whole list.
##################################################################################
vstacklet::apt::gate() {
	local out ext pol line os_o
	local -a missing=()
	vstacklet::apt::pins
	vstacklet::dependencies::array
	vstacklet::apt::repos
	vstacklet::apt::conflicts
	vstacklet::apt::private::setup
	if ! out="$(vstacklet::apt::priv apt-get -q -o DPkg::Lock::Timeout=300 --error-on=any update 2>&1)"; then
		vstacklet::gate::refuse "apt could not update the package lists: $(printf '%s\n' "${out}" | grep -E '^(E|Err):' | head -n 3 | tr '\n' ' ')"
	fi
	vstacklet::apt::warnings "${out}" vstacklet::gate::refuse
	# @script-note: the release's own suites, as apt sees them: Debian names a suite in its codename (n=trixie-security), Ubuntu in its archive (a=noble-security, n=noble), so both are read
	pol="$(vstacklet::apt::priv apt-cache policy 2>/dev/null | awk '/^ +release / {o=""; n=""; s=""; c=""; m=split($2, a, ","); for (i=1;i<=m;i++) {if (a[i] ~ /^o=/) o=substr(a[i],3); if (a[i] ~ /^n=/) n=substr(a[i],3); if (a[i] ~ /^a=/) s=substr(a[i],3); if (a[i] ~ /^c=/) c=substr(a[i],3)}; print o "|" n "|" c; if (s != "" && s != n) print o "|" s "|" c}' | sort -u)"
	[[ ${distro} == "Debian" ]] && os_o="Debian" || os_o="Ubuntu"
	for line in "${os_o}|${codename}|main" "${os_o}|${codename}-security|main"; do
		grep -qxF "${line}" <<<"${pol}" || missing+=("${line#*|}")
	done
	[[ ${distro} == "Ubuntu" ]] && { grep -qxF "${os_o}|${codename}|universe" <<<"${pol}" || missing+=("${codename}|universe"); }
	((${#missing[@]})) && vstacklet::gate::refuse "this server's package sources lack ${missing[*]//|/ }; add them, then run vstacklet again."
	grep -qxF "${os_o}|${codename}-updates|main" <<<"${pol}" || vstacklet::gate::notice "this server's package sources have no ${codename}-updates suite; packages install without the release's latest fixes until it is added."
	for ext in "${vs_repos[@]}"; do
		awk -F'|' -v o="${VS_REPO_ORIGIN[${ext}]}" -v n="$(vstacklet::apt::suite "${ext}")" '$1 == o && $2 == n {f=1} END {exit !f}' <<<"${pol}" || vstacklet::gate::refuse "the ${ext} repository offers nothing for ${distro} ${codename} on ${vstacklet_arch}."
	done
	# @script-note: PHP extensions: a required one with no candidate stops here; an optional one is skipped with a message
	for ext in "${vs_php_required[@]}" "${vs_php_optional[@]}"; do
		if [[ -z $(vstacklet::apt::priv apt-cache policy "php${php}-${ext}" 2>/dev/null | awk '/Candidate:/ && $2 != "(none)" {print $2}') ]]; then
			if [[ " ${vs_php_required[*]} " == *" ${ext} "* ]]; then vstacklet::gate::refuse "PHP ${php} has no ${ext} extension package for ${distro} ${codename}."; fi
			vs_php_skipped+=("${ext}")
			continue
		fi
		vs_packages+=("php${php}-${ext}")
	done
	((${#vs_php_skipped[@]})) && vstacklet::gate::notice "PHP ${php} extensions not offered here and skipped: ${vs_php_skipped[*]}."
	vstacklet::apt::plan priv "${vs_packages[@]}" | LC_ALL=C sort >"${vs_apt_tmp}/plan.gate"
	vstacklet::apt::plan::check "${vs_apt_tmp}/plan.gate" vstacklet::gate::refuse
	awk -F'\t' '$1 == "REMOVE" && $2 ~ /^ufw(:|$)/ {f = 1} END {exit !f}' "${vs_apt_tmp}/plan.gate" && vstacklet::gate::notice "ufw is installed and inactive; the package that saves vStacklet's firewall (iptables-persistent) removes it, and vstacklet --rollback reinstalls it."
	declare -g vs_plan_count
	vs_plan_count="$(grep -cvE '^(FAIL|REMOVE)' "${vs_apt_tmp}/plan.gate")"
	# @script-note: only the checked keys and the plan are needed from here on; the private lists and caches can be large and /tmp may be in RAM
	rm -rf -- "${vs_apt_tmp:?}/state" "${vs_apt_tmp:?}/cache" "${vs_apt_tmp:?}/log"
	return 0
}

vstacklet::apt::resume_units() {
	((${#vs_held_units[@]})) && systemctl start "${vs_held_units[@]}" >/dev/null 2>&1
	vs_held_units=()
	return 0
}

# @script-note: apt's W: lines from an update: one about a source vStacklet adds (a vstacklet-* file, nginx.org, packages.sury.org, repo.mysql.com, packages.varnish-software.com, apt.postgresql.org) stops the run; one about the server's own sources is shown as a notice, since it is not vStacklet's to fix
vstacklet::apt::warnings() {
	local out="$1" fail="$2" ours rest
	ours="$(grep -E '^W: ' <<<"${out}" | grep -E 'vstacklet-|nginx\.org|packages\.sury\.org|repo\.mysql\.com|packages\.varnish-software\.com|apt\.postgresql\.org' | head -n 3 | tr '\n' ' ')"
	rest="$(grep -E '^W: ' <<<"${out}" | grep -vE 'vstacklet-|nginx\.org|packages\.sury\.org|repo\.mysql\.com|packages\.varnish-software\.com|apt\.postgresql\.org' | head -n 3 | tr '\n' ' ')"
	[[ -n ${rest} ]] && vstacklet::gate::notice "apt warned about this server's own package sources (not changed by vStacklet): ${rest}"
	[[ -n ${ours} ]] && "${fail}" "apt warned about a package source vStacklet adds: ${ours}"
	return 0
}

# @script-note: a failure after changes: the error path, never gate::refuse (which says no change was made)
vstacklet::apt::fail() {
	declare -g vstacklet_failed_step="$*; run vstacklet --rollback to undo this install"
	vstacklet::error::display log
}

##################################################################################
# @name: vstacklet::packages::install
# @description: After the record: writes the checked keys (the same bytes the gate checked), the vendor sources and pins, updates the real package lists, simulates once more on the real state and refuses a plan whose names or origins differ from the gate's, then installs the whole list in one apt call.
# @break
##################################################################################
vstacklet::packages::install() {
	local r out k
	vstacklet::shell::text::white "installing ${vs_plan_count} packages in one step ... "
	# @script-note: the system's own apt timers are held from here to the end of the install, so they cannot move a package between the check and the install
	local u
	declare -ga vs_held_units=()
	for u in apt-daily.timer apt-daily-upgrade.timer unattended-upgrades.service; do
		systemctl is-active --quiet "${u}" 2>/dev/null && vs_held_units+=("${u}")
	done
	((${#vs_held_units[@]})) && systemctl stop "${vs_held_units[@]}" >/dev/null 2>&1
	install -d -m 0755 /etc/apt/keyrings /etc/apt/sources.list.d /etc/apt/preferences.d || vstacklet::apt::fail "could not create the apt folders"
	for r in "${vs_repos[@]}"; do
		k="/etc/apt/keyrings/vstacklet-${r}.gpg"
		if ! install -m 0644 -o root -g root "${vs_apt_tmp}/keys/${r}.gpg" "${k}.new" || ! mv -f "${k}.new" "${k}"; then vstacklet::apt::fail "could not write the ${r} key"; fi
		cmp -s "${vs_apt_tmp}/keys/${r}.gpg" "${k}" || vstacklet::apt::fail "the ${r} key written differs from the one checked"
		vstacklet::apt::sources_text "${r}" "${k}" >"/etc/apt/sources.list.d/vstacklet-${r}.sources" || vstacklet::apt::fail "could not write the ${r} source"
		vstacklet::apt::prefs_text "${r}" >"/etc/apt/preferences.d/vstacklet-${r}" || vstacklet::apt::fail "could not write the ${r} pin"
		chmod 0644 "/etc/apt/sources.list.d/vstacklet-${r}.sources" "/etc/apt/preferences.d/vstacklet-${r}"
	done
	out="$(vstacklet::apt::real apt-get -q -o DPkg::Lock::Timeout=300 --error-on=any update 2>&1)" || { printf '%s\n' "${out}" >>"${vslog}"; vstacklet::apt::fail "apt-get update failed (see the log)"; }
	printf '%s\n' "${out}" >>"${vslog}"
	vstacklet::apt::warnings "${out}" vstacklet::apt::fail
	vstacklet::apt::plan real "${vs_packages[@]}" | LC_ALL=C sort >"${vs_apt_tmp}/plan.real"
	vstacklet::apt::plan::check "${vs_apt_tmp}/plan.real" vstacklet::apt::fail
	if ! diff -q <(cut -f1,3 "${vs_apt_tmp}/plan.gate") <(cut -f1,3 "${vs_apt_tmp}/plan.real") >/dev/null; then
		vstacklet::apt::fail "the package plan changed since the check ($(diff <(cut -f1,3 "${vs_apt_tmp}/plan.gate") <(cut -f1,3 "${vs_apt_tmp}/plan.real") | grep -E '^[<>]' | head -n 5 | tr '\t\n' ' '))"
	fi
	# @script-note: MySQL starts during its own install and listens on every address unless told otherwise, so its loopback settings are written first
	[[ -n ${mysql} ]] && vstacklet::mysql::settings
	vstacklet::apt::real apt-get -y -q -o DPkg::Lock::Timeout=300 -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold install --no-install-recommends "${vs_packages[@]}" >>"${vslog}" 2>&1 || vstacklet::apt::fail "apt-get install failed (see the log)"
	vstacklet::apt::resume_units
	# @script-note: packages from a vendor outside the PHP, nginx, MySQL and PostgreSQL sets are named, so a vendor library never arrives unseen
	out="$(awk -F'\t' -v os="$([[ ${distro} == "Debian" ]] && echo Debian || echo Ubuntu)" '{split($3, a, "@")} a[1] != os && $1 !~ /^(php|nginx|mysql-|postgresql-|libpq5$)/ {printf "%s (%s) ", $1, a[1]}' "${vs_apt_tmp}/plan.real")"
	[[ -n ${out} ]] && vstacklet::shell::text::white "also from a vendor repository: ${out}"
	# @script-note: kept for the 3.x tools that read it
	printf '%s\n' "${vs_packages[@]}" >>"${vstacklet_base_path}/config/system/dependencies"
	# @script-note: a PHP package that a later upgrade would hold back means the pins and the vendor disagree; say so
	# @script-note: C locale so the heading is never translated; apt 2.x and apt-get on 3.x print "The following packages have been kept back:", apt 3.x at output version 30 or later prints "Not upgrading:"; names may be packed several to a line
	out="$(LC_ALL=C vstacklet::apt::real apt-get -s -o DPkg::Lock::Timeout=300 upgrade 2>/dev/null | awk '/(kept back|^Not upgrading):$/ {f=1; next} f && /^  / {print} f && !/^  / {f=0}' | tr -s ' \n' ' ')"
	declare -g vs_php_kept_back=""
	# shellcheck disable=SC2086 # one package name per word
	for k in ${out}; do [[ ${k} == "php${php}" || ${k} == php${php}-* || ${k} == "php-common" ]] && vs_php_kept_back+="${k} "; done
	[[ -n ${vs_php_kept_back} ]] && vstacklet::shell::text::warning "a later upgrade would hold back these PHP packages: ${vs_php_kept_back}(see the PHP pin in /etc/apt/preferences.d)."
	vstacklet::shell::text::green "packages installed."
}

##################################################################################
# @name: vstacklet::apt::refresh_keys
# @description: `vstacklet --refresh-keys`: re-fetches each vendor key vStacklet wrote (/etc/apt/keyrings/vstacklet-*.gpg), checks it against the pins, and replaces it (a temporary file renamed into place) only when it passes; then updates the package lists. A vendor that changed its primary key needs an updated vStacklet, because the pins live in the code.
##################################################################################
vstacklet::apt::refresh_keys() {
	local k name out n=0
	vstacklet::apt::refresh::refuse() { vstacklet::shell::text::error "$*"; vstacklet::shell::text::error "no key was replaced."; exit 1; }
	vstacklet::apt::refresh::notice() { vstacklet::shell::text::warning "$*"; }
	declare -g vs_refuse=vstacklet::apt::refresh::refuse vs_notice=vstacklet::apt::refresh::notice
	[[ ${EUID} -eq 0 ]] || vstacklet::apt::refresh::refuse "run vstacklet --refresh-keys as root."
	command -v gpg >/dev/null 2>&1 || vstacklet::apt::refresh::refuse "gpg is not installed; install it with apt-get install gpg."
	vstacklet::apt::pins
	declare -g vs_apt_tmp
	vs_apt_tmp="$(mktemp -d /tmp/vstacklet-apt.XXXXXXXX)" || vstacklet::apt::refresh::refuse "could not make a temporary folder."
	trap 'vstacklet::exit::cleanup' EXIT
	install -d -m 0700 "${vs_apt_tmp}/keys"
	for k in /etc/apt/keyrings/vstacklet-*.gpg; do
		[[ -f ${k} && ! -L ${k} ]] || continue
		name="${k##*/vstacklet-}" name="${name%.gpg}"
		[[ -n ${VS_REPO_KEY_URL[${name}]-} ]] || { vstacklet::apt::refresh::notice "${k} is not a key this vStacklet manages; left as it is."; continue; }
		vstacklet::apt::key "${name}"
		if cmp -s "${vs_apt_tmp}/keys/${name}.gpg" "${k}"; then
			vstacklet::shell::text::white "${name}: the key is unchanged."
			continue
		fi
		if ! install -m 0644 -o root -g root "${vs_apt_tmp}/keys/${name}.gpg" "${k}.new" || ! mv -f "${k}.new" "${k}"; then
			rm -f "${k}.new"
			vstacklet::apt::refresh::refuse "could not replace ${k}."
		fi
		vstacklet::shell::text::green "${name}: the key was renewed."
		n=$((n + 1))
	done
	out="$(LC_ALL=C apt-get -q -o DPkg::Lock::Timeout=300 --error-on=any update 2>&1)" || { printf '%s\n' "${out}" | grep -E '^(E|Err|W):' | head -n 5; vstacklet::shell::text::error "apt-get update failed after the key refresh."; return 1; }
	if grep -qE '^W: ' <<<"${out}"; then
		grep -E '^W: ' <<<"${out}" | head -n 5
		vstacklet::shell::text::error "apt warned while reading the package sources after the key refresh (above)."
		return 1
	fi
	vstacklet::shell::text::white "key refresh done: ${n} renewed."
	return 0
}
