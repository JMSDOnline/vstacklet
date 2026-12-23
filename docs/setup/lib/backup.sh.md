# backup.sh - v4.2.0


---

vstacklet --backup, --backup-check, --restore and --backup-schedule: encrypted backups of the databases (MariaDB or MySQL, and PostgreSQL), the chosen folders (/var/www by default) and vStacklet's configuration. Sourced by setup/vstacklet-server-stack.sh through its loader; defines functions only, nothing runs at load time.

---



### vstacklet::backup::first()

The backup commands of a finished vStacklet 4 install: `--backup` takes a backup now, `--backup-check` proves a backup can be restored, `--restore` puts one back, `--backup-schedule` runs `--backup` every day. They run before the release gates, after the root check, so a server whose release has left support can still be backed up, and they take only their own `--backup-` options.

notes:
- a backup is one folder, /backup/vstacklet/<UTC time>, holding the databases (each MariaDB or MySQL database dumped by root through the socket, each PostgreSQL database by postgres through its socket, with no password on any command line), the database accounts that hold grants on them and PostgreSQL's roles, the chosen folders (/var/www by default) and the configuration vStacklet writes, each file encrypted with gpg (AES256) from the key in /root/vstacklet/backup.key, never the database password
- /backup and its folders are mode 700 and every file in them 600; a backup is built in a private folder (mktemp -d) beside the others and renamed into place only when it is whole
- the commands change only with vStacklet itself, through its pinned modules; nothing updates itself
- with `--backup-remote`, each backup is also copied with rclone to a remote set up with `rclone config` (its credentials stay in rclone's own root-only file)

#### options:

-  `--backup` - take a backup now
-  `--backup-check [time]` - check a backup (the newest by default): its checksums, every file decrypted, each database (MariaDB, MySQL or PostgreSQL) loaded into a scratch database and dropped again, each archive listed, the remote copy compared
-  `--restore <time>` - put a backup back, after a plan and a typed yes; a backup of the same databases and folders is taken first
-  `--backup-schedule <HH:MM|off>` - run `--backup` every day at that time (server time), with the options given beside it; `off` removes the schedule
-  `--backup-db <name|none>` - back up this database (repeat for more; a name on both MariaDB or MySQL and PostgreSQL takes both); `none` for no database; by default every database
-  `--backup-dir <folder|none>` - back up this folder (repeat for more); `none` for no folder; by default /var/www
-  `--backup-keep <1-365>` - keep the newest backups, here and at the remote, and remove older ones (the schedule keeps 7 unless told otherwise)
-  `--backup-keep-remote <1-365>` - keep this many of the newest backups at each remote instead, so a server with a small disk keeps fewer here than away from it (`--backup-keep` still counts the ones here)
-  `--backup-remote <remote:path>` - also copy each backup to this rclone remote

#### examples:

```
 vstacklet --backup
 vstacklet --backup-schedule 02:30 --backup-keep 14 --backup-remote offsite:vstacklet
 vstacklet --backup-schedule 02:30 --backup-keep 3 --backup-keep-remote 14 --backup-remote offsite:vstacklet
 vstacklet --backup-check
 vstacklet --restore 20261201T023000Z
```

---

### vstacklet::backup::args()

Reads the backup commands' options strictly: one command, only `--backup-` options beside it, every value checked against a strict pattern before it is used (it may end up in the schedule's unit file).

### vstacklet::backup::key()

The encryption key: /root/vstacklet/backup.key, owned by root, mode 600, made from 48 random bytes the first time a backup is taken; it is never the database password. With "make" a missing key is made; otherwise a missing key stops the command.

### vstacklet::backup::engine()

Sets vsb_engine (mariadb or mysql, the database server vStacklet installed, or empty), its client and its dump tool. Every call signs in as root through the socket (or as the admin account in /root/.my.cnf where -mariadbU or -mysqlU made one), so no password is ever in a command's arguments.

### vstacklet::backup::pgengine()

Sets vsb_pg (postgresql when vStacklet's PostgreSQL is installed, or empty), the port of its one cluster (main), its version and the folder of its own pg_dump and pg_restore. Every call signs in as postgres through the socket (peer), so no password is ever used or shown.

### vstacklet::backup::take()

Takes one backup into a new folder /backup/vstacklet/<UTC time>: each database dumped by root through the socket (one transaction, routines, events and triggers), the accounts that hold grants on them, each folder as a tar archive with owners and modes, and the configuration vStacklet writes, every file compressed and encrypted on the way to disk, so no plain copy is ever written; then SHA256SUMS. Built in the private work folder and renamed into place only when whole. Sets vsb_stamp to the backup's name.

#### arguments:

-  $1 - a note for the manifest (for example "before restoring <time>")

### vstacklet::backup::run()

`vstacklet --backup`: the key (made the first time), the folders, one backup, the copy to the remote when one is given, then the old backups removed when `--backup-keep` is given (here and at the remote; `--backup-keep-remote` gives the remotes a count of their own).

### vstacklet::backup::check()

`vstacklet --backup-check [time]`, the restore check: the backup's files against SHA256SUMS, every file decrypted (gpg's integrity check), each database loaded into a scratch database whose table count must match the backup's, then dropped; the accounts read; each folder archive listed in full and its count matched; the configuration listed; and the copy at the remote compared when the backup has one. Changes nothing but the scratch database, which it drops.

### vstacklet::backup::restore()

`vstacklet --restore <time>` puts a backup back. It runs only on that flag, after checking the backup (SHA256SUMS, the key, every file decrypted whole) and what is installed (the same database server, not older than the one the backup was taken on; for PostgreSQL databases, PostgreSQL of the same or a newer major, and every role each database needs on the server or in the backup, its roles, settings and grants tried on a scratch database first; no folder that is, or holds, a mount point), and stops with nothing changed when they do not match. It shows its plan and goes ahead only on the word yes. Before any change it takes a backup of the same databases and folders as they are now, and loads every dump into a scratch database; then it replaces each database (dropped and loaded, with its own character set and collation), creates the accounts that are missing (existing accounts keep their passwords; the backup's grants on these databases are added to them), creates the PostgreSQL roles that are missing (existing roles keep their passwords) and replaces each PostgreSQL database (dropped, created with its owner, encoding and locales, and loaded with its owners and grants in one transaction), and replaces each folder (unpacked beside it, then swapped in). The configuration is unpacked to /root/vstacklet/restore-<time> for comparing and is never applied; the Nginx files that differ from it are listed. A stop after the first change names the backup of the state before.

### vstacklet::backup::schedule()

`vstacklet --backup-schedule HH:MM` runs `vstacklet --backup` every day at that time through a systemd timer (Persistent, so a run missed while the server was off happens at the next boot), with the `--backup-` options given beside it and `--backup-keep 7` unless another count is given (`--backup-keep-remote` beside it keeps another count at the remotes); its output is in the journal (journalctl -u vstacklet-backup). The options are checked as a run would check them before the timer is written. `vstacklet --backup-schedule off` removes it; vstacklet --rollback removes it too.


