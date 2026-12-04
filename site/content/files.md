# Файлы и журналы

Код, настройки, состояние и журналы лежат раздельно. Обновление LuckyStack заменяет код и не трогает настройки.

| Путь | Что там |
|---|---|
| /opt/luckystack/releases/ | Выпуски кода, `current` указывает на рабочий |
| /etc/luckystack/setup.conf | Настройки и пароли, доступ только у root |
| /var/lib/luckystack/ | Отметки пройденных этапов |
| /var/log/luckystack/ | Журналы установки, обновлений, изменений файлов и заданий панели |
| /usr/local/sbin/luckyctl | Команда |

Где всё лежит на конкретном сервере, показывает `luckyctl paths`.

## Журналы {#logs}

| Файл | Что в нём |
|---|---|
| /var/log/luckystack/setup.log | Подробный журнал установки и обновлений. Пароли в нём замаскированы. Хвост журнала: `luckyctl log` |
| /var/log/luckystack/panel/job-N.log | Журнал задания из панели, N это номер задания на вкладке Обновление |
| /var/log/luckystack/changes.log | Какие файлы настроек менял каждый шаг установщика. Читать командой `luckyctl changes` |
| /var/backups/server/backup.log | Журнал всех запусков бэкапа |
| /var/log/server-tg-bot.log | Журнал бота Telegram |
| /var/log/nginx/ | Журналы nginx, у сайтов свои в /var/log/ispconfig/httpd/ |
| journalctl -u crowdsec | Что и за что банит CrowdSec |
