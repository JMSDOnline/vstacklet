# gate.sh - v4.2.0


---

The checks before any change that are not in the entry script: the four proven releases only, the PHP version's support dates, fresh servers only (no earlier install, Docker, apache2, active ufw or unfinished dpkg run), each option's own check and the package check; and --rollback run ahead of the release gates, so a server whose release left support can still roll back. Sourced by setup/vstacklet-server-stack.sh through its loader; defines functions only, nothing runs at load time.

---



### vstacklet::gate::rollback_first()

With --rollback, runs the rollback before the release gates, after the root check, so a server whose release has left support since its install can still roll back. --rollback runs on its own only. The release is worked out from /etc/os-release the way vstacklet::gate::system does (by ID and VERSION_ID through the release table); a server whose release changed since the install (an OS upgrade) is refused by name, because a rollback would put back the old release's packages, and the refusal lists, read-only, what vStacklet added so it can be removed by hand.

### vstacklet::gate::install()

Runs after the options are read and before anything on the server is changed: the PHP version's support dates, fresh servers only (no earlier vStacklet install, no apache2, no nginx site of its own, the web ports free), then dpkg's state (nothing unfinished; packages left reinstall-required are named with the command that clears them), then the package check (vstacklet::apt::gate: the server's sources, the vendor keys, and a simulated install of the whole package list in a private apt state).


