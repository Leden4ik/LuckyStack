# Backups

Every night a snapshot is taken: a dump of all databases, `/etc` and the ISPConfig configs. Optionally the snapshot includes sites and mail. Old snapshots are deleted by age, the last three always stay.

## Settings {#settings}

| Setting | Default | Notes |
|---|---|---|
| BACKUP_DIR | /var/backups/server | A separate directory. System directories, /var/www and /var/vmail cannot be chosen, this protects against accidental deletion |
| BACKUP_TIME | 03:30 | Start time |
| BACKUP_RETENTION_DAYS | 7 | How many days to keep |
| BACKUP_INCLUDE_WWW | n | Include site files |
| BACKUP_INCLUDE_MAIL | n | Include mailboxes. The wizard offers to turn it on |
| ISPC_SITE_BACKUPS | asks | Daily site backups by ISPConfig itself (Sites › site › Backup). Asked during an update, the default answer is no. If turned off on purpose (n), the check shows it as a note |
| BACKUP_REMOTE_TYPE | none | A copy on another server: rsync over SSH or rclone to S3, B2 and SFTP |

## Commands {#commands}

```
luckyctl backup                     # take a snapshot now
luckyctl backup list                # list snapshots
luckyctl restore                    # pick a snapshot and what to restore
```

The backup is made by the `/usr/local/sbin/server-backup.sh` script. It works without LuckyStack too, so a snapshot can be restored on a new server.

## Restoring {#restore}

By default only databases from the latest snapshot are restored. Everything else is chosen explicitly:

```
server-backup.sh --restore 20261107-033000 --db --etc
server-backup.sh --restore --all --yes
```

> [!warn]
> Restoring overwrites the current data. Take a fresh snapshot before it, in case the wrong one is picked.

Site files are restored together with the protection ISPConfig puts on their directories, there is no need to remove it by hand.

![The Backup / Restore panel: schedule, a copy on another server and restoring from the list of snapshots](img/backup.webp)

## Coming next {#next}

A copy on a second server in append-only mode: the server adds new snapshots but cannot delete or rewrite old ones. Then even a compromised server cannot destroy its own backups.
