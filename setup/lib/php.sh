#!/usr/bin/env bash
##################################################################################
# <START METADATA>
# @file_name: php.sh
# @version: 4.2.0
# @description: PHP's settings for the chosen version (FPM and CLI), and the ionCube Loader checked against its pinned SHA-256 (-ioncube).
#
# @project_name: vstacklet
#
# @path: setup/lib/php.sh
#
# @brief: PHP's settings for the chosen version (FPM and CLI), and the ionCube Loader checked against its pinned SHA-256 (-ioncube). Sourced by setup/vstacklet-server-stack.sh through its loader; defines functions only, nothing runs at load time.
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
# @name: vstacklet::php::install (23)
# @description: Configure PHP after the one package install: php.ini for FPM and CLI, exactly one PHP version at the end.
#
# notes:
# - supported: "8.3", "8.4" (default, DEFAULT_PHP) and "8.5" (SUPPORTED_PHP); any other value is refused
# - where PHP comes from: the release's own archive when it ships that version (Debian 13 with 8.4, Ubuntu 24.04 with 8.3, Ubuntu 26.04 with 8.5), otherwise packages.sury.org with a pin that keeps every other package there below the release's archive
# - extensions installed when offered for the release and version: required fpm, cli, common, xml, mbstring, curl, zip, gd, intl, and mysql with a database (a missing one stops the install); optional opcache, bcmath, gmp, readline, soap, igbinary, msgpack, imagick, memcached (a missing one is skipped with a message)
# @option: $1 - `-php | --php`
# @arg: $2 - `[version]` - `8.3` | `8.4` | `8.5`
# @example: vstacklet -php 8.4
# @example: vstacklet --php 8.5
# @null
# @break
##################################################################################
vstacklet::php::install() {
	[[ -n ${php} ]] || return 0
	local file n
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white "configuring PHP ${php} ... "
	# @script-note: the packages are installed by vstacklet::packages::install (one apt call for the whole list); the extensions enable themselves on install
	for file in "/etc/php/${php}/fpm/php.ini" "/etc/php/${php}/cli/php.ini"; do
		[[ -f ${file} ]] || vstacklet::apt::fail "${file} is missing after the PHP install"
		sed -i.bak -e "s/.*post_max_size =.*/post_max_size = 92M/" -e "s/.*upload_max_filesize =.*/upload_max_filesize = 92M/" -e "s/.*expose_php =.*/expose_php = Off/" -e "s/.*memory_limit =.*/memory_limit = 768M/" -e "s/.*session.cookie_secure =.*/session.cookie_secure = 1/" -e "s/.*session.cookie_httponly =.*/session.cookie_httponly = 1/" -e "s/.*session.cookie_samesite =.*/session.cookie_samesite = Lax/" -e "s/.*cgi.fix_pathinfo=.*/cgi.fix_pathinfo=0/" -e "s/.*opcache.enable=.*/opcache.enable=1/" -e "s/.*opcache.memory_consumption=.*/opcache.memory_consumption=128/" -e "s/.*opcache.max_accelerated_files=.*/opcache.max_accelerated_files=4000/" "${file}" || vstacklet::apt::fail "could not edit ${file}"
	done
	# @script-note: exactly one PHP on the server at the end
	n="$(dpkg-query -W -f='${db:Status-Abbrev} ${binary:Package}\n' 'php*-common' 2>/dev/null | awk '$1 == "ii" && $2 ~ /^php[0-9]+\.[0-9]+-common/' | wc -l)"
	[[ ${n} -eq 1 ]] || vstacklet::apt::fail "expected exactly one PHP version on this server after the install, found ${n}"
	vstacklet::log systemctl restart "php${php}-fpm"
	vstacklet::shell::text::green "PHP ${php} configured${vs_php_skipped:+; extensions not offered here and skipped: ${vs_php_skipped[*]}}."
}

##################################################################################
# @name: vstacklet::ioncube::pins
# @description: The ionCube Loader release vStacklet installs and where it goes. ionCube's download links serve its newest loader, and ionCube publishes no checksum or signature on its download pages, so vStacklet pins the SHA-256 of the archive it tested, per architecture; when ionCube publishes a newer loader the download no longer matches and -ioncube stops before any change until a later vStacklet release pins it.
##################################################################################
vstacklet::ioncube::pins() {
	# @script-note: ionCube Loader 15.5.1, released 2026-09-18, the newest on 2026-12-04; each SHA-256 read on lab downloads from three servers on 2026-12-04 (the same file on all three); a new pin updates both architectures in one commit, after the lab has read both archives (the 8.3, 8.4 and 8.5 loaders present, the arm64 ones built for aarch64 with 64 KB LOAD alignment, so they map on 4, 16 and 64 KB page kernels, and asking for no newer glibc than the oldest supported release ships)
	declare -g VSTACKLET_IONCUBE_VERSION="15.5.1"
	declare -gA VSTACKLET_IONCUBE_FILE=([amd64]="ioncube_loaders_lin_x86-64.tar.gz" [arm64]="ioncube_loaders_lin_aarch64.tar.gz")
	declare -gA VSTACKLET_IONCUBE_SHA256=([amd64]="739962bd012e77ee82bf01f77a9641f050e4be057f0a5d1a95fe59ce11fd62ba" [arm64]="b091974aa80a76bd798d71fd5209797d93749b0be13eaff978a3dbe0106b9e1f")
	declare -g VSTACKLET_IONCUBE_URL="https://downloads.ioncube.com/loader_downloads"
	# @script-note: the folder ionCube's own README names for the loader when it is not put in PHP's extension folder, so the file is vStacklet's and never one of the PHP package's; and what the install did (read by the rollback)
	declare -g VSTACKLET_IONCUBE_DIR="/usr/local/ioncube"
	declare -g VSTACKLET_IONCUBE_STATE="/etc/vstacklet/ioncube"
}

##################################################################################
# @name: vstacklet::ioncube::gate
# @description: Called by the gate, before any change: refuses -ioncube where no download is pinned for this architecture, where /usr/local/ioncube exists, where an ini file under /etc/php names ionCube (a loader already set up for some PHP), or where the ini file or a 00-ioncube.ini link the install writes already exists.
##################################################################################
vstacklet::ioncube::gate() {
	vstacklet::ioncube::pins
	local m
	[[ -n ${VSTACKLET_IONCUBE_FILE[${vstacklet_arch-}]-} ]] || vstacklet::gate::refuse "ionCube Loader: no pinned download for the architecture '${vstacklet_arch:-unknown}'; run without -ioncube."
	[[ -e ${VSTACKLET_IONCUBE_DIR} || -L ${VSTACKLET_IONCUBE_DIR} ]] && vstacklet::gate::refuse "${VSTACKLET_IONCUBE_DIR} already exists; -ioncube installs the ionCube Loader there, on servers without one. Nothing was changed."
	# @script-note: -R follows conf.d links that point outside /etc/php; the paths the install writes are refused whatever they hold, so the rollback removes only vStacklet's own files
	m="$(grep -Rlis --include='*.ini' -e 'ioncube' /etc/php 2>/dev/null)"
	[[ -n ${m} ]] && vstacklet::gate::refuse "an ionCube Loader is already set up for PHP on this server (${m%%$'\n'*}); -ioncube installs it on servers without one. Nothing was changed."
	for m in "/etc/php/${php}/mods-available/ioncube.ini" "/etc/php/${php}/cli/conf.d/00-ioncube.ini" "/etc/php/${php}/fpm/conf.d/00-ioncube.ini"; do
		[[ -e ${m} || -L ${m} ]] && vstacklet::gate::refuse "${m} already exists; -ioncube writes that file itself, so it installs only where the file is absent. Nothing was changed."
	done
	return 0
}

##################################################################################
# @name: vstacklet::ioncube::fetch
# @description: Called by the gate after the package check, before any change: downloads the pinned archive for this architecture into a private folder (mktemp -d, inside the gate's own temporary folder, removed on exit) and refuses the install unless it matches the pinned SHA-256 and holds the loader for the chosen PHP. No script from the download is run; the install copies the loader and its licence from it later, and PHP loads the loader.
##################################################################################
vstacklet::ioncube::fetch() {
	vstacklet::ioncube::pins
	local v="${VSTACKLET_IONCUBE_VERSION}" arch="${vstacklet_arch-}" f u d got m
	f="${VSTACKLET_IONCUBE_FILE[${arch}]-}"
	[[ -n ${f} ]] || vstacklet::gate::refuse "ionCube Loader: no pinned download for the architecture '${arch:-unknown}'; run without -ioncube."
	[[ -n ${vs_apt_tmp-} && -d ${vs_apt_tmp} ]] || vstacklet::gate::refuse "ionCube Loader: the gate's temporary folder is missing."
	d="$(mktemp -d "${vs_apt_tmp}/ioncube.XXXXXXXX")" || vstacklet::gate::refuse "ionCube Loader: could not make a private folder for the download."
	u="${VSTACKLET_IONCUBE_URL}/${f}"
	curl -fsS --proto '=https' --tlsv1.2 --location --max-redirs 3 --max-time 300 -o "${d}/${f}" "${u}" 2>"${d}/curl.err" || vstacklet::gate::refuse "the ionCube Loader could not be downloaded from ${u} ($(head -n 1 "${d}/curl.err")). Nothing was changed."
	got="$(sha256sum "${d}/${f}" | cut -d' ' -f1)"
	[[ ${got} == "${VSTACKLET_IONCUBE_SHA256[${arch}]}" ]] || vstacklet::gate::refuse "the ionCube Loader download does not match the SHA-256 vStacklet pins for ${v} (it has SHA-256 ${got}, $(stat -c %s "${d}/${f}") bytes); ionCube has probably published a newer loader. Get the newest vStacklet by running the bootstrap again (the README's Installation); if it still pins ${v}, it does not have the new loader yet, so run without -ioncube. Nothing from the download was used, and nothing was changed."
	# @script-note: the listing is read whole before it is searched, so a search that stops early cannot fail the listing
	m="$(tar -tzf "${d}/${f}" 2>/dev/null)" || vstacklet::gate::refuse "the ionCube Loader ${v} download could not be read as an archive; run without -ioncube. Nothing was changed."
	[[ $'\n'${m}$'\n' == *$'\n'"ioncube/ioncube_loader_lin_${php}.so"$'\n'* ]] || vstacklet::gate::refuse "the ionCube Loader ${v} download holds no loader for PHP ${php}; run without -ioncube. Nothing was changed."
	declare -g vs_ioncube_archive="${d}/${f}"
}

##################################################################################
# @name: vstacklet::ioncube::fail
# @description: Stops the install with the reason.
# @arg: $1 - the reason
##################################################################################
vstacklet::ioncube::fail() {
	vstacklet::apt::fail "ionCube Loader: $1"
}

##################################################################################
# @name: vstacklet::ioncube::install (28)
# @description: Installs the ionCube Loader for the chosen PHP, for PHP-FPM and the CLI, from the download the gate checked.
#
# notes:
# - off by default; needed only to run PHP files encoded with ionCube's Encoder
# - the release: ionCube Loader 15.5.1 from downloads.ioncube.com; ionCube publishes no checksum or signature on its download pages, so before any change the download must match the SHA-256 vStacklet pins for this architecture (amd64 or arm64), or the install stops; when ionCube publishes a newer loader the pin no longer matches, and a later vStacklet release pins it
# - the loader for the chosen PHP (8.3, 8.4 or 8.5) goes to /usr/local/ioncube with ionCube's licence, owned by root; nothing else from the download is kept, no script from it is run, and PHP loads the loader
# - /etc/php/<version>/mods-available/ioncube.ini loads it, linked as 00-ioncube.ini into PHP-FPM's and the CLI's conf.d so it loads before the other extensions there, as ionCube asks
# - the install checks that the CLI runs PHP code with it and that PHP-FPM loads it, and stops with the reason if not
# - tested on amd64; on arm64 the loader has not been run by vStacklet's tests, and the same checks stop the install with the reason (the architecture, the kernel's page size and PHP's own error) if it does not load
# - vstacklet --rollback removes /usr/local/ioncube, the ini file and its two links
# @option: $1 - `-ioncube | --ioncube` (optional) (takes no arguments)
# @example: vstacklet -nginx -php 8.4 -ioncube
# @null
# @break
##################################################################################
vstacklet::ioncube::install() {
	[[ -n ${ioncube-} ]] || return 0
	vstacklet::ioncube::pins
	local v="${VSTACKLET_IONCUBE_VERSION}" dir="${VSTACKLET_IONCUBE_DIR}" src so ini l out err why rc
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white "installing the ionCube Loader ${v} for PHP ${php} (checked before the install began) ... "
	[[ -n ${vs_ioncube_archive-} && -f ${vs_ioncube_archive} ]] || vstacklet::ioncube::fail "the checked download is missing"
	[[ $(sha256sum "${vs_ioncube_archive}" | cut -d' ' -f1) == "${VSTACKLET_IONCUBE_SHA256[${vstacklet_arch}]}" ]] || vstacklet::ioncube::fail "the checked download changed since the gate"
	src="${vs_ioncube_archive%/*}/src"
	{ mkdir -m 0700 "${src}" && tar -xzf "${vs_ioncube_archive}" -C "${src}" --no-same-owner --no-same-permissions "ioncube/ioncube_loader_lin_${php}.so" ioncube/LICENSE.txt 2>>"${vslog}"; } || vstacklet::ioncube::fail "the loader could not be unpacked from the download"
	so="${src}/ioncube/ioncube_loader_lin_${php}.so"
	[[ -f ${so} && ! -L ${so} && -f ${src}/ioncube/LICENSE.txt && ! -L ${src}/ioncube/LICENSE.txt ]] || vstacklet::ioncube::fail "the download did not hold the loader for PHP ${php} and its licence as plain files"
	ini="/etc/php/${php}/mods-available/ioncube.ini"
	# @script-note: the state file comes first, so the rollback knows the ini file and its links are vStacklet's even when a later step stops the install
	{ mkdir -p "${VSTACKLET_IONCUBE_STATE%/*}" && printf '%s\n' "version=${v}" "php=${php}" "ini=${ini}" >"${VSTACKLET_IONCUBE_STATE}"; } || vstacklet::ioncube::fail "could not write ${VSTACKLET_IONCUBE_STATE}"
	{ install -d -m 0755 -o root -g root "${dir}" && install -m 0644 -o root -g root "${so}" "${dir}/ioncube_loader_lin_${php}.so" && install -m 0644 -o root -g root "${src}/ioncube/LICENSE.txt" "${dir}/LICENSE.txt"; } || vstacklet::ioncube::fail "could not copy the loader to ${dir}"
	rm -rf -- "${src}"
	printf '%s\n' "; vStacklet: the ionCube Loader ${v} for PHP ${php}, from ${dir} (vstacklet -ioncube)." "; ionCube asks for it to be the first Zend extension, so it is linked as 00-ioncube.ini, before the other extensions in conf.d." "; priority=00" "zend_extension=${dir}/ioncube_loader_lin_${php}.so" >"${ini}" || vstacklet::ioncube::fail "could not write ${ini}"
	chmod 0644 "${ini}" || vstacklet::ioncube::fail "could not set the mode of ${ini}"
	for l in "/etc/php/${php}/cli/conf.d/00-ioncube.ini" "/etc/php/${php}/fpm/conf.d/00-ioncube.ini"; do
		ln -s "${ini}" "${l}" || vstacklet::ioncube::fail "could not link ${l}"
	done
	# @script-note: ioncube_loader_version() exists only while the loader is loaded, so the CLI check runs PHP code with it, and php -v names the version loaded; PHP-FPM's own -m reads PHP-FPM's ini files; a stop names what is needed to report it (the loader file, the architecture, the kernel's page size and PHP's own first error line)
	err="${src%/*}/php.err"
	why="(loader ${dir}/ioncube_loader_lin_${php}.so, architecture ${vstacklet_arch}, page size $(getconf PAGESIZE 2>/dev/null || echo unknown))"
	out="$("php${php}" -r 'echo function_exists("ioncube_loader_version") ? ioncube_loader_version() : "";' 2>"${err}")" && rc=0 || rc=$?
	[[ -n ${out} ]] || vstacklet::ioncube::fail "PHP ${php}'s CLI did not load the loader ${why}; PHP exited ${rc} and said: $(grep -m 1 . "${err}")"
	# @script-note: ioncube_loader_version() gives the major and minor only (15.5); php -v names the full version
	out="$("php${php}" -v 2>"${err}")"
	[[ ${out} == *"with the ionCube PHP Loader v${v},"* ]] || vstacklet::ioncube::fail "PHP ${php}'s CLI did not report the ionCube Loader ${v} ${why}; php -v said: $(grep -i -m 1 ioncube <<<"${out}")"
	# @script-note: the loader's own line under [Zend Modules], read whole; a load warning naming the loader's path is not that line
	out="$("php-fpm${php}" -m 2>"${err}")" && rc=0 || rc=$?
	[[ $'\n'${out}$'\n' == *$'\nthe ionCube PHP Loader\n'* ]] || vstacklet::ioncube::fail "PHP-FPM ${php} did not load the loader ${why}; PHP-FPM exited ${rc} and said: $(grep -m 1 . "${err}")"
	vstacklet::log systemctl restart "php${php}-fpm"
	systemctl is-active --quiet "php${php}-fpm" || vstacklet::ioncube::fail "PHP-FPM ${php} did not start with the loader; see: journalctl -u php${php}-fpm"
	vstacklet::shell::text::green "ionCube Loader ${v} loaded by PHP ${php} (FPM and CLI)."
}
