# nginx.sh - v4.2.0


---

Nginx from nginx.org, and Cloudflare's published address ranges for the real visitor address. Sourced by setup/vstacklet-server-stack.sh through its loader; defines functions only, nothing runs at load time.

---



### vstacklet::nginx::install()

Install NGinx and configure. [see function](https://github.com/JMSDOnline/vstacklet/blob/main/setup/lib/nginx.sh)

notes:
- The following profiles are included:
  - Location profiles
    - cache-busting
    - cross-domain-fonts
    - expires
    - protect-system-files
    - letsencrypt
  - Security profiles
    - ssl
    - cloudflare-real-ip
    - common-exploit-prevention
    - mime-type-security
    - reflected-xss-prevention
    - sec-bad-bots
    - sec-file-injection
    - sec-php-easter-eggs
    - server-security-options
    - socket-settings
- These config can be found at [/etc/nginx/server.configs/](https://github.com/JMSDOnline/vstacklet/tree/main/config/nginx/server.configs)

#### options:

-  $1 - `-nginx | --nginx` (optional) (takes no arguments)

#### return codes:

- 21 - failed to edit NGINX configuration file.
- 22 - failed to enable NGINX configuration file.
- 23 - failed to generate dhparam file.
- 24 - failed to generate self-signed certificate.
- 25 - failed to create the web root's public folder.

#### examples:

```
 vstacklet -nginx
 vstacklet --nginx
 vstacklet -nginx -php 8.4 -varnish
 vstacklet --nginx --php 8.4 --varnish
```

---

### vstacklet::nginx::cloudflare::ranges()

Refresh the installed Cloudflare real-IP file from Cloudflare's published lists, so a server installed long after a vStacklet release still trusts exactly Cloudflare's current ranges.

notes:
- reads https://www.cloudflare.com/ips-v4 and https://www.cloudflare.com/ips-v6 over HTTPS
- a list passes only when every line is one well-formed range (no host bits set; no private, shared, loopback, link-local, multicast, documentation or other reserved range; none broader than /8 for IPv4 or /16 for IPv6), no range repeats, and it holds 5 to 100 IPv4 or 3 to 100 IPv6 ranges
- when both lists pass, the file trusts exactly those ranges; when either fails, the ranges vStacklet shipped stay and a warning names the reason

#### arguments:

-  $1 - the installed cloudflare-real-ip.conf

#### return codes:

- 0 - always: a failed fetch or check keeps the shipped ranges

---

### vstacklet::nginx::cloudflare::list()

Check one of Cloudflare's published lists. Prints its ranges, one per line, when it passes; prints the reason and returns 1 when it does not. The list's own text is never printed.

#### arguments:

-  $1 - the address family, 4 or 6
-  $2 - the list as fetched

---

### vstacklet::nginx::cloudflare::range4()

True when $1 is an IPv4 range Cloudflare could publish: dotted quad without leading zeros, prefix /8 to /32, no host bits set, and no overlap with a private, shared, loopback, link-local, documentation, benchmark, multicast or reserved block.

#### arguments:

-  $1 - the range

---

### vstacklet::nginx::cloudflare::range6()

True when $1 is an IPv6 range Cloudflare could publish: well-formed (at most one ::), prefix /16 to /128, no host bits set, inside global unicast (2000::/3) and not documentation (2001:db8::/32).

#### arguments:

-  $1 - the range

---


