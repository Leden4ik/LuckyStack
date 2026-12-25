# Настройки setup.conf

Все ответы мастера хранятся в файле `/etc/luckystack/setup.conf`. Его можно править руками, изменения подхватываются при следующем обновлении. Ниже основные ключи, полный список с пояснениями в [DOCUMENTATION.md](https://github.com/Leden4ik/LuckyStack/blob/main/DOCUMENTATION.md).

## Сервер {#server}

| Ключ | Значения | Что задаёт |
|---|---|---|
| SERVER_FQDN | имя | Полное имя сервера |
| TIMEZONE | Europe/Moscow | Часовой пояс для всего сервера |
| DNS_RESOLVERS | auto, local, keep, адреса | DNS-резолверы в resolv.conf. auto меняет их, только если какой-то не отвечает: 127.0.0.1 (свой named), 1.1.1.1, 8.8.8.8, без named 1.1.1.1, 8.8.8.8, 9.9.9.10. Яндекс 77.88.8.8 ставится, только если из них отвечают меньше трёх. local ставит named первым всегда. keep не трогает. Можно дать свои адреса через пробел, используются первые три. Прежний файл сохраняется в /var/backups/luckystack. Если ключа нет, resolv.conf не трогается |
| IPV6_MODE | auto, prefer4, off, kernel | Режим IPv6. auto: наружу по IPv4 первым, только если IPv6 у хостера не работает. prefer4: всегда IPv4 первым, IPv6 остаётся. off: IPv6 выключен на сетевых интерфейсах через sysctl, без перезагрузки, ::1 на loopback остаётся. kernel: IPv6 выключен в ядре (ipv6.disable=1), нужна перезагрузка, строки listen [::] в nginx и Dovecot закомментированы. В off и kernel секции inet6 в /etc/network/interfaces закомментированы, бэкап в /var/backups/luckystack. Возврат в auto откатывает всё |
| TLS_MODE | modern, compat | Что отдаёт nginx. modern: TLS 1.2 и 1.3, HTTP/3, если nginx собран с ним. compat: только TLS 1.2, HTTP/3 выключен. Меняется командой `luckyctl tls`, `luckyctl update` в compat применяет его заново |
| UI_LANG | ru, en | Язык консоли и уведомлений |
| SERVER_HAS_IPV6 | y, n | Определяется сам, задаётся только чтобы отключить IPv6 |
| TUNE_SWAP | y, n | Создать swap-файл на сервере с малой памятью |

## Веб и PHP {#web}

| Ключ | Значения | Что задаёт |
|---|---|---|
| WEBSERVER | nginx, apache | Веб-сервер |
| APACHE_SOURCE | distro, sury | Apache из дистрибутива или от Sury |
| APACHE_WAF | detect, block, off | WAF ModSecurity: наблюдение, блокировка или выключен |
| NGINX_CHANNEL | stable, mainline | Какую ветку nginx собирать |
| NGINX_AUTO_VERSION | y, n | Брать последнюю версию ветки или закреплённую |
| OPENSSL_BRANCH | 3.5, 4.1, 4.0 | Ветка OpenSSL для nginx, по умолчанию 3.5 LTS |
| NGX_BROTLI, NGX_ZSTD | y, n | Сжатие Brotli и zstd |
| NGX_QUIC_RETRY | y, n | Проверка адреса клиента для HTTP/3, защита от подмены адреса |
| NGX_TIGHT_TIMEOUTS | y, n | Короткие таймауты клиентов |
| HTTP_IP_POLICY | landing, redirect, deny | Что отдавать на порт 80 по IP или чужому имени: стартовую страницу, переадресацию на имя сервера или ничего |
| PHP_DEFAULT | 8.4 | Версия PHP по умолчанию для новых сайтов и служебных страниц |
| PHP_CLI_DEFAULT | как PHP_DEFAULT | Что запускается командой php в консоли и cron |
| NODEJS_VERSION | 24, 26, 22 | Версия Node.js, если он выбран |

## Базы и почта {#db-mail}

| Ключ | Значения | Что задаёт |
|---|---|---|
| MARIADB_SOURCE | official, debian | MariaDB из её репозитория или из Debian |
| MARIADB_AUTO_VERSION | y, n | Последняя LTS или закреплённая версия |
| INSTALL_CLAMAV | y, n | Антивирус для почты. clamd с базами держит около 1 ГБ памяти, поэтому при RAM меньше 2,8 ГБ мастер предлагает от него отказаться. При RAM меньше 4 ГБ базы после обновления перезагружаются по очереди, без второй копии в памяти |
| CLAMAV_MIRROR | auto, official, адрес | Откуда качать базы ClamAV. auto: официальный CDN, а если он закрыт для региона сервера, первое рабочее зеркало (packages.microsoft.com/clamav, clamav-mirror.ru, mirror.truenetwork.ru/clamav). ClamAV 1.5 и новее берёт только зеркало с подписями баз. official: только CDN. Можно дать адрес своего зеркала. Подменить базы зеркало не может, freshclam проверяет их подпись |
| RC_SOURCE | upstream, debian | Откуда ставить Roundcube |
| RC_BRANCH | 1.7, 1.6 | Ветка Roundcube, по умолчанию 1.7. Ветка 1.6 не получает исправлений. После смены нужен `luckyctl update security` |

## Доступ и защита {#access}

| Ключ | Значения | Что задаёт |
|---|---|---|
| FIREWALL | crowdsec, ufw, none | Чем защищаться |
| CROWDSEC_WITH_UFW | y, n | ufw с закрытыми портами вместе с CrowdSec |
| ANTISCAN | off, watch, block | Антисканер: выключен (по умолчанию), наблюдение или блок. Меняется командой `luckyctl antiscan` или в панели |
| ANTISCAN_LISTS | scan, skipa, gov | Какие списки включены, по умолчанию `scan skipa` |
| SSH_PORT | число | Порт SSH |
| SSH_ALLOW_IPS | IP через пробел | С каких адресов пускать по SSH, пусто значит со всех |
| SSH_HARDEN | y, n | Вход только по ключу |
| ISPCONFIG_ADMIN_IPS | IP через пробел | С каких адресов открывается панель |
| ISPCONFIG_BRANCH | stable, nightly | Откуда ставить и обновлять ISPConfig: официальный выпуск или ночная сборка. После смены выполните `luckyctl update ispconfig` |
| ISPCONFIG_PANEL_PORT | число | Порт панели |
| PANEL_FQDN_ONLY | y, n | Панель только по имени, не по IP |
| FTP_TLS_REQUIRED | y, n | FTP только с шифрованием |
| SEC_SERVICE_HARDEN | y, n | Ограничения systemd для nginx и MariaDB |
| SEC_DIR_LISTING | y, n | Оставить всем пользователям системы просмотр папок сайтов и почты и чтение файлов настроек сайтов, по умолчанию n |
| MAIL_DKIM_LOCAL | y, n | Подписывать DKIM письма, которые сайты отправляют через mail(), по умолчанию y |
| SEC_AUTO_UPDATES_3RD | y, n | Автообновления безопасности и из сторонних репозиториев |

## Бэкап и уведомления {#backup}

| Ключ | Значения | Что задаёт |
|---|---|---|
| BACKUP_* | см. [Бэкапы](backup.md#settings) | Каталог, время, срок хранения, что включать, копия на другой сервер |
| NOTIFY_EMAIL | адреса через запятую | Куда слать письма |
| NOTIFY_TG_TOKEN | токен | Токен бота Telegram |
| NOTIFY_TG_CHATS | id через пробел | Чаты, куда слать и от кого принимать команды |
| NOTIFY_QUIET | 23:00-08:00 | Тихие часы |
