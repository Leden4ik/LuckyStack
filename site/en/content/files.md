# Files and logs

Code, settings, state and logs are kept separately. A LuckyStack update replaces the code and does not touch the settings.

| Path | What is there |
|---|---|
| /opt/luckystack/releases/ | Code releases, `current` points to the active one |
| /etc/luckystack/setup.conf | Settings and passwords, root-only access |
| /var/lib/luckystack/ | Markers of completed stages |
| /var/log/luckystack/ | Logs of installs, updates, file changes and panel jobs |
| /usr/local/sbin/luckyctl | The command |

`luckyctl paths` shows where everything is on a particular server.

## Logs {#logs}

| File | What is in it |
|---|---|
| /var/log/luckystack/setup.log | Detailed log of installs and updates. Passwords in it are masked. The tail of the log: `luckyctl log` |
| /var/log/luckystack/panel/job-N.log | Log of a panel job, N is the job number on the Update tab |
| /var/log/luckystack/changes.log | Which config files each installer step changed. Read it with `luckyctl changes` |
| /var/backups/server/backup.log | Log of all backup runs |
| /var/log/server-tg-bot.log | Telegram bot log |
| /var/log/nginx/ | nginx logs, sites have their own in /var/log/ispconfig/httpd/ |
| journalctl -u crowdsec | What CrowdSec bans and why |
