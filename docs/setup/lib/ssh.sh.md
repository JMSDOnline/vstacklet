# ssh.sh - v4.2.0


---

Moves the SSH port (-ssh), with checks before and after and the previous settings put back if one fails. Sourced by setup/vstacklet-server-stack.sh through its loader; defines functions only, nothing runs at load time.

---



### vstacklet::ssh::set()

Moves SSH to the -ssh port (when -ssh is not given, nothing changes). Sets the Port line in /etc/ssh/sshd_config, or adds one when it has none, checks it with sshd -t and that sshd -T names the port, then restarts SSH: where sshd starts from ssh.socket (as on Ubuntu 24.04 and 26.04) it reloads systemd, so sshd-socket-generator writes the new port into the socket's listen lines, and restarts the socket; otherwise it restarts ssh.service. Open sessions stay. When a check fails or sshd does not listen on the port, the previous sshd_config is put back and SSH restarted on it before the installer stops. The firewall and fail2ban, set up after this step, follow the new port.

#### options:

-  $1 - `-ssh | --ssh_port` (optional) (takes one argument)

#### arguments:

-  $2 - `[port]` - the port to set for ssh

#### return codes:

- 7 - failed to set SSH port.
- 8 - failed to restart SSH daemon service.

#### examples:

```
 vstacklet -ssh 2222
 vstacklet --ssh_port 2222
```

---


