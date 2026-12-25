# The luckyctl command

Everything done with the server from the console is done with the `luckyctl` command. It works from any directory. Help for a subcommand opens with `luckyctl help <command>`. Without a command, `luckyctl` opens the main menu with the same actions.

Any command can be run once in the other language, the `--lang` key goes anywhere: `luckyctl check --lang en`.

## Commands {#commands}

| Command | What it does |
|---|---|
| install | The setup wizard. Flags `--resume`, `--only`, `--from`, `--unattended`, `--reconfigure`, `--force`, `--dry-run`, `--clean-build` |
| status | What is installed, which versions and what is waiting for an update |
| check | Health check: services, ports, certificates, backups, security, security fixes and mail reputation |
| cve | Whether security fixes are out for nginx, OpenSSL in the nginx build, PHP and Roundcube, whether Rspamd, MariaDB and CrowdSec have newer versions, whether a PHP version or the Roundcube branch has reached end of support |
| blacklist | Mail reputation: the PTR reverse record of the external IP, the IP in the Spamhaus ZEN, SpamCop, PSBL and Mailspike blacklists, mail domains in Spamhaus DBL |
| sites | How every ISPConfig site responds over https and http, plus the panel, Roundcube and phpMyAdmin, and what changed since the last check |
| changes | Which config files each installer step added, changed or deleted. `changes 5` shows the last 5 steps, `changes /etc/nginx/nginx.conf` the history of one file |
| log 100 | The last lines of the installer log |
| paths | Where the code, settings, state and log are |
| update | Update packages and reapply the LuckyStack settings. The core only after confirmation |
| rollback nginx | Bring back the previous nginx build. Running it again undoes the rollback |
| rollback roundcube | Bring back the previous Roundcube version together with the database schema |
| rollback luckystack | Bring back the previous LuckyStack release |
| backup | Make a backup now, `backup list` shows the snapshots |
| restore | Restore databases, configs, sites or mail from a snapshot |
| add-php 8.6 | Add a PHP version, it shows up in the sites' list right away |
| remove-php 8.3 | Remove a PHP version. A version that has sites on it, including sites on the default PHP, cannot be removed |
| fix-world-writable | Remove write access for everyone from files in /etc, /usr/local and /var/www. The old permissions are saved, to bring them back: `fix-world-writable --revert FILE` |
| timezone Europe/Moscow | Change the time zone in the system, PHP, MariaDB, ISPConfig and cron |
| resolvers | Show which DNS resolvers from resolv.conf answer |
| resolvers auto | Replace broken resolvers with working ones (the local named first, if there is one) |
| resolvers 1.1.1.1 77.88.8.8 | Set your own resolvers, the first three are used. `keep` stops touching resolv.conf |
| ipv6 | Current IPv6 state: in the kernel, on the interfaces, addresses, whether it works outward |
| ipv6 prefer4 | Always go out over IPv4 first, keep IPv6 on |
| ipv6 off | Disable IPv6 on the interfaces without a reboot |
| ipv6 kernel | Disable IPv6 in the kernel, a reboot is needed afterwards. Does not work in containers |
| ipv6 auto | Back to the usual mode, undoing off and kernel |
| tls | What nginx serves now: whether TLS 1.3 is in the config and UDP/443 is open for HTTP/3 |
| tls compat | TLS 1.2 only, HTTP/3 off. For when sites stop opening from some network and TLS 1.3 or QUIC is suspected. Site, panel and apps vhosts, ISPConfig templates and frozen vhosts are changed, `update` applies it again |
| tls modern | Bring back TLS 1.3 and HTTP/3, exactly the compat changes are removed |
| antiscan | Anti-scanner: mode, lists, how many matches and who matched. Details in [Anti-scanner](security.md#antiscan) |
| antiscan watch | Watch: matches with the scanner lists are only counted and logged |
| antiscan block | New connections from the listed networks are dropped, open ones are not cut |
| antiscan off | Turn off, the rules and ipset sets are removed |
| antiscan allow add 1.2.3.0/24 office | Your own exceptions, `allow del` removes one |
| ip-change 1.2.3.4 5.6.7.8 | Move the server to a new IP when the hoster gives you another one: outgoing address, interfaces, hosts, DNS and the server IP in ISPConfig, fail2ban, CrowdSec, rspamd. `--dry-run` shows what will change, `--with-env` also changes the address in site .env files |
| adopt | Add backup, notifications and protection to a server that was set up by hand |
| diagnostics | Collect an archive for troubleshooting, without passwords and keys |
| uninstall | Remove components. Data stays, with `--purge` it is removed too |
| self-update | Install the latest LuckyStack release from GitHub if the signature and checksum match. The previous release stays for a rollback |
| version | Which version is installed, where it came from, whether there is a newer one and what changed in it |

## luckyctl status {#status}

Shows what is installed on the server and which versions. Output on the test server, Russian interface, the blocks with services and database admin tools are removed:

```term
════════════════════════════════════════════════════════════════════════════════
             Состояние системы — установленные компоненты и версии
════════════════════════════════════════════════════════════════════════════════
┌─ ОС ─────────────────────────────────────────────────────────────────────────┐
│   Debian GNU/Linux 12 (bookworm)                                             │
└──────────────────────────────────────────────────────────────────────────────┘
┌─ Веб-сервер ─────────────────────────────────────────────────────────────────┐
│   nginx: 1.30.8 · active                                                     │
└──────────────────────────────────────────────────────────────────────────────┘
┌─ PHP ────────────────────────────────────────────────────────────────────────┐
│   php7.4: PHP 7.4.33 · active                                                │
│   php8.2: PHP 8.2.35 · active                                                │
│   php8.4: PHP 8.4.27 · active                                                │
│   php8.5: PHP 8.5.12 · active                                                │
│   default php → PHP 8.4.27                                                   │
└──────────────────────────────────────────────────────────────────────────────┘
┌─ Базы данных ────────────────────────────────────────────────────────────────┐
│   MariaDB: 12.3.3-MariaDB · active                                           │
│   Redis: 7.0.15 · active                                                     │
└──────────────────────────────────────────────────────────────────────────────┘
┌─ Почта / антиспам ───────────────────────────────────────────────────────────┐
│   Postfix: 3.7.11 · active                                                   │
│   Dovecot: 2.3.19.1 · active                                                 │
│   Rspamd: 4.2.3 · active                                                     │
│   ClamAV: 1.4.6 · active                                                     │
└──────────────────────────────────────────────────────────────────────────────┘
┌─ Безопасность ───────────────────────────────────────────────────────────────┐
│   CrowdSec: v1.8.2 · active                                                  │
│   UFW: active                                                                │
│   fail2ban: 2 · active                                                       │
└──────────────────────────────────────────────────────────────────────────────┘
┌─ Обновления ─────────────────────────────────────────────────────────────────┐
│   Пакетов apt к обновлению: 0                                                │
│   ISPConfig: 3.4.1 — актуальная версия                                       │
└──────────────────────────────────────────────────────────────────────────────┘
```

## luckyctl check {#check}

Checks the server item by item and writes a summary at the end.

| Mark | Meaning |
|---|---|
| ✓ | fine |
| ! | warning |
| ✗ | error |
| i | for information, not counted in the summary |

Besides services, ports, certificates and backups the check has the sections Security fixes (the same as `luckyctl cve`) and Mail reputation (the same as `luckyctl blacklist`, if mail is installed). The same check runs in the background every six hours and sends a notification when a new problem shows up. Security fixes and blacklists are reported by the monitor once a day.

Output on the test server, Russian interface, only some of the 48 items are shown:

```term
════════════════════════════════════════════════════════════════════════════════
                           Проверка здоровья сервера
════════════════════════════════════════════════════════════════════════════════
┌─ Сервисы ────────────────────────────────────────────────────────────────────┐
│   ✓ nginx (nginx): active                                                    │
│   ✓ MariaDB (mariadb): active                                                │
│   ✓ PHP-FPM 8.4 (php8.4-fpm): active                                         │
│   ✓ Postfix (postfix): active                                                │
│   ✓ CrowdSec (crowdsec): active                                              │
│   ✓ конфигурация nginx валидна (nginx -t)                                    │
└──────────────────────────────────────────────────────────────────────────────┘
┌─ Сетевые порты (LISTEN) ─────────────────────────────────────────────────────┐
│   ✓ порт 443 (web) слушается                                                 │
│   ✓ HTTP/3: nginx слушает UDP/443 (QUIC)                                     │
│   ✓ HTTP/3: UDP/443 открыт в ufw                                             │
│   ✓ чувствительные сервисы (БД/кэш) не торчат наружу (только localhost)      │
└──────────────────────────────────────────────────────────────────────────────┘
┌─ TLS-сертификаты ────────────────────────────────────────────────────────────┐
│   ✓ панель ISPConfig: валиден (87 дн.) (Let's Encrypt)                       │
│   ✓ LE server.example.com: валиден (87 дн.)                                  │
└──────────────────────────────────────────────────────────────────────────────┘
┌─ Исправления безопасности ───────────────────────────────────────────────────┐
│   ✓ nginx 1.30.8: известных уязвимостей нет (nginx.org)                      │
│   ✓ OpenSSL в nginx 3.5.9: последний в ветке 3.5                             │
│   ✓ PHP 8.4.28: последняя версия                                             │
│   ✓ Roundcube 1.7.7: последняя версия ветки 1.7                              │
│   ✓ Rspamd 4.3.1: последняя версия в репозитории                             │
└──────────────────────────────────────────────────────────────────────────────┘
┌─ Репутация почты ────────────────────────────────────────────────────────────┐
│   ✓ PTR 203.0.113.10 → server.example.com                                    │
│   ✓ IP 203.0.113.10 не в чёрных списках (4 проверено)                        │
│   ✓ почтовые домены не в Spamhaus DBL (3)                                    │
└──────────────────────────────────────────────────────────────────────────────┘
┌─ Безопасность и бэкапы ──────────────────────────────────────────────────────┐
│   ✓ ufw включён и переживёт перезагрузку                                     │
│   ! SSH: вход по паролю разрешён (надёжнее только по ключу)                  │
│   ✓ серверный бэкап (БД и конфиги) по расписанию                             │
│   ! бэкапы только на этом диске, копии вне сервера нет                       │
│   ! почта (/var/vmail) в бэкап не входит                                     │
└──────────────────────────────────────────────────────────────────────────────┘
┌─ Итог ───────────────────────────────────────────────────────────────────────┐
│   OK: 43   ВНИМАНИЕ: 5   ОШИБКА: 0                                           │
└──────────────────────────────────────────────────────────────────────────────┘
[!] Есть предупреждения (5) — посмотрите пункты с !.
```

The exit code is 0 if there are no errors, so the command can be called from your own monitoring.

## luckyctl cve and blacklist {#cve}

`luckyctl cve` checks whether security fixes and new versions are out for what is installed on the server:

- nginx is checked against the vulnerability list on nginx.org;
- OpenSSL in the nginx build against the latest release of its branch;
- PHP against the package repository and php.net;
- Roundcube against its releases on GitHub;
- for Rspamd, MariaDB and CrowdSec it checks whether their repositories have a newer version.

If something is out, the command says what to update with: `luckyctl update nginx`, `luckyctl update pkgs` or `luckyctl update security`.

A new PHP package build without security fixes is shown as a note, not a warning: the check reads the package changelog. For old PHP branches such as 7.4 it takes into account that the Sury repository backports fixes from newer versions, and shows the date of the last backport. If the Roundcube branch no longer gets fixes, like 1.6 since November 2026, the check warns about moving to 1.7. The check goes online once a day and uses the saved answer the rest of the time.

`luckyctl blacklist` checks mail reputation: whether the external IP has a PTR reverse record and the name points back to that IP, whether the IP is in the Spamhaus ZEN, SpamCop, PSBL and Mailspike lists, whether any mail domains are in Spamhaus DBL. Spamhaus does not answer queries through public DNS like 1.1.1.1, so the queries go through the local BIND. If the DNS server was not installed, this part of the check is skipped.

Both checks are part of `luckyctl check` and the panel, the daily monitor sends a notification about new findings.

```
luckyctl cve                        # fixes and new versions of server software
luckyctl blacklist                  # PTR and blacklists
```

## luckyctl sites {#sites}

Shows how every active ISPConfig site responds over https and http, plus the panel, Roundcube and phpMyAdmin. Requests go to this same server by site name, so DNS and an external firewall do not affect the result. At the end the command shows what changed since the last check. The exit code is 1 if some address does not respond or returns a 5xx error. The same check runs on every update, see [Updates](updates.md#sitecheck).

```
luckyctl sites                      # how sites respond and what changed
```

## luckyctl changes {#changes}

Every install and update step, as well as add-php, remove-php, time zone change, rollback, restore and adopt, records which config files it added (+), changed (~) or deleted (-). It watches /etc, ISPConfig files, /usr/local/sbin, /usr/local/bin, Roundcube settings and plugins, and crontab. A file rewritten with the same content does not count as a change. The log is kept since version 0.1.5 and lives in `/var/log/luckystack/changes.log`.

```
luckyctl changes                    # last 10 steps
luckyctl changes 5                  # last 5 steps
luckyctl changes /etc/nginx/nginx.conf   # history of one file
```
