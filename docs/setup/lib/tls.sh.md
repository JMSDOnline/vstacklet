# tls.sh - v4.2.0


---

Let's Encrypt certificates through a pinned acme.sh (-d, -tls, --dns cloudflare). Sourced by setup/vstacklet-server-stack.sh through its loader; defines functions only, nothing runs at load time.

---



### vstacklet::tls::pins()

The acme.sh release vStacklet installs, pinned three ways, and the paths the TLS step uses.

notes:
- acme.sh is downloaded as GitHub's archive of the pinned commit and checked before anything in it runs: the archive holds only files and folders, the tree's manifest (the SHA-256 of every file, sorted by path) must match VSTACKLET_ACME_TREE, and the version line inside acme.sh must name the pinned tag. Releases before 3.1.7 let values from the certificate authority run shell commands.
- acme.sh's own --upgrade fetches its newest unreleased code from GitHub without these checks; vStacklet never runs it. A later vStacklet release raises the pin, and `vstacklet --tls-update` installs the pinned release over the one on the server (the account, certificates and cron line stay).

---

### vstacklet::tls::first()

The TLS commands on a finished install, each only with its own options, after the release gates and before the install's own option reader; none returns. `vstacklet -tls` gets the site vStacklet installed its Let's Encrypt certificate (the only way to re-run an install step), with -d (must name that site), -e, --dns cloudflare, --dns-proxied and --tls-staging. `vstacklet --tls-token` replaces the Cloudflare API token acme.sh renews with. `vstacklet --tls-update` installs the acme.sh release this vStacklet pins over the one on the server.

notes:
- the usual order when moving a site: install, test through a hosts entry, point DNS at the server, then `vstacklet -tls`
- -tls is refused when the site already has a production certificate from vStacklet, or a certificate vStacklet did not issue

---

### vstacklet::tls::args()

Reads the -tls, --tls-token and --tls-update modes' options strictly; anything else is refused before any change.

### vstacklet::tls::site()

Finds the site vStacklet installed: the name in the install marker (site=), or for an install made before it was recorded, the one site file in /etc/nginx/sites-available whose server_name is its own name. Sets tls_site, tls_file and tls_root (its document root); -d, when given, must name it.

### vstacklet::tls::state_check()

For -tls: refuses when the site already has a production certificate from vStacklet, or uses a certificate vStacklet did not issue. A staging certificate may be replaced by a production one.

### vstacklet::tls::addr()

Prints this server's public IPv4 (4) or IPv6 (6) address as the internet sees it (behind any NAT): Cloudflare's trace service, else ipify; or nothing. IPv6 is asked only where the server has an IPv6 default route.

### vstacklet::tls::doh()

Prints the public DNS answers of one type (1 for A, 28 for AAAA) for a name, read over HTTPS from Cloudflare's resolver (so the server's own /etc/hosts never answers). Returns 1 when the resolver cannot be asked, 2 when it answers with an error other than "no such name" (SERVFAIL and the like).

### vstacklet::tls::preflight()

Every check before the TLS step changes anything. The server's public address; acme.sh not set up by someone else; then for HTTP validation that the name's public A and AAAA records point at this server (the site serving the challenge files is proved later, just before Let's Encrypt is asked), and for Cloudflare the token (read without echo), the zone, and the plan for the name's records, shown and, when it creates or changes any record, agreed to with a typed yes. In -tls mode a failed check stops with nothing changed; at install a failed DNS check skips the certificate with directions and the install goes on, while a refused token or record plan stops the install before its first change.

### vstacklet::tls::token_read()

Reads the Cloudflare API token from standard input without echo (a prompt at a terminal), never from an option or the environment, so it is in no command's arguments, no environment and no log. Accepts only the characters Cloudflare tokens use. Sets vstacklet_cf_token (never exported).

### vstacklet::tls::cf()

One call to Cloudflare's API: $1 method, $2 path, $3 a JSON body or nothing. The token goes to curl on its standard input as a config line, never in its arguments or environment. Prints the answer; returns 0 when Cloudflare answers success, 1 when it answers with an error, 2 when it does not answer.

### vstacklet::tls::cf_zone()

Finds the active Cloudflare zone holding the name, walking up its labels (Zone Read); sets tls_zone and tls_zone_name, or vstacklet_tls_why and returns 1.

### vstacklet::tls::cf_preflight()

For --dns cloudflare: reads the token, finds the zone, reads the name's CNAME, A and AAAA records, and plans them: a missing A record (and AAAA where the server has public IPv6) is created pointing here, DNS only unless --dns-proxied; one that already points here is kept; one that points elsewhere is changed. Any create or change needs a typed yes; a keep-only plan asks nothing. A CNAME, more than one record of a type, or a record of a family the server has no public address in is refused. Changes nothing.

### vstacklet::tls::cf_records()

Carries out the record plan's steps of the kinds named (create, change) at Cloudflare, notes each record in the TLS state file (created=, or changed= with its old address), then reads it back: it must point here. See vstacklet::tls::cf_confirm for when each runs.

### vstacklet::tls::acme_install()

Installs acme.sh at the pinned release into /root/.acme.sh, without an alias in root's profile and with acme.sh's own cron line, then writes vStacklet's Cloudflare hook beside acme.sh's own DNS plugins. Over an acme.sh vStacklet installed earlier, the account, the certificates and the cron line stay.

### vstacklet::tls::hook()

Writes dns_vstacklet_cf.sh into acme.sh's dnsapi folder (root only). It makes the calls acme.sh's own dns_cf makes (the zone found by name with Zone Read, the _acme-challenge TXT record added, then found and deleted), but hands curl the Authorization header as a config line on its standard input: acme.sh's dns_cf passes it as a curl argument, which every local account can read while it runs. It reads the token from account.conf (SAVED_CF_Token) through acme.sh's own reader and saves nothing.

### vstacklet::tls::cf_save()

Writes the Cloudflare token into acme.sh's account.conf as SAVED_CF_Token, the one place vStacklet's hook reads it from at every renewal: a new file made beside it, mode 600, root only, then renamed into place; no command is given the token. No zone ID is saved, and any Cloudflare credential in the certificate's own config is removed, so the token is kept in one place.

### vstacklet::tls::http_check()

Before Let's Encrypt is asked by HTTP: writes a random file under the document root's .well-known/acme-challenge/ and fetches it from this server by the site's name on port 80; a mismatch stops the step with nothing issued, so a broken challenge path never spends one of Let's Encrypt's five failed checks an hour.

### vstacklet::tls::apply()

The TLS step after its checks, in the order that leaves the least behind on a failure: acme.sh at the pin with its cron line confirmed, then the account (Let's Encrypt set first); with Cloudflare the token saved for renewals and, when the plan changes no record, the new records created; by HTTP the challenge path proved; then the certificate issued and its chain checked (ECDSA P-256; no fixed --days, so acme.sh renews when Let's Encrypt's renewal window (ARI) opens or by its own schedule), installed with the full chain to /etc/nginx/ssl/<site>/ (folder 700, key 600) with a reload of Nginx at every renewal, and the site pointed at it (nginx -t first, the old file put back on a failure), and only then the state file's site, method and CA lines; when the plan changes a record, every create and change comes last. Returns 0, 1 (no certificate; the site and the state as before, no saved token) or 2 (the certificate is installed; a record step failed), with vstacklet_tls_why set.

### vstacklet::tls::site_switch()

Points the site's ssl_certificate at the full chain and ssl_certificate_key at the key, keeps the earlier file, checks with nginx -t and reloads; on a failed check or reload the earlier file is put back.

### vstacklet::tls::cron_ok()

Confirms renewal before any certificate is asked for: root's crontab holds acme.sh's own --cron line for /root/.acme.sh (acme.sh's --install writes it), and cron is enabled and running.

### vstacklet::tls::summary()

What was installed, when it renews, and, for Cloudflare, where the token is kept and how to replace it.

### vstacklet::tls::token_replace()

`vstacklet --tls-token`: reads a new Cloudflare token without echo, checks it reads the site's zone and records and can edit them (it creates and deletes a TXT record _vstacklet-check.<site>), then saves it for acme.sh's renewals in place of the old one. The old token is not revoked: delete it at Cloudflare afterwards.

### vstacklet::tls::update()

`vstacklet --tls-update`: on a server where vStacklet installed acme.sh, installs the release this vStacklet pins over it with the same checks as the first install (download by commit, tree digest, version line), writes vStacklet's Cloudflare hook again and confirms the cron line; the account, the certificates and their renewal settings stay. Nothing is done when the pinned release and the current hook are already there.

### vstacklet::domain::ssl()

The install's TLS step, with -d: runs vstacklet::tls::apply when the checks before the install passed. A failure here leaves the site on its temporary certificate with a warning and the install goes on; `vstacklet -tls` tries again later.

#### options:

-  `-d | --domain` - the site's name, and a Let's Encrypt certificate for it
-  `-e | --email` - optional: the Let's Encrypt account's contact address (sent to Let's Encrypt only)
-  `--dns cloudflare` - validate through Cloudflare's DNS, the token read without echo; the A and AAAA records are made through Cloudflare's API
-  `--dns-proxied` - with --dns cloudflare: records vStacklet creates are proxied through Cloudflare
-  `--tls-staging` - a test certificate from Let's Encrypt's staging CA

#### examples:

```
 vstacklet -nginx -mariadb -d example.com
 vstacklet -nginx -mariadb -d example.com -e you@example.com --dns cloudflare
```

---


