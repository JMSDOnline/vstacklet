# wordpress.sh - v4.2.0


---

WordPress, checked against wordpress.org's checksum, with its own database and user (-wp). Sourced by setup/vstacklet-server-stack.sh through its loader; defines functions only, nothing runs at load time.

---



### vstacklet::wordpress::install()

Install WordPress. This will also configure WordPress to use the database that was created during the installation process. [see function](https://github.com/JMSDOnline/vstacklet/blob/main/setup/lib/wordpress.sh)

notes:
- this function is only called under the following conditions:
  - the option `-wp` is used directly
- this function will install wordpress and configure the database.
- wordpress is an active build option and asks the owner for the site's details while it runs. these arguments are:
  - wordpress database name
  - wordpress database user (a new account: an existing one, such as the -mariadbU or -mysqlU admin, is refused)
  - wordpress database password
- this function requires the following options to be used:
  - database: `-mariadb | --mariadb` or `-mysql | --mysql`
  - webserver: `-nginx | --nginx` (with `-varnish | --varnish` in front of the site, if wanted)
  - php: `-php | --php`
- this function will optionally use the following options:
  - web root: `-wr | --web_root` (default: /var/www/html/vsapp)

#### options:

-  $1 - `-wp | --wordpress` (optional)

*function has no arguments*

#### return codes:

- 96 - failed to download WordPress.
- 97 - failed to extract WordPress.
- 98 - failed to move WordPress to the web root.
- 99 - failed to create WordPress upload directory.
- 100 - failed to create WordPress configuration file.
- 101 - failed to modify WordPress configuration file.
- 102 - failed to create WordPress database.
- 103 - failed to create WordPress database user.
- 104 - failed to grant WordPress database user privileges.
- 105 - failed to flush WordPress database privileges.
- 106 - failed to remove WordPress installation files.
- 107 - failed to install WordPress.
- 108 - failed to install WordPress plugins [varnish-http-purge] or to point it at Varnish's purge listener.

#### examples:

```
 vstacklet -wp -mariadb -nginx -php "8.4" -wr "/var/www/html/vsapp"
 vstacklet -wp -mysql -nginx -php "8.4" -wr "/var/www/html/vsapp"
 vstacklet -wp -mariadb -nginx -php "8.4" -varnish
```

---


