# environment.sh - v4.2.0


---

Sets up the run's environment and stores the options it was given. Sourced by setup/vstacklet-server-stack.sh through its loader; defines functions only, nothing runs at load time.

---



### vstacklet::environment::init()

Setup the environment and set variables. [see function](https://github.com/JMSDOnline/vstacklet/blob/main/setup/lib/environment.sh)

![@dev-note: This function is required](https://img.shields.io/badge/%40dev--note-This%20function%20is%20required-blue)

---

### vstacklet::environment::store_flags_args()

Store the flags and arguments to a file for rollback if needed.  [see function](https://github.com/JMSDOnline/vstacklet/blob/main/setup/lib/environment.sh)

#### parameters:

-  command_string

#### examples:

```
 vstacklet::environment::store_flags_args "command_string"
```

---

### vstacklet::environment::functions()

Stage various functions for the setup environment. [see function](https://github.com/JMSDOnline/vstacklet/blob/main/setup/lib/environment.sh)

![@dev-note: This function is required](https://img.shields.io/badge/%40dev--note-This%20function%20is%20required-blue)

---


