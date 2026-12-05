# php.sh - v4.2.0


---

PHP's settings for the chosen version (FPM and CLI), and the ionCube Loader checked against its pinned SHA-256 (-ioncube). Sourced by setup/vstacklet-server-stack.sh through its loader; defines functions only, nothing runs at load time.

---



### vstacklet::php::install()

Configure PHP after the one package install: php.ini for FPM and CLI, exactly one PHP version at the end.

notes:
- supported: "8.3", "8.4" (default, DEFAULT_PHP) and "8.5" (SUPPORTED_PHP); any other value is refused
- where PHP comes from: the release's own archive when it ships that version (Debian 13 with 8.4, Ubuntu 24.04 with 8.3, Ubuntu 26.04 with 8.5), otherwise packages.sury.org with a pin that keeps every other package there below the release's archive
- extensions installed when offered for the release and version: required fpm, cli, common, xml, mbstring, curl, zip, gd, intl, and mysql with a database (a missing one stops the install); optional opcache, bcmath, gmp, readline, soap, igbinary, msgpack, imagick, memcached (a missing one is skipped with a message)

#### options:

-  $1 - `-php | --php`

#### arguments:

-  $2 - `[version]` - `8.3` | `8.4` | `8.5`

#### examples:

```
 vstacklet -php 8.4
 vstacklet --php 8.5
```

---

### vstacklet::ioncube::pins()

The ionCube Loader release vStacklet installs and where it goes. ionCube's download links serve its newest loader, and ionCube publishes no checksum or signature on its download pages, so vStacklet pins the SHA-256 of the archive it tested, per architecture; when ionCube publishes a newer loader the download no longer matches and -ioncube stops before any change until a later vStacklet release pins it.

### vstacklet::ioncube::gate()

Called by the gate, before any change: refuses -ioncube where no download is pinned for this architecture, where /usr/local/ioncube exists, where an ini file under /etc/php names ionCube (a loader already set up for some PHP), or where the ini file or a 00-ioncube.ini link the install writes already exists.

### vstacklet::ioncube::fetch()

Called by the gate after the package check, before any change: downloads the pinned archive for this architecture into a private folder (mktemp -d, inside the gate's own temporary folder, removed on exit) and refuses the install unless it matches the pinned SHA-256 and holds the loader for the chosen PHP. No script from the download is run; the install copies the loader and its licence from it later, and PHP loads the loader.

### vstacklet::ioncube::fail()

Stops the install with the reason.

#### arguments:

-  $1 - the reason

### vstacklet::ioncube::install()

Installs the ionCube Loader for the chosen PHP, for PHP-FPM and the CLI, from the download the gate checked.

notes:
- off by default; needed only to run PHP files encoded with ionCube's Encoder
- the release: ionCube Loader 15.5.1 from downloads.ioncube.com; ionCube publishes no checksum or signature on its download pages, so before any change the download must match the SHA-256 vStacklet pins for this architecture (amd64 or arm64), or the install stops; when ionCube publishes a newer loader the pin no longer matches, and a later vStacklet release pins it
- the loader for the chosen PHP (8.3, 8.4 or 8.5) goes to /usr/local/ioncube with ionCube's licence, owned by root; nothing else from the download is kept, no script from it is run, and PHP loads the loader
- /etc/php/<version>/mods-available/ioncube.ini loads it, linked as 00-ioncube.ini into PHP-FPM's and the CLI's conf.d so it loads before the other extensions there, as ionCube asks
- the install checks that the CLI runs PHP code with it and that PHP-FPM loads it, and stops with the reason if not
- tested on amd64; on arm64 the loader has not been run by vStacklet's tests, and the same checks stop the install with the reason (the architecture, the kernel's page size and PHP's own error) if it does not load
- vstacklet --rollback removes /usr/local/ioncube, the ini file and its two links

#### options:

-  $1 - `-ioncube | --ioncube` (optional) (takes no arguments)

#### examples:

```
 vstacklet -nginx -php 8.4 -ioncube
```

---


