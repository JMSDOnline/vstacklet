# Contributing

> vStacklet is an open source project licensed under the MIT License. This project has been forked and completely rewritten from [Quick LEMP](https://github.com/jbradach/quick-lemp/). Though the two are not the same and are entirely different, vStacklet has drawn inspiration from Quick LEMP and is grateful for the work that has been done. I appreciate pull requests as well as other types of contributions. Any contributions, suggestions, or comments are welcome!

---

## Documentation

Documentation is available at: [/docs/](https://github.com/JMSDOnline/vstacklet/tree/main/docs)
 - :book: [vStacklet Documentation](https://github.com/JMSDOnline/vstacklet/blob/main/docs/setup/vstacklet.sh.md) (the bootstrap, `setup/vstacklet.sh`)
 - :book: [vStacklet Server Stack Documentation](https://github.com/JMSDOnline/vstacklet/blob/main/docs/setup/vstacklet-server-stack.sh.md) (the installer, `setup/vstacklet-server-stack.sh`, and every option)
 - :book: [vStacklet Module Documentation](https://github.com/JMSDOnline/vstacklet/tree/main/docs/setup/lib) (one page for each installer module in `setup/lib`)

The 3.x helper tools stay in the repository, frozen, for servers still on 3.x; vStacklet 4 does not install them: [www-permissions.sh](https://github.com/JMSDOnline/vstacklet/blob/main/docs/bin/www-permissions.sh.md), [www-permissions-standalone.sh](https://github.com/JMSDOnline/vstacklet/blob/main/docs/bin/www-permissions-standalone.sh.md), [vs-backup](https://github.com/JMSDOnline/vstacklet/blob/main/docs/bin/backup/vs-backup.md) and [vstacklet-backup-standalone.sh](https://github.com/JMSDOnline/vstacklet/blob/main/docs/bin/backup/vstacklet-backup-standalone.sh.md).

---

## How to Contribute to vStacklet - You want to contribute feedback, support, or general issue reporting

 - It's the most important step of all! [Grab the vStacklet script](https://github.com/JMSDOnline/vstacklet/tree/main#getting-started-back-to-top) and [run it on a fresh server](https://github.com/JMSDOnline/vstacklet/tree/main#example-back-to-top).
 - Report a problem or suggest an improvement in the [issue tracker](https://github.com/JMSDOnline/vstacklet/issues/new/choose); the forms there ask for what I need to reproduce it. Never paste a password, token or key into an issue.
 - Found a security problem? Report it privately, as [SECURITY.md](SECURITY.md) explains, not in a public issue.
 - Assist with testing on the supported releases (Debian 12 and 13, Ubuntu 24.04 and 26.04), and on arm64, which my own test runs do not cover.
 - Say thanks and/or spread the word. :heart:
 - "Do you accept donations?" Nope, but I do accept feedback and support. :smile:
   - "But I really want to donate!" Okay, you can donate to the [Electronic Frontier Foundation](https://www.eff.org/) or your favorite charity.

---

## How to Contribute to vStacklet - You want to contribute code

### Branches and pull requests

 - `devops` is where work comes together; `main` holds the released versions, and each release is tagged (`v4.2` and so on). The older `development` and `deprecated` branches are no longer used.
 - Fork the repository, make a branch from `devops` for your change, and open your pull request against `devops`, never `main`. Releases reach `main` from `devops` after their own test round.
 - Keep one change to a pull request, and say in it what you tested and where: the pull request form lists what I look for.
 - Open an issue first for a larger change (a new option, a new component, a change to what the installer does by default), so we can agree on the approach before you build it.
 - I use [VSCode](https://code.visualstudio.com/) for development, but you can use whatever you want. The extensions I use, and the settings to add to your own VSCode settings for them, are below.
 - The code is indented with tabs, as `shfmt` formats it (Trunk runs it; see below).

### Testing your change

 - Test on a fresh server you can throw away (a virtual machine or a cloud server, snapshotted first), never on a server you depend on: the installer changes packages, the firewall and SSH.
 - Install with the options your change touches, check that they work, then run `vstacklet --rollback` and check that it ends with "Server rolled back to its recorded state." and that its line starting "differences from the record" shows nothing missing, and no package added beyond the ones it says it left in place on purpose. The rollback keeps sudo, the `vstacklet` command and its folders, and the backups on purpose; the README's item "Rollback: what it removes and what stays", under [Working with your server](https://github.com/JMSDOnline/vstacklet/tree/main#working-with-your-server-back-to-top), lists all of it.
 - Say in the pull request which releases (Debian 12, Debian 13, Ubuntu 24.04, Ubuntu 26.04), PHP versions and options you tested, and what you checked.
 - Run `bash -n` on every script you change, and shellcheck with the repository's settings (they are in `.trunk/config/.shellcheckrc`): `shellcheck -o all -e SC2154 -x -P SCRIPTDIR <file>`. Trunk runs it for you in VSCode.
 - Run the offline tests in `developer_resources`, each in turn: `for t in developer_resources/test-*.sh; do bash "$t" || echo "FAILED: $t"; done`. They replace dpkg and apt with stubs, so they change nothing on the machine and need no root.
 - Check that no password, token or key ends up on a command line, in the installer's output or in a log: the installer reads secrets from root-only files or prompts, never from its arguments.

### Modules, pins and documentation

 - The installer's functions live in `setup/lib`, one module per area. The installer loads a module only when its SHA-256 matches the list in `setup/vstacklet-server-stack.sh`: after any change to a module, run `bash developer_resources/pin-modules.sh` and commit the new list with the module. `bash developer_resources/pin-modules.sh --check` tells you whether the list is current.
 - The release table and its checks (the block between `# >>> vstacklet gate` and `# <<< vstacklet gate`) are kept identical in `setup/vstacklet.sh` and `setup/vstacklet-server-stack.sh`; change both together.
 - A change to an option or to a step every install runs updates `developer_resources/OPTIONS-4.0.md` in the same commit.
 - Every page in `docs/setup` is generated by `developer_resources/doc.awk` from the comments in the code, so change the comment, not the page, and commit the regenerated page with the code. The next section explains how the pages are made and kept current.

### Visual Studio Code Setup

#### Extensions

##### [Run on Save](https://marketplace.visualstudio.com/items?itemName=emeraldwalk.RunOnSave)

> Needed for the scripts in `developer_resources`
> - RunOnSave runs `developer_resources/onSave` on the file you save.
> - For a file whose header sets `automated_versioning: true`, it raises the version number in the header; the installer's files set it to `false`, and their versions move only at a release.
> - For a file whose header sets `automated_documentation: true`, it regenerates the file's page in the `docs` folder with `developer_resources/doc.awk`.
> - Each installer module in `setup/lib` has its own page in `docs/setup/lib` (for example `setup/lib/redis.sh` becomes `docs/setup/lib/redis.sh.md`), generated by `doc.awk` from the module's metadata header (its `@brief` is the page's summary) and the comment block directly above each function (`@description`, `@option`, `@arg`, `@param`, `@return_code`, `@example`). The section takes its title from the function line right below the block, so keep each block directly above its function and its `@name` the same as that function; `doc.awk` reports a block that sits above another function and exits with status 2. RunOnSave regenerates the page when you save; without it, run `gawk -f developer_resources/doc.awk setup/lib/redis.sh > docs/setup/lib/redis.sh.md` (`doc.awk` needs GNU awk). Commit the regenerated page with the module, and regenerate the module pins with `developer_resources/pin-modules.sh` in the same commit: the loader refuses a module whose SHA-256 is not pinned.

##### [Trunk](https://marketplace.visualstudio.com/items?itemName=trunk.io)

> Needed for the `.trunk/trunk.yaml` file in the root of the project. This is not required, but it is recommended. It runs shellcheck, shfmt, markdownlint, prettier and gitleaks on your changes, which handles the linting and formatting checks for you.

<br />

#### Visual Studio Code Settings

##### Run on Save Settings

```json
  "emeraldwalk.runonsave": {
    "commands": [
      {
        "match": ".*",
        "isAsync": false,
        "cmd": "bash \"${workspaceFolder}/developer_resources/onSave\" \"${file}\" \"${workspaceFolder}\""
      }
    ],
  }
```

##### Trunk Settings

No big setup required, just install the extension and it will do the rest.

<br />

#### Windows compatibility

You'll need to add your Git folder (Normally located at `C:/Program Files/Git` to your system environments, then restart vscode). After that replace `bash` with `git-bash` in the above codeblock.

**This also might work:**
Windows users might need to enable BASH. To do this:
 1. Go to **Settings** > **Update & Security** > **For Developers**. Check the Developer Mode radio button.
 2. And search for “*Windows Features*”
 3. Choose “*Turn Windows features on or off*”
 4. Scroll to find ***WSL***, check the box, and then install it.
 5. Once done, one has to reboot to finish installing the requested changes.
 6. Press Restart now.

<br />

### Coding Practices

#### File Header

Files should follow this example header, as the modules in `setup/lib` do: <sup>(Aids in proper formatting for associated documentation. example: [the redis module's page](https://github.com/JMSDOnline/vstacklet/blob/main/docs/setup/lib/redis.sh.md))</sup>

```bash
#!/usr/bin/env bash
##################################################################################
# <START METADATA>
# @file_name: example.sh
# @version: 4.2.0
# @description: One sentence on what the file covers.
#
# @project_name: vstacklet
#
# @path: setup/lib/example.sh
#
# @brief: The same sentence, which becomes the summary at the top of the file's page, then anything a reader of the page needs first.
#
# @save_tasks:
#  automated_versioning: false
#  automated_documentation: true
#
# @author: Jason Matthews (JMSolo), ... <add_your_name_next>
# @author_contact: https://github.com/JMSDOnline/vstacklet
#
# @license: MIT License (Included in LICENSE)
# Copyright (C) 2016-2026, Jason Matthews
# All rights reserved.
# <END METADATA>
##################################################################################
```

This allows the post process scripts in `developer_resources` to process how each file needs to be handled.

#### Function Comments

Each function is preceded directly by a comment block like this one, with nothing between the block and the function line: <sup>(Aids in proper formatting for associated documentation. example: [a function in the docs](https://github.com/JMSDOnline/vstacklet/blob/main/docs/setup/lib/redis.sh.md#vstackletredisgate))</sup>

```bash
##################################################################################
# @name: vstacklet::example::task
# @description: What the function does, when it runs, and what it changes or refuses. A long description may run over several comment lines; a line with only # starts a new paragraph.
# @arg: $1 - what the first argument is
# @option: `-example | --example` - a command-line option the function reads
# @return_code: 1 - when it fails, and why
# @example: vstacklet::example::task "value"
# @break
##################################################################################
vstacklet::example::task() {
```

Use `@noargs` or `@nooptions` when a function takes none. A short helper may go without a block; it then has no section on the page.

#### Function Naming

Functions should be named with `function_group::function_name` syntax. This makes it easier to identify where the function is being called, and what it is responsible for doing. You'll see a lot of `function_group::function_name::function_task()` throughout the vStacklet code, again, this is to keep things transparent and easy to follow as per their intended function.
