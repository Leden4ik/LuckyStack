# setup.conf settings

All the wizard answers are kept in `/etc/luckystack/setup.conf`. It can be edited by hand, changes are picked up on the next update. Below are the main keys, the full list with explanations is in [DOCUMENTATION.md](https://github.com/Leden4ik/LuckyStack/blob/main/DOCUMENTATION.md).

## Server {#server}

| Key | Values | What it sets |
|---|---|---|
| SERVER_FQDN | name | Full server name |
| TIMEZONE | Europe/Moscow | Time zone for the whole server |
| DNS_RESOLVERS | auto, local, keep, addresses | DNS resolvers in resolv.conf. auto changes them only if one does not answer: 127.0.0.1 (the local named), 1.1.1.1, 8.8.8.8, without named 1.1.1.1, 8.8.8.8, 9.9.9.10. Yandex 77.88.8.8 is used only if fewer than three of them answer. local always puts named first. keep leaves them alone. You can give your own addresses separated by spaces, the first three are used. The old file is kept in /var/backups/luckystack. Without the key resolv.conf is not touched |
| IPV6_MODE | auto, prefer4, off, kernel | IPv6 mode. auto: outgoing over IPv4 first only if the provider's IPv6 does not work. prefer4: always IPv4 first, IPv6 stays. off: IPv6 disabled on the network interfaces with sysctl, no reboot, ::1 on loopback stays. kernel: IPv6 disabled in the kernel (ipv6.disable=1), needs a reboot, listen [::] lines in nginx and Dovecot are commented out. In off and kernel the inet6 sections in /etc/network/interfaces are commented out, backup in /var/backups/luckystack. Going back to auto undoes it all |
| TLS_MODE | modern, compat | What nginx serves. modern: TLS 1.2 and 1.3, HTTP/3 if nginx is built with it. compat: TLS 1.2 only, HTTP/3 off. Changed with `luckyctl tls`, `luckyctl update` in compat applies it again |
| UI_LANG | ru, en | Language of the console and notifications |
| SERVER_HAS_IPV6 | y, n | Detected automatically, set only to turn IPv6 off |
| TUNE_SWAP | y, n | Create a swap file on a server with little memory |

## Web and PHP {#web}

| Key | Values | What it sets |
|---|---|---|
| WEBSERVER | nginx, apache | Web server |
| APACHE_SOURCE | distro, sury | Apache from the distribution or from Sury |
| APACHE_WAF | detect, block, off | ModSecurity WAF: detection, blocking or off |
| NGINX_CHANNEL | stable, mainline | Which nginx branch to build |
| NGINX_AUTO_VERSION | y, n | Take the latest version of the branch or the pinned one |
| OPENSSL_BRANCH | 3.5, 4.1, 4.0 | OpenSSL branch for nginx, 3.5 LTS by default |
| NGX_BROTLI, NGX_ZSTD | y, n | Brotli and zstd compression |
| NGX_QUIC_RETRY | y, n | Client address validation for HTTP/3, protects against address spoofing |
| NGX_TIGHT_TIMEOUTS | y, n | Short client timeouts |
| HTTP_IP_POLICY | landing, redirect, deny | What to serve on port 80 for the IP or a foreign name: a start page, a redirect to the server name, or nothing |
| PHP_DEFAULT | 8.4 | Default PHP version for new sites and service pages |
| PHP_CLI_DEFAULT | same as PHP_DEFAULT | What runs as the php command in the console and cron |
| NODEJS_VERSION | 24, 26, 22 | Node.js version, if Node.js is selected |

## Databases and mail {#db-mail}

| Key | Values | What it sets |
|---|---|---|
| MARIADB_SOURCE | official, debian | MariaDB from its own repository or from Debian |
| MARIADB_AUTO_VERSION | y, n | Latest LTS or the pinned version |
| INSTALL_CLAMAV | y, n | Antivirus for mail. clamd with its databases holds about 1 GB of memory, so with less than 2.8 GB of RAM the wizard offers to skip it. With less than 4 GB of RAM the databases are reloaded one at a time after an update, without a second copy in memory |
| CLAMAV_MIRROR | auto, official, URL | Where ClamAV downloads its databases from. auto: the official CDN, and if it is blocked for the server's region, the first working mirror (packages.microsoft.com/clamav, clamav-mirror.ru, mirror.truenetwork.ru/clamav). ClamAV 1.5 and newer only uses a mirror that has the database signatures. official: only the CDN. You can give the URL of your own mirror. A mirror cannot forge the databases, freshclam checks their signature |
| RC_SOURCE | upstream, debian | Where to install Roundcube from |
| RC_BRANCH | 1.7, 1.6 | Roundcube branch, 1.7 by default. Branch 1.6 gets no fixes. After a change run `luckyctl update security` |

## Access and security {#access}

| Key | Values | What it sets |
|---|---|---|
| FIREWALL | crowdsec, ufw, none | What protects the server |
| CROWDSEC_WITH_UFW | y, n | ufw with closed ports together with CrowdSec |
| ANTISCAN | off, watch, block | Anti-scanner: off (default), watch or block. Changed with `luckyctl antiscan` or in the panel |
| ANTISCAN_LISTS | scan, skipa, gov | Which lists are on, `scan skipa` by default |
| SSH_PORT | number | SSH port |
| SSH_ALLOW_IPS | space-separated IPs | Which addresses are allowed in over SSH, empty means all |
| SSH_HARDEN | y, n | Key-only login |
| ISPCONFIG_ADMIN_IPS | space-separated IPs | Which addresses can open the panel |
| ISPCONFIG_BRANCH | stable, nightly | Where ISPConfig is installed and updated from: the official release or the nightly build. After changing it, run `luckyctl update ispconfig` |
| ISPCONFIG_PANEL_PORT | number | Panel port |
| PANEL_FQDN_ONLY | y, n | Panel only by name, not by IP |
| FTP_TLS_REQUIRED | y, n | FTP only with encryption |
| SEC_SERVICE_HARDEN | y, n | systemd restrictions for nginx and MariaDB |
| SEC_DIR_LISTING | y, n | Let all system users list the website and mail folders and read website config files, n by default |
| MAIL_DKIM_LOCAL | y, n | Sign mail sent by websites with mail() with DKIM, y by default |
| SEC_AUTO_UPDATES_3RD | y, n | Automatic security updates, also from third-party repositories |

## Backup and notifications {#backup}

| Key | Values | What it sets |
|---|---|---|
| BACKUP_* | see [Backups](backup.md#settings) | Directory, time, retention, what to include, a copy on another server |
| NOTIFY_EMAIL | comma-separated addresses | Where to send emails |
| NOTIFY_TG_TOKEN | token | Telegram bot token |
| NOTIFY_TG_CHATS | space-separated ids | Chats to send to and to accept commands from |
| NOTIFY_QUIET | 23:00-08:00 | Quiet hours |
