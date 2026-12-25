# The Add-ons panel

Everything LuckyStack adds to ISPConfig is collected in one menu group: System › Add-ons. The native ISPConfig items stay where they are. The group lives in a separate menu directory, so an ISPConfig update does not wipe it.

![The Add-ons group in the System menu, the new ISPConfig 3.4 design](img/panel-menu.webp)

## The ISPConfig 3.4 design {#design}

ISPConfig 3.4 has a new panel design: the main menu is on the left, search is at the top and opens with Ctrl+K, a button in the header switches between light and dark. The LuckyStack pages use its colors and change along with it.

Earlier ISPConfig versions had no dark mode, so LuckyStack added its own switch. In the new 3.4 design it is removed automatically and the native one stays.

The old look is still there: Tools › User Settings, the classic theme. Each user picks it separately, and the LuckyStack pages work in it too. Classic has no native dark mode, so LuckyStack adds its own switch to the header.

## Menu items {#items}

| Item | What it has |
|---|---|
| Server maintenance | Versions, checks, security fixes and mail reputation, updating item by item, rollback, the file change log and nginx build settings |
| Notifications | Email and Telegram, which events to send, quiet hours, a test message. More on the [Notifications and bot](notify.md) page |
| Backup / Restore | The list of snapshots, a backup at the push of a button and restoring the part you pick: databases, configs, sites, mail. More on the [Backups](backup.md) page |
| Firewall IP-rules | Which ports are open to which addresses. Replaces the native ISPConfig Firewall, where a port is opened only to all addresses at once |
| Firewall blocklist (ufw) | Block an address or a whole subnet, with a comment |
| Trusted IPs | Addresses that neither CrowdSec nor fail2ban bans: your office, your monitoring |
| Anti-scanner | Mode (off, watch, block), lists, who matched and your own exceptions. Details in [Anti-scanner](security.md#antiscan) |
| CrowdSec | Who is banned right now, for what and from where, lifting a ban |
| Fail2ban | Jail status, the list of bans, unbanning |
| Node.js / Composer | Versions, updating Composer, checking site dependencies for known vulnerabilities |
| Vhost freeze | A checkbox in the site form: manual edits to the nginx config stay after ISPConfig regenerates the site |

## Server maintenance {#maint}

The main page of the group. Tabs: Status, Update, File changes, Settings and Action log.

Besides versions and checks, the Status tab has a Security fixes and mail reputation block. It shows the same as `luckyctl cve` and `luckyctl blacklist`, with explanations and a link to the Spamhaus request form. The block is refreshed together with the server check. The panel sends no separate alert about it, findings are reported by the daily monitor.

![The Status tab: versions of LuckyStack, nginx, OpenSSL, PHP, MariaDB, ISPConfig and security checks with fix buttons](img/maint-overview.webp)

![The Security fixes and mail reputation block: nginx, OpenSSL, PHP and blacklists](img/maint-fixes.webp)

The Security block has fix buttons next to the warnings:

- "Remove write-for-all" takes write access for everyone off the files found in /etc, /usr/local and /var/www. The old permissions are saved in `/root/luckystack-backups` and can be restored from the console.
- "Jail: name" is shown for every shell user without a jail and, after a confirmation, moves the user into a jail through ISPConfig. A user script that needs the whole system stops working in a jail, so check who the user is before pressing it.

On the Update tab you tick the update items, rollback and recent jobs are there too. Before updating nginx and ISPConfig the panel makes a backup.

![The Update tab: update items, nginx rollback and recent jobs](img/maint-update.webp)

The File changes tab shows the last 20 installer steps and which config files each of them added, changed or removed. The full log and the history of one file are shown in the console with `luckyctl changes`.

![The File changes tab: which config files each step changed](img/maint-changes.webp)

On the Settings tab you change the nginx and OpenSSL branch, the build modules, hardening and the address for ISPConfig security emails. Saving only records the setting, it is applied on the next update. The Action log shows who did what, when and from which IP in all the panels of the group.

The screenshots were taken on a test server with ISPConfig 3.4.1 and the Russian interface, names, domains and addresses are replaced with sample ones.

## How the panel changes the server {#jobs}

The ISPConfig panel does not run as root and does not change anything on the server itself. Pressing a button writes a job to a table. Within a minute a service script running as root picks it up and does only actions from its allow list.

- Before running the installer, the script checks that the installer files are owned by root and nobody else can change them. Otherwise the job is rejected.
- If the installer is already running, a second job does not start.
- A backup is made before updating nginx or ISPConfig. If it fails, the update does not start.
- Each job writes its own log, it is shown in the panel, the result arrives in notifications.

## Vhost freeze {#freeze}

ISPConfig keeps the site config on its side and overwrites the file in `/etc/nginx/sites-available` every time the site is saved, manual edits are lost. With the Do not regenerate vhost checkbox your version of the config is put back after regeneration.

Where it is: Sites › Website › Options › Do not regenerate vhost.

If you change the PHP version of a frozen site, LuckyStack fixes the PHP-FPM address in your config, even if the connection changed from a socket to a port. If the address in the config was written by hand and does not look like the standard one, a warning appears in the panel and the config stays as it is.
