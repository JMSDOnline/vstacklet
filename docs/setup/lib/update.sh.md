# update.sh - v4.2.0


---

vstacklet --check_update: looks for a newer 4.x release of the installed branch and, on a yes, moves /opt/vstacklet to it and installs its vstacklet command. Sourced by setup/vstacklet-server-stack.sh through its loader; defines functions only, nothing runs at load time.

---



### vstacklet::update::check()

Checks the branch this server was installed from for a newer 4.x release tag and, on a yes, moves /opt/vstacklet to that tag and installs its installer as /usr/local/bin/vstacklet. Runs only on a server with a completed 4.x install; the 3.x tools are never installed.

*function has no options*

*function has no arguments*

---


