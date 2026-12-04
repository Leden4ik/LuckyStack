# Unattended install

For several servers the wizard answers can be written to a file once:

1. Install the code without the wizard: `bash server-setup.sh --install-code`.
2. Put `setup.conf` in `/etc/luckystack/` with mode 600.
3. Run the installation with the `--unattended` flag.

Anything missing from the file takes the default. Passwords are generated and saved to the same file.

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

All keys are listed on the [setup.conf settings](config.md) page.
