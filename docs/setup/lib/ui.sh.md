# ui.sh - v4.2.0


---

The intro, the help, the version, the cleanup and service start at the end, the end summary and the install marker. Sourced by setup/vstacklet-server-stack.sh through its loader; defines functions only, nothing runs at load time.

---



### vstacklet::intro()

Prints the intro message. [see function](https://github.com/JMSDOnline/vstacklet/blob/main/setup/lib/ui.sh)

![@dev-note: This function is required](https://img.shields.io/badge/%40dev--note-This%20function%20is%20required-blue)

---

### vstacklet::clean::complete()

Cleans up the system after a successful installation. This function is called after the installation is complete. It removes the temporary files and directories created during the installation process. This function will also enable and start services that were installed. [see function](https://github.com/JMSDOnline/vstacklet/blob/main/setup/lib/ui.sh)

![@dev-note: This function is required](https://img.shields.io/badge/%40dev--note-This%20function%20is%20required-blue)

*function has no options*

*function has no arguments*

---

### vstacklet::message::complete()

Outputs success message on completion of setup. This function is called after the installation is complete. It outputs a success message to the user and provides them with the necessary information to access their new server. [see function](https://github.com/JMSDOnline/vstacklet/blob/main/setup/lib/ui.sh)

![@dev-note: This function is required](https://img.shields.io/badge/%40dev--note-This%20function%20is%20required-blue)

*function has no options*

*function has no arguments*

---

### vstacklet::marker::write()

Writes the 4.x install marker after every step has finished, with the site's name when Nginx was installed (site=, read by -tls). The gate refuses a second install where it exists, and --check_update needs it.

#### return codes:

- 120 - failed to write the install marker.

### vstacklet::help::display()

Displays the help menu for vStacklet. [see function](https://github.com/JMSDOnline/vstacklet/blob/main/setup/lib/ui.sh)

![@dev-note: This function is required](https://img.shields.io/badge/%40dev--note-This%20function%20is%20required-blue)

*function has no options*

*function has no arguments*

---

### vstacklet::version::display()

Displays the current version of vStacklet. [see function](https://github.com/JMSDOnline/vstacklet/blob/main/setup/lib/ui.sh)

![@dev-note: This function is required](https://img.shields.io/badge/%40dev--note-This%20function%20is%20required-blue)

*function has no options*

*function has no arguments*

---


