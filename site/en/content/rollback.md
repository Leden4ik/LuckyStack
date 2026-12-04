# Rollback

With every nginx and Roundcube update the previous version is kept alongside. It can be brought back with a button on the Update tab or with a command. Rolling back again returns the new version.

## nginx

The previous build is kept as `/usr/sbin/nginx.backup`. Before the swap it checks your current config. If the config does not suit it, the rollback is cancelled and nginx stays as it was.

```term
# luckyctl rollback nginx
[→] Откат nginx: nginx/1.30.8 OpenSSL 3.5.9 → nginx/1.30.8 OpenSSL 4.1.0
[✓] nginx: откат выполнен, работает nginx/1.30.8 OpenSSL 4.1.0. Прошлая сборка теперь nginx/1.30.8 OpenSSL 3.5.9
```

## Roundcube

Before the webmail update the previous directory, the schema and a dump of its database are saved. If the new version changed the schema, the database is restored from the dump on rollback. If the login page does not open after the rollback, everything goes back to the new version on its own.

```term
# luckyctl rollback roundcube
[→] Откат Roundcube 1.7.7 → 1.6.22
[✓] Roundcube: откат на 1.6.22 выполнен. Следующий --update снова предложит новую версию этой ветки.
```

## LuckyStack

LuckyStack releases live in `/opt/luckystack/releases`, the last three are kept. `luckyctl rollback luckystack` switches the active release to the previous one, running it again switches back. Settings and stage markers are stored separately and do not change.

## ISPConfig and databases

ISPConfig has no second copy alongside, so a full backup of databases and configs is made before updating it. You can go back with a [restore](backup.md#restore) from the snapshot taken before the update.
