# Updates

Updating from the panel and with `luckyctl update` follows the same path. By default packages and the LuckyStack settings are updated, the core is not touched. After an update from the console the panel refreshes its data and checks within a couple of minutes.

## Order {#steps}

1. Backup. Made only if the core is selected. If the backup fails, the update does not start.
2. Core: the nginx build, the ISPConfig updater. The new nginx checks your config before the swap.
3. LuckyStack changes: everything the ISPConfig updater overwrote is applied again.
4. Report: the result goes to Telegram and email, the log is in the panel.

## What is always updated {#always}

- System packages through apt.
- Automatic security updates, sysctl, fail2ban, config permissions.
- ISPConfig templates: HTTP/2, TLS 1.3 and HTTP/3 for the panel and sites.
- Access restriction by IP: the panel only by server name, phpMyAdmin only from your own addresses.
- All panels of the Add-ons group and registration of PHP versions in ISPConfig.
- PHP metapackages such as php-mysql are pinned to their branch, so `apt full-upgrade` does not pull in a whole new PHP branch.
- Where ClamAV downloads its databases from: if the official CDN is blocked for the server's region, a working mirror is used (CLAMAV_MIRROR), the databases are downloaded and the antivirus is started.

Each item can be run any number of times. If everything is already in place, the item says so and changes nothing.

On Ubuntu, while apt upgrades openssh-server, SSH does not accept new connections for a few seconds: the package restarts the service. Open sessions are not dropped, and the update goes on. If you could not connect at that moment, wait a little and try again.

## Checking sites before and after {#sitecheck}

Before the first step the update records how the panel, Roundcube, phpMyAdmin and every ISPConfig site respond over https and http, and after all steps it asks them again. If an address stopped responding or returns a 5xx or a 4xx error instead of a page, this goes into the update summary as an error: into the job log in the panel and into the notification. Such addresses are rechecked several times, because services may still be restarting.

If nginx was rebuilt this time and the update runs from the console, the check offers to bring back the previous build right away. Addresses that were already down before the update do not count as errors.

To turn the check off: `UPDATE_SITECHECK=n`. [luckyctl sites](luckyctl.md#sites) does the same by hand.

## The core only on request {#core}

Rebuilding nginx and updating ISPConfig happen only if they were ticked in the panel or confirmed in the console. The MariaDB root password and the main service configs are not touched during an update.

```
luckyctl update                     # asks what to update
luckyctl update --dry-run           # show the plan without changing anything
luckyctl update pkgs security       # only these items, no questions
luckyctl update nginx ispconfig     # update the core without questions
```

Items: `pkgs`, `security`, `confcustom`, `tuning`, `mail`, `certs`, `rcplugins`, `backup`, `notify`, `nginx`, `ispconfig`.

## Update log {#log}

A job log from the panel (Add-ons › Server maintenance › job 156), Russian interface, shortened:

```term
                           Режим обновления / патчей
[i] Ядро — nginx (пересборка) и ISPConfig (офиц. апдейтер) — обновляется ТОЛЬКО по явному запросу.
[i] Пароль root MariaDB и базовые конфиги служб НЕ трогаются.
[→] Обновление: Модернизация vhost панели/apps (http2/http3)
[i] vhost панели/apps уже современны (http2 on; + TLSv1.3) — изменений нет.
[i] UFW: UDP для QUIC/HTTP3 — панель 3333 только с 198.51.100.7 198.51.100.8, apps 3331 всем.
[→] Обновление: Регистрация версий PHP в ISPConfig
[✓] Версии PHP в ISPConfig: добавлено 0, синхронизировано 4.
[→] Обновление: Расширение firewall ISPConfig (IP-ограничения портов)
[i] В панель Firewall засеяно правил-источников: 5 (SSH/панель/MySQL). Существующие не тронуты.
[✓] Firewall ISPConfig расширен: модуль «Firewall IP-rules» (отдельные поля) + плагин (before.rules).
[→] Обновление: Заморозка vhost (галочка «Не обновлять vhost»)
[✓] Заморозка vhost развёрнута: галочка у сайта + плагин (restore frozen-vhost после регенерации).
[→] Обновление: Панель CrowdSec (активные баны + снятие)
[✓] Панель CrowdSec развёрнута (меню «Дополнения» → CrowdSec; кэш решений + очередь снятия + cron).
[→] Обновление: Composer (глобально)
[i] Composer уже установлен: Composer version 2.11.1 2026-10-30 14:52:10
...
```

| Mark | Meaning |
|---|---|
| [→] | start of a step |
| [✓] | done |
| [i] | note |
| [!] | warning |
| [✗] | error |

> [!note]
> One failed step does not stop the rest. If, for example, the new Roundcube version did not download, the other steps still run, and the summary says which step failed. It can be rerun on its own.

## Updating LuckyStack {#self-update}

The LuckyStack code is updated separately from the server. `luckyctl version` shows which version is installed, whether there is a newer one and what changed in it, `luckyctl self-update` installs the new one.

Every release is signed. The GitHub release has the archive, a SHA256SUMS file with the checksum and a signature for it. Before installing, the server checks the signature with the key from the version already installed, using ssh-keygen, then the archive checksum and that the version inside matches the release number. If anything does not match, the update stops and nothing changes.

The new version is installed next to the old one, `luckyctl rollback luckystack` goes back. The server settings do not change in the process, new things for the server itself are applied by `luckyctl update`. What changed in each version is in the [changelog](https://github.com/Leden4ik/LuckyStack/blob/main/CHANGELOG.md).

```
luckyctl version                    # what is installed and whether there is a newer one
luckyctl self-update                # install the latest release
luckyctl rollback luckystack        # go back to the previous one
```

> [!warn]
> Releases before 0.1.6 have no signed archive, self-update does not install them. Such a release is installed without signature checking: `SELF_UPDATE_REF=v0.1.5 SELF_UPDATE_ALLOW_UNSIGNED=y luckyctl self-update`.
