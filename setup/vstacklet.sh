#!/bin/bash
################################################################################
# <START METADATA>
# @file_name: vstacklet.sh
# @version: 4.2.0
# @description: This script downloads vStacklet 4 to /opt/vstacklet and installs the vstacklet command (this only handles downloading and setting up the vStacklet scripts). The 3.x VS-Perms and VS-Backup tools stay in the repository for 3.x servers and are not installed by vStacklet 4. Please read the documentation before continuing.
#
# @project_name: vstacklet
#
# @path: /usr/local/bin/vstacklet
#
# @brief: This script is designed to be run as root on a fresh Debian 12 (bookworm), Debian 13 (trixie), Ubuntu 24.04 (noble) or Ubuntu 26.04 (resolute) server. It records the server before adding its own tools, so `vstacklet --rollback` can remove them again. If you have any questions, comments, or suggestions, please feel free to open an issue on GitHub.
#
# - Documentation is available at: [/docs/](https://github.com/JMSDOnline/vstacklet/tree/main/docs)
#   - :book: [vStacklet Documentation](https://github.com/JMSDOnline/vstacklet/blob/main/docs/setup/vstacklet.sh.md)
#   - :book: [vStacklet Server Stack Documentation](https://github.com/JMSDOnline/vstacklet/blob/main/docs/setup/vstacklet-server-stack.sh.md)
#   - :book: [vStacklet Module Documentation](https://github.com/JMSDOnline/vstacklet/tree/main/docs/setup/lib)
#
# vStacklet 4.2 installs and configures the following:
# - Nginx from nginx.org (HTTP server)
# - PHP 8.3, 8.4 (default) or 8.5 (FPM)
# - MariaDB from the release's own archive (10.11 on Debian 12 and Ubuntu 24.04, 11.8 on Debian 13 and Ubuntu 26.04), or MySQL 8.4 LTS from MySQL's own signed repository
# - with -wp, WordPress
# - A firewall for IPv4 and IPv6 that drops inbound traffic except SSH, HTTP and HTTPS (and with -ftp the FTPS port and ports 40000 to 40099)
# - fail2ban for SSH, and with -ftp for FTPS
# - on request, each off by default: phpMyAdmin (-pma), an FTPS server (-ftp), sendmail (-sendmail), Varnish (-varnish), Redis (-redis), PostgreSQL 18 (-postgre) and the ionCube Loader (-ioncube)
#
# @save_tasks:
#  automated_versioning: false
#  automated_documentation: true
#
# @build_tasks:
#  automated_comment_strip: false
#  automated_encryption: false
#
# @author: Jason Matthews (JMSolo)
# @author_contact: https://github.com/JMSDOnline/vstacklet
#
# @license: MIT License (Included in LICENSE)
# Copyright (C) 2016-2026, Jason Matthews
# All rights reserved.
# <END METADATA>
################################################################################
# shellcheck disable=SC2068,SC2034,SC1091
################################################################################
# >>> vstacklet gate: this block is kept identical in setup/vstacklet.sh and setup/vstacklet-server-stack.sh
# Row: id|version|codename|regular security end|free security end|end as the vendor states it|who supports it until then
declare -ga VSTACKLET_GATE_RELEASES=(
	"debian|12|bookworm|2026-07-11|2028-06-30|30 June 2028|Debian LTS"
	"debian|13|trixie|2028-08-09|2030-06-30|30 June 2030|Debian LTS"
	"ubuntu|24.04|noble|2029-05-31|2029-05-31|May 2029 (month only)|Ubuntu standard support"
	"ubuntu|26.04|resolute|2031-05-31|2031-05-31|May 2031 (month only)|Ubuntu standard support"
)
# Row: PHP version|end of active support|end of security support
declare -ga VSTACKLET_GATE_PHP=(
	"8.3|2025-12-31|2027-12-31"
	"8.4|2026-12-31|2028-12-31"
	"8.5|2027-12-31|2029-12-31"
)
vstacklet::gate::refuse() {
	printf 'vStacklet: %s\n' "$@" >&2
	printf 'vStacklet: the install has stopped before any change was made to this server.\n' >&2
	exit 1
}
vstacklet::gate::notice() {
	printf 'vStacklet notice: %s\n' "$@" >&2
}
##################################################################################
# @name: vstacklet::gate::system (0)
# @description: Runs before anything on the server is changed: root, the release and its support dates, the architecture.
#
# Support dates come from the vendors' own pages, read 2026-11-23:
# - Debian: https://www.debian.org/releases/bookworm/ , https://www.debian.org/releases/trixie/ , https://wiki.debian.org/LTS
# - Ubuntu: https://ubuntu.com/about/release-cycle (states a month only; the gate uses the last day of that month)
# - PHP:    https://www.php.net/supported-versions.php
#
# A release counts as supported until its free security support ends: for Debian the end of Debian LTS (a Debian project), for Ubuntu the end of standard support. Paid extended support (Freexian ELTS for Debian, Ubuntu ESM) is not counted. A Debian release past its regular security support but inside Debian LTS installs with a notice.
# @break
##################################################################################
vstacklet::gate::system() {
	local key value os_id="" os_version="" os_codename="" row r_id r_ver r_code r_regular r_free r_shown r_who today arch r2 a v f ok=""
	[[ ${EUID} -eq 0 ]] || vstacklet::gate::refuse "run the installer as root."
	[[ -r /etc/os-release ]] || vstacklet::gate::refuse "cannot read /etc/os-release, so the release cannot be checked."
	# @script-note: read three keys only; the file is never sourced
	while IFS='=' read -r key value; do
		value="${value%\"}" && value="${value#\"}"
		case "${key}" in
		ID) os_id="${value}" ;;
		VERSION_ID) os_version="${value}" ;;
		VERSION_CODENAME) os_codename="${value}" ;;
		esac
	done </etc/os-release
	today="$(date +%F)"
	for row in "${VSTACKLET_GATE_RELEASES[@]}"; do
		IFS='|' read -r r_id r_ver r_code r_regular r_free r_shown r_who <<<"${row}"
		[[ ${os_id} == "${r_id}" && ${os_version} == "${r_ver}" ]] || continue
		[[ -z ${os_codename} || ${os_codename} == "${r_code}" ]] || vstacklet::gate::refuse "${os_id} ${os_version} reports the codename '${os_codename}', expected '${r_code}'; the release cannot be confirmed."
		if [[ ${today} > "${r_free}" ]]; then
			# @script-note: the releases named are read from the table, so the refusal never names one whose support has ended
			for r2 in "${VSTACKLET_GATE_RELEASES[@]}"; do
				IFS='|' read -r a v _ _ f _ <<<"${r2}"
				[[ ${today} > "${f}" ]] || ok+="${ok:+, }${a^} ${v}"
			done
			vstacklet::gate::refuse "${os_id} ${os_version} reached the end of its free security support (${r_who}, ${r_shown}). Rebuild the server on a release still in its free security support: ${ok:-see the README}."
		fi
		[[ ${today} > "${r_regular}" ]] && vstacklet::gate::notice "${os_id} ${os_version} has left regular security support and is covered by ${r_who} until ${r_shown}, for fewer packages and architectures. Plan a move to a newer release."
		arch="$(dpkg --print-architecture 2>/dev/null)"
		[[ ${arch} == "amd64" || ${arch} == "arm64" ]] || vstacklet::gate::refuse "the architecture '${arch:-unknown}' is not supported (amd64 or arm64)."
		declare -g distro codename vstacklet_arch="${arch}"
		codename="${r_code}"
		[[ ${r_id} == "debian" ]] && distro="Debian"
		[[ ${r_id} == "ubuntu" ]] && distro="Ubuntu"
		return 0
	done
	vstacklet::gate::refuse "${os_id:-unknown} ${os_version:-unknown} is not supported. Supported: Debian 12 and 13 and Ubuntu 24.04 and 26.04. For Debian 11 or Ubuntu 20.04 and 22.04, the last 3.x release is the tag v3.1.2239, which is no longer maintained."
}
# <<< vstacklet gate
# @script-note: the releases whose pairs are proven on the bench: Debian 12 and 13 and Ubuntu 24.04 and 26.04; a release added to the release table stays refused here, before any change, until its pairs are proven
vstacklet::gate::interim() {
	[[ ${1-} == "bookworm" || ${1-} == "trixie" || ${1-} == "noble" || ${1-} == "resolute" ]] || vstacklet::gate::refuse "vStacklet installs on Debian 12 and 13 and Ubuntu 24.04 and 26.04; this release is not supported yet, and vStacklet refuses it before making any change."
}

##################################################################################
# @name: vstacklet::environment::checkroot (1)
# @description: Check if the user is root. [see function](https://github.com/JMSDOnline/vstacklet/blob/main/setup/vstacklet.sh)
# @break
##################################################################################
vstacklet::environment::checkroot() {
	[[ $(whoami) != "root" ]] && {
		printf -- "%s\n" "Please run this script as root. Elevate your privileges with (sudo su -) and try again."
		exit 1
	}
}

##################################################################################
# @name: vstacklet::environment::functions (2)
# @description: Stage various functions for the setup environment. [see function](https://github.com/JMSDOnline/vstacklet/blob/main/setup/vstacklet.sh)
#
# ![@dev-note: This function is required](https://img.shields.io/badge/%40dev--note-This%20function%20is%20required-blue)
# @break
##################################################################################
vstacklet::environment::functions() {
	# @script-note: tput reads the terminal type; without a terminal (no TERM, as under cron or ssh running a command) it warns on every colour, so its warnings are dropped and the text prints without colour
	tput() { command tput "$@" 2>/dev/null; }
	vstacklet::array::contains() {
		if [[ $# -lt 2 ]]; then
			_result=2
			vstacklet::shell::text::yellow "[${_result}]: ${FUNCNAME[0]} is missing arguments for ${_named_array}"
		fi
		declare _named_array="$2"
		declare _value="$1"
		shift
		declare -a _array=("$@")
		local _result=1
		for _element in "${_array[@]}"; do
			if [[ ${_element} == "${_value}" ]]; then
				_result=0
				#vstacklet::shell::text::success "[${_result}]: ${_named_array} array contains ${_value}"
				break
			fi
		done
		[[ ${_result} == "1" ]] && vstacklet::shell::text::error "[${_result}]: ${_named_array} array does not contain ${_value}" # && exit 1
		return "${_result}"                                                                                                       # 0 if found, 1 if not found, 2 if missing arguments
	}
	vstacklet::shell::output() {
		declare shell_reset
		shell_reset=$(tput sgr0)
		if [[ -z ${shell_newline} ]]; then
			declare shell_newline="\n"
		else
			unset shell_newline
		fi
		if [[ -n ${shell_icon} && -n "$*" ]]; then
			declare shell_newline="\n"
		elif [[ -n ${shell_icon} && -z "$*" ]]; then
			unset shell_newline
		fi
		case "${shell_option}" in
		bold) shell_option=$(tput bold) ;;
		underline) shell_option=$(tput smul) ;;
		standout) shell_option=$(tput smso) ;;
		esac
		case "${shell_icon}" in
		arrow) shell_icon="➜ ${shell_reset}" ;;
		warning) shell_icon="⚠ warning: ${shell_reset}" && shell_warning="1" ;;
		check) shell_icon="✓ ${shell_reset}" ;;
		cross) shell_icon="✗ ${shell_reset}" ;;
		success) shell_icon="✓ success: ${shell_reset}" && shell_success="1" ;;
		error) shell_icon="✗ error: ${shell_reset}" && shell_error="1" ;;
		rollback) shell_icon="⎌ rollback: ${shell_reset}" && shell_rollback="1" ;;
		esac
		if [[ ${shell_success} == "1" ]]; then
			printf -- "${shell_reset}$(tput bold)${shell_color}${shell_icon}${shell_reset} ${output_color}%s${shell_newline}${shell_reset}" "$@"
		elif [[ ${shell_warning} == "1" ]]; then
			printf -- "${shell_reset}$(tput bold)${shell_color}${shell_icon}${shell_reset} ${output_color}%s${shell_newline}${shell_reset}" "$@"
		elif [[ ${shell_error} == "1" ]]; then
			printf -- "${shell_reset}$(tput bold)${shell_color}${shell_icon}${shell_reset} ${output_color}%s${shell_newline}${shell_reset}" "$@"
		elif [[ ${shell_rollback} == "1" ]]; then
			printf -- "${shell_reset}$(tput bold)${shell_color}${shell_icon}${shell_reset} ${output_color}%s${shell_newline}${shell_reset}" "$@"
		else
			printf -- "${shell_reset}${shell_color}${shell_icon}${shell_option}%s${shell_newline}${shell_reset}" "$@"
		fi
		unset shell_color shell_newline shell_option shell_icon
	}
	vstacklet::shell::misc::nl() {
		printf "\n"
	}
	vstacklet::shell::text::white() {
		declare -g shell_color
		shell_color=$(tput setaf 7)
		vstacklet::shell::output "$@"
	}
	vstacklet::shell::text::white::sl() {
		declare -g shell_color shell_newline=0
		shell_color=$(tput setaf 7)
		vstacklet::shell::output "$@"
	}
	vstacklet::shell::text::error() {
		declare -g shell_color shell_icon
		shell_color=$(tput setaf 1)
		shell_icon="error"
		output_color=$(tput setaf 7)
		vstacklet::shell::output "$@"
	}
	vstacklet::shell::text::red() {
		declare -g shell_color
		shell_color=$(tput setaf 1)
		vstacklet::shell::output "$@"
	}
	vstacklet::shell::text::red::sl() {
		declare -g shell_color shell_newline=0
		shell_color=$(tput setaf 1)
		vstacklet::shell::output "$@"
	}
	vstacklet::shell::text::success() {
		declare -g shell_color shell_icon
		shell_color=$(tput setaf 2)
		shell_icon="success"
		output_color=$(tput setaf 7)
		vstacklet::shell::output "$@"
	}
	vstacklet::shell::text::green() {
		declare -g shell_color
		shell_color=$(tput setaf 2)
		vstacklet::shell::output "$@"
	}
	vstacklet::shell::text::green::sl() {
		declare -g shell_color shell_newline=0
		shell_color=$(tput setaf 2)
		vstacklet::shell::output "$@"
	}
	vstacklet::shell::text::warning() {
		declare -g shell_color shell_icon
		shell_color=$(tput setaf 3)
		shell_icon="warning"
		output_color=$(tput setaf 7)
		vstacklet::shell::output "$@"
	}
	vstacklet::shell::text::yellow() {
		declare -g shell_color
		shell_color=$(tput setaf 3)
		vstacklet::shell::output "$@"
	}
	vstacklet::shell::text::yellow::sl() {
		declare -g shell_color shell_newline=0
		shell_color=$(tput setaf 3)
		vstacklet::shell::output "$@"
	}
	vstacklet::shell::text::magenta() {
		declare -g shell_color
		shell_color=$(tput setaf 5)
		vstacklet::shell::output "$@"
	}
	vstacklet::shell::text::magenta::sl() {
		declare -g shell_color shell_newline=0
		shell_color=$(tput setaf 5)
		vstacklet::shell::output "$@"
	}
	vstacklet::shell::text::rollback() {
		declare -g shell_color shell_icon
		shell_color=$(tput setaf 5)
		shell_icon="rollback"
		output_color=$(tput setaf 7)
		vstacklet::shell::output "$@"
	}
	vstacklet::shell::icon::arrow::white() {
		declare -g shell_color shell_icon
		shell_color=$(tput setaf 7)
		shell_icon="arrow"
		vstacklet::shell::output "$@"
	}
	vstacklet::shell::icon::check::green() {
		declare -g shell_color shell_icon shell_newline=0
		shell_color=$(tput setaf 2)
		shell_icon="check"
		vstacklet::shell::output "$@"
	}
}

##################################################################################
# @name: vstacklet::setup::variables (3)
# @description: Set the variables for the setup. [see function](https://github.com/JMSDOnline/vstacklet/blob/main/setup/vstacklet.sh)
#
# notes: this script function is responsible for setting the variables for the setup.
# @break
##################################################################################
vstacklet::setup::variables() {
	# @script-note: options come from the command line only, never from variables already set in the caller's shell
	help=false
	version=false
	unset branch vstacklet_git_branch
	while [ $# -gt 0 ]; do
		case "${1}" in
		-V | --version)
			version=true
			shift
			;;
		-h | --help)
			help=true
			shift
			;;
		-b | --branch)
			# @script-note: a branch name only (letters, digits, . _ / -), never another option
			[[ $# -ge 2 && ${2} =~ ^[A-Za-z0-9][A-Za-z0-9._/-]{0,99}$ && ${2} != *..* ]] || { printf -- "%s\n" "Invalid branch name for -b: '${2-}'" && exit 1; }
			branch="${2}"
			shift
			shift
			;;
		*)
			printf -- "%s\n" "Invalid argument: ${1}"
			exit 1
			;;
		esac
	done
	# @script-note: Set the necessary declarations
	declare -g vstacklet_base_path vstacklet_setup_path vstacklet_config_path vstacklet_config_php8_path vstacklet_config_nginx_path vstacklet_config_varnish_path server_ip server_hostname vstacklet_server_stack_script vstacklet_git vstacklet_git_branch
	# @script-note: Set the vstacklet base path
	# @script-note: fixed install path (the installer expects it; the -P option was removed in 4.0, it passed its value to rm -rf)
	vstacklet_base_path="/opt/vstacklet"
	# @script-note: Set the vstacklet setup path
	vstacklet_setup_path="${vstacklet_setup_path:-${vstacklet_base_path}/setup}"
	# @script-note: Set the vstacklet config path
	vstacklet_config_path="${vstacklet_config_path:-${vstacklet_base_path}/config}"
	# @script-note: Set the vstacklet config php8 path
	vstacklet_config_php8_path="${vstacklet_config_php8_path:-${vstacklet_config_path}/php8}"
	# @script-note: Set the vstacklet config nginx path
	vstacklet_config_nginx_path="${vstacklet_config_nginx_path:-${vstacklet_config_path}/nginx}"
	# @script-note: Set the vstacklet config varnish path
	vstacklet_config_varnish_path="${vstacklet_config_varnish_path:-${vstacklet_config_path}/varnish}"
	# @script-note: Set the IP address of the server
	server_ip="${server_ip:-$(ip addr show | grep 'inet ' | grep -v 127.0.0.1 | awk '{print $2}' | cut -d/ -f1 | head -n 1)}"
	# @script-note: Set the hostname of the server
	server_hostname="${server_hostname:-$(hostname --fqdn)}"
	# @script-note: Set the local vstacklet server stack script (this is the script that will be loaded to /usr/local/bin/vstacklet)
	vstacklet_server_stack_script="${vstacklet_base_path}/setup/vstacklet-server-stack.sh"
	# @script-note: Set the vstacklet github repository url
	vstacklet_git="https://github.com/JMSDOnline/vstacklet.git"
	# @script-note: Set the vstacklet github repository branch (default: main)
	vstacklet_git_branch="${vstacklet_git_branch:-${branch:-main}}"
}

# @script-note: prints the version from FILE's "# @version:" line (one of its first 30 lines); fails when there is none or it isn't a plain dotted number
vstacklet::setup::version_of() {
	local line v
	line="$(head -n 30 "${1}" 2>/dev/null | grep -m1 -E '^# @version:')" || return 1
	v="${line#'# @version:'}"
	v="${v//[[:space:]]/}"
	[[ ${v} =~ ^[0-9]+(\.[0-9]+){0,3}$ ]] || return 1
	printf -- "%s\n" "${v}"
}

# @script-note: this bootstrap installs vStacklet 4 only; a branch holding another version (or none it can read) is refused
vstacklet::setup::is_v4() {
	[[ ${1-} =~ ^4(\.|$) ]]
}

# @script-note: words for what a branch or checkout holds, for the refusals below: its version, or that none could be read
vstacklet::setup::holds() {
	if [[ -n ${1-} ]]; then printf '%s' "holds vStacklet ${1}"; else printf '%s' "has no vStacklet version this bootstrap can read"; fi
}

# @script-note: vStacklet 4 installs on fresh servers only and does not upgrade 3.x: a server with a vStacklet 3.x install is refused before apt runs (the 4.0 bootstrap writes none of these paths; a 4.0 install keeps /etc/vstacklet and writes it before its first log, and a 4.0 rollback moves its log folder aside); ROOT prefixes the paths (empty on a server)
vstacklet::setup::v3_gate() {
	local root="${1-}" p
	[[ -e ${root}/etc/vstacklet ]] && return 0
	for p in /opt/vstacklet/config/system/.install_complete /usr/local/bin/vs-backup /usr/local/bin/vs-perms /var/log/vstacklet; do
		if [[ -e ${root}${p} || -L ${root}${p} ]]; then
			printf -- "%s\n" "Error: This server has a vStacklet 3.x install (${p}). vStacklet 4 installs on fresh servers only and does not upgrade 3.x; the 3.x install was left as it is. Nothing was changed."
			return 1
		fi
	done
	return 0
}

# @script-note: before anything is installed, reads the chosen branch's installer version from GitHub (that one file, nothing cloned or installed) and refuses a branch that doesn't hold vStacklet 4
vstacklet::setup::branch_gate() {
	local branch="${1}" url f found rc=0
	url="https://raw.githubusercontent.com/JMSDOnline/vstacklet/${branch}/setup/vstacklet-server-stack.sh"
	f="$(mktemp)" || { printf -- "%s\n" "Error: Unable to create a temporary file to check branch '${branch}'. Nothing was changed." && return 1; }
	if command -v curl >/dev/null 2>&1; then
		curl -fsSL --proto '=https' --max-time 30 -o "${f}" "${url}" >/dev/null 2>&1 || rc=1
	elif command -v wget >/dev/null 2>&1; then
		wget -q --https-only --timeout=30 -O "${f}" "${url}" >/dev/null 2>&1 || rc=1
	else
		rm -f "${f}"
		printf -- "%s\n" "Error: curl is needed to check the branch before installing: run 'apt update && apt -y install curl', then run the bootstrap again. Nothing was changed."
		return 1
	fi
	if [[ ${rc} -ne 0 ]]; then
		rm -f "${f}"
		printf -- "%s\n" "Error: Unable to read branch '${branch}' from GitHub (it may not exist, or this server can't reach GitHub). Nothing was changed."
		return 1
	fi
	found="$(vstacklet::setup::version_of "${f}")" || found=""
	rm -f "${f}"
	vstacklet::setup::is_v4 "${found}" && return 0
	if [[ ${branch} == "main" ]]; then
		printf -- "%s\n" "Error: Branch 'main' $(vstacklet::setup::holds "${found}"); this bootstrap installs vStacklet 4 only. Nothing was changed."
	else
		printf -- "%s\n" "Error: Branch '${branch}' $(vstacklet::setup::holds "${found}"); this bootstrap installs vStacklet 4 only. Run it without -b to install from main. Nothing was changed."
	fi
	return 1
}

# @script-note: after the clone, checks the checkout in DIR again (a branch can move between the two reads); a checkout that isn't vStacklet 4 is removed and refused; the caller says what happens to the rest (the old checkout kept, or the bootstrap's own changes undone)
vstacklet::setup::clone_ok() {
	local dir="${1}" branch="${2}" found
	found="$(vstacklet::setup::version_of "${dir}/setup/vstacklet-server-stack.sh")" || found=""
	vstacklet::setup::is_v4 "${found}" && return 0
	rm -rf "${dir}"
	printf -- "%s\n" "Error: Branch '${branch}' changed while installing and now $(vstacklet::setup::holds "${found}"); this bootstrap installs vStacklet 4 only, so the new checkout was removed."
	return 1
}

# @script-note: boot, kernel, SSH and package-manager packages the bootstrap added stay when it undoes itself; the same rule as vstacklet::rollback::system_pkg in setup/lib/rollback.sh (developer_resources/test-bootstrap-record.sh checks the two match)
vstacklet::setup::system_pkg() {
	[[ ${1%%:*} =~ ^(linux-(image|modules|headers)|linux-.*-signed|grub|shim|initramfs-tools|firmware-|openssh-|systemd|cloud-init|qemu-guest-agent|sudo$|apt$|dpkg$) ]]
}

# @script-note: when a fresh bootstrap stops after installing its tools and before the vstacklet command is in place (the clone failed, or the checkout was refused), no vstacklet command is left to undo it, so it undoes itself from its own record before it exits: it removes the packages it added (boot, kernel, SSH and package-manager packages stay, and nothing is removed when a simulated purge would take another package with them), puts back the manual marks it changed and /root/.bashrc (removed when this run created it), and removes the folders this run created (MADE: /root/vstacklet and the /backup folders, each only when empty) and its record; the package upgrades it ran stay. FRESH is set when this run recorded the server (a fresh server); without it the line says what the bootstrap did and nothing is undone
vstacklet::setup::undo() {
	local -x LC_ALL=C DEBIAN_FRONTEND=noninteractive
	local -
	set -o pipefail
	local fresh="${1-}" p=/root/vstacklet/pre-bootstrap out i did="" fail=""
	local -a made=("${@:2}") added=() purge=() kept=() lost=() auto=() manual=() left=()
	local -a apt_opts=(-y -o DPkg::Lock::Timeout=300 -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold)
	if [[ -z ${fresh} ]]; then
		printf -- "%s\n" "The bootstrap had already installed any of its tools that were missing and created /backup; nothing else was installed."
		return 0
	fi
	if [[ -L ${p} || ! -f ${p}/packages || ! -s ${p}/packages.after || ! -s ${p}/packages.manual || ! -s ${p}/packages.manual.after ]]; then
		printf -- "%s\n" "The bootstrap had already upgraded this server's packages, installed any of its tools that were missing and created /backup; its record of this server is incomplete, so it cannot undo them and left them in place. Nothing else was installed."
		return 1
	fi
	# @script-note: the packages this run added that are still installed (dpkg's names)
	mapfile -t added < <(comm -23 <(sort -u "${p}/packages.after") <(sort -u "${p}/packages") | comm -12 - <(vstacklet::setup::installed))
	for i in "${added[@]}"; do
		if vstacklet::setup::system_pkg "${i}"; then kept+=("${i}"); else purge+=("${i}"); fi
	done
	if ((${#purge[@]})); then
		if ! out="$(apt-get -s purge "${purge[@]}" 2>&1)"; then
			fail="apt could not plan their removal"
		else
			mapfile -t lost < <(printf '%s\n' "${out}" | awk '$1 == "Purg" || $1 == "Remv" {print $2}' | sed 's/:.*//' | sort -u | comm -23 - <(printf '%s\n' "${purge[@]%%:*}" | sort -u))
			((${#lost[@]})) && fail="removing them would also remove packages it did not install: ${lost[*]}"
		fi
		if [[ -z ${fail} ]]; then
			if apt-get "${apt_opts[@]}" purge "${purge[@]}" >/dev/null 2>&1; then did="removed the ${#purge[@]} packages it had installed (${purge[*]})"; else fail="apt-get purge reported a problem"; fi
		fi
	fi
	# @script-note: manual marks keep apt-mark's names: those this run set go back to auto, those it cleared go back to manual
	mapfile -t auto < <(comm -23 <(sort -u "${p}/packages.manual.after") <(sort -u "${p}/packages.manual") | comm -12 - <(apt-mark showmanual | sort -u))
	mapfile -t manual < <(comm -13 <(sort -u "${p}/packages.manual.after") <(sort -u "${p}/packages.manual") | comm -12 - <(dpkg-query -W -f='${Package}\n' | sort -u) | comm -23 - <(apt-mark showmanual | sort -u))
	if ((${#auto[@]} + ${#manual[@]})); then
		if { ((${#auto[@]} == 0)) || apt-mark auto "${auto[@]}" >/dev/null 2>&1; } && { ((${#manual[@]} == 0)) || apt-mark manual "${manual[@]}" >/dev/null 2>&1; }; then did="${did:+${did}, }put back the manual marks it changed (${auto[*]:+to auto ${auto[*]}}${auto[*]:+${manual[*]:+; }}${manual[*]:+to manual ${manual[*]}})"; else fail="${fail:+${fail}; }apt-mark could not put back the manual marks"; fi
	fi
	# @script-note: /root/.bashrc goes back to its copy from before this run when it still holds what this run left (removed when this run created it); a file changed meanwhile is kept
	if [[ -f ${p}/files_root_.bashrc ]] && cmp -s "${p}/files_root_.bashrc" /root/.bashrc; then
		:
	elif [[ ! -f ${p}/files_root_.bashrc && ! -e /root/.bashrc ]]; then
		:
	elif [[ -f ${p}/files_root_.bashrc.after ]] && cmp -s "${p}/files_root_.bashrc.after" /root/.bashrc; then
		if [[ -f ${p}/files_root_.bashrc ]]; then
			if cp -a "${p}/files_root_.bashrc" /root/.bashrc; then did="${did:+${did}, }put back /root/.bashrc"; else fail="${fail:+${fail}; }/root/.bashrc could not be put back"; fi
		else
			if rm -f /root/.bashrc; then did="${did:+${did}, }removed the /root/.bashrc it created"; else fail="${fail:+${fail}; }/root/.bashrc could not be removed"; fi
		fi
	else
		did="${did:+${did}, }kept /root/.bashrc with its TERM line (export TERM=xterm), since the file changed while it ran"
	fi
	mapfile -t left < <(comm -12 <(printf '%s\n' "${added[@]}" | grep . | sort -u) <(vstacklet::setup::installed) | grep -vxF -f <(printf '%s\n' "${kept[@]}" | grep .))
	for ((i = ${#made[@]} - 1; i >= 0; i--)); do
		if [[ ${made[i]} == /backup* ]]; then rmdir "${made[i]}" 2>/dev/null; fi
	done
	if [[ -n ${fail} || ${#left[@]} -gt 0 ]]; then
		printf -- "%s\n" "The bootstrap had already upgraded this server's packages, installed any of its tools that were missing and created /backup, and could not undo all of it (${fail:-apt-get purge left some of them installed}). ${did:+It ${did}. }${left[*]:+Still installed from this run: ${left[*]}; remove them with: apt-get purge ${left[*]}. }Its record of this server is in ${p}. Nothing else was installed."
		return 1
	fi
	rm -rf "${p}"
	for ((i = ${#made[@]} - 1; i >= 0; i--)); do
		if [[ ${made[i]} != /backup* ]]; then rmdir "${made[i]}" 2>/dev/null; fi
	done
	printf -- "%s\n" "The bootstrap undid its own changes: it ${did:+${did}, and }removed the folders it created and its record of this server.${kept[*]:+ It left in place ${#kept[@]} boot, kernel, SSH or package-manager packages it had installed (remove them yourself if you do not want them): ${kept[*]}.} The package upgrades it ran first stay; nothing else was changed."
	return 0
}

# @script-note: installed and half-installed packages by dpkg's full name, sorted
vstacklet::setup::installed() {
	dpkg-query -W -f='${db:Status-Status} ${binary:Package}\n' | awk '$1 != "not-installed" && $1 != "config-files" {print $2}' | LC_ALL=C sort -u
}

# @script-note: adds "export TERM=xterm" to FILE once, as a line of its own: a file that doesn't end in a newline gets one first, and an exact line already there is left alone
vstacklet::setup::term_line() {
	local f="$1"
	grep -qxF "export TERM=xterm" "${f}" 2>/dev/null && return 0
	if [[ -s ${f} && -n $(tail -c 1 "${f}") ]]; then printf '\n' >>"${f}"; fi
	printf '%s\n' "export TERM=xterm" >>"${f}"
}

# @script-note: the packages, manual marks and /root/.bashrc as they are before the bootstrap installs anything, with this machine's id and the time; read by the installer's record (setup/lib/rollback.sh, vstacklet::rollback::pre_ok)
vstacklet::setup::pre_record() {
	local -x LC_ALL=C
	local -
	set -o pipefail
	local root=/root/vstacklet p=/root/vstacklet/pre-bootstrap t=/root/vstacklet/pre-bootstrap.new
	[[ -L ${root} || -L ${p} || -L ${t} ]] && return 1
	{ mkdir -p "${root}" && chmod 700 "${root}" && rm -rf "${t}" && mkdir -p "${t}" && chmod 700 "${t}"; } || return 1
	dpkg-query -W -f='${db:Status-Status} ${binary:Package}\n' | awk '$1 != "not-installed" && $1 != "config-files" {print $2}' | sort -u >"${t}/packages" || return 1
	[[ -s ${t}/packages ]] || return 1
	apt-mark showmanual | sort -u >"${t}/packages.manual" || return 1
	[[ -s ${t}/packages.manual ]] || return 1
	if [[ -f /root/.bashrc ]]; then cp -a /root/.bashrc "${t}/files_root_.bashrc" || return 1; fi
	printf 'machine-id=%s\nrecorded=%s\n' "$(cat /etc/machine-id 2>/dev/null)" "$(date +%s)" >"${t}/complete" || return 1
	{ sync && rm -rf "${p}" && mv "${t}" "${p}" && sync; } || return 1
}

# @script-note: true when /root/vstacklet/pre-bootstrap is a whole record an earlier bootstrap took on this machine and finished (a root-only folder, this machine's id, its after= line, every file's SHA-256 as recorded); a bootstrap run again before any install, such as after a refused one, keeps it, since a new record would count the first bootstrap's tools and its .bashrc line as the owner's (the same checks as the installer's vstacklet::rollback::pre_intact)
vstacklet::setup::pre_kept() {
	local -x LC_ALL=C
	local p=/root/vstacklet/pre-bootstrap mid rec aft f h
	[[ -d ${p} && ! -L ${p} && -f ${p}/complete && ! -L ${p}/complete && $(stat -c '%u %a' "${p}") == "0 700" ]] || return 1
	for f in packages packages.manual packages.after packages.manual.after; do
		[[ -f ${p}/${f} && ! -L ${p}/${f} && -s ${p}/${f} ]] || return 1
	done
	mid="$(sed -n 's/^machine-id=//p' "${p}/complete")"
	rec="$(sed -n 's/^recorded=//p' "${p}/complete")"
	aft="$(sed -n 's/^after=//p' "${p}/complete")"
	[[ -n ${mid} && ${mid} == "$(cat /etc/machine-id 2>/dev/null)" && ${rec} =~ ^[0-9]+$ && ${aft} =~ ^[0-9]+$ ]] || return 1
	((aft >= rec)) || return 1
	for f in packages packages.manual packages.after packages.manual.after files_root_.bashrc files_root_.bashrc.after; do
		h="$(sed -n "s/^sha256=\\([0-9a-f]\\{64\\}\\) ${f}\$/\\1/p" "${p}/complete")"
		if [[ -e ${p}/${f} ]]; then
			[[ -n ${h} && ! -L ${p}/${f} && ${h} == "$(sha256sum <"${p}/${f}" | cut -d' ' -f1)" ]] || return 1
		else
			[[ -z ${h} ]] || return 1
		fi
	done
	for f in dpkg apt base-files; do
		grep -qxE "${f}(:[a-z0-9]+)?" "${p}/packages" || return 1
	done
}

# @script-note: after the bootstrap's own install, the same folder also records the packages, manual marks and /root/.bashrc as the bootstrap left them; the installer's record then removes only what the bootstrap added, and keeps anything installed or edited between the bootstrap and the installer. complete gains the time and a SHA-256 for each file; without these lines the installer does not use the folder
vstacklet::setup::pre_record_after() {
	local -x LC_ALL=C
	local -
	set -o pipefail
	local p=/root/vstacklet/pre-bootstrap f c
	[[ -d ${p} && ! -L ${p} && -f ${p}/complete && ! -L ${p}/complete ]] || return 1
	dpkg-query -W -f='${db:Status-Status} ${binary:Package}\n' | awk '$1 != "not-installed" && $1 != "config-files" {print $2}' | sort -u >"${p}/packages.after.tmp" || return 1
	[[ -s ${p}/packages.after.tmp ]] || return 1
	apt-mark showmanual | sort -u >"${p}/packages.manual.after.tmp" || return 1
	[[ -s ${p}/packages.manual.after.tmp ]] || return 1
	rm -f "${p}/files_root_.bashrc.after"
	if [[ -f /root/.bashrc ]]; then cp -a /root/.bashrc "${p}/files_root_.bashrc.after" || return 1; fi
	mv "${p}/packages.after.tmp" "${p}/packages.after" && mv "${p}/packages.manual.after.tmp" "${p}/packages.manual.after" || return 1
	c="$(grep -E '^(machine-id|recorded)=' "${p}/complete")" || return 1
	{
		printf '%s\nafter=%s\n' "${c}" "$(date +%s)"
		for f in packages packages.manual packages.after packages.manual.after files_root_.bashrc files_root_.bashrc.after; do
			if [[ -f ${p}/${f} ]]; then printf 'sha256=%s %s\n' "$(sha256sum <"${p}/${f}" | cut -d' ' -f1)" "${f}"; fi
		done
	} >"${p}/complete.tmp" || return 1
	{ sync && mv "${p}/complete.tmp" "${p}/complete" && sync; } || return 1
}

################################################################################
# @name: vstacklet::setup::download() (4)
# @description: Setup the environment and download vStacklet. [see function](https://github.com/JMSDOnline/vstacklet/blob/main/setup/vstacklet.sh)
#
# notes:
# - This script function is responsible for downloading vStacklet from GitHub and setting up the environment for the installation.
#   - VStacklet will be downloaded to `/opt/vstacklet`.
#   - `vstacklet-server-stack.sh` will be loaded to `/usr/local/bin/vstacklet`. This will allow you to run `vstacklet [options] [args]` from anywhere on the server.
# - This script function will also check for the existence of the required packages and install them if they are not found.
#   - these include:
#     ```bash
#     curl sudo wget git gpg lsb-release bind9-dnsutils openssl bc jq
#     ```
# - Run again before any install (after one the installer refused, say), it keeps the record of the server the first bootstrap took, so a rollback still removes the tools that bootstrap installed.
# - On a fresh server, when the clone fails or the branch no longer holds vStacklet 4 after the check, it undoes its own changes before it stops: it removes the packages it installed (tools already on the server stay), puts back their manual marks and `/root/.bashrc`, and removes the `/backup` and `/root/vstacklet` folders it created and its record of the server; the package upgrades it ran first stay.
#
# @break
################################################################################
vstacklet::setup::download() {
	# @script-note: move to the home directory (as root, this would be `/root`)
	cd "${HOME}" || { printf -- "%s\n" "Error: Unable to move to ${HOME}" && exit 1; }
	# @script-note: run apt update and upgrade (quietly and non-interactive)
	# @script-note: a fresh server's own updates may hold the apt lock for a few minutes; wait for it rather than fail
	DEBIAN_FRONTEND=noninteractive apt-get -yqq -o DPkg::Lock::Timeout=300 -o Dpkg::Options::="--force-confdef" -o Dpkg::Options::="--force-confold" update >/dev/null 2>&1 || { printf -- "%s\n" "Error: apt-get update failed; check this server's package sources with 'apt-get update', then run the bootstrap again" && exit 1; }
	# @script-note: upgrade only a fresh server; on a server vStacklet already changed, an upgrade would move the state its rollback compares against
	if [[ ! -e /root/vstacklet/baseline/complete && ! -e /etc/vstacklet ]]; then
		DEBIAN_FRONTEND=noninteractive apt-get -yqq -o DPkg::Lock::Timeout=300 -o Dpkg::Options::="--force-confdef" -o Dpkg::Options::="--force-confold" upgrade >/dev/null 2>&1 || { printf -- "%s\n" "Error: Unable to run apt-upgrade, please check your apt with 'apt -y update && apt -y upgrade'" && exit 1; }
	fi
	# @script-note: on a fresh server, record what is installed before the bootstrap adds its own tools; the installer's record uses it, so a rollback removes those tools too (tools that were already here stay)
	local vs_pre_taken="" vs_p
	# @script-note: the folders this run creates, so the bootstrap can remove them again when it undoes itself (vstacklet::setup::undo)
	local -a vs_made=()
	if [[ ! -e /root/vstacklet/baseline/complete && ! -e /etc/vstacklet ]]; then
		if vstacklet::setup::pre_kept; then
			printf -- "%s\n" "Kept this server's record from the first bootstrap ($(date -d "@$(sed -n 's/^recorded=//p' /root/vstacklet/pre-bootstrap/complete)" '+%F %H:%M %Z')), so a rollback still removes the tools that bootstrap installed"
		else
			[[ -e /root/vstacklet || -L /root/vstacklet ]] || vs_made+=(/root/vstacklet)
			vstacklet::setup::pre_record || { printf -- "%s\n" "Error: Unable to record this server's packages in /root/vstacklet/pre-bootstrap before adding the bootstrap's tools; nothing was installed" && exit 1; }
			vs_pre_taken=1
		fi
	fi
	# @script-note: install the essential dependencies
	# @script-note: on a server vStacklet already changed, only missing tools are added; present ones keep their versions, so the rollback's record still matches
	local -a vs_apt_opts=()
	[[ -e /root/vstacklet/baseline/complete || -e /etc/vstacklet ]] && vs_apt_opts=(--no-upgrade)
	apt-get -yqq -o DPkg::Lock::Timeout=300 "${vs_apt_opts[@]}" install curl sudo wget git gpg lsb-release bind9-dnsutils openssl bc jq >/dev/null 2>&1 || { printf -- "%s\n" "Error: Unable to install script dependencies" && exit 1; }
	# @script-note: adjust .bashrc TERM variable if not set (fixes some issues with nano)
	vstacklet::setup::term_line /root/.bashrc
	# @script-note: on a fresh server, record the state the bootstrap's install left, so the installer's record keeps anything added after it
	if [[ -n ${vs_pre_taken} ]]; then
		vstacklet::setup::pre_record_after || { rm -rf /root/vstacklet/pre-bootstrap; printf -- "%s\n" "Warning: Unable to record this server's packages after the bootstrap's install; a rollback will keep the tools the bootstrap installed"; }
	fi
	# @script-note: source the .bashrc
	source "${HOME}/.bashrc"
	# @script-note: create vstacklet & backup directory strucutre
	for vs_p in /backup /backup/files /backup/databases; do
		[[ -e ${vs_p} || -L ${vs_p} ]] || vs_made+=("${vs_p}")
	done
	mkdir -p /backup/{files,databases} || { printf -- "%s\n" "Error: Unable to create /backup/{files,databases}" && exit 1; }
	# @script-note: download vStacklet
	if [[ -d "${vstacklet_base_path}/.git" ]]; then
		# @script-note: update vStacklet: a fresh clone replaces the checkout, so it stays a real git checkout of the branch (the installer's repair text relies on that); only the installer's own state in config/system is carried over
		local vs_new vs_old
		vs_new="$(mktemp -d "${vstacklet_base_path%/*}/.vstacklet-new.XXXXXX")" || { printf -- "%s\n" "Error: Unable to create a temporary folder beside ${vstacklet_base_path}" && exit 1; }
		chmod 755 "${vs_new}"
		git clone --quiet --branch "${vstacklet_git_branch}" "${vstacklet_git}" "${vs_new}/vstacklet" || { rm -rf "${vs_new}"; printf -- "%s\n" "Error: Unable to update vStacklet from GitHub" && exit 1; }
		vstacklet::setup::clone_ok "${vs_new}/vstacklet" "${vstacklet_git_branch}" || { rm -rf "${vs_new}"; printf -- "%s\n" "The current ${vstacklet_base_path} was kept." && exit 1; }
		if [[ -d ${vstacklet_base_path}/config/system ]]; then
			if ! { mkdir -p "${vs_new}/vstacklet/config/system" && cp -a "${vstacklet_base_path}/config/system/." "${vs_new}/vstacklet/config/system/"; }; then
				rm -rf "${vs_new}"
				printf -- "%s\n" "Error: Unable to keep ${vstacklet_base_path}/config/system"
				exit 1
			fi
		fi
		# @script-note: swap by rename on the same filesystem: the old checkout stays in place until the new one is complete
		vs_old="${vs_new}/old"
		if ! mv "${vstacklet_base_path}" "${vs_old}"; then
			rm -rf "${vs_new}"
			printf -- "%s\n" "Error: Unable to move the old ${vstacklet_base_path} aside"
			exit 1
		fi
		if ! mv "${vs_new}/vstacklet" "${vstacklet_base_path}"; then
			mv "${vs_old}" "${vstacklet_base_path}"
			printf -- "%s\n" "Error: Unable to put the new ${vstacklet_base_path} in place; the old one was kept"
			exit 1
		fi
		rm -rf "${vs_new}"
	else
		# @script-note: install vStacklet
		[[ -d ${vstacklet_base_path} ]] && rm -rf "${vstacklet_base_path}"
		# @script-note: a failed clone or a refused checkout leaves no vstacklet command to undo the bootstrap with, so the bootstrap undoes itself before it exits
		if ! git clone --quiet --branch "${vstacklet_git_branch}" "${vstacklet_git}" "${vstacklet_base_path}"; then
			printf -- "%s\n" "Error: Unable to clone vStacklet from GitHub."
			vstacklet::setup::undo "${vs_pre_taken}" "${vs_made[@]}"
			exit 1
		fi
		if ! vstacklet::setup::clone_ok "${vstacklet_base_path}" "${vstacklet_git_branch}"; then
			vstacklet::setup::undo "${vs_pre_taken}" "${vs_made[@]}"
			exit 1
		fi
	fi
	# @script-note: the 3.x tools (bin/backup/vs-backup, bin/www-permissions.sh) stay frozen for 3.x servers and are not installed here
	# @script-note: send vStacklet server stack script to /usr/local/bin
	cp -f "${vstacklet_server_stack_script}" "/usr/local/bin/vstacklet" || { printf -- "%s\n" "Error: Unable to copy vstacklet to /usr/local/bin" && exit 1; }
	# @script-note: make vstacklet executable
	chmod +x "/usr/local/bin/vstacklet" || { printf -- "%s\n" "Error: Unable to make the installation script executable." && exit 1; }
	# @script-note: create vstacklet directories
	mkdir -p "${vstacklet_base_path}/setup_temp"    # temporary setup directory - stores default files edited by vStacklet
	mkdir -p "${vstacklet_base_path}/config/system" # system configuration directory - stores dependencies, keys, and other system files
	# @script-note: store the branch in the vstacklet config for future reference and updates
	echo "${vstacklet_git_branch}" >"${vstacklet_base_path}/config/system/branch" || { printf -- "%s\n" "Error: Unable to store the branch in the vstacklet config" && exit 1; }
	# Execute the installation script (let's get this party started!)
	# Allow for the installation script to be run from anywhere on the server
	# by the user through calling `vstacklet [options] [args]`
	# @script-note: display the outro
	echo "The vStacklet installer has been installed on your server."
	echo "You can now run vstacklet from anywhere on your server."
	echo "Please see the documentation for more information."
	echo ""
	echo "Documentation can be found here:"
	echo "https://github.com/JMSDOnline/vstacklet/blob/main/docs/setup/vstacklet-server-stack.sh.md"
	echo ""
	echo "You can also run the following command for more information:"
	echo "vstacklet -h"
	echo ""
}

##################################################################################
# @name: vstacklet::setup::help()
# @description: Display the help menu for the setup script. [see function](https://github.com/JMSDOnline/vstacklet/blob/main/setup/vstacklet.sh)
# @break
##################################################################################
vstacklet::setup::help() {
	cat <<EOF
Usage: vstacklet [options] [args]

Options:
  -V, --version   Display the version of vStacklet
  -h, --help      Display this help menu
  -b, --branch    Install from another branch (default: main); other branches may hold older or unfinished code; a branch that doesn't hold vStacklet 4 is refused before anything is installed

Examples:
  # Install vStacklet from the main branch
  bash <(curl -s https://raw.githubusercontent.com/JMSDOnline/vstacklet/main/setup/vstacklet.sh)

  # Display the help menu
  bash <(curl -s https://raw.githubusercontent.com/JMSDOnline/vstacklet/main/setup/vstacklet.sh) -h

EOF
}

##################################################################################
# @name: vstacklet::version::display()
# @description: Display the version of vStacklet. [see function](https://github.com/JMSDOnline/vstacklet/blob/main/setup/vstacklet.sh)
# @break
##################################################################################
vstacklet::version::display() {
	vstacklet_version="$(grep -oP '(?<=Version: v)[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+' <"${vstacklet_base_path}"/README.md)"
	vstacklet_sa_version="$(grep -E '^# @version:' "${vstacklet_base_path}/setup/vstacklet-server-stack.sh" | awk '{print $3}')"
	vstacklet::shell::misc::nl
	vstacklet::shell::text::white "vStacklet Full Kit Version: ${vstacklet_version}"
	vstacklet::shell::text::white "vStacklet Server Stack Version: ${vstacklet_sa_version}"
	# @script-note: display the current branch
	vstacklet::shell::text::white "vStacklet Branch: $(cat "${vstacklet_base_path}"/config/system/branch)"
	vstacklet::shell::misc::nl
	exit 0
}

################################################################################
# @description: Calls functions in required order.
# @break
################################################################################
vstacklet::setup::main() {
	vstacklet::environment::checkroot
	vstacklet::environment::functions
	vstacklet::setup::variables "$@"
	[[ "${help}" == "true" ]] && vstacklet::setup::help && exit 0
	[[ "${version}" == "true" ]] && vstacklet::version::display && exit 0
	# @script-note: the release, its support dates and the architecture are checked before apt runs or anything is downloaded
	vstacklet::gate::system
	vstacklet::gate::interim "${codename}"
	# @script-note: a server with a vStacklet 3.x install is refused before apt runs; vStacklet 4 does not upgrade 3.x
	vstacklet::setup::v3_gate "" || exit 1
	# @script-note: the chosen branch must hold vStacklet 4, checked before apt runs or anything is installed
	vstacklet::setup::branch_gate "${vstacklet_git_branch}" || exit 1
	vstacklet::setup::download
}

# @script-note: the checkout and everything the bootstrap writes get the same modes whatever the caller's umask (under 077 the clone was private and its modes reached /etc/nginx); files that must stay private set their own modes
umask 022
# @script-note: call the main function
vstacklet::setup::main "$@"
# @script-note: unset the variables
unset vstacklet_base_path vstacklet_setup_path vstacklet_config_path vstacklet_config_php8_path vstacklet_config_nginx_path vstacklet_config_varnish_path server_ip server_hostname vstacklet_git vstacklet_git_branch vstacklet_server_stack_script vstacklet_version help version branch
# @script-note: exit the script
exit 0
