# What LuckyStack is

LuckyStack installs a web and mail server on nginx, PHP and ISPConfig on a clean Debian or Ubuntu. The installation runs through a wizard, after that the server is maintained from the ISPConfig panel or with the `luckyctl` command.

Install on a clean server, as root:

```
curl -fsSL https://raw.githubusercontent.com/Leden4ik/LuckyStack/main/get.sh | sudo bash
```

Source code and releases: [github.com/Leden4ik/LuckyStack](https://github.com/Leden4ik/LuckyStack).

## What LuckyStack does

After ISPConfig is installed by the usual guide, nginx comes from packages without HTTP/3 and Brotli, the firewall is not set up, there is no backup, and a panel update overwrites manual edits in its files. LuckyStack:

- builds nginx from source with HTTP/3, Brotli and zstd, or installs Apache from packages;
- installs several PHP versions, MariaDB, Redis and mail with spam filtering;
- turns on the firewall, CrowdSec, fail2ban and hardening of SSH, the kernel and PHP;
- makes a daily backup and sends notifications by email and to Telegram;
- adds an Add-ons menu group to ISPConfig: versions, checks, updates, rollback, backups, bans and notifications;
- applies its changes again after an ISPConfig update, and rolls back nginx and Roundcube with one command.

## What you get on the server

| Part | What is installed | Source |
|---|---|---|
| Web server | nginx with HTTP/3, Brotli, zstd and OpenSSL 3.5 LTS. Or Apache from packages with the ModSecurity WAF for sites with `.htaccess` | built from source or apt |
| PHP | Several FPM versions at once, from 7.4 to 8.6, the version is chosen per site | Sury |
| Databases | MariaDB latest LTS, Redis. PostgreSQL optionally | mariadb.org |
| Mail | Postfix and Dovecot, Rspamd and ClamAV, Roundcube webmail, DKIM, SPF and DMARC | apt and roundcube.net |
| Panel | ISPConfig 3.3 and the Add-ons group of 10 menu items | ispconfig.org |
| Protection | CrowdSec with ufw, fail2ban, hardening of SSH, the kernel and PHP, malware scanning | apt |
| Certificates | Let's Encrypt for sites, the panel and mail, renewed automatically | acme.sh |
| Maintenance | Daily backup, notifications by email and Telegram, checks of server health, security fixes and mail reputation, a log of file changes | own scripts |

## How it is tested

Every change is installed on a test server first. On every code push GitHub checks the scripts with ShellCheck, runs the tests, checks the PHP syntax of the panels and looks for passwords that got in by accident. Before a release, end-to-end tests create a client on the test server with a site, a database, a mailbox and a DNS zone, and check the site, mail, DNS, backup with restore, and notifications. A release is built by a script from code that passed the checks, and signed.

## Language

The console and notifications speak Russian or English, the language is chosen in the wizard. The terminal examples on these pages come from a server with the Russian interface.
