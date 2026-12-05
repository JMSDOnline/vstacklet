<!-- Open this pull request against the devops branch, not main. CONTRIBUTING.md explains the branches and the checks. Never paste a password, token or key here. -->

## What this changes

<!-- What the change does and why. Link the issue it answers, if there is one. -->

## How I tested it

<!-- On a fresh server you can throw away. Fill in what you ran; leave out what you did not. -->

- Releases: <!-- Debian 12, Debian 13, Ubuntu 24.04, Ubuntu 26.04; amd64 or arm64 -->
- PHP version and options used: <!-- for example: -nginx -php 8.4 -mariadb -wp -->
- What I checked after the install:
- `vstacklet --rollback` afterwards: <!-- paste the rollback's line that starts "differences from the record" and its last line, which should read "Server rolled back to its recorded state." -->

## Checklist

- [ ] The branch is based on `devops` and this pull request targets `devops`.
- [ ] `bash -n` and shellcheck with the repository's settings (`shellcheck -o all -e SC2154 -x -P SCRIPTDIR`) pass on every script I changed.
- [ ] The offline tests pass: `for t in developer_resources/test-*.sh; do bash "$t" || echo "FAILED: $t"; done` prints no FAILED line.
- [ ] If I changed a module in `setup/lib`, I ran `bash developer_resources/pin-modules.sh` and committed the new pins with it.
- [ ] If I changed a comment block or a file header, I regenerated its page in `docs/setup` with `doc.awk` and committed it.
- [ ] If the change adds a file or package the installer puts on the server, the rollback and the backups know about it.
- [ ] If I changed an option or a step every install runs, I updated `developer_resources/OPTIONS-4.0.md`.
- [ ] No password, token or key appears on a command line, in the installer's output or in a log.
- [ ] The README says what changed for users, if anything did.
