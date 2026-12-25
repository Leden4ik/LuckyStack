<p align="center"><img src="docs/img/logo.svg" alt="" width="96"></p>
<h1 align="center">LuckyStack</h1>
<p align="center">Сервер хостинга на ISPConfig одной командой и помощь с его обслуживанием потом.</p>
<p align="center"><a href="README.md">English</a> | <b>Русский</b></p>
<p align="center"><a href="https://luckystack.luckyman.name/docs/">Документация</a> · <a href="GETTING-STARTED.md">Первые шаги</a> · <a href="CHANGELOG.md">Изменения</a></p>
<p align="center">
  <a href="https://github.com/Leden4ik/LuckyStack/releases/latest"><img src="https://img.shields.io/github/v/release/Leden4ik/LuckyStack?label=%D0%B2%D0%B5%D1%80%D1%81%D0%B8%D1%8F&color=ffb347" alt="Последний выпуск"></a>
  <img src="https://img.shields.io/badge/Debian-12%20%7C%2013-7fd3ff" alt="Debian 12, 13">
  <img src="https://img.shields.io/badge/Ubuntu-22.04%2B-7fd3ff" alt="Ubuntu 22.04+">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-5b6790" alt="MIT"></a>
</p>

```bash
curl -fsSL https://raw.githubusercontent.com/Leden4ik/LuckyStack/main/get.sh | sudo bash
```

![Установка: язык, меню, мастер, этапы и итог](docs/img/install-ru.gif)

На записи демо-прогон (`--dry-run`), часть вопросов мастера вырезана. Настоящая установка идёт дольше:
nginx собирается прямо на сервере.

Установщик сервера хостинга на ISPConfig. Ставит nginx, PHP, MariaDB, почту, DNS,
FTP, сертификаты и саму панель, а потом остаётся на сервере и помогает его
обслуживать: обновлять, бэкапить, следить за безопасностью.

Начиналось всё с гайда HowtoForge «The Perfect Server», по которому я руками
собирал серверы. Руками долго, и каждый раз что-то забываешь, поэтому гайд
превратился в пошаговый мастер. Потом к нему обросли дополнения, без которых мне
уже неудобно жить: панель обслуживания прямо в ISPConfig, уведомления в Telegram,
CrowdSec, бэкапы с восстановлением из панели и так далее.

Документация с примерами: https://luckystack.luckyman.name/docs/

Консоль говорит по-русски и по-английски: язык спрашивается при первом запуске
мастера, а любую команду можно запустить с `--lang en`. Уведомления тоже можно
получать на английском (Дополнения → Уведомления → Язык уведомлений).

## Что ставится

- nginx, собранный из исходников: HTTP/3, Brotli и zstd, свежий OpenSSL. Профиль
  сборки выбирается в мастере, можно отметить модули вручную.
- PHP нескольких версий сразу (7.4–8.6 из репозитория Sury), FPM и OPcache.
- MariaDB из официального репозитория или из пакетов системы, Redis по желанию.
- Почта: Postfix, Dovecot, Rspamd, ClamAV, Roundcube.
- DNS на BIND, FTP на PureFTPd с квотами.
- Сертификаты Let's Encrypt, в том числе настоящий сертификат для имени самого
  сервера (панель и почта).
- Защита: CrowdSec или UFW, fail2ban, проверка на вредоносные файлы.
- Monit, Node.js, phpMyAdmin, PostgreSQL с pgAdmin по желанию.
- ISPConfig, по умолчанию официальный выпуск, можно выбрать ночную сборку.

Всё, кроме основы, включается галочками в мастере.

Веб-сервер на выбор: nginx, который я собираю из исходников, или Apache из пакетов, если
сайтам нужен .htaccess. Для Apache сделано то же усиление, что для nginx, плюс WAF на
ModSecurity с правилами OWASP CRS. По умолчанию WAF только наблюдает и пишет в журнал.

## Что сверху

- Панель обслуживания в ISPConfig: обновления по пунктам, бэкап перед обновлением
  ядра, откат nginx и Roundcube, проверка здоровья сервера, кнопки для исправления
  найденных проблем.
- Уведомления на почту и в Telegram. Из бота можно разрешить IP (`/allow`)
  и посмотреть, где он забанен (`/check`).
- Панели CrowdSec и fail2ban: кто забанен, снять бан, список доверенных IP.
- Бэкапы по таймеру и восстановление из панели.
- Заморозка vhost: правки в конфиге сайта не пропадают, когда ISPConfig его
  перегенерирует.
- Автотюнинг MariaDB, PHP и Postfix под память сервера.

<picture>
  <source media="(prefers-color-scheme: light)" srcset="https://luckystack.luckyman.name/img/maint-overview-light.webp">
  <img src="https://luckystack.luckyman.name/img/maint-overview-dark.webp" alt="Панель обслуживания: версии и проверки безопасности с кнопками исправления" width="720">
</picture>

<picture>
  <source media="(prefers-color-scheme: light)" srcset="https://luckystack.luckyman.name/img/crowdsec-light.webp">
  <img src="https://luckystack.luckyman.name/img/crowdsec-dark.webp" alt="Панель CrowdSec: кто забанен, за что, и кнопка снятия бана" width="720">
</picture>

## Требования

- Чистый Debian 12 или 13, Ubuntu 22.04 или новее.
- root.
- От 2 ГБ памяти (nginx собирается на месте) и пара гигабайт на диске.
- Имя сервера вида `server1.example.com` с A-записью на IP сервера.

Установщик рассчитан на чистую систему. Если на сервере уже что-то работает,
он это заметит и предложит безопасные варианты.

## Как поставить

Проще всего одной командой:

```bash
curl -fsSL https://raw.githubusercontent.com/Leden4ik/LuckyStack/main/get.sh | sudo bash
```

Она скачивает последний выпуск, проверяет его подпись и контрольную сумму и
запускает установщик. Если подпись не сходится, ничего не ставится.

Или вручную:

```bash
curl -L https://github.com/Leden4ik/LuckyStack/archive/refs/heads/main.tar.gz | tar xz
cd LuckyStack-main
sudo bash server-setup.sh
```

Откроется меню, дальше мастер спросит всё по порядку. Сначала установщик
копирует себя в `/opt/luckystack` и дальше работает уже оттуда.

Если хочется сначала посмотреть, что он будет делать, есть демо-прогон,
который ничего не меняет:

```bash
sudo bash server-setup.sh --dry-run
```

Сборка nginx и первая загрузка баз ClamAV идут долго, это нормально.
Что происходит, видно в журнале: `tail -f /var/log/luckystack/setup.log`.

## Как пользоваться потом

После установки всё делается командой `luckyctl`. Просто `luckyctl` открывает
то же меню, а для частых дел есть команды:

```bash
luckyctl status                # что стоит и каких версий
luckyctl check                 # проверка здоровья сервера
luckyctl cve                   # не вышли ли исправления безопасности для nginx и PHP
luckyctl blacklist             # не попали ли IP и почтовые домены в чёрные списки
luckyctl sites                 # как отвечают все сайты и панель
luckyctl changes               # какие файлы менял установщик и когда
luckyctl update                # обновить пакеты и заново наложить наши настройки
luckyctl update nginx          # пересобрать nginx на свежую версию
luckyctl rollback nginx        # вернуть прошлую сборку nginx
luckyctl backup                # сделать бэкап сейчас
luckyctl add-php 8.4           # доставить версию PHP
luckyctl log                   # хвост журнала
luckyctl help                  # все команды
```

Большую часть того же можно сделать из панели ISPConfig, в меню «Дополнения».

## Где что лежит

```
/opt/luckystack/current          код рабочего выпуска (прошлые рядом, для отката)
/etc/luckystack/setup.conf       ответы мастера и пароли, только для root
/var/lib/luckystack/setup.state  какие этапы пройдены
/var/log/luckystack/setup.log    журнал
```

В `setup.conf` лежат сгенерированные пароли, его никуда не выкладывайте.

После установки на экране будут все доступы. Пароль `admin` от панели ISPConfig
смените сразу.

## Если что-то пошло не так

Если этап упал, установщик покажет последние строки журнала и предложит повторить,
пропустить или выйти. Продолжить потом можно с того же места: `luckyctl install --resume`.

Если сборка nginx падает раз за разом, помогает чистая сборка без остатков
прошлых попыток: `luckyctl install --clean-build --only webserver`.

Подробно про все ключи, этапы и настройки написано в
[DOCUMENTATION.md](DOCUMENTATION.md), про первые шаги после установки в
[GETTING-STARTED.md](GETTING-STARTED.md).

Страницы сайта с документацией лежат в site/content, английские в
site/en/content. Собираются командой `node site/build.mjs каталог`.

## Важно

Скрипт ставит пакеты и меняет системные настройки: fstab, firewall, systemd,
конфиги служб. Перед боевым сервером лучше прогнать его на тестовом.

## Версии и обновление

Каждая версия выходит релизом на GitHub, что в ней поменялось, написано в
[CHANGELOG.md](CHANGELOG.md). Узнать, что стоит и есть ли новее, и обновиться:

```bash
luckyctl version
luckyctl self-update
```

Обновление ставит новую версию рядом со старой, вернуться можно командой
`luckyctl rollback luckystack`. Настройки сервера оно не трогает, то новое, что
касается самого сервера, применяет `luckyctl update`.

## Лицензия

MIT, полный текст в [LICENSE](LICENSE). Пользуйтесь, меняйте и встраивайте куда
угодно, только сохраните строку с копирайтом.
