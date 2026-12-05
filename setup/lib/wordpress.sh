#!/usr/bin/env bash
##################################################################################
# <START METADATA>
# @file_name: wordpress.sh
# @version: 4.2.0
# @description: WordPress, checked against wordpress.org's checksum, with its own database and user (-wp).
#
# @project_name: vstacklet
#
# @path: setup/lib/wordpress.sh
#
# @brief: WordPress, checked against wordpress.org's checksum, with its own database and user (-wp). Sourced by setup/vstacklet-server-stack.sh through its loader; defines functions only, nothing runs at load time.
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
# @name: vstacklet::wordpress::install (36)
# @description: Install WordPress. This will also configure WordPress to use
# the database that was created during the installation process. [see function](https://github.com/JMSDOnline/vstacklet/blob/main/setup/lib/wordpress.sh)
#
# notes:
# - this function is only called under the following conditions:
#   - the option `-wp` is used directly
# - this function will install wordpress and configure the database.
# - wordpress is an active build option and asks the owner for the site's details while it runs.
# these arguments are:
#   - wordpress database name
#   - wordpress database user (a new account: an existing one, such as the -mariadbU or -mysqlU admin, is refused)
#   - wordpress database password
# - this function requires the following options to be used:
#   - database: `-mariadb | --mariadb` or `-mysql | --mysql`
#   - webserver: `-nginx | --nginx` (with `-varnish | --varnish` in front of the site, if wanted)
#   - php: `-php | --php`
# - this function will optionally use the following options:
#   - web root: `-wr | --web_root` (default: /var/www/html/vsapp)
#
# @option: $1 - `-wp | --wordpress` (optional)
# @noargs
# @example: vstacklet -wp -mariadb -nginx -php "8.4" -wr "/var/www/html/vsapp"
# @example: vstacklet -wp -mysql -nginx -php "8.4" -wr "/var/www/html/vsapp"
# @example: vstacklet -wp -mariadb -nginx -php "8.4" -varnish
# @null
# @return_code: 96 - failed to download WordPress.
# @return_code: 97 - failed to extract WordPress.
# @return_code: 98 - failed to move WordPress to the web root.
# @return_code: 99 - failed to create WordPress upload directory.
# @return_code: 100 - failed to create WordPress configuration file.
# @return_code: 101 - failed to modify WordPress configuration file.
# @return_code: 102 - failed to create WordPress database.
# @return_code: 103 - failed to create WordPress database user.
# @return_code: 104 - failed to grant WordPress database user privileges.
# @return_code: 105 - failed to flush WordPress database privileges.
# @return_code: 106 - failed to remove WordPress installation files.
# @return_code: 107 - failed to install WordPress.
# @return_code: 108 - failed to install WordPress plugins [varnish-http-purge] or to point it at Varnish's purge listener.
# @break
##################################################################################
vstacklet::wordpress::install() {
	# @script-note: check if WordPress has been selected
	if [[ -n ${wordpress} ]]; then
		declare wp_db_name wp_db_user wp_db_password wp_sum
		vstacklet::shell::misc::nl
		vstacklet::shell::text::white "please enter the following information for WordPress:"
		# @script-note: get WordPress database name
		vstacklet::wp::db() {
			vstacklet::shell::text::white::sl "WordPress database name: "
			vstacklet::shell::icon::arrow::white
			while read -r wp_db_name; do
				[[ ! ${wp_db_name} =~ ^[A-Za-z0-9_]{1,64}$ ]] && vstacklet::shell::text::error "use letters, digits and underscores only (64 at most)." && vstacklet::shell::text::white::sl "WordPress database name: " && vstacklet::shell::icon::arrow::white && continue
				break
			done
		}
		# @script-note: get WordPress database user
		vstacklet::wp::user() {
			vstacklet::shell::text::white::sl "WordPress database user: "
			vstacklet::shell::icon::arrow::white
			while read -r wp_db_user; do
				[[ ! ${wp_db_user} =~ ^[a-z_][a-z0-9_]{0,31}$ || ${wp_db_user} == "root" ]] && vstacklet::shell::text::error "use lowercase letters, digits and underscores (32 at most), not root." && vstacklet::shell::text::white::sl "WordPress database user: " && vstacklet::shell::icon::arrow::white && continue
				# @script-note: WordPress gets its own database user, limited to its own database: an existing account (the -mariadbU or -mysqlU admin among them) is refused, so no other account's password goes into wp-config.php or the summary
				db_user_present="$(vstacklet::db::sql "SELECT EXISTS(SELECT 1 FROM mysql.user WHERE user = '${wp_db_user}');" --batch --skip-column-names)"
				[[ ${db_user_present} == "1" ]] && vstacklet::shell::text::error "a database account named ${wp_db_user} already exists; WordPress gets its own, so choose another name." && vstacklet::shell::text::white::sl "WordPress database user: " && vstacklet::shell::icon::arrow::white && continue
				# @script-note: check if WordPress database user is empty
				[[ -z ${wp_db_user} ]] && vstacklet::shell::text::error "WordPress database user cannot be empty." && vstacklet::shell::text::white::sl "WordPress database user: " && vstacklet::shell::icon::arrow::white && continue
				break
			done
		}
		# @script-note: get WordPress database password
		vstacklet::wp::password() {
			vstacklet::shell::text::white::sl "WordPress database password: "
			vstacklet::shell::icon::arrow::white
			while read -r wp_db_password; do
				[[ ! ${wp_db_password} =~ ^[A-Za-z0-9!#%*+,.:\;=?@^_~-]{8,128}$ ]] && vstacklet::shell::text::error "use 8 to 128 letters, digits or !#%*+,.:;=?@^_~- (no quotes, spaces or slashes)." && vstacklet::shell::text::white::sl "WordPress database password: " && vstacklet::shell::icon::arrow::white && continue
				break
			done
		}
		# @script-note: get WordPress Site URL
		vstacklet::wp::site_url() {
			if [[ -n ${domain} ]]; then
				wp_site_url="https://${domain}"
			else
				wp_site_url="https://${server_ip}"
			fi
		}
		# @script-note: get WordPress Site Title
		vstacklet::wp::site_title() {
			vstacklet::shell::text::white::sl "WordPress Site Title: "
			vstacklet::shell::icon::arrow::white
			while read -r wp_site_title; do
				[[ -z ${wp_site_title} ]] && vstacklet::shell::text::error "WordPress Site Title cannot be empty." && vstacklet::shell::text::white::sl "WordPress Site Title: " && vstacklet::shell::icon::arrow::white && continue
				break
			done
		}
		# @script-note: get WordPress Admin Username
		vstacklet::wp::admin_user() {
			vstacklet::shell::text::white::sl "WordPress Admin Username: "
			vstacklet::shell::icon::arrow::white
			while read -r wp_admin_user; do
				[[ -z ${wp_admin_user} ]] && vstacklet::shell::text::error "WordPress Admin Username cannot be empty." && vstacklet::shell::text::white::sl "WordPress Admin Username: " && vstacklet::shell::icon::arrow::white && continue
				break
			done
		}
		# @script-note: get WordPress Admin Password
		vstacklet::wp::admin_password() {
			vstacklet::shell::text::white::sl "WordPress Admin Password: "
			vstacklet::shell::icon::arrow::white
			while read -r wp_admin_password; do
				[[ -z ${wp_admin_password} ]] && vstacklet::shell::text::error "WordPress Admin Password cannot be empty." && vstacklet::shell::text::white::sl "WordPress Admin Password: " && vstacklet::shell::icon::arrow::white && continue
				break
			done
		}
		# @script-note: get WordPress Admin Email
		vstacklet::wp::admin_email() {
			vstacklet::shell::text::white::sl "WordPress Admin Email: "
			vstacklet::shell::icon::arrow::white
			while read -r wp_admin_email; do
				[[ -z ${wp_admin_email} ]] && vstacklet::shell::text::error "WordPress Admin Email cannot be empty." && vstacklet::shell::text::white::sl "WordPress Admin Email: " && vstacklet::shell::icon::arrow::white && continue
				break
			done
		}
		# @script-note: call Wordpress information functions
		vstacklet::wp::db
		vstacklet::wp::user
		vstacklet::wp::password
		vstacklet::wp::site_url
		vstacklet::wp::site_title
		vstacklet::wp::admin_user
		vstacklet::wp::admin_password
		vstacklet::wp::admin_email
		# @script-note: only y or yes goes on; n or no asks for the details again; anything else asks the question again; no answer at all (no terminal) stops, so WordPress is never skipped silently
		vstacklet::wp::confirm() {
			vstacklet::shell::misc::nl
			vstacklet::shell::text::white::sl "Are the entered details correct? "
			vstacklet::shell::text::green::sl "[y]"
			vstacklet::shell::text::white::sl "es"
			vstacklet::shell::text::white::sl " or "
			vstacklet::shell::text::red::sl "[n]"
			vstacklet::shell::text::white::sl "o: "
			vstacklet::shell::icon::arrow::white
		}
		while :; do
			vstacklet::wp::confirm
			read -r wp_input || vstacklet::apt::fail "no answer to the WordPress confirmation (no terminal?), so WordPress was not installed"
			case "${wp_input,,}" in
			y | yes) break ;;
			n | no)
				vstacklet::wp::db
				vstacklet::wp::user
				vstacklet::wp::password
				vstacklet::wp::site_url
				vstacklet::wp::site_title
				vstacklet::wp::admin_user
				vstacklet::wp::admin_password
				vstacklet::wp::admin_email
				;;
			*) vstacklet::shell::text::white "please answer y or n." ;;
			esac
		done
		vstacklet::shell::misc::nl
		declare wp_input_continue="true"
		if [[ ${wp_input_continue} == "true" ]]; then
			vstacklet::shell::text::white "installing and configuring WordPress ... "
			# @script-note: download WordPress
			vstacklet::log curl -fsSL --proto '=https' -o /tmp/wordpress.tar.gz https://wordpress.org/latest.tar.gz || vstacklet::error::display 96
			wp_sum="$(curl -fsSL --proto '=https' https://wordpress.org/latest.tar.gz.sha1)" || vstacklet::error::display 96
			[[ ${wp_sum} =~ ^[0-9a-f]{40}$ && $(sha1sum /tmp/wordpress.tar.gz | cut -d' ' -f1) == "${wp_sum}" ]] || { declare -g vstacklet_failed_step="the WordPress download does not match wordpress.org's published checksum"; vstacklet::error::display log; }
			# @script-note: extract WordPress
			vstacklet::log tar -xzf /tmp/wordpress.tar.gz -C /tmp || vstacklet::error::display 97
			# @script-note: move WordPress to the web root
			mv /tmp/wordpress/* "${web_root:-/var/www/html/vsapp}/public" || vstacklet::error::display 98
			# @script-note: create the uploads directory
			mkdir -p "${web_root:-/var/www/html/vsapp}/public/wp-content/uploads" || vstacklet::error::display 99
			# @script-note: download the WordPress CLI
			# @script-note: wp-cli 2.12.0, checked against the SHA-512 published with the release (read 2026-11-24)
			vstacklet::log curl -fsSL --proto '=https' -o /usr/local/bin/wp.new https://github.com/wp-cli/wp-cli/releases/download/v2.12.0/wp-cli-2.12.0.phar
			[[ $(sha512sum /usr/local/bin/wp.new | cut -d' ' -f1) == "be928f6b8ca1e8dfb9d2f4b75a13aa4aee0896f8a9a0a1c45cd5d2c98605e6172e6d014dda2e27f88c98befc16c040cbb2bd1bfa121510ea5cdf5f6a30fe8832" ]] || { rm -f /usr/local/bin/wp.new; declare -g vstacklet_failed_step="the wp-cli download does not match its published SHA-512"; vstacklet::error::display log; }
			vstacklet::log mv -f /usr/local/bin/wp.new /usr/local/bin/wp
			# @script-note: set the correct permissions
			vstacklet::log chmod +x /usr/local/bin/wp
			vstacklet::shell::text::yellow::sl "configuring WordPress ... " &
			vs::stat::progress::start # @script-note: start progress status
			# @script-note: create the wp-config.php file
			vstacklet::log cp -f "${web_root:-/var/www/html/vsapp}/public/wp-config-sample.php" "${web_root:-/var/www/html/vsapp}/public/wp-config.php" || vstacklet::error::display 100
			# @script-note: wp-config.php holds the database password: readable by its owner (the PHP-FPM user, www-data) only, from before the password goes in
			vstacklet::log chmod 600 "${web_root:-/var/www/html/vsapp}/public/wp-config.php" || vstacklet::error::display 100
			# @script-note: fill in the database details in the shell itself, so the password is never in a command's arguments (every user on the server can read those); the replacements are quoted, so no character in them is read as a pattern
			declare wp_cfg_text
			wp_cfg_text="$(<"${web_root:-/var/www/html/vsapp}/public/wp-config.php")" || vstacklet::error::display 101
			wp_cfg_text="${wp_cfg_text//database_name_here/"${wp_db_name}"}"
			wp_cfg_text="${wp_cfg_text//username_here/"${wp_db_user}"}"
			wp_cfg_text="${wp_cfg_text//password_here/"${wp_db_password}"}"
			printf '%s\n' "${wp_cfg_text}" >"${web_root:-/var/www/html/vsapp}/public/wp-config.php" || vstacklet::error::display 101
			unset wp_cfg_text
			# @script-note: remove old salt keys
			sed -i -e "/define( 'AUTH_KEY',/d" -e "/define( 'SECURE_AUTH_KEY',/d" -e "/define( 'LOGGED_IN_KEY',/d" -e "/define( 'NONCE_KEY',/d" -e "/define( 'AUTH_SALT',/d" -e "/define( 'SECURE_AUTH_SALT',/d" -e "/define( 'LOGGED_IN_SALT',/d" -e "/define( 'NONCE_SALT',/d" "${web_root:-/var/www/html/vsapp}/public/wp-config.php"
			# @script-note: import updated salt keys
			wp_salts=$(curl -fsSL --proto '=https' https://api.wordpress.org/secret-key/1.1/salt/)
			[[ $(grep -c "define(" <<<"${wp_salts}") -eq 8 ]] || { declare -g vstacklet_failed_step="could not fetch fresh WordPress salts"; vstacklet::error::display log; }
			sed -i "/#@-/r /dev/stdin" "${web_root:-/var/www/html/vsapp}/public/wp-config.php" <<<"${wp_salts}"
			# @script-note: add security constants to wp-config.php (disable the file editor)
			sed -i "/Add any custom values between this line and the \"stop editing\" line./a \\\n/**\n * The plugins and themes file editor is a very convenient tool because it\n * enables you to make quick changes without the need to use FTP.\n *\n * Unfortunately, it's also a security issue because it not only shows the\n * PHP source code, it also enables attackers to inject malicious code into\n * your site if they manage to gain access to admin.\n * To prevent this, you can disable the file editor.\n *\n * @link https://developer.wordpress.org/advanced-administration/wordpress/wp-config/#disable-the-plugin-and-theme-file-editor\n */\n\ndefine('DISALLOW_FILE_EDIT', true);\n" "${web_root:-/var/www/html/vsapp}/public/wp-config.php"
			# @script-note: create the database
			vstacklet::db::sql "CREATE DATABASE \`${wp_db_name}\` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;" >>"${vslog}" 2>&1 || vstacklet::error::display 102
			# @script-note: create the database user (the prompt refused an existing one)
			vstacklet::db::sql "CREATE USER '${wp_db_user}'@'localhost' IDENTIFIED BY '${wp_db_password}';" >>"${vslog}" 2>&1 || vstacklet::error::display 103
			# @script-note: grant privileges to the database user
			vstacklet::db::sql "GRANT ALL PRIVILEGES ON \`${wp_db_name}\`.* TO '${wp_db_user}'@'localhost';" >>"${vslog}" 2>&1 || vstacklet::error::display 104
			# @script-note: flush privileges
			vstacklet::db::sql "FLUSH PRIVILEGES;" >>"${vslog}" 2>&1 || vstacklet::error::display 105
			# @script-note: remove the WordPress installation files
			vstacklet::log rm -rf /tmp/wordpress /tmp/wordpress.tar.gz || vstacklet::error::display 106
			# @script-note: run wp core install
			# @script-note: the admin password goes to wp-cli on stdin (--prompt), never in its arguments; after a prompt, wp-cli prints the whole command with the values entered (masked only from wp-cli 3.0), so its output is dropped and only its errors go to the log
			printf '%s\n' "${wp_admin_password}" | wp --path="${web_root:-/var/www/html/vsapp}/public" core install --url="${wp_site_url}" --title="${wp_site_title}" --admin_user="${wp_admin_user}" --admin_email="${wp_admin_email}" --prompt=admin_password --allow-root >/dev/null 2>>"${vslog}" || vstacklet::error::display 107
			printf '%s\n' "wp core install: done (its output is not logged, since it repeats the admin password)" >>"${vslog}"
			vs::stat::progress::stop # stop progress status
			if [[ -n ${varnish} ]]; then
				vstacklet::shell::text::yellow::sl "installing Proxy Cache Purge plugin ... " &
				# @script-note: if varnish is installed, install the varnish-http-purge plugin and activate it
				wp --path="${web_root:-/var/www/html/vsapp}/public" plugin install varnish-http-purge --allow-root >>"${vslog}" 2>&1 || vstacklet::error::display 108
				# @script-note: the plugin's files are checked against the checksums wordpress.org publishes for the version installed, as WordPress's own are, before any of its code runs (it is activated only after the check)
				if ! wp --path="${web_root:-/var/www/html/vsapp}/public" plugin verify-checksums varnish-http-purge --allow-root >>"${vslog}" 2>&1; then
					declare -g vstacklet_failed_step="the Proxy Cache Purge plugin's files could not be matched against the checksums wordpress.org publishes for them (a version released in the last hours may not have them yet; the log says which; after vstacklet --rollback, the install may pass later)"
					vstacklet::error::display log
				fi
				wp --path="${web_root:-/var/www/html/vsapp}/public" plugin activate varnish-http-purge --allow-root >>"${vslog}" 2>&1 || vstacklet::error::display 108
				# @script-note: the plugin sends PURGE to the address in VHP_VARNISH_IP, with the host of WordPress's address as the Host header (seen on the bench); Varnish accepts PURGE only on its purge listener (127.0.0.1:6091), where each purge bans by address whatever the host, so the plugin's purges reach pages cached under the site's name
				wp --path="${web_root:-/var/www/html/vsapp}/public" config set VHP_VARNISH_IP '127.0.0.1:6091' --type=constant --allow-root >>"${vslog}" 2>&1 || vstacklet::error::display 108
				vs::stat::progress::stop # stop progress status
			fi
			# @script-note: wordpress installation complete
			vstacklet::shell::text::green "WordPress installed and configured. see details below:"
			vstacklet::shell::text::white::sl "WordPress Database Name: "
			vstacklet::shell::text::green "${wp_db_name}"
			vstacklet::shell::text::white::sl "WordPress Database User: "
			vstacklet::shell::text::green "${wp_db_user}"
			vstacklet::shell::text::white::sl "WordPress Database Password: "
			vstacklet::shell::text::green "${wp_db_password}"
			vstacklet::shell::text::white::sl "WordPress Admin User: "
			vstacklet::shell::text::green "${wp_admin_user}"
			vstacklet::shell::text::white::sl "WordPress Admin Password: "
			vstacklet::shell::text::green "${wp_admin_password}"
			vstacklet::shell::text::white::sl "WordPress Admin Email: "
			vstacklet::shell::text::green "${wp_admin_email}"
			vstacklet::shell::text::white::sl "Login to your WordPress installation at: "
			vstacklet::shell::text::green "https://${domain:-${server_ip}}/wp-login.php"
			# @script-note: adjust web root permissions
			vstacklet::permissions::adjust
		fi
	fi
}
