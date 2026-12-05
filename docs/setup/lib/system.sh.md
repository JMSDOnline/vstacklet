# system.sh - v4.2.0


---

Root's shell profile, the hostname, the web root and its permissions, the locale, the SSDP block, the firewall, and fail2ban for SSH (and FTPS with -ftp). Sourced by setup/vstacklet-server-stack.sh through its loader; defines functions only, nothing runs at load time.

---



### vstacklet::bashrc::set()

Set ~/.bashrc and ~/.profile for vstacklet. [see function](https://github.com/JMSDOnline/vstacklet/blob/main/setup/lib/system.sh)

![@dev-note: This function is required](https://img.shields.io/badge/%40dev--note-This%20function%20is%20required-blue)

*function has no options*

*function has no arguments*

---

### vstacklet::hostname::set()

Set system hostname. [see function](https://github.com/JMSDOnline/vstacklet/blob/main/setup/lib/system.sh)

notes:
- hostname must be a valid hostname.
  - It can contain only letters, numbers, and hyphens.
  - It must start with a letter and end with a letter or number.
  - It must not contain consecutive hyphens.
  - If hostname is not provided, the server keeps its hostname (-d names the site, not the server).

#### options:

-  $1 - `-hn | --hostname` (optional) (takes one argument)

#### arguments:

-  $2 - `[hostname]` - the hostname to set for the system (optional)

#### examples:

```
 vstacklet -hn myhostname
 vstacklet --hostname myhostname
```

---

### vstacklet::webroot::set()

Set main web root directory. [see function](https://github.com/JMSDOnline/vstacklet/blob/main/setup/lib/system.sh)

notes:
- if the directory already exists, it will be used.
- if the directory does not exist, it will be created.
- the addition of subdirectories will be handled by the vStacklet software. the subdirectories created in the web root directory will be:
  - ~/public
  - ~/logs
  - ~/ssl
- if `-wr | --web_root` is not set, the default directory will be used. e.g. `/var/www/html/vsapp/{public,logs,ssl}`

#### options:

-  $1 - `-wr | --web_root` (optional) (takes one argument)

#### arguments:

-  $2 - `[web_root_directory]` - (optional) (default: /var/www/html/vsapp)

#### examples:

```
 vstacklet -wr /var/www/mydirectory
 vstacklet --web_root /srv/www/mydirectory
```

---

### vstacklet::block::ssdp()

Blocks an insecure port 1900 that may lead to DDoS masked attacks. Only remove this function if you absolutely need port 1900. In most cases, this is a junk port. [see function](https://github.com/JMSDOnline/vstacklet/blob/main/setup/lib/system.sh)

*function has no options*

*function has no arguments*

#### return codes:

- 11 - failed to block SSDP port.
- 12 - failed to save iptables rules.

---

### vstacklet::firewall::set()

Sets up the firewall for IPv4 and IPv6: inbound traffic is dropped unless it is loopback, a reply to the server's own connections, ICMP, a DHCP reply, or TCP to the SSH, HTTP or HTTPS ports, and with -ftp the FTPS port and its passive ports 40000 to 40099. The SSH ports are those sshd is configured for (after -ssh), those it listens on and ssh.socket's when active, so a session is not cut off. The rules live in their own chain, vstacklet-input, joined to INPUT only once complete; INPUT's policy stays ACCEPT. Saved to /etc/iptables/rules.v4 and rules.v6, which netfilter-persistent loads at boot. Outbound traffic is not limited.

*function has no options*

*function has no arguments*

#### return codes:

- 14 - failed to set up the firewall.

---

### vstacklet::fail2ban::set()

Sets up fail2ban for sshd: after repeated failed logins an address is refused on the SSH ports, the same ports the firewall opens (after -ssh). fail2ban reads sshd's lines from the systemd journal (python3-systemd), which works whether or not the server also writes /var/log/auth.log, and matches them by the ssh unit or by the sshd and sshd-session processes, so OpenSSH 9 and 10 and socket activation are covered. Bans go through iptables and ip6tables, which vStacklet installs, ahead of the vstacklet-input chain. The jail is /etc/fail2ban/jail.d/vstacklet.local; fail2ban's own ban time, find time and retry count are kept and shown. With -ftp a second jail, vsftpd, reads vsftpd's failed logins from /var/log/vsftpd.log and refuses the address on the FTPS port and its passive ports.

*function has no options*

*function has no arguments*

#### return codes:

- 16 - failed to set up fail2ban for SSH.

---

### vstacklet::locale::set()

This function sets the locale to en_US.UTF-8 and sets the timezone to UTC. [see function](https://github.com/JMSDOnline/vstacklet/blob/main/setup/lib/system.sh)

![@dev-note: This function is required](https://img.shields.io/badge/%40dev--note-This%20function%20is%20required-blue)

todo: This function is still a work in progress.
- [ ] implement arguments to set the locale
- [ ] implement arguments to set the timezone (or a separate function)

*function has no options*

*function has no arguments*

#### return codes:

- 13 - failed to set locale.

---

### vstacklet::permissions::adjust()

Adjust permissions for the web root. [see function](https://github.com/JMSDOnline/vstacklet/blob/main/setup/lib/system.sh)

notes:
- Permissions are adjusted based the following variables:
  - adjustments are made to the assigned web root on the `-wr | --web-root` option
  - adjustments are made to the default web root of `/var/www/html/vsapp` if the `-wr | --web-root` option is not used
- permissions are adjusted to the following:
  - `www-data:www-data` (user:group)
  - `755` (directory)
  - `644` (file)
  - `g+rw` (group read/write)
  - `g+s` (group sticky)
  - `600` for `public/wp-config.php` when it exists (it holds the database password; owner www-data, the PHP-FPM user)

*function has no options*

*function has no arguments*

---


