# Security

## Supported versions

| Version | Supported |
| ------- | --------- |
| The latest 4.x release | Yes |
| Earlier 4.x releases | Update to the latest release: `vstacklet --check_update` |
| 3.x | No. A 3.x server cannot be upgraded in place; see the README's [3.x question](https://github.com/JMSDOnline/vstacklet/blob/main/README.md#faq-back-to-top) |

Fixes are made on the `devops` branch and reach `main` in the next release.

## Reporting a vulnerability

Please report it privately, through the repository's [private vulnerability reporting form](https://github.com/JMSDOnline/vstacklet/security/advisories/new), not in a public issue. The form needs a GitHub account; only I see the report.

Please include:

- the vStacklet version (`vstacklet -V`), the release and the architecture;
- the options the server was installed with;
- what an attacker can do, and the steps or requests that show it;
- whether it needs an account on the server, or works from outside.

Leave out real passwords, tokens and keys; describe them instead.

I will confirm the report, work on a fix in private, and credit you in the release notes unless you would rather not be named. Please keep it private until the fix is released.

## Scope

In scope: the installer, the bootstrap, the rollback and the backups in this repository, and the configuration they write (Nginx, PHP-FPM, the databases, the firewall, fail2ban and the optional components). Out of scope: problems in the packages vStacklet installs from Debian, Ubuntu or a vendor's repository (report those upstream), and the 3.x helper tools in `bin`, which are frozen.
