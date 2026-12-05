# ftp.sh - v4.2.0


---

The FTPS server (-ftp): vsftpd with TLS required for every login and transfer, one login kept to the web root. Sourced by setup/vstacklet-server-stack.sh through its loader; defines functions only, nothing runs at load time.

---



### vstacklet::ftp::pins()

Where the FTPS server's settings go and the passive ports it uses. vsftpd comes from the release's own archive; vStacklet's settings live in their own folder and reach vsftpd through a systemd drop-in, so the package's /etc/vsftpd.conf is never used or changed.

### vstacklet::ftp::gate()

Called by the gate, before any change, with -ftp: refuses a server that already has an FTP server, a listener on the FTPS port or a passive port, or the paths -ftp writes; needs openssl for the certificate. Then shows the warning the owner reads before the install begins.

### vstacklet::ftp::fail()

Stops the install with the reason.

#### arguments:

-  $1 - the reason

### vstacklet::ftp::prepare()

With -ftp, after the record and before the package install: writes vsftpd's settings, its certificate and its PAM service, and the systemd drop-in that starts vsftpd with them, so the first start of the package's service already requires TLS and accepts no login (the login list is empty until the login step).

notes:
- the settings: /etc/vstacklet/ftp/vsftpd.conf (root, 600); TLS required for every login and every transfer (anonymous logins off, SSL 2, SSL 3 and TLS 1.0 off, TLS 1.2 ciphers with forward secrecy only, so TLS 1.1 finds no cipher either), each transfer reusing the login's TLS session, no client certificate asked; passive mode only, on ports 40000 to 40099, with the server's public address when the server sits behind NAT; active mode off
- the certificate: self-signed, RSA 3072, for the hostname, valid ten years, in /etc/vstacklet/ftp (key 600); the end of the install shows its SHA-256 fingerprint, to compare with the one your FTP client shows the first time
- the login: one FTPS login that is not a server account; its name and password hash in /etc/vstacklet/ftp/passwd, checked by the PAM service /etc/pam.d/vstacklet-ftp only (pam_pwdfile); it works as www-data, the site's owner, kept to the web root

---

### vstacklet::ftp::set()

With -ftp: checks that vsftpd runs with vStacklet's settings and listens on its port, and makes its log for fail2ban. Without -ftp nothing is installed and nothing listens for FTP.

#### options:

-  $1 - `-ftp | --ftp` (optional) (takes no arguments): FTPS only, off by default
-  $2 - `-ftpP | --ftp_port` (optional) (takes one argument): the FTPS port (default 21)
-  $3 - `-ftpU | --ftp_user` (needed with -ftp) (takes one argument): the FTPS login's name
-  $4 - `-ftpPw | --ftp_password` (optional) (takes one argument): a file holding the login's password (owned by root, mode 600 or 400); left out, one is generated into /root/vstacklet-ftp.pw

#### examples:

```
 vstacklet -nginx -ftp -ftpU siteftp
 vstacklet -nginx -ftp -ftpU siteftp -ftpPw /root/ftp-login.pw -ftpP 2121
```

---

### vstacklet::ftp::login()

With -ftp, after the site is in place: makes the one FTPS login (its password from -ftpPw, or generated into /root/vstacklet-ftp.pw, root only), restarts vsftpd so it reads the login list, and shows how to connect, with the certificate's fingerprint. The password reaches openssl on stdin only and is stored only as its SHA-512 crypt hash.


