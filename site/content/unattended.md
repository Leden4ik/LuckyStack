# Установка без вопросов

Для нескольких серверов ответы мастера можно записать в файл один раз:

1. Поставьте код без мастера: `bash server-setup.sh --install-code`.
2. Положите `setup.conf` в `/etc/luckystack/` с правами 600.
3. Запустите установку с ключом `--unattended`.

Всё, чего нет в файле, берётся по умолчанию. Пароли генерируются и сохраняются в тот же файл.

```
# /etc/luckystack/setup.conf
SERVER_FQDN='server.example.com'
TIMEZONE='Europe/Moscow'
WEBSERVER='nginx'
NGINX_CHANNEL='stable'
OPENSSL_BRANCH='3.5'
PHP_VERSIONS='8.2 8.4 8.5'
PHP_DEFAULT='8.4'
FIREWALL='crowdsec'
CROWDSEC_WITH_UFW='y'
SSH_PORT='2222'
SSH_ALLOW_IPS='198.51.100.7 198.51.100.8'
ISPCONFIG_ADMIN_IPS='198.51.100.7 198.51.100.8'
ISPCONFIG_PANEL_PORT='3333'
BACKUP_TIME='03:30'
BACKUP_RETENTION_DAYS='14'
NOTIFY_EMAIL='admin@example.org'
```

```
luckyctl install --unattended
```

Все ключи перечислены на странице [Настройки setup.conf](config.md).
