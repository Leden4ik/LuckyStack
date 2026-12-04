# Notifications and bot

The server reports what needs attention. Channels: email and Telegram, or both. It is set up in the panel: System › Add-ons › Notifications.

![The Notifications panel: channels, events, quiet hours and check thresholds](img/notify.webp)

## Events {#events}

| Event | When it is sent |
|---|---|
| monitor | A new problem in the health check, the disk is running out, a certificate expires soon, no backup for a long time, a panel job finished. Once a day at 08:00: security fixes are out for nginx, OpenSSL or PHP, the server IP or a mail domain got on a blacklist |
| backup | A backup failed |
| malware | The scanner found a suspicious file |
| login | A login to the panel or over SSH. By default only from an address nobody has logged in from for 180 days |
| digest | A daily summary at 08:00, even if everything is fine |

A message about a new problem is sent once, not on every check. During quiet hours, for example from 23:00 to 08:00, Telegram messages arrive silently, except critical ones: a failed backup, an antivirus find.

Messages come in the server language chosen in the wizard. In the notifications panel the language is changed separately: the Notification language field, Russian or English. The Telegram bot replies in the same language.

## Telegram bot {#bot}

The bot accepts commands. It only answers chats from the list in the settings. Actions that change something are confirmed with a button under the message, and each one goes into the panel log.

| Command | What it does |
|---|---|
| /status | Load, disk, memory, which services are down, when the last backup was |
| /bans | Who is banned right now in CrowdSec and fail2ban |
| /check 203.0.113.5 | Where the address is banned and why |
| /unban 203.0.113.5 | Lift the ban from an address |
| /allow 203.0.113.5 4 | Add the address to trusted for 4 hours. Without a number for a day, 0 means forever |
| /backup | Make a backup now |
| /help | List of commands |

A sample reply to /status, the numbers are made up:

```term
Server server.example.com
Uptime: 1 d 15 h, load: 0.21 0.18 0.15
Disk /: 43%, memory: 2310 of 3915 MB
Services: all running
Backup: last one 0 days ago (2026-11-07 03:30)
Reboot: not needed
```
