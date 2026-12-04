#!/usr/bin/env bash
# shellcheck disable=2016,2317
# Checks vstacklet::gate::rollback_first offline: --rollback runs on its own, the release is read the way the install gate reads it (an empty VERSION_CODENAME is mapped through the release table), and a release change is refused by name with what the install added listed. Runs a copy of the function with /etc/os-release, the install record and the vendor apt files moved into a temporary folder, and with root and the rollback itself stubbed.
# Usage: bash developer_resources/test-rollback-first.sh
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "${tmp}"' EXIT
pass=0 fail=0
releases="$(sed -n '/^declare -ga VSTACKLET_GATE_RELEASES=(/,/^)/p' "${here}/setup/vstacklet-server-stack.sh")"
sed -e "s#/etc/os-release#${tmp}/os-release#g" -e "s#/root/vstacklet#${tmp}/vstacklet#g" -e "s#/etc/apt/#${tmp}/apt/#g" -e "s#/etc/vstacklet#${tmp}/etcv#g" -e "s#/opt/vstacklet#${tmp}/opt#g" -e "s#/var/log/vstacklet#${tmp}/logv#g" -e 's#\${EUID}#${TEST_EUID}#g' "${here}/setup/lib/gate.sh" >"${tmp}/gate.sh"

# run CASE_ARGS...: prints what the function printed and its exit code
run() {
	(
		eval "${releases}"
		vstacklet::rollback() { printf 'ROLLBACK RAN\n'; exit 0; }
		dpkg() { printf 'amd64\n'; }
		# shellcheck source=/dev/null
		source "${tmp}/gate.sh"
		vstacklet::gate::rollback_first "$@"
		printf 'RETURNED\n'
	) 2>&1
	printf 'rc=%s\n' "$?"
}
check() {
	local name="$1" want="$2" out="$3"
	if [[ ${out} == *"${want}"* ]]; then pass=$((pass + 1)) && printf 'ok   %s\n' "${name}"; else fail=$((fail + 1)) && printf 'FAIL %s\n  wanted: %s\n  got: %s\n' "${name}" "${want}" "${out}"; fi
}
osr() { printf '%s\n' "$@" >"${tmp}/os-release"; }
record() {
	mkdir -p "${tmp}/vstacklet/baseline" "${tmp}/vstacklet/setup_temp"
	printf 'machine-id=x\nrelease=%s\narch=amd64\n' "$1" >"${tmp}/vstacklet/baseline/complete"
	printf '/etc/nginx\n' >"${tmp}/vstacklet/baseline/paths.checked"
	: >"${tmp}/vstacklet/baseline/paths.present"
	printf 'Command: -nginx -php 8.4\n' >"${tmp}/vstacklet/setup_temp/vstacklet_install_command.1.txt"
}

export TEST_EUID=0
osr 'ID=debian' 'VERSION_ID="12"' 'VERSION_CODENAME=bookworm'
check "without --rollback it returns and reads nothing" "RETURNED" "$(run -nginx)"
check "--rollback with another option is refused" "takes no other options" "$(run -nginx --rollback)"
check "a value spelled --rollback is refused, not run" "takes no other options" "$(run -e --rollback)"
check "--rollback as a non-root user is refused" "run the installer as root" "$(TEST_EUID=1000 run --rollback)"
record "Debian bookworm"
check "the same release runs the rollback" "ROLLBACK RAN" "$(run --rollback)"
osr 'ID=debian' 'VERSION_ID="12"'
check "an empty VERSION_CODENAME is mapped through the release table, no false release change" "ROLLBACK RAN" "$(run --rollback)"
osr 'ID=debian' 'VERSION_ID="99"'
check "an unknown release with no codename is refused by name" "cannot read this server's release codename" "$(run --rollback)"
osr 'ID=debian' 'VERSION_ID="13"' 'VERSION_CODENAME=trixie'
mkdir -p "${tmp}/apt/sources.list.d" && : >"${tmp}/apt/sources.list.d/vstacklet-nginx.sources"
out="$(run --rollback)"
check "a release change is refused, naming both releases by number" "recorded on Debian 12 (bookworm) and now runs Debian 13 (trixie)" "${out}"
check "the refusal lists the vendor files the install added" "vstacklet-nginx.sources" "${out}"
check "the refusal lists the install options" "the install options:  -nginx -php 8.4" "${out}"
check "the refusal changes nothing and never runs the rollback" "rc=1" "${out}"
# the option reader: -e without -d or -sendmail, and the TLS options without -d, are refused before any change; -sendmail needs -e, -sendmailP needs -sendmail, -redisPw and -redisP need -redis, -redisPw takes a file path, -varnishP needs -varnish, -varnish needs -nginx and keeps 8080 and the ports below 1024 from -varnishP, and -e takes single dots only; -postgreU, -postgrePw and -postgreP need -postgre, -postgrePw needs -postgreU and a file path, -postgreP is 1024 or more, -postgreU is not postgres or pg_, and -wp with -postgre alone is refused
args_run() {
	(
		vstacklet::shell::text::error() { printf 'ERROR %s\n' "$*"; }
		vstacklet::update::check() { printf 'UPDATE RAN\n'; exit 0; }
		# shellcheck source=/dev/null
		source "${here}/setup/lib/args.sh"
		# the installer runs without set -u, and the option reader's checks after its loop read options that were not given
		set +u
		# the entry script's PHP range, so checks after the PHP check (ports, password files) are reached
		# shellcheck disable=SC2034
		DEFAULT_PHP="8.4" SUPPORTED_PHP=("8.3" "8.4" "8.5")
		vstacklet::args::process "$@"
		printf 'RETURNED\n'
	) 2>&1
	printf 'rc=%s\n' "$?"
}
check "-e without -d is refused" "ERROR -e gives Let's Encrypt (with -d) and sendmail (with -sendmail) your address; add -d with the site's name or -sendmail, or leave it out. Nothing was changed."$'\n'"rc=1" "$(args_run -e 'owner@example.com' -nginx)"
check "--email without -d is refused" "ERROR -e gives Let's Encrypt (with -d) and sendmail (with -sendmail) your address; add -d with the site's name or -sendmail, or leave it out. Nothing was changed."$'\n'"rc=1" "$(args_run --email 'owner@example.com')"
check "--tls-staging without -d is refused" "ERROR --dns, --dns-proxied and --tls-staging set up the Let's Encrypt certificate; add -d with the site's name, or leave them out. Nothing was changed."$'\n'"rc=1" "$(args_run --tls-staging -nginx)"
check "-sendmail without -e is refused" "ERROR -sendmail sends mail for root to the address -e names; add -e with your address (for example -e you@example.com). Nothing was changed."$'\n'"rc=1" "$(args_run -nginx -sendmail)"
check "-sendmailP without -sendmail is refused" "ERROR -sendmailP sets sendmail's submission port; add -sendmail, or leave it out. Nothing was changed."$'\n'"rc=1" "$(args_run -nginx -sendmailP 2587)"
check "-varnishP without -varnish is refused" "ERROR -varnishP sets Varnish's port on this server; add -varnish, or leave it out. Nothing was changed."$'\n'"rc=1" "$(args_run -nginx -varnishP 6090)"
check "-varnish without -nginx is refused" "ERROR -varnish puts Varnish between nginx and the site; add -nginx. Nothing was changed."$'\n'"rc=1" "$(args_run -varnish)"
check "3.x's -varnishP 80 is refused with the new usage" "ERROR option '-varnishP': Varnish now listens on this server only, behind nginx, which keeps ports 80 and 443" "$(args_run -nginx -varnish -varnishP 80 -http 8080)"
check "-http 8080 with -varnish is refused" "ERROR port 8080 is set for http_port, but -varnish uses it on this server" "$(args_run -nginx -varnish -http 8080)"
check "-redisPw without -redis is refused" "ERROR -redisPw and -redisP set up Redis; add -redis, or leave them out. Nothing was changed."$'\n'"rc=1" "$(args_run -nginx -redisPw /root/redis.pw)"
check "-redisP without -redis is refused" "ERROR -redisPw and -redisP set up Redis; add -redis, or leave them out. Nothing was changed."$'\n'"rc=1" "$(args_run -nginx -redisP 6380)"
check "-redisPw with a password, not a file path, is refused" "ERROR option '-redisPw' takes the path of a file holding the password" "$(args_run -nginx -redis -redisPw 'secretvalue1')"
check "-redisP below 1024 is refused" "ERROR option '-redisP': Redis runs as its own account and cannot listen on a port below 1024" "$(args_run -nginx -redis -redisP 637)"
check "-redisP below 1024 exits 1" $'\n'"rc=1" "$(args_run -nginx -redis -redisP 637)"
check "-redisPw with a password exits 1" $'\n'"rc=1" "$(args_run -nginx -redis -redisPw 'secretvalue1')"
check "-varnishP below 1024 (1023) is refused" "ERROR option '-varnishP': Varnish now listens on this server only, behind nginx, which keeps ports 80 and 443; choose a port from 1024 to 65535 for it (default 6081)" "$(args_run -nginx -varnish -varnishP 1023)"
check "-varnishP 1023 exits 1" $'\n'"rc=1" "$(args_run -nginx -varnish -varnishP 1023)"
for p in 6082 6091 8080; do
	check "-varnishP ${p} is refused" "ERROR port ${p} is set for varnish_port, but -varnish uses it on this server (its admin port, its purge listener and the site block it fetches from take 6082, 6091 and 8080); choose another port. Nothing was changed."$'\n'"rc=1" "$(args_run -nginx -varnish -varnishP "${p}")"
done
check "-varnishP 80 exits 1" $'\n'"rc=1" "$(args_run -nginx -varnish -varnishP 80 -http 8080)"
check "-http 8080 with -varnish exits 1" $'\n'"rc=1" "$(args_run -nginx -varnish -http 8080)"
check "-redisP on the MariaDB port is refused" "ERROR port 3306 is set for both mariadb_port and redis_port; each service needs its own port." "$(args_run -nginx -mariadb -redis -redisP 3306)"
check "-postgreU without -postgre is refused" "ERROR -postgreU, -postgrePw and -postgreP set up PostgreSQL; add -postgre, or leave them out. Nothing was changed."$'\n'"rc=1" "$(args_run -nginx -postgreU pgadmin)"
check "-postgreP without -postgre is refused" "ERROR -postgreU, -postgrePw and -postgreP set up PostgreSQL; add -postgre, or leave them out. Nothing was changed."$'\n'"rc=1" "$(args_run -nginx -postgreP 5433)"
check "-postgrePw without -postgreU is refused" "ERROR -postgrePw names the file holding the admin role's password; name the role with -postgreU. Nothing was changed."$'\n'"rc=1" "$(args_run -nginx -postgre -postgrePw /root/postgresql-admin.pw)"
check "-postgrePw with a password, not a file path, is refused" "ERROR option '-postgrePw' takes the path of a file holding the password" "$(args_run -nginx -postgre -postgreU pgadmin -postgrePw 'secretvalue1')"
check "-postgreP below 1024 is refused" "ERROR option '-postgreP': PostgreSQL runs as its own account and cannot listen on a port below 1024; choose a port from 1024 to 65535 (default 5432). Nothing was changed."$'\n'"rc=1" "$(args_run -nginx -postgre -postgreP 543)"
check "-postgreU postgres is refused" "ERROR option '-postgreU': the admin role cannot be 'postgres'" "$(args_run -nginx -postgre -postgreU postgres)"
check "-postgreU with the pg_ prefix is refused" "ERROR option '-postgreU': the admin role cannot be 'pg_admin'" "$(args_run -nginx -postgre -postgreU pg_admin)"
check "-wp with -postgre alone is refused" "ERROR WordPress needs MariaDB or MySQL, and does not use PostgreSQL; add -mariadb or -mysql (PostgreSQL can stay beside it). Nothing was changed."$'\n'"rc=1" "$(args_run -nginx -postgre -wp)"
check "-postgreP on the MariaDB port is refused" "ERROR port 3306 is set for both mariadb_port and postgresql_port; each service needs its own port." "$(args_run -nginx -mariadb -postgre -postgreP 3306)"
check "-redisP on PostgreSQL's default port is refused" "ERROR port 5432 is set for both postgresql_port and redis_port; each service needs its own port." "$(args_run -nginx -postgre -redis -redisP 5432)"
check "-e with two dots in a row is refused" "ERROR option '-e': 'a..b@example.com' is not a valid email address."$'\n'"rc=1" "$(args_run -nginx -sendmail -e 'a..b@example.com')"
# options come from the command line only: values the caller's environment exports are not taken as options
env_run() {
	(
		vstacklet::shell::text::error() { printf 'ERROR %s\n' "$*"; }
		vstacklet::update::check() { printf 'UPDATE RAN\n'; exit 0; }
		# shellcheck source=/dev/null
		source "${here}/setup/lib/args.sh"
		set +u
		# shellcheck disable=SC2034
		DEFAULT_PHP="8.4" SUPPORTED_PHP=("8.3" "8.4" "8.5")
		vstacklet::args::process "$@"
		printf 'nginx=[%s] mariadb=[%s] mysql=[%s] wordpress=[%s] php=[%s] http_port=[%s] https_port=[%s] ssh_port=[%s] web_root=[%s] setup_reboot=[%s] phpmyadmin=[%s] tls_staging=[%s]\n' "${nginx-}" "${mariadb-}" "${mysql-}" "${wordpress-}" "${php-}" "${http_port-}" "${https_port-}" "${ssh_port-}" "${web_root-}" "${setup_reboot-}" "${phpmyadmin-}" "${tls_staging-}"
	) 2>&1
}
check "exported options are not taken as options" "nginx=[1] mariadb=[] mysql=[] wordpress=[] php=[8.4] http_port=[] https_port=[] ssh_port=[] web_root=[] setup_reboot=[] phpmyadmin=[] tls_staging=[]" "$(nginx=x mariadb=1 mysql=1 wordpress=1 php=7.4 http_port=81 https_port=444 ssh_port=2222 web_root=/srv/x setup_reboot=1 phpmyadmin=1 tls_staging=1 env_run -nginx)"
# the entry script clears the installer's own state flags (the failure messages and the interrupt trap read them) before its first step
flags="$(sed -n 's/^unset -v \(rollback .*\)$/\1/p' "${here}/setup/vstacklet-server-stack.sh")"
for f in rollback rollback_started vstacklet_changes_started vstacklet_failed_step verbosity pg_pid; do
	check "the entry script clears ${f} before its first step" " ${f} " " ${flags} "
done
check "the flags are cleared before the interrupt trap is set and the first step runs" "yes" "$(awk '/^unset -v rollback /{u=NR} /^trap /{if (!t) t=NR} /^vstacklet::environment::functions /{f=NR} END {print (u && t && f && u < t && u < f) ? "yes" : "no"}' "${here}/setup/vstacklet-server-stack.sh")"
# the installer's gate names a vStacklet 3.x server (its install record or log folder, no /etc/vstacklet, no 4.0 install record) instead of saying "rebuild the server"
is_v3() {
	# shellcheck source=/dev/null
	(source "${tmp}/gate.sh" && vstacklet::gate::is_v3 "$1") && echo yes || echo no
}
rm -rf "${tmp}/etcv" "${tmp}/vstacklet/baseline"
check "a 3.x install record with no /etc/vstacklet reads as 3.x" "yes" "$(is_v3 "${tmp}/opt/config/system/.install_complete")"
check "a 3.x log folder with no /etc/vstacklet reads as 3.x" "yes" "$(is_v3 "${tmp}/logv")"
check "a 4.0 marker never reads as 3.x" "no" "$(is_v3 "${tmp}/etcv/installed")"
mkdir -p "${tmp}/etcv"
check "with /etc/vstacklet present, the install record is not read as 3.x" "no" "$(is_v3 "${tmp}/opt/config/system/.install_complete")"
rm -rf "${tmp}/etcv" && record bookworm
check "with a 4.0 install record present, the install record is not read as 3.x" "no" "$(is_v3 "${tmp}/opt/config/system/.install_complete")"
rm -rf "${tmp}/vstacklet/baseline"
check "the install gate refuses a 3.x server with the 3.x line, before the rebuild line" "yes" "$(awk '/vstacklet::gate::is_v3 "\$\{f\}" && vstacklet::gate::refuse "this server has a vStacklet 3.x install/{a=NR} /no install record to roll back/{b=NR} END{print (a && b && a<b) ? "yes" : "no"}' "${tmp}/gate.sh")"
printf 'test-rollback-first: %s/%s passed\n' "${pass}" "$((pass + fail))"
((fail == 0))
