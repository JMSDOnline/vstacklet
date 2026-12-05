# core.sh - v4.2.0


---

vStacklet installer module: core. Sourced by setup/vstacklet-server-stack.sh through its loader; defines functions only, nothing runs at load time.

---



### vs::stat::progress()


---

vStacklet installer module: core. Sourced by setup/vstacklet-server-stack.sh through its loader; defines functions only, nothing runs at load time.

---

### vstacklet::log::check()

Check if the log file exists and create it if it doesn't. [see function](https://github.com/JMSDOnline/vstacklet/blob/main/setup/lib/core.sh)

![@dev-note: This function is required](https://img.shields.io/badge/%40dev--note-This%20function%20is%20required-blue)

notes:
- one log per run: /var/log/vstacklet/vstacklet.<date-time>.<pid>.log (mode 600); earlier logs are kept
- vstacklet::log takes a command as separate words ("$@"), never a string, and stops the install when it fails; vstacklet::log::try logs and returns the status for the few calls whose failure is tolerated today

*function has no options*

*function has no arguments*

---

### vstacklet::error::display()

Displays error messages for vStacklet. [see function](https://github.com/JMSDOnline/vstacklet/blob/main/setup/lib/core.sh)

*function has no options*

*function has no arguments*

---


