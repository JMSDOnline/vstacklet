# redis.sh - v4.2.0


---

Redis on the server itself only, with its password in a root-only file (-redis). Sourced by setup/vstacklet-server-stack.sh through its loader; defines functions only, nothing runs at load time.

---



### vstacklet::redis::pins()

What -redis sets up. Redis comes from the release's own archive and listens on the loopback address only. Its password and port live in vStacklet's own settings file, readable by root only, which systemd hands to Redis at each start (LoadCredential) through a drop-in, so the package's /etc/redis/redis.conf is never changed and the password is never on a command line.

### vstacklet::redis::gate()

Called by the gate, before any change, with -redis: refuses a server that has or had Redis or Valkey, Redis's account or folders, vStacklet's Redis files, or a listener on the Redis port. Then shows the notice the owner reads before the install begins.

### vstacklet::redis::fail()

Stops the install with the reason.

#### arguments:

-  $1 - the reason

### vstacklet::redis::prepare()

With -redis, after the record and before the package install: writes vStacklet's state file, Redis's settings file (the loopback address, the port and the password; root only) and the systemd drop-in that hands that file to Redis, so the package's first start already listens on the loopback address only and asks for the password.

notes:
- the password: from the root-only file named with -redisPw, or 32 generated letters and digits; it is written only to /etc/vstacklet/redis/redis.conf (root, 600), and Redis reads it there through systemd's LoadCredential, never from a command line
- every character a password may hold (letters, digits and ! # % * + , . : ; = ? @ ^ _ ~ -, the set -redisPw accepts; a generated one has letters and digits only) is read by Redis as part of one plain value, so the value is written without quotes

---

### vstacklet::redis::ask()

Sends commands to Redis on the loopback address through redis-cli's standard input (never its arguments) and prints the replies; with the password when $1 is "auth".

### vstacklet::redis::install()

With -redis: sets vm.overcommit_memory to 1 (its own file in /etc/sysctl.d), restarts Redis, and checks that it runs with vStacklet's settings, listens on the loopback address only, refuses a client without the password and answers one with it, and that PHP has the redis extension. Without -redis nothing is installed and nothing listens.

#### options:

-  $1 - `-redis | --redis` (optional) (takes no arguments): Redis on this server only, off by default
-  $2 - `-redisP | --redis_port` (optional) (takes one argument): Redis's port on the loopback address (1024 to 65535; default 6379)
-  $3 - `-redisPw | --redis_password` (optional) (takes one argument): a file holding Redis's password (owned by root, mode 600 or 400); left out, one is generated into /etc/vstacklet/redis/redis.conf

#### examples:

```
 vstacklet -nginx -redis
 vstacklet -nginx -redis -redisPw /root/redis.pw -redisP 6380
```

---


