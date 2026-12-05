# database.sh - v4.2.0


---

MariaDB from the release's archive (-mariadb), MySQL 8.4 LTS from its signed repository (-mysql) and PostgreSQL 18 from its own repository (-postgre). Sourced by setup/vstacklet-server-stack.sh through its loader; defines functions only, nothing runs at load time.

---



### vstacklet::db::prepare()

With -mariadb or -mysql, after the record and before the package install: writes vStacklet's state file saying whether the mysql account and group were on the server before, since the MariaDB and MySQL packages add them and their removal keeps them, so the rollback removes them only when the install added them.

### vstacklet::mariadb::install()

Configure MariaDB from the release's own archive (10.11 on Debian 12 and Ubuntu 24.04, 11.8 on Debian 13 and Ubuntu 26.04).

notes:
- root signs in through the unix socket (run `mariadb` as root); no root password is set or stored
- the full-access admin account with a stored password is created only when `-mariadbU` names it, with a generated password or the one in the file `-mariadbPw` names, kept in /root/.my.cnf (0600)
- each WordPress site gets its own database user (see `-wp`)

#### options:

-  $1 - `-mariadb | --mariadb` (optional) (takes no arguments)
-  $2 - `-mariadbP | --mariadb_port` (optional) (takes one argument)
-  $3 - `-mariadbU | --mariadb_user` (optional) (takes one argument): create the admin account
-  $4 - `-mariadbPw | --mariadb_password` (optional) (takes one argument): a file holding its password (needs `-mariadbU`); the file must be owned by root and readable by root only (mode 600 or 400)

#### arguments:

-  $2 - `[port]` (optional) (default: 3306)

#### return codes:

- 38 - failed to set the MariaDB server configuration.
- 39 - failed to write /root/.my.cnf.
- 40 - failed to create the MariaDB admin account.
- 41 - failed to grant the MariaDB admin account its privileges.

#### examples:

```
 vstacklet -mariadb
 vstacklet -mariadb -mariadbU admin
 vstacklet --mariadb --mariadb_port 3306 --mariadb_user admin --mariadb_password /root/mariadb-admin.pw
```

---

### vstacklet::db::sql()

Runs SQL on the local MariaDB or MySQL server through its socket, as root (or the admin account in /root/.my.cnf). The SQL goes in on stdin, never in a command's arguments, since every user on the server can read those (/proc/*/cmdline).

#### arguments:

-  $1 - the SQL; any further arguments go to the client (for example --batch --skip-column-names)

### vstacklet::mysql::settings()

Writes MySQL's server settings before its packages are installed, because the server starts during its own install and, by default, listens on every address (3306 and the X Protocol port 33060). Called by vstacklet::packages::install.

#### return codes:

- 46 - failed to write the MySQL server settings.

### vstacklet::mysql::install()

Configure MySQL 8.4 LTS from MySQL's own signed repository (repo.mysql.com, its key pinned by fingerprint), installed by vstacklet::packages::install with its server settings written first.

notes:
- MySQL listens on 127.0.0.1 only, the X Protocol (port 33060) too
- root signs in through the unix socket (run `mysql` as root); MySQL's packages set this when no root password is given, and no root password is set or stored
- the full-access admin account with a stored password is created only when `-mysqlU` names it, with a generated password or the one in the file `-mysqlPw` names, kept in /root/.my.cnf (0600)
- each WordPress site gets its own database user (see `-wp`)
- MySQL and MariaDB cannot be installed together (one socket and port; MySQL's packages conflict with MariaDB's)

#### options:

-  $1 - `-mysql | --mysql` (optional) (takes no arguments)
-  $2 - `-mysqlP | --mysql_port` (optional) (takes one argument)
-  $3 - `-mysqlU | --mysql_user` (optional) (takes one argument): create the admin account
-  $4 - `-mysqlPw | --mysql_password` (optional) (takes one argument): a file holding its password (needs `-mysqlU`); the file must be owned by root and readable by root only (mode 600 or 400)

#### arguments:

-  $2 - `[port]` (optional) (default: 3306)

#### return codes:

- 46 - failed to write the MySQL server settings.
- 47 - failed to write /root/.my.cnf.
- 48 - failed to create the MySQL admin account.
- 49 - failed to grant the MySQL admin account its privileges.

#### examples:

```
 vstacklet -mysql
 vstacklet -mysql -mysqlU admin
 vstacklet --mysql --mysql_port 3306 --mysql_user admin --mysql_password /root/mysql-admin.pw
```

---

### vstacklet::postgre::pins()

What -postgre sets up. PostgreSQL 18 comes from PostgreSQL's own repository (its key pinned in the apt module, the 18 line pinned) and its one cluster (18/main) listens on the loopback address only. Its address and port are in a createcluster.d file written before the package creates and starts the cluster, so the first start already listens on this server only.

### vstacklet::postgre::gate()

Called by the gate, before any change, with -postgre: refuses a server that has or had a PostgreSQL server or postgresql-common, the postgres account, PostgreSQL's folders, vStacklet's PostgreSQL files, /root/.pgpass (with -postgreU) or a listener on the PostgreSQL port. Then shows the notice the owner reads before the install begins.

### vstacklet::postgre::fail()

Stops the install with the reason, after stopping PostgreSQL and keeping it from starting at boot.

#### arguments:

-  $1 - the reason

### vstacklet::postgre::prepare()

With -postgre, after the record and before the package install: writes vStacklet's state file and a createcluster.d file holding the loopback addresses and the port, which the package's pg_createcluster copies into the first cluster's postgresql.conf before it starts it, and initdb's options, so the cluster is UTF-8 whatever locale the install runs in (the one apt call runs with LC_ALL=C, which would make it SQL_ASCII).

### vstacklet::pg::sql()

Runs SQL on the local PostgreSQL as postgres through its socket (peer). The SQL goes in on stdin, never in a command's arguments, since every user on the server can read those (/proc/*/cmdline). Prints rows unaligned, without headers.

#### arguments:

-  $1 - the SQL; $2 - the database (default postgres); $3 - the port (default the -postgre port)

### vstacklet::postgre::install()

With -postgre: checks that the cluster PostgreSQL's package created (18/main) runs with vStacklet's settings, listens on the loopback address only and takes passwords only from the loopback address, that postgres signs in through the socket, and that PHP has the pgsql extension; with -postgreU, creates the admin role and checks its sign-in over 127.0.0.1. Without -postgre nothing is installed and nothing listens.

notes:
- postgres, PostgreSQL's superuser, signs in through the unix socket only (peer: run `runuser -u postgres -- psql`); no password is set for it
- the admin role is created only when `-postgreU` names it, a superuser that signs in with a password over 127.0.0.1 or ::1; its password (generated, or from the file `-postgrePw` names) is kept in /root/.pgpass (root, 600), with its colons escaped as that file needs
- the password reaches PostgreSQL only through psql's standard input, in a session that keeps the statement out of the server's log

#### options:

-  $1 - `-postgre | --postgresql` (optional) (takes no arguments): PostgreSQL 18 on this server only, off by default
-  $2 - `-postgreP | --postgresql_port` (optional) (takes one argument): its port on the loopback address (default 5432)
-  $3 - `-postgreU | --postgresql_user` (optional) (takes one argument): create the admin role
-  $4 - `-postgrePw | --postgresql_password` (optional) (takes one argument): a file holding its password (needs `-postgreU`); the file must be owned by root and readable by root only (mode 600 or 400)

#### examples:

```
 vstacklet -nginx -postgre
 vstacklet -nginx -postgre -postgreU pgadmin -postgrePw /root/postgresql-admin.pw -postgreP 5433
```

---


