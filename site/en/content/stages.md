# Stages

The installation runs in stages. Each finished stage is marked, so after a failure the installation continues from where it stopped.

| Stage | Type | What it does |
|---|---|---|
| preflight | always | Hostname, time, /etc/hosts, base packages, swap when memory is short |
| database | always | MariaDB and Redis. An existing root password is not reset |
| webserver | always | nginx built from source or Apache from packages |
| php | always | PHP-FPM of the selected versions, OPcache, security settings |
| nodejs | optional | Node.js LTS: 24 by default, 26 or 22 |
| phpmyadmin | optional | phpMyAdmin or Adminer, access only by the server name and from a list of IPs |
| postgresql | optional | PostgreSQL alongside MariaDB |
| mail | optional | Postfix and Dovecot, login only over TLS |
| rspamd | optional | Rspamd and ClamAV |
| dns | optional | BIND9 and a zone template with SPF, DMARC and CAA |
| ftp | optional | PureFTPd, encrypted only |
| ssl | always | Let's Encrypt client |
| security | optional | Firewall, fail2ban, SSH and kernel hardening, automatic security updates |
| monit | optional | Monit, restarts services that went down |
| webmail | optional | Roundcube |
| ispconfig | always | The ISPConfig panel and the Add-ons group |
| hostcert | optional | A Let's Encrypt certificate for the server name, for the panel and mail |
| rcplugins | optional | Roundcube plugins: password change, autoreply and filters from the mailbox |
| maildeliver | optional | TLS for outgoing mail and hints on DNS records |
| mailsni | optional | Each domain gets its own mail certificate |
| tuning | optional | Tuning MariaDB, PHP and Postfix to the memory and CPU |
| backup | optional | Daily backup of databases and configs |
| malware | optional | rkhunter and a malware scanner that sends an email when it finds something |

## If a stage fails {#resume}

The wizard says which stage it stopped at and where the log is. After fixing the cause the installation continues:

```
luckyctl install --resume          # continue from the first unfinished stage
luckyctl install --only php        # run one stage
luckyctl install --from security   # start from a stage and go to the end
```

If the nginx build keeps failing, run a clean build without leftovers from previous attempts: `luckyctl install --clean-build --only webserver`.
