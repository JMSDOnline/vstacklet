# rollback.sh - v4.2.0


---

Takes the record of the server before the first change, and vstacklet --rollback undoes an install, or a bootstrap, from it. Sourced by setup/vstacklet-server-stack.sh through its loader; defines functions only, nothing runs at load time.

---



### vstacklet::rollback::baseline()

Records the server's state before the installer's first change, so vstacklet --rollback can bring it back: every installed or half-installed package by its full name, the manual marks, the apt sources and keys, the enabled units, root's crontab, five system files, and which installer paths existed. Each install that passes the fresh-server gate records afresh; when the bootstrap recorded this server just before and just after adding its own tools (same machine, at most 6 hours earlier, intact, nothing removed since), the record takes the packages and manual marks from before the bootstrap plus anything installed between the bootstrap and the installer, and /root/.bashrc from before unless it was edited after, so a rollback removes the bootstrap's own additions and keeps the rest. The record is built in a temporary folder and ends with a manifest (machine id, release, architecture, a hash of every file) that the rollback checks before it changes anything. Stored in /root/vstacklet/baseline (mode 700).

#### return codes:

- 1 - the record could not be written; nothing was changed.

### vstacklet::rollback::check()

Succeeds only when /root/vstacklet/baseline is a complete record of this server: real folders owned by root with mode 700, the same machine id, release and architecture, every file listed in the manifest and every hash matching.

### vstacklet::rollback::plan()

Works out what a rollback would change and stops before any change when it would remove something that was there before: the packages added since the record (boot, kernel, SSH and package-manager packages are left in place and listed), a simulated purge that must not take any recorded package with it, the units to disable and to enable again, the installer paths to delete (named in plain words when they hold sites or databases), and the files and apt sources that differ. With "quiet" it only refreshes the lists.

### vstacklet::rollback::restore()

Applies the plan: finishes any interrupted dpkg run (reinstalling first any package dpkg left reinstall-required), swaps the recorded apt sources back in, disables the services added since the record and removes the backup schedule (the backups and their key stay), removes the installer's firewall rules and any fail2ban chains left behind (while iptables is still installed), removes exactly the planned packages, reinstalls recorded packages that went missing, applies only the differences in the manual marks, deletes the planned installer paths, removes from the kernel a database server's AppArmor profile left loaded with neither its file nor its server, restores the files, root's crontab and the SSH listener, then compares packages, units, paths and sources with the record. Succeeds only when nothing differs.

### vstacklet::rollback::boot()

Undoes the bootstrap alone, from its own record (/root/vstacklet/pre-bootstrap), when the installer stopped before its first change (an option or check refused, or the owner left at the prompt), so there is no install record. It removes the packages the bootstrap added, except boot, kernel, SSH and package-manager packages (sudo among them) and any that a package installed since depends on, and a simulated purge must remove nothing else; it puts back the manual marks the bootstrap changed, and /root/.bashrc unless the file was missing before the bootstrap or was edited after it. The vStacklet command, its folders and the empty /backup folders stay, as after a full rollback. It shows the plan first and goes ahead only on the word yes. The record is kept afterwards as /root/vstacklet/pre-bootstrap.undone; the next bootstrap records the server afresh.

### vstacklet::rollback()

Brings a server back to the state recorded before vStacklet's first change. When the installer stopped before its first change, so there is no install record, it undoes the bootstrap from the bootstrap's own record instead (vstacklet::rollback::boot). It refuses, changing nothing, when the record is missing (a server set up by an earlier vStacklet version), damaged or from another server. It shows the full plan first, including any sites and databases it would delete, and goes ahead only on the word yes. A lock stops a second rollback, a dropped connection does not stop this one, and the run is logged in /root/vstacklet. The install markers are cleared, so the installer can run again, only when nothing differs from the record afterwards.

*function has no options*

*function has no arguments*

#### examples:

```
 vstacklet --rollback
```

---


