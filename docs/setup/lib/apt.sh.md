# apt.sh - v4.2.0


---

Package sources and the vendor keys vStacklet pins by fingerprint (with their expiry checks), the package plan and its install, and vstacklet --refresh-keys. Sourced by setup/vstacklet-server-stack.sh through its loader; defines functions only, nothing runs at load time.

---



### vstacklet::apt::pins()

The vendor repositories vStacklet may add, and the primary-key fingerprints it trusts for each.

notes:
- a key file holding any other primary key is refused; a pinned key that is expired or revoked, or whose signing subkeys have all expired or been revoked, is left out of the keyring with a notice, and the repository is refused when no pinned key is left
- a vendor that moves to a new primary key needs an updated vStacklet, because the pins live here

---

### vstacklet::php::origin()

Where the chosen PHP comes from on this release: the release's own archive when it ships that version, otherwise packages.sury.org. Prints "os" or "sury".

### vstacklet::dependencies::array()

The one list of packages the install adds through apt, for the options chosen: the installer's own tools, PHP and its extensions, nginx, and MariaDB or MySQL. The gate checks this list and the install installs exactly it, in one apt call.

notes:
- PHP extensions are split into required (a missing one stops the install) and optional (a missing one is skipped with a message)
- no 3.x build tools, no NFS client, no PPA tooling; the FTP server (vsftpd, with pam_pwdfile for its one login) only with -ftp; sendmail (with libsasl2-modules, for a relay that asks for a login) only with -sendmail; Varnish 9.1 (with the compiler it builds its rules with) only with -varnish; Redis (redis-server, from the release's archive) and PHP's redis extension only with -redis; PostgreSQL 18 (server and client, from apt.postgresql.org) and PHP's pgsql extension only with -postgre

---

### vstacklet::apt::repos()

The vendor repositories this install adds, from the options and the release.

### vstacklet::apt::sources_text()

The deb822 source file for a vendor repository. The gate's private copy and the file written to the server come from here; only the Signed-By path differs.

#### arguments:

-  $1 - repository name; $2 - keyring path for Signed-By

### vstacklet::apt::prefs_text()

The apt preferences file for a vendor repository.

### vstacklet::apt::conflicts()

Reads the server's own package sources (never writes them) and refuses, before any change, a CD-ROM source or an existing entry for a repository vStacklet would add or that would pull the stack away from the release's archive.

### vstacklet::apt::key()

Fetches a vendor key once into the gate's private folder, checks every primary key in it against the pins, and exports only the valid pinned keys as a binary keyring. Refuses an unpinned primary key, and a repository left with no valid pinned key; warns 90 days before a pinned key expires.

#### arguments:

-  $1 - repository name

### vstacklet::apt::private::setup()

A private apt state for the gate: copies of the server's sources, preferences and package lists, plus the candidate vendor sources, keys and pins, so the check reads exactly what the install would use and writes nothing outside its own temporary folder.

### vstacklet::apt::plan()

Simulates the install of the whole list in the given state ("priv" or "real") and prints one line per package it would install: name, version, origin (o= of the source apt would use) and "new" or "replace".

### vstacklet::apt::plan::check()

The rules every plan must meet: nothing removed but an inactive ufw (the gate refuses an active one; iptables-persistent removes it); exactly the chosen PHP version, never another; PHP from the origin the matrix picks; nginx from nginx.org; the MySQL server and client from repo.mysql.com; PostgreSQL 18, its common tools and libpq5 from apt.postgresql.org; no installed package replaced from a vendor unless the release's library list allows it.

### vstacklet::apt::gate()

The package check, before any change (called from vstacklet::gate::install): the server's sources, the vendor keys, one update in the private state, the release's suites, the PHP extensions on offer, and a simulated install of the whole list.

### vstacklet::packages::install()

After the record: writes the checked keys (the same bytes the gate checked), the vendor sources and pins, updates the real package lists, simulates once more on the real state and refuses a plan whose names or origins differ from the gate's, then installs the whole list in one apt call.

---

### vstacklet::apt::refresh_keys()

`vstacklet --refresh-keys`: re-fetches each vendor key vStacklet wrote (/etc/apt/keyrings/vstacklet-*.gpg), checks it against the pins, and replaces it (a temporary file renamed into place) only when it passes; then updates the package lists. A vendor that changed its primary key needs an updated vStacklet, because the pins live in the code.


