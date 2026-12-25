# Setup wizard

The wizard asks its questions in order, writes the answers to a settings file and only then starts installing. Nothing on the server changes until the final confirmation.

The first question is the language: Russian or English. The choice is saved in `setup.conf` (the `UI_LANG` key), and every `luckyctl` command then speaks it. The ISPConfig panels follow the language of the ISPConfig user, which is set in the panel itself.

## What a question looks like

Each question is a box with options. The default option is in square brackets, Enter picks it. Wizard output on the test server, Russian interface:

```term
┌─ Какую версию nginx собирать ────────────────────────────────────────────────┐
│ 1) stable — проверенная стабильная (рекомендуется)                           │
│ 2) mainline — новее, свежие возможности (чуть менее обкатана)                │
└──────────────────────────────────────────────────────────────────────────────┘
Ваш выбор [1]: 1

┌─ Какой OpenSSL собирать с nginx ─────────────────────────────────────────────┐
│ 1) 3.5 LTS — поддержка до апреля 2030 (рекомендуется)                        │
│ 2) 4.1 — самая новая, поддержка до ноября 2027                               │
│ 3) 4.0 — поддержка до мая 2027                                               │
└──────────────────────────────────────────────────────────────────────────────┘
Ваш выбор [1]: ▍
```

## Questions

Questions come in groups. If a part is not selected, the questions about it are skipped.

| Question | Default | Notes |
|---|---|---|
| Server name and time zone | from the system | The full name with an A record. If the hosting provider already set a name, the wizard fills it in. The time zone is set at once in the system, PHP, MariaDB and ISPConfig |
| DNS resolvers | working ones | Asked only if a resolver in resolv.conf does not answer. You can replace them with working ones, give your own addresses or leave them alone |
| IPv6 | as usual | Asked only if the server has an IPv6 address. You can always go over IPv4 first, disable IPv6 on the interfaces or in the kernel |
| Install profile | Web + mail | Minimal, Web + mail, Full or Custom. A profile pre-selects components, they can be adjusted |
| Web server | nginx | nginx is built from source with HTTP/3 and Brotli. Apache is installed from packages, understands `.htaccess` and has a WAF. For Apache the wizard then asks where to install it from and which WAF mode to use, see [Apache](apache.md) |
| nginx branch | stable | mainline gets new features earlier |
| nginx feature set | Recommended | HTTP/3, Brotli, zstd and speedups. Full adds traffic statistics, in Custom the modules are picked by hand |
| OpenSSL branch | 3.5 LTS | 3.5 is supported until April 2030, 4.1 until November 2027, 4.0 until May 2027 |
| PHP versions | 8.4 and the system version | Several can be selected, plus the default one. Another version is added later with `luckyctl add-php` |
| Server components | per profile | Mail, antispam, DNS, FTP, phpMyAdmin, PostgreSQL, Node.js |
| Attack protection | CrowdSec and ufw | CrowdSec with shared attacker lists and ufw with ports closed by default |
| Panel port | 8080 | Any free port. The panel opens only by the server name, by IP it is closed |
| Panel access by IP | empty | Your static IPs separated by spaces. Empty means the panel is open to all addresses |
| SSH port | current | Enter keeps the port SSH runs on now. A new port is switched on at the very end, with protection against losing access |
| ISPConfig version | stable | Stable is the official release. Nightly is a build from git made every night: fixes arrive there earlier, and so do bugs. If the server is already on nightly, Enter keeps it |
| Where to install Roundcube from | developers' site, branch 1.7 | This version can be rolled back. Branch 1.6 gets no fixes since November 2026. The Debian package is older and updates with the system |
| Backup and notifications | backup at 03:30 | Directory, retention, email and Telegram for notifications |

## Summary before installing

After the questions the wizard saves the answers to `/etc/luckystack/setup.conf`, shows a summary and asks whether to start the installation. If you answer no, nothing changes on the server. To change an answer, run `luckyctl install` again.
