# args.sh - v4.2.0


---

Reads and checks the command-line options before anything on the server changes. Sourced by setup/vstacklet-server-stack.sh through its loader; defines functions only, nothing runs at load time.

---



### vstacklet::args::info()

Prints the help or the version and exits when -h or -V is given. Runs before the gate, since printing changes nothing on the server.

### vstacklet::args::process()

Process the options and values passed to the script. [see function](https://github.com/JMSDOnline/vstacklet/blob/main/setup/lib/args.sh)

![@dev-note: This function is required](https://img.shields.io/badge/%40dev--note-This%20function%20is%20required-blue)

#### options:
| Short | Long                       | Description
| ----- | -------------------------- | ------------------------------------------
| -h    | --help                     | show help
| -V    | --version                  | show version
| -e    | --email                    | with -d or -tls: the Let's Encrypt account's contact address (optional); with -sendmail: where mail for root goes (needed)
| -ftp  | --ftp                      | an FTPS server (FTP with TLS required), one login kept to the web root; needs -nginx and -ftpU
| -ftpP | --ftp_port                 | the FTPS port (default 21)
| -ftpU | --ftp_user                 | the FTPS login's name (not a server account)
| -ftpPw | --ftp_password            | a file holding the login's password (owned by root, mode 600 or 400)
| -ssh  | --ssh_port                 | port to use for the SSH server
| -http | --http_port                | port to use for the HTTP server
| -https| --https_port               | port to use for the HTTPS server
| -ioncube | --ioncube               | the ionCube Loader for the chosen PHP (FPM and CLI), from ionCube's download checked against a pinned SHA-256
| -hn   | --hostname                 | hostname to use for the server
| -d    | --domain                   | the site's name, and a Let's Encrypt certificate for it
| -php  | --php                      | PHP version to install (8.3, 8.4, 8.5; default 8.4)
| -hhvm | --hhvm                     | refused: HHVM is no longer supported
| -nginx| --nginx                    | install Nginx
| -varnish | --varnish               | Varnish 9.1 LTS between nginx and the site, on this server only (127.0.0.1); needs -nginx
| -varnishP | --varnish_port         | Varnish's port on the loopback address (1024 to 65535; default 6081)
| -mariadb | --mariadb               | install MariaDB
| -mariadbP | --mariadb_port         | port to use for the MariaDB server
| -mariadbU | --mariadb_user         | user to use for the MariaDB server<br>Avoid using 'root' as the username
| -mariadbPw | --mariadb_password    | a file holding that account's password (owned by root, mode 600 or 400)
| -mysql | --mysql                   | install MySQL 8.4 LTS from MySQL's own signed repository
| -mysqlP | --mysql_port             | port to use for the MySQL server
| -mysqlU | --mysql_user             | the MySQL admin account to create<br>Avoid using 'root' as the username
| -mysqlPw | --mysql_password        | a file holding that account's password (owned by root, mode 600 or 400)
| -postgre | --postgresql             | PostgreSQL 18 from PostgreSQL's own repository, on this server only (127.0.0.1 and ::1; port 5432); postgres through the socket only
| -postgreP | --postgresql_port       | PostgreSQL's port on the loopback address (1024 to 65535; default 5432)
| -postgreU | --postgresql_user       | a PostgreSQL admin role (superuser) to create, signing in with a password, over 127.0.0.1 or the socket
| -postgrePw | --postgresql_password  | a file holding that role's password (owned by root, mode 600 or 400)
| -pma | --phpmyadmin                | phpMyAdmin on this server only (127.0.0.1:8306, through an SSH tunnel); needs -nginx and -mariadb or -mysql
| -csf | --csf                       | refused: CSF is no longer supported
| -csfCf | --csf_cloudflare          | refused: CSF is no longer supported
| -redis | --redis                   | Redis on this server only (127.0.0.1, and ::1 where the server has IPv6; port 6379), with a password, and PHP's redis extension
| -redisP | --redis_port             | Redis's port on the loopback address (1024 to 65535; default 6379)
| -redisPw | --redis_password        | a file holding Redis's password (owned by root, mode 600 or 400); left out, one is generated
| -sendmail | --sendmail              | sendmail on this server only (127.0.0.1, ports 25 and 587); needs -e and a fully qualified hostname
| -sendmailP | --sendmail_port        | sendmail's submission port on 127.0.0.1 (default 587)
| --dns | --dns_provider             | cloudflare: validate through Cloudflare's DNS (API token read without echo)
| --dns-proxied |                    | with --dns cloudflare: records vStacklet creates are proxied
| --tls-staging |                    | a test certificate from Let's Encrypt's staging CA
| -tls  | --tls                      | on a finished install: a certificate for the installed site
| --tls-token |                      | on a finished install: replace the Cloudflare token acme.sh renews with
| --tls-update |                     | on a finished install: install the acme.sh release this vStacklet pins
| -wr | --web_root				   | web root to use for the server
| -wp | --wordpress				   | install WordPress
| -r | --reboot					   | reboot the server after installation
| --rollback						   | undo an install: restore the state recorded before its first change
| --check_update					   | check the installed branch for a newer 4.x release

#### examples:

```
 vstacklet --help
 vstacklet -hn "server.example.com" -nginx -php "8.4" -mariadb -mariadbU "db_user" -wr "/var/www/html/vsapp" -wp
```

---

### vstacklet::args::need_value()

Strict option values. Exits unless the option has a value that is present, not empty and not another option.

#### parameters:

-  $1 - the option, $2 - the number of words left including the option, $3 - the value

### vstacklet::args::port()

Exits unless the value is a port number from 1 to 65535, checked as text before it is used as a number.

### vstacklet::args::fqdn()

Exits unless the value is a fully qualified domain name: letters, digits and inner hyphens per label, a letter-only top level, 253 characters at most.

### vstacklet::args::email()

Exits unless the value is a plain address (local part of letters, digits and _ % + -, with single dots between them, 64 at most, then a domain name).

### vstacklet::args::dbuser()

Exits unless the value is a database user name (a lowercase letter or underscore, then up to 31 lowercase letters, digits or underscores) other than root.

### vstacklet::args::password_file()

For an option that takes its password from a file, so the password never goes on the command line (every user on the server can read a command's arguments): exits unless the value is the absolute path of a regular file, not a symbolic link, owned by root and readable by root only (mode 600 or 400), in folders that are real folders owned by root and writable by root only (so no other account can swap the file between the checks and the read), whose first line is a password of 8 to 128 characters from letters, digits and ! # % * + , . : ; = ? @ ^ _ ~ - (quotes, backslashes, dollar signs, spaces and other shell or SQL characters are refused). Stores the password in the variable named by $3 (mariadb_password, mysql_password, ftp_password, redis_password or postgresql_password); the file itself is left as it is.

### vstacklet::args::pguser()

Exits unless the value is a PostgreSQL role name for -postgreU: a database user name as for -mariadbU, other than postgres (the server's own superuser, which signs in through the socket only) and not starting with pg_ (PostgreSQL keeps those names for itself).

### vstacklet::args::ftpuser()

Exits unless the value is an FTPS login name (a lowercase letter or underscore, then up to 31 lowercase letters, digits, underscores or hyphens) other than root, ftp and anonymous, which FTP servers treat as special.

### vstacklet::args::webroot()

Exits unless the value is a folder under /var/www/ or /srv/ whose every part starts with a letter or digit and holds only letters, digits and . _ - (no .., no hidden parts, no system folders).


