# phpmyadmin.sh - v4.2.0


---

phpMyAdmin from its checked release, on the server itself only (-pma). Sourced by setup/vstacklet-server-stack.sh through its loader; defines functions only, nothing runs at load time.

---



### vstacklet::phpmyadmin::pins()

The phpMyAdmin release vStacklet installs and where it goes. The release is pinned: its version, the SHA-256 phpMyAdmin publishes for its all-languages tar.gz, and the fingerprint of the key that signs it. vStacklet does not update phpMyAdmin after the install; a later vStacklet release pins a newer one for new installs.

### vstacklet::phpmyadmin::fetch()

Called by the gate, before any change: downloads the pinned phpMyAdmin release, its signature and phpMyAdmin's keyring into a folder inside the gate's private folder (removed on exit), and refuses the install unless the archive matches the pinned SHA-256 and carries a good signature by the pinned key (an expired key still counts, as old releases stay signed; a revoked one does not). The install unpacks it later from there.

### vstacklet::phpmyadmin::fail()

Stops the install with the reason.

#### arguments:

-  $1 - the reason

### vstacklet::phpmyadmin::install()

Installs phpMyAdmin from its upstream release, reachable from this server only, for a database administrator to reach through an SSH tunnel.

notes:
- needs -nginx and a database server (-mariadb or -mysql); refused before any change without them, or when port 8306, /opt/phpmyadmin, /var/lib/phpmyadmin, phpMyAdmin's PHP pool file or a phpmyadmin user or group is already on the server
- the release: phpMyAdmin 5.2.3 (all languages) from files.phpmyadmin.net, never the distro package (it depends on unversioned php packages that would pull in another PHP); before any change, the download must match the SHA-256 vStacklet pins and carry a good signature by the key vStacklet pins (release manager Isaac Bennetch, 3D06 A59E CE73 0EB7 1B51 1C17 CE75 2F17 8259 BD92), checked with phpMyAdmin's own keyring; otherwise the install is refused
- vStacklet does not update phpMyAdmin after the install; phpMyAdmin's own version check offers only releases phpMyAdmin lists for the server's PHP (5.2.3 is listed for PHP below 8.4, so on 8.4 and 8.5 the check stays quiet; vStacklet's lab tests run it on 8.3, 8.4 and 8.5); the README points to phpMyAdmin's news and security pages
- the code goes to /opt/phpmyadmin, outside every web root, owned by root and read-only to PHP; the setup and examples folders are left out
- PHP runs it in its own PHP-FPM pool as its own system user (phpmyadmin), with its sessions, temp files and PHP error log in /var/lib/phpmyadmin (mode 700), errors never shown in the page, old sessions cleared, and PHP kept to those two folders
- Nginx serves it on 127.0.0.1:8306 only, for the names localhost and 127.0.0.1 only, so it answers on the server itself and never on a public address; the firewall stays as it is. From your computer: `ssh -L 8306:127.0.0.1:8306 you@your-server` (add `-p` with your SSH port), then open http://localhost:8306/
- cookie login, with no database user or password stored in its configuration (/opt/phpmyadmin/config.inc.php, root and the pool only); a random 32-byte cookie secret; root signs in to the database by socket only, so it cannot sign in through phpMyAdmin: sign in with the admin account from -mariadbU or -mysqlU (its password is in /root/.my.cnf), the WordPress site's database user, or an account you create at the mariadb or mysql prompt
- vstacklet --rollback removes /opt/phpmyadmin, /var/lib/phpmyadmin, the pool, the Nginx server block and the phpmyadmin user and group

#### options:

-  $1 - `-pma | --phpmyadmin` (optional) (takes no arguments)

#### examples:

```
 vstacklet -nginx -mariadb -mariadbU dbadmin -pma
 vstacklet -nginx -mysql -mysqlU dbadmin -pma -wp
```

---


