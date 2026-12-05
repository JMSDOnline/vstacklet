# mail.sh - v4.2.0


---

sendmail on the server itself only (-sendmail). Sourced by setup/vstacklet-server-stack.sh through its loader; defines functions only, nothing runs at load time.

---



### vstacklet::sendmail::pins()

What -sendmail sets up. sendmail comes from the release's own archive and listens on the loopback address only: port 25, where the server's own programs hand it mail, and the submission port (587, or the -sendmailP port). vStacklet's state file says what was on the server before, for the rollback.

### vstacklet::sendmail::fqdn()

Prints the name sendmail will know the server by: the -hn name, which the installer sets before sendmail is configured, or else the server's own fully qualified name.

### vstacklet::sendmail::gate()

Called by the gate, before any change, with -sendmail: refuses a server that has or had another mail server, sendmail's accounts or folders, a listener on port 25 or the submission port, or no fully qualified name (sendmail waits on every start without one, and local mail is not delivered: seen on all three tested releases). Then shows the notice the owner reads before the install begins.

### vstacklet::sendmail::fail()

Stops the install with the reason.

#### arguments:

-  $1 - the reason

### vstacklet::sendmail::prepare()

With -sendmail, after the record and before the package install: writes vStacklet's state file, so the rollback knows sendmail's accounts were not on the server before (the gate refuses them), even when a later step stops the install.

### vstacklet::sendmail::set()

With -sendmail: keeps sendmail on the loopback address only, moves its submission port to the -sendmailP port, sends mail for root to the -e address, rebuilds sendmail's settings and checks what it listens on. Without -sendmail nothing is installed and nothing listens for mail.

notes:
- sendmail comes from the release's archive (the sendmail package, with libsasl2-modules for a relay that asks for a login); Debian's and Ubuntu's sendmail.mc already binds both listeners to 127.0.0.1, and this step refuses to go on if any listener is bound elsewhere
- /etc/aliases: on a server with none (or an empty one), the usual system names (postmaster, webmaster, abuse and others) go to root and root goes to the -e address; an existing file keeps its lines and only root's line is set
- the settings are rebuilt from /etc/mail/sendmail.mc with make in /etc/mail, as Debian's sendmail README describes

#### options:

-  $1 - `-sendmail | --sendmail` (optional) (takes no arguments): sendmail on this server only; needs -e
-  $2 - `-sendmailP | --sendmail_port` (optional) (takes one argument): the submission port on 127.0.0.1 (default 587)
-  $3 - `-e | --email` (needed with -sendmail) (takes one argument): the address mail for root goes to

#### examples:

```
 vstacklet -hn server.example.com -nginx -sendmail -e you@example.com
 vstacklet -hn server.example.com -nginx -sendmail -e you@example.com -sendmailP 2587
```

---


