# varnish.sh - v4.2.0


---

Varnish 9.1 LTS from the vendor's repository between Nginx and the site, on the server itself only (-varnish). Sourced by setup/vstacklet-server-stack.sh through its loader; defines functions only, nothing runs at load time.

---



### vstacklet::varnish::pins()

What -varnish sets up. Varnish 9.1 LTS comes from the vendor's repository (its key pinned in the apt module) and runs on the loopback address only: nginx keeps the HTTP and HTTPS ports and passes every request to Varnish, and Varnish's backend is the site's own nginx block on the loopback address. vStacklet's VCL, the admin secret and a systemd drop-in are written before the package is installed, so the package's first start already uses them.

### vstacklet::varnish::gate()

Called by the gate, before any change, with -varnish: refuses a server that has or had Varnish, its accounts or folders, or a listener on one of the loopback ports -varnish uses. Then shows the notice the owner reads before the install begins.

### vstacklet::varnish::fail()

Stops the install with the reason, after stopping Varnish and keeping it from starting at boot.

#### arguments:

-  $1 - the reason

### vstacklet::varnish::prepare()

With -varnish, after the record and before the package install: writes vStacklet's state file, /etc/varnish with the admin secret (root, 600) and vStacklet's VCL, and the systemd drop-in that starts Varnish with them on the loopback address only, so the package's first start (which would otherwise listen on port 80 on every address) already uses them.

notes:
- the VCL: the site block on 127.0.0.1:8080 as the backend; PURGE only on the purge listener and from the loopback address, each a ban on the stored address whatever the host (a wildcard purge, X-Purge-Method: regex, from the address's start; any other on the path and its query-string copies), a bad address refused with 400; each page varies on the scheme the visitor used (http or https), so a redirect from one is never served for the other, and one PURGE removes both; otherwise Varnish's built-in rules apply (requests with a cookie or an Authorization header, and responses that set a cookie, are not cached)
- the secret: 48 random bytes, base64; varnishadm needs it (varnishadm -T 127.0.0.1:6082 -S /etc/varnish/secret)

---

### vstacklet::varnish::install()

With -varnish (and -nginx): restarts Varnish once the site block it fetches from is in place, and checks that it runs with vStacklet's settings, listens on the loopback address only (its port, the admin port and the purge listener), answers varnishadm with the secret only, and passes a request through to the site. Without -varnish nothing is installed and nothing listens.

#### options:

-  $1 - `-varnish | --varnish` (optional) (takes no arguments): Varnish 9.1 LTS between nginx and the site, on this server only; needs -nginx
-  $2 - `-varnishP | --varnish_port` (optional) (takes one argument): Varnish's port on the loopback address (1024 to 65535; default 6081)

#### examples:

```
 vstacklet -nginx -varnish
 vstacklet -nginx -varnish -varnishP 6090
```

---


